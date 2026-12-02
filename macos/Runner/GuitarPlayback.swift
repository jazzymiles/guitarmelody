import AudioToolbox
import AVFoundation
import Foundation

/// Studio guitar playback engine: sampled steel/nylon/user SoundFonts, optional
/// multi-articulation Apple electric-guitar instruments, a six-string physical
/// electric fallback, amp saturation, guitar body/cabinet EQ, studio ambience,
/// and string-aware pick articulation.
/// This engine is independent of capture: microphone audio is never monitored.
final class GuitarPlayback {
  struct VoiceKey: Hashable {
    let midi: UInt8
    let channel: UInt8
  }

  struct Articulation {
    let pitch: Int
    let string: Int?
    let fret: Int?
    let channel: UInt8
    let delay: Double
    let velocity: UInt8
    let ringDuration: Double
    let initialPitchBend: UInt16
  }

  private struct WaveguideState {
    var line: [Double]
    var index = 0
    var previousDelay = 0.0
    var allpassInput = 0.0
    var allpassOutput = 0.0
    let loopFilter: Double
    let allpassCoefficient: Double
    let loopGain: Double

    mutating func next() -> Double {
      let displacement = line[index]
      let damped = (1 - loopFilter) * displacement
        + loopFilter * previousDelay
      previousDelay = displacement
      let dispersed = allpassCoefficient * damped
        + allpassInput
        - allpassCoefficient * allpassOutput
      allpassInput = damped
      allpassOutput = dispersed
      line[index] = loopGain * dispersed
      index += 1
      if index == line.count { index = 0 }
      return displacement
    }
  }

  private struct PickupComb {
    var history: [Double]
    var index = 0
    let delay: Double
    let normalization: Double

    init(delay: Double, position: Double) {
      self.delay = max(1, delay)
      history = [Double](repeating: 0, count: max(4, Int(ceil(delay)) + 2))
      normalization = max(0.2, 2 * sin(Double.pi * position))
    }

    mutating func process(_ input: Double) -> Double {
      history[index] = input
      var readPosition = Double(index) - delay
      while readPosition < 0 { readPosition += Double(history.count) }
      let lower = Int(floor(readPosition)) % history.count
      let fraction = readPosition - floor(readPosition)
      let upper = (lower + 1) % history.count
      let delayed = history[lower] * (1 - fraction)
        + history[upper] * fraction
      index += 1
      if index == history.count { index = 0 }
      return (input - delayed) / normalization
    }
  }

  private struct BiquadState {
    let b0: Double
    let b1: Double
    let b2: Double
    let a1: Double
    let a2: Double
    var z1 = 0.0
    var z2 = 0.0

    mutating func process(_ input: Double) -> Double {
      let output = b0 * input + z1
      z1 = b1 * input - a1 * output + z2
      z2 = b2 * input - a2 * output
      return output
    }
  }

  let engine: AVAudioEngine
  private let player = AVAudioPlayerNode()
  private let clickPlayer = AVAudioPlayerNode()
  private let attackPlayers = (0..<6).map { _ in AVAudioPlayerNode() }
  private let sourceMixer = AVAudioMixerNode()
  private let amp = AVAudioUnitDistortion()
  private let bodyEQ = AVAudioUnitEQ(numberOfBands: 6)
  private let roomReverb = AVAudioUnitReverb()
  private let guitarMixer = AVAudioMixerNode()
  private var sampler: AVAudioUnitSampler?
  private let useInstalledElectricSamples: Bool
  private var loadedKey: String?
  private var installedElectricURL: URL?
  private var unavailableElectricURLs = Set<URL>()
  private(set) var sound = "acoustic"
  private(set) var electricSource = "none"
  private(set) var customSoundFontPath: String?
  private var nextAttackPlayer = 0
  private var performanceTake: UInt64 = 0
  private var voiceGeneration: UInt64 = 0
  private var voiceTokens = [VoiceKey: UInt64]()
  private var physicalTokens = [UInt8: UInt64]()
  private var physicalStarts = [UInt8: DispatchWorkItem]()
  private var noteOns = [VoiceKey: DispatchWorkItem]()
  private var noteOffs = [VoiceKey: DispatchWorkItem]()
  private var bendSettles = [VoiceKey: DispatchWorkItem]()
  private var configurationObserver: NSObjectProtocol?
  private var needsGraphReconnect = false
  static let systemBankURL = URL(
    fileURLWithPath: "/System/Library/Components/CoreAudio.component/Contents/Resources/gs_instruments.dls"
  )

  init(
    engine: AVAudioEngine = AVAudioEngine(),
    useInstalledElectricSamples: Bool = true
  ) {
    self.engine = engine
    self.useInstalledElectricSamples = useInstalledElectricSamples
    engine.attach(player)
    engine.attach(clickPlayer)
    for attackPlayer in attackPlayers { engine.attach(attackPlayer) }
    engine.attach(sourceMixer)
    engine.attach(amp)
    engine.attach(bodyEQ)
    engine.attach(roomReverb)
    engine.attach(guitarMixer)
    amp.loadFactoryPreset(.multiDistortedCubed)
    amp.preGain = -8
    amp.wetDryMix = 0
    roomReverb.loadFactoryPreset(.smallRoom)
    roomReverb.wetDryMix = 13
    guitarMixer.outputVolume = 0.85
    engine.connect(sourceMixer, to: amp, format: nil)
    engine.connect(amp, to: bodyEQ, format: nil)
    engine.connect(bodyEQ, to: roomReverb, format: nil)
    engine.connect(roomReverb, to: guitarMixer, format: nil)
    engine.connect(guitarMixer, to: engine.mainMixerNode, format: nil)
    let monoFormat = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1)
    for (index, attackPlayer) in attackPlayers.enumerated() {
      engine.connect(
        attackPlayer,
        to: sourceMixer,
        fromBus: 0,
        toBus: AVAudioNodeBus(index),
        format: monoFormat
      )
    }
    engine.connect(player, to: engine.mainMixerNode, format: monoFormat)
    engine.connect(clickPlayer, to: engine.mainMixerNode, format: monoFormat)
    configureToneChain(for: "acoustic")
    configurationObserver = NotificationCenter.default.addObserver(
      forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil
    ) { [weak self] _ in
      DispatchQueue.main.async { [weak self] in
        guard let self, !self.engine.isInManualRenderingMode else { return }
        self.needsGraphReconnect = true
      }
    }
  }

  func setCustomSoundFont(path: String?) {
    if customSoundFontPath != path {
      customSoundFontPath = path
      if loadedKey?.hasPrefix("custom:") == true {
        loadedKey = nil
      }
    }
  }

  func validateAndSetCustomSoundFont(path: String?) throws {
    guard let path, !path.isEmpty else {
      setCustomSoundFont(path: nil)
      return
    }
    let url = URL(fileURLWithPath: path)
    guard FileManager.default.isReadableFile(atPath: url.path) else {
      throw Self.failure("Файл SoundFont не найден или недоступен для чтения.")
    }
    let probe = AVAudioUnitSampler()
    let (bankMSB, bankLSB, program) = Self.detectBestGuitarPreset(at: url)
    do {
      try probe.loadSoundBankInstrument(at: url, program: program, bankMSB: bankMSB, bankLSB: bankLSB)
    } catch {
      throw Self.failure("Файл не является поддерживаемым SoundFont (.sf2 / .dls): \(error.localizedDescription)")
    }
    setCustomSoundFont(path: path)
  }

  private static func bundledSoundFontURL(named filename: String) -> URL? {
    let fm = FileManager.default
    let bundleCandidates: [URL] = [
      Bundle.main.bundleURL
        .appendingPathComponent("Contents/Frameworks/App.framework/Resources/flutter_assets/assets/soundfonts")
        .appendingPathComponent(filename),
      Bundle.main.resourceURL?.appendingPathComponent(filename),
      URL(fileURLWithPath: fm.currentDirectoryPath)
        .appendingPathComponent("assets/soundfonts")
        .appendingPathComponent(filename),
    ].compactMap { $0 }
    return bundleCandidates.first(where: { fm.isReadableFile(atPath: $0.path) })
  }

  /// GarageBand and Logic install multi-articulation electric instruments in a
  /// shared, sandbox-readable library. Clean uses the brighter Strat source;
  /// drive prefers the warmer source before the amp. Nothing is copied or
  /// bundled, and Macs without these optional instruments use the physical
  /// six-string model below.
  private static func installedElectricInstrumentURLs(for preset: String) -> [URL] {
    let vintage = [
      "/Library/Application Support/Logic/Sampler Instruments/08 Guitars/Vintage Strat.exs",
      "/Library/Application Support/GarageBand/Instrument Library/Sampler/Sampler Instruments/Vintage Strat.exs",
    ]
    let warm = [
      "/Library/Application Support/Logic/Sampler Instruments/08 Guitars/Warm Electric.exs",
      "/Library/Application Support/GarageBand/Instrument Library/Sampler/Sampler Instruments/Warm Electric.exs",
    ]
    let candidates = (preset == "overdrive" ? warm + vintage : vintage)
      .map(URL.init(fileURLWithPath:))
    return candidates.filter {
      FileManager.default.isReadableFile(atPath: $0.path)
    }
  }

  private static func readU32LE(_ data: Data, _ offset: Int) -> Int {
    Int(data[offset])
      | (Int(data[offset + 1]) << 8)
      | (Int(data[offset + 2]) << 16)
      | (Int(data[offset + 3]) << 24)
  }

  private static func matchesFourCC(
    _ data: Data,
    _ offset: Int,
    _ a: UInt8,
    _ b: UInt8,
    _ c: UInt8,
    _ d: UInt8
  ) -> Bool {
    data[offset] == a
      && data[offset + 1] == b
      && data[offset + 2] == c
      && data[offset + 3] == d
  }

  private static func findPhdrPayloadRange(in data: Data) -> Range<Int>? {
    guard data.count >= 12,
          matchesFourCC(data, 0, 0x52, 0x49, 0x46, 0x46), // "RIFF"
          matchesFourCC(data, 8, 0x73, 0x66, 0x62, 0x6B) // "sfbk"
    else {
      return nil
    }
    var topPos = 12
    while topPos + 8 <= data.count {
      let chunkSize = readU32LE(data, topPos + 4)
      guard chunkSize >= 0 else { break }
      let payloadStart = topPos + 8
      let payloadEnd = min(data.count, payloadStart + chunkSize)
      if matchesFourCC(data, topPos, 0x4C, 0x49, 0x53, 0x54), // "LIST"
         payloadStart + 4 <= payloadEnd,
         matchesFourCC(data, payloadStart, 0x70, 0x64, 0x74, 0x61) // "pdta"
      {
        var subPos = payloadStart + 4
        while subPos + 8 <= payloadEnd {
          let subSize = readU32LE(data, subPos + 4)
          guard subSize >= 0 else { break }
          let subPayload = subPos + 8
          let subEnd = min(payloadEnd, subPayload + subSize)
          if matchesFourCC(data, subPos, 0x70, 0x68, 0x64, 0x72) { // "phdr"
            return subPayload..<subEnd
          }
          let aligned = subSize + (subSize & 1)
          if subPayload > payloadEnd - aligned { break }
          subPos = subPayload + aligned
        }
      }
      let aligned = chunkSize + (chunkSize & 1)
      if payloadStart > data.count - aligned { break }
      topPos = payloadStart + aligned
    }
    return nil
  }

  /// Inspects RIFF SF2 `pdta -> phdr` records in O(1) header jumps (skipping `sdta`
  /// audio waveforms) so both single-instrument guitar `.sf2` files (bank 0, preset 0)
  /// and full 128-preset General MIDI `.sf2` banks automatically select a guitar program
  /// instead of Acoustic Grand Piano.
  private static func detectBestGuitarPreset(at url: URL) -> (UInt8, UInt8, UInt8) {
    let defaultMelodic = UInt8(kAUSampler_DefaultMelodicBankMSB)
    guard url.pathExtension.lowercased() == "sf2",
          let data = try? Data(contentsOf: url, options: [.mappedIfSafe]),
          let phdrRange = findPhdrPayloadRange(in: data) else {
      return (defaultMelodic, 0, 0)
    }
    var pos = phdrRange.lowerBound
    let limit = phdrRange.upperBound
    var presets = [(bank: UInt16, program: UInt16)]()
    while pos + 38 <= limit {
      let prog = UInt16(data[pos + 20]) | (UInt16(data[pos + 21]) << 8)
      let bank = UInt16(data[pos + 22]) | (UInt16(data[pos + 23]) << 8)
      if pos + 38 < limit && prog <= 127 && bank <= 127 {
        presets.append((bank: bank, program: prog))
      }
      pos += 38
    }
    for preferred: UInt16 in [25, 24, 27, 26, 0] {
      if presets.contains(where: { $0.bank == 0 && $0.program == preferred }) {
        return (defaultMelodic, 0, UInt8(preferred))
      }
    }
    if let first = presets.first {
      return (defaultMelodic, UInt8(first.bank & 0x7F), UInt8(first.program & 0x7F))
    }
    return (defaultMelodic, 0, 0)
  }

  private func configureToneChain(for preset: String) {
    guard bodyEQ.bands.count >= 6 else { return }
    let lowCut = bodyEQ.bands[0]
    let body = bodyEQ.bands[1]
    let lowMid = bodyEQ.bands[2]
    let presence = bodyEQ.bands[3]
    let air = bodyEQ.bands[4]
    let highCut = bodyEQ.bands[5]

    lowCut.filterType = .highPass
    body.filterType = .parametric
    lowMid.filterType = .parametric
    presence.filterType = .parametric
    air.filterType = .parametric
    highCut.filterType = .lowPass
    for band in bodyEQ.bands {
      band.bypass = false
    }

    switch preset {
    case "nylon":
      lowCut.frequency = 52; lowCut.bandwidth = 0.7
      body.frequency = 98; body.bandwidth = 1.1; body.gain = 2.2
      lowMid.frequency = 340; lowMid.bandwidth = 1.0; lowMid.gain = -2.0
      presence.frequency = 2450; presence.bandwidth = 1.2; presence.gain = 1.4
      air.frequency = 6500; air.bandwidth = 1.0; air.gain = -0.5
      highCut.frequency = 9600; highCut.bandwidth = 0.7
      amp.preGain = -10; amp.wetDryMix = 0
      roomReverb.wetDryMix = 15
      guitarMixer.outputVolume = 0.84
    case "electric":
      // Clean combo: gentle non-linearity and the bandwidth of a real guitar speaker.
      lowCut.frequency = 72; lowCut.bandwidth = 0.72
      body.frequency = 120; body.bandwidth = 1.0; body.gain = 1.4
      lowMid.frequency = 390; lowMid.bandwidth = 1.05; lowMid.gain = -2.2
      presence.frequency = 2200; presence.bandwidth = 0.9; presence.gain = 2.0
      air.frequency = 4300; air.bandwidth = 1.0; air.gain = 0.7
      highCut.frequency = 7200; highCut.bandwidth = 0.72
      amp.preGain = -7; amp.wetDryMix = 11
      roomReverb.wetDryMix = 10
      guitarMixer.outputVolume = electricSource == "installed" ? 0.90 : 0.76
    case "overdrive":
      // Tube-like saturation into a closed 4x12 cabinet contour.
      lowCut.frequency = 82; lowCut.bandwidth = 0.72
      body.frequency = 125; body.bandwidth = 1.0; body.gain = 1.0
      lowMid.frequency = 360; lowMid.bandwidth = 1.0; lowMid.gain = -2.0
      presence.frequency = 1250; presence.bandwidth = 0.9; presence.gain = 2.7
      air.frequency = 3100; air.bandwidth = 0.9; air.gain = 1.5
      highCut.frequency = 5400; highCut.bandwidth = 0.72
      amp.preGain = electricSource == "installed" ? 0 : 3
      amp.wetDryMix = electricSource == "installed" ? 48 : 55
      roomReverb.wetDryMix = 8
      guitarMixer.outputVolume = electricSource == "installed" ? 0.54 : 0.56
    case "custom":
      lowCut.frequency = 38; lowCut.bandwidth = 0.7
      body.frequency = 105; body.bandwidth = 1.1; body.gain = 1.2
      lowMid.frequency = 330; lowMid.bandwidth = 1.0; lowMid.gain = -1.2
      presence.frequency = 3200; presence.bandwidth = 1.2; presence.gain = 1.2
      air.frequency = 7200; air.bandwidth = 1.0; air.gain = 0
      highCut.frequency = 12000; highCut.bandwidth = 0.7
      amp.preGain = -10; amp.wetDryMix = 0
      roomReverb.wetDryMix = 13
      guitarMixer.outputVolume = 0.85
    default: // "acoustic" — Dreadnought steel-string spruce/rosewood body
      lowCut.frequency = 52; lowCut.bandwidth = 0.7
      body.frequency = 105; body.bandwidth = 1.1; body.gain = 2.4
      lowMid.frequency = 320; lowMid.bandwidth = 1.0; lowMid.gain = -2.4
      presence.frequency = 3600; presence.bandwidth = 1.1; presence.gain = 2.6
      air.frequency = 7800; air.bandwidth = 1.0; air.gain = 0.8
      highCut.frequency = 11500; highCut.bandwidth = 0.7
      amp.preGain = -10; amp.wetDryMix = 0
      roomReverb.wetDryMix = 13
      guitarMixer.outputVolume = 0.88
    }
  }

  private func ensureEngineRunning() throws {
    if needsGraphReconnect && !engine.isInManualRenderingMode {
      needsGraphReconnect = false
      engine.stop()
      if let previous = sampler {
        engine.detach(previous)
        sampler = nil
      }
      loadedKey = nil
      installedElectricURL = nil
      let monoFormat = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1)
      engine.connect(sourceMixer, to: amp, format: nil)
      engine.connect(amp, to: bodyEQ, format: nil)
      engine.connect(bodyEQ, to: roomReverb, format: nil)
      engine.connect(roomReverb, to: guitarMixer, format: nil)
      engine.connect(guitarMixer, to: engine.mainMixerNode, format: nil)
      for (index, attackPlayer) in attackPlayers.enumerated() {
        engine.connect(
          attackPlayer,
          to: sourceMixer,
          fromBus: 0,
          toBus: AVAudioNodeBus(index),
          format: monoFormat
        )
      }
      engine.connect(player, to: engine.mainMixerNode, format: monoFormat)
      engine.connect(clickPlayer, to: engine.mainMixerNode, format: monoFormat)
      try select(sound: sound)
    }
    if !engine.isRunning { try engine.start() }
  }

  private static let standardOpenPitch = [
    1: 64, 2: 59, 3: 55, 4: 50, 5: 45, 6: 40,
  ]

  /// Builds a deterministic performance plan while retaining the physical
  /// string/fret identity that plain MIDI normally throws away.
  static func makeArticulationPlan(
    notes: [Int],
    strings: [Int]? = nil,
    frets: [Int]? = nil,
    duration: Double,
    sound: String,
    stroke: String?,
    take: UInt64 = 0
  ) -> [Articulation] {
    struct InputVoice {
      let pitch: Int
      let string: Int?
      let fret: Int?
      let sourceIndex: Int
    }

    var usedStrings = Set<Int>()
    var inputs = [InputVoice]()
    for (index, pitch) in notes.enumerated() where (24...127).contains(pitch) {
      let suppliedString = strings.flatMap { index < $0.count ? $0[index] : nil }
      let suppliedFret = frets.flatMap { index < $0.count ? $0[index] : nil }
      var resolvedString = suppliedString.flatMap { (1...6).contains($0) ? $0 : nil }

      if resolvedString == nil {
        let candidates = (1...6).compactMap { guitarString -> (Int, Int)? in
          guard !usedStrings.contains(guitarString),
                let open = standardOpenPitch[guitarString] else { return nil }
          let fret = pitch - open
          return (0...24).contains(fret) ? (guitarString, fret) : nil
        }
        resolvedString = candidates.min {
          $0.1 == $1.1 ? $0.0 > $1.0 : $0.1 < $1.1
        }?.0
      }
      if let resolvedString { usedStrings.insert(resolvedString) }
      let inferredFret = resolvedString.flatMap { standardOpenPitch[$0] }.map { pitch - $0 }
      let resolvedFret = suppliedFret.flatMap { $0 >= 0 ? $0 : nil } ?? inferredFret
      inputs.append(InputVoice(
        pitch: pitch,
        string: resolvedString,
        fret: resolvedFret,
        sourceIndex: index
      ))
    }

    let upward = stroke == "up"
    inputs.sort { lhs, rhs in
      if let ls = lhs.string, let rs = rhs.string, ls != rs {
        return upward ? ls < rs : ls > rs
      }
      if lhs.pitch != rhs.pitch {
        return upward ? lhs.pitch > rhs.pitch : lhs.pitch < rhs.pitch
      }
      return lhs.sourceIndex < rhs.sourceIndex
    }

    let step = stroke == "arpeggio" ? 0.024 : (upward ? 0.009 : 0.011)
    let baseVelocity: Int
    let ringAllowance: Double
    switch sound {
    case "nylon": baseVelocity = 82; ringAllowance = 0.08
    case "electric": baseVelocity = 88; ringAllowance = 0.24
    case "overdrive": baseVelocity = 98; ringAllowance = 0.18
    case "custom": baseVelocity = 92; ringAllowance = 0
    default: baseVelocity = 94; ringAllowance = 0.20
    }

    return inputs.enumerated().map { position, voice in
      let stringSeed = UInt64(voice.string ?? (position % 6 + 1))
      let fretSeed = UInt64(max(0, voice.fret ?? 0))
      let seed = take &* 1_103_515_247
        &+ UInt64(voice.pitch) &* 2_654_435_761
        &+ stringSeed &* 97
        &+ fretSeed &* 17
        &+ UInt64(position) &* 53
      let humanVelocity = Int(seed % 9) - 4
      let edgeContour = position == 0 ? 4 : (position == inputs.count - 1 ? 2 : -1)
      let directionContour = upward ? -3 : 0
      let openStringLift = voice.fret == 0 ? 2 : 0
      let highFretSoftening = min(5, max(0, voice.fret ?? 0) / 5)
      let velocity = UInt8(max(64, min(
        116,
        baseVelocity + humanVelocity + edgeContour + directionContour
          + openStringLift - highFretSoftening
      )))
      let jitter = position == 0 ? 0 : (Double(Int(seed % 5) - 2) * 0.00055)
      let delay = max(0, Double(position) * step + jitter)
      let channel = UInt8(max(0, min(5, (voice.string ?? (position % 6 + 1)) - 1)))
      let bendRange: Int
      switch sound {
      case "electric", "overdrive": bendRange = 95
      case "nylon": bendRange = 28
      default: bendRange = 52
      }
      let pitchBend = UInt16(min(16_383, 8192 + bendRange + Int(seed % 75)))
      return Articulation(
        pitch: voice.pitch,
        string: voice.string,
        fret: voice.fret,
        channel: channel,
        delay: delay,
        velocity: velocity,
        ringDuration: min(8, duration + ringAllowance),
        initialPitchBend: pitchBend
      )
    }
  }

  private static func randomSample(_ state: inout UInt64) -> Double {
    state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
    return Double(Int64(bitPattern: state) >> 33) / Double(1 << 30)
  }

  private static func makeWaveguide(
    frequency: Double,
    sampleRate: Double,
    loopFilter: Double,
    t60: Double,
    pickPosition: Double,
    velocity: Double,
    seed: UInt64
  ) -> WaveguideState {
    let period = sampleRate / frequency
    var delayLength = max(2, Int(floor(period - loopFilter)))
    var fractionalDelay = period - Double(delayLength) - loopFilter
    while fractionalDelay < 0 && delayLength > 2 {
      delayLength -= 1
      fractionalDelay += 1
    }
    while fractionalDelay >= 1 {
      delayLength += 1
      fractionalDelay -= 1
    }
    let allpass = fractionalDelay <= 0.000_001
      ? 1.0
      : (1 - fractionalDelay) / (1 + fractionalDelay)
    let loopGain = min(0.9998, exp(-6.907_755 / (max(0.5, t60) * frequency)))

    var rng = seed
    var noise = [Double](repeating: 0, count: delayLength)
    var smoothedNoise = 0.0
    let pickLowPass = 0.76 - 0.50 * velocity
    for index in 0..<delayLength {
      let white = randomSample(&rng)
      smoothedNoise = pickLowPass * smoothedNoise + (1 - pickLowPass) * white
      noise[index] = smoothedNoise
    }

    let position = min(0.92, max(0.05, pickPosition))
    let pickOffset = max(1, min(delayLength - 1, Int((position * period).rounded())))
    let hardness = 0.045 + 0.16 * velocity
    var line = [Double](repeating: 0, count: delayLength)
    for index in 0..<delayLength {
      let x = Double(index) / Double(max(1, delayLength - 1))
      let triangle = x < position
        ? x / position
        : (1 - x) / (1 - position)
      let pickNoise = noise[index]
        - 0.58 * noise[(index + delayLength - pickOffset) % delayLength]
      line[index] = triangle + hardness * pickNoise
    }
    let mean = line.reduce(0, +) / Double(line.count)
    var energy = 0.0
    for index in line.indices {
      line[index] -= mean
      energy += line[index] * line[index]
    }
    let rms = sqrt(energy / Double(line.count))
    let scale = rms > 0.000_001 ? 0.30 / rms : 1
    for index in line.indices { line[index] *= scale }
    return WaveguideState(
      line: line,
      loopFilter: loopFilter,
      allpassCoefficient: allpass,
      loopGain: loopGain
    )
  }

  private static func pickupResonance(
    sampleRate: Double,
    frequency: Double,
    q: Double,
    gainDB: Double
  ) -> BiquadState {
    let amplitude = pow(10, gainDB / 40)
    let omega = 2 * Double.pi * frequency / sampleRate
    let alpha = sin(omega) / (2 * q)
    let a0 = 1 + alpha / amplitude
    return BiquadState(
      b0: (1 + alpha * amplitude) / a0,
      b1: (-2 * cos(omega)) / a0,
      b2: (1 - alpha * amplitude) / a0,
      a1: (-2 * cos(omega)) / a0,
      a2: (1 - alpha / amplitude) / a0
    )
  }

  /// Renders the raw output of a physically modelled steel string and magnetic
  /// pickups. Clean and drive share this source; their amplifier/cabinet chains
  /// shape it later in the AVAudioEngine graph.
  static func renderModeledElectricVoice(
    articulation: Articulation,
    sound: String,
    take: UInt64,
    voiceCount: Int,
    includeDelay: Bool = true,
    sampleRate: Double = 44_100
  ) -> AVAudioPCMBuffer? {
    guard let format = AVAudioFormat(
      standardFormatWithSampleRate: sampleRate,
      channels: 1
    ) else { return nil }
    let leadFrames = includeDelay
      ? max(0, Int((articulation.delay * sampleRate).rounded()))
      : 0
    let releaseT60 = sound == "overdrive" ? 0.28 : 0.34
    let voiceSeconds = min(5, max(0.55, articulation.ringDuration + releaseT60))
    let voiceFrames = max(64, Int((voiceSeconds * sampleRate).rounded()))
    let totalFrames = leadFrames + voiceFrames
    guard let buffer = AVAudioPCMBuffer(
      pcmFormat: format,
      frameCapacity: AVAudioFrameCount(totalFrames)
    ), let output = buffer.floatChannelData?[0] else { return nil }
    buffer.frameLength = AVAudioFrameCount(totalFrames)
    for index in 0..<totalFrames { output[index] = 0 }

    let guitarString = min(6, max(1, articulation.string ?? Int(articulation.channel) + 1))
    let fret = max(0, articulation.fret ?? 0)
    let frequency = 440 * pow(2, Double(articulation.pitch - 69) / 12)
    let velocity = min(1, max(0, Double(Int(articulation.velocity) - 1) / 126))
    let loopFilters: [Double] = [0, 0.075, 0.085, 0.10, 0.14, 0.15, 0.16]
    let openT60: [Double] = [0, 3.0, 3.4, 3.8, 4.3, 4.8, 5.2]
    let fretDecay = max(0.72, 1 - 0.010 * Double(fret))
    let t60 = openT60[guitarString] * fretDecay

    let seed = take &* 1_103_515_247
      &+ UInt64(articulation.pitch) &* 2_654_435_761
      &+ UInt64(guitarString) &* 104_729
      &+ UInt64(fret) &* 7_919
    let pickJitter = (Double(Int(seed % 2_001) - 1_000) / 1_000) * 0.012
    let fretScale = pow(2, Double(fret) / 12)
    let basePickPosition = sound == "overdrive" ? 0.13 : 0.17
    let pickPosition = min(
      0.92,
      max(0.05, (basePickPosition - 0.025 * velocity + pickJitter) * fretScale)
    )
    var primary = makeWaveguide(
      frequency: frequency,
      sampleRate: sampleRate,
      loopFilter: loopFilters[guitarString],
      t60: t60,
      pickPosition: pickPosition,
      velocity: velocity,
      seed: seed
    )
    let polarizationCents = 0.25 + Double(6 - guitarString) * 0.13
    let secondFrequency = frequency * pow(2, polarizationCents / 1_200)
    var secondary = makeWaveguide(
      frequency: secondFrequency,
      sampleRate: sampleRate,
      loopFilter: min(0.22, loopFilters[guitarString] + 0.018),
      t60: t60 * 0.75,
      pickPosition: min(0.92, pickPosition * 1.035),
      velocity: velocity,
      seed: seed ^ 0x9E37_79B9_7F4A_7C15
    )

    let period = sampleRate / frequency
    let relativeScale = pow(2, Double(fret) / 12)
    let pickupOnePosition: Double
    let pickupTwoPosition: Double
    let pickupOneMix: Double
    if sound == "overdrive" {
      pickupOnePosition = min(0.92, 0.078 * relativeScale)
      pickupTwoPosition = min(0.92, 0.102 * relativeScale)
      pickupOneMix = 0.50
    } else {
      pickupOnePosition = min(0.92, 0.235 * relativeScale)
      pickupTwoPosition = min(0.92, 0.075 * relativeScale)
      pickupOneMix = 0.60
    }
    var pickupOne = PickupComb(
      delay: pickupOnePosition * period,
      position: pickupOnePosition
    )
    var pickupTwo = PickupComb(
      delay: pickupTwoPosition * period,
      position: pickupTwoPosition
    )
    var resonance = pickupResonance(
      sampleRate: sampleRate,
      frequency: sound == "overdrive" ? 2_800 : 3_800,
      q: sound == "overdrive" ? 0.9 : 1.0,
      gainDB: sound == "overdrive" ? 2.0 : 3.0
    )
    let cableCutoff = sound == "overdrive" ? 7_200.0 : 8_500.0
    let cableCoefficient = exp(-2 * Double.pi * cableCutoff / sampleRate)
    let velocityCoefficient = exp(-2 * Double.pi * 7_000 / sampleRate)
    var cableLowPass = 0.0
    var velocityLowPass = 0.0
    var previousPickup = 0.0
    var previousDCInput = 0.0
    var dcOutput = 0.0
    var noiseState = seed ^ 0xD1B5_4A32_D192_ED03
    var previousNoise = 0.0

    let velocityAmplitude = 0.18 + 0.82 * pow(velocity, 1.55)
    let chordNormalization = sqrt(1 + 0.34 * Double(max(0, voiceCount - 1)))
    let outputGain = (sound == "overdrive" ? 0.55 : 0.60)
      * velocityAmplitude / chordNormalization
    let pickNoiseGain = 0.002 + 0.010 * velocity * velocity
    let fadeFrames = max(32, Int(0.025 * sampleRate))
    let pickEnvelopeStep = exp(-620 / sampleRate)
    var pickEnvelope = 1.0
    let releaseStartFrame = Int(articulation.ringDuration * sampleRate)
    let releaseStep = exp(-6.907_755 / (releaseT60 * sampleRate))
    var release = 1.0

    for frame in 0..<voiceFrames {
      let time = Double(frame) / sampleRate
      let displacement = primary.next() + 0.13 * secondary.next()
      let firstPickup = pickupOne.process(displacement)
      let secondPickup = pickupTwo.process(displacement)
      var pickup = pickupOneMix * firstPickup
        + (1 - pickupOneMix) * secondPickup
      let derivative = (pickup - previousPickup)
        * sampleRate / (2 * Double.pi * frequency)
      previousPickup = pickup
      let softenedVelocity = derivative / (1 + 0.5 * abs(derivative))
      velocityLowPass = velocityCoefficient * velocityLowPass
        + (1 - velocityCoefficient) * softenedVelocity
      pickup = 0.90 * pickup + 0.10 * velocityLowPass

      let dcBlocked = pickup - previousDCInput + 0.995 * dcOutput
      previousDCInput = pickup
      dcOutput = dcBlocked
      let white = randomSample(&noiseState)
      let pickNoise = white - 0.82 * previousNoise
      previousNoise = white
      let excited = dcBlocked + pickNoiseGain * pickEnvelope * pickNoise
      pickEnvelope *= pickEnvelopeStep
      let resonant = resonance.process(excited)
      cableLowPass = cableCoefficient * cableLowPass
        + (1 - cableCoefficient) * resonant

      let onset = min(1, time / 0.0008)
      let tail = min(1, Double(voiceFrames - frame) / Double(fadeFrames))
      if frame >= releaseStartFrame { release *= releaseStep }
      let value = outputGain * onset * tail * release * cableLowPass
      let safeValue = value.isFinite ? value : 0
      output[leadFrames + frame] = Float(max(-0.95, min(0.95, safeValue)))
    }
    return buffer
  }

  private func stopVoices(on channel: UInt8) {
    let keys = voiceTokens.keys.filter { $0.channel == channel }
    for key in keys {
      noteOns.removeValue(forKey: key)?.cancel()
      noteOffs.removeValue(forKey: key)?.cancel()
      bendSettles.removeValue(forKey: key)?.cancel()
      sampler?.stopNote(key.midi, onChannel: key.channel)
      sampler?.sendPitchBend(8192, onChannel: key.channel)
      voiceTokens.removeValue(forKey: key)
    }
  }

  private func triggerVoice(_ articulation: Articulation, key: VoiceKey, token: UInt64) {
    guard voiceTokens[key] == token, let sampler else { return }
    bendSettles.removeValue(forKey: key)?.cancel()
    sampler.stopNote(key.midi, onChannel: key.channel)
    let bend = engine.isInManualRenderingMode ? UInt16(8192) : articulation.initialPitchBend
    sampler.sendPitchBend(bend, onChannel: key.channel)
    sampler.sendController(11, withValue: 120, onChannel: key.channel)
    sampler.startNote(
      key.midi,
      withVelocity: articulation.velocity,
      onChannel: key.channel
    )
    noteOns.removeValue(forKey: key)

    guard bend != 8192 else { return }
    let settle = DispatchWorkItem { [weak self] in
      guard let self, self.voiceTokens[key] == token else { return }
      self.sampler?.sendPitchBend(8192, onChannel: key.channel)
      self.bendSettles.removeValue(forKey: key)
    }
    bendSettles[key] = settle
    let settleDelay = 0.032 + Double((articulation.fret ?? 0) % 4) * 0.004
    DispatchQueue.main.asyncAfter(deadline: .now() + settleDelay, execute: settle)
  }

  /// A short, shaped pick/finger transient restores the non-periodic attack
  /// missing from one-layer GM SoundFonts. It is intentionally subtle.
  private func playAttackLayer(_ plan: [Articulation]) {
    guard !plan.isEmpty,
          let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1) else { return }
    let sampleRate = format.sampleRate
    let modeledSeconds: Double
    switch sound {
    case "electric": modeledSeconds = 0.09
    case "overdrive": modeledSeconds = 0.085
    case "acoustic": modeledSeconds = 0.08
    default: modeledSeconds = 0.045
    }
    let endTime = (plan.map(\.delay).max() ?? 0) + modeledSeconds
    let frames = AVAudioFrameCount(max(64, Int(ceil(endTime * sampleRate))))
    guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames),
          let output = buffer.floatChannelData?[0] else { return }
    buffer.frameLength = frames
    for index in 0..<Int(frames) { output[index] = 0 }

    let gain: Double
    let decay: Double
    let clickFrequency: Double
    switch sound {
    case "nylon": gain = 0.007; decay = 145; clickFrequency = 1450
    case "electric": gain = 0.016; decay = 120; clickFrequency = 2600
    case "overdrive": gain = 0.013; decay = 105; clickFrequency = 2200
    case "custom": gain = 0.006; decay = 135; clickFrequency = 2100
    default: gain = 0.014; decay = 125; clickFrequency = 2350
    }

    for articulation in plan {
      let velocityScale = Double(articulation.velocity) / 96.0
      let start = min(Int(frames) - 1, max(0, Int(articulation.delay * sampleRate)))
      let count = min(Int(0.030 * sampleRate), Int(frames) - start)
      var rng = UInt64(articulation.pitch * 7919 + Int(articulation.channel) * 104729)
        &+ performanceTake &* 65_537
      var previousNoise = 0.0
      for offset in 0..<count {
        rng = rng &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        let white = Double(Int64(bitPattern: rng) >> 33) / Double(1 << 30)
        let highPassed = white - 0.78 * previousNoise
        previousNoise = white
        let t = Double(offset) / sampleRate
        let attack = min(1, t / 0.0007)
        let envelope = attack * exp(-decay * t)
        let tone = sin(2 * Double.pi * (clickFrequency + Double(articulation.pitch) * 3.5) * t)
        let raw = gain * velocityScale * envelope * (0.72 * highPassed + 0.28 * tone)
        let shaped = sound == "overdrive" ? tanh(2.2 * raw) / 2.2 : raw
        output[start + offset] += Float(shaped)
      }

      // Blend only the initial vibration from a varying physical-string model.
      // The sampled instrument remains the body/sustain, while this layer makes
      // consecutive attacks and different strings stop sounding cloned.
      guard modeledSeconds > 0.05 else { continue }
      let frequency = 440.0 * pow(2.0, Double(articulation.pitch - 69) / 12.0)
      let delayLength = max(8, Int((sampleRate / frequency).rounded()))
      var ring = [Double](repeating: 0, count: delayLength)
      var excitationLowPass = 0.0
      let pickOffset = max(1, delayLength / 5)
      var burst = [Double](repeating: 0, count: delayLength)
      for index in 0..<delayLength {
        rng = rng &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        let white = Double(Int64(bitPattern: rng) >> 33) / Double(1 << 30)
        excitationLowPass = 0.58 * excitationLowPass + 0.42 * white
        burst[index] = excitationLowPass
      }
      for index in 0..<delayLength {
        ring[index] = burst[index]
          - 0.48 * burst[(index + delayLength - pickOffset) % delayLength]
      }

      let modelGain: Double
      let loss: Double
      switch sound {
      case "electric": modelGain = 0.018; loss = 0.9962
      case "overdrive": modelGain = 0.014; loss = 0.9955
      default: modelGain = 0.012; loss = 0.9958
      }
      let modelCount = min(Int(modeledSeconds * sampleRate), Int(frames) - start)
      var cursor = 0
      var previousString = 0.0
      var pickupPrevious = 0.0
      var cabinetLowPass = 0.0
      var bodyLow = 0.0
      for offset in 0..<modelCount {
        let string = ring[cursor]
        let next = loss * (0.62 * string + 0.38 * previousString)
        previousString = string
        ring[cursor] = next
        cursor += 1
        if cursor == delayLength { cursor = 0 }

        let pickup = string - 0.46 * pickupPrevious
        pickupPrevious = string
        cabinetLowPass = 0.66 * cabinetLowPass + 0.34 * pickup
        bodyLow = 0.96 * bodyLow + 0.04 * string
        var modeled = sound == "acoustic"
          ? string + 0.28 * bodyLow
          : cabinetLowPass
        if sound == "overdrive" { modeled = tanh(2.8 * modeled) / 2.8 }
        let t = Double(offset) / sampleRate
        let onset = min(1, t / 0.0012)
        let tail = min(1, Double(modelCount - offset) / (0.012 * sampleRate))
        output[start + offset] += Float(
          modelGain * velocityScale * onset * tail * modeled
        )
      }
    }
    for index in 0..<Int(frames) {
      output[index] = tanh(output[index])
    }
    let attackPlayer = attackPlayers[nextAttackPlayer % attackPlayers.count]
    nextAttackPlayer = (nextAttackPlayer + 1) % attackPlayers.count
    attackPlayer.stop()
    attackPlayer.scheduleBuffer(buffer)
    attackPlayer.play()
  }

  private func playModeledElectric(_ plan: [Articulation]) throws {
    let manualRendering = engine.isInManualRenderingMode
    var rendered = [(Articulation, AVAudioPCMBuffer)]()
    rendered.reserveCapacity(plan.count)
    for articulation in plan {
      physicalStarts.removeValue(forKey: articulation.channel)?.cancel()
      guard let buffer = Self.renderModeledElectricVoice(
        articulation: articulation,
        sound: sound,
        take: performanceTake,
        voiceCount: plan.count,
        includeDelay: manualRendering
      ) else {
        throw Self.failure("Не удалось смоделировать электрогитарную струну.")
      }
      rendered.append((articulation, buffer))
    }

    for (articulation, buffer) in rendered {
      let player = attackPlayers[Int(articulation.channel) % attackPlayers.count]
      voiceGeneration &+= 1
      let token = voiceGeneration
      physicalTokens[articulation.channel] = token
      let start = { [weak self, weak player] in
        guard let self, let player,
              self.physicalTokens[articulation.channel] == token else { return }
        player.stop()
        player.scheduleBuffer(buffer)
        player.play()
        self.physicalStarts.removeValue(forKey: articulation.channel)
      }
      if manualRendering || articulation.delay <= 0.0001 {
        start()
      } else {
        let item = DispatchWorkItem(block: start)
        physicalStarts[articulation.channel] = item
        DispatchQueue.main.asyncAfter(
          deadline: .now() + articulation.delay,
          execute: item
        )
      }
    }
  }

  func select(sound requested: String) throws {
    guard ["reference", "acoustic", "nylon", "electric", "overdrive", "custom"].contains(requested) else {
      throw Self.failure("Неизвестный тембр воспроизведения.")
    }
    let modeledElectric = requested == "electric" || requested == "overdrive"
    if modeledElectric {
      guard requested != sound || loadedKey?.hasSuffix(":\(requested)") != true else {
        return
      }
      let targetInstruments = useInstalledElectricSamples
        ? Self.installedElectricInstrumentURLs(for: requested).filter {
          !unavailableElectricURLs.contains($0)
        }
        : []
      let targetInstrument = targetInstruments.first
      if electricSource == "installed", sampler != nil,
         installedElectricURL == targetInstrument {
        silence()
        configureToneChain(for: requested)
        loadedKey = "installed:\(requested)"
        sound = requested
        return
      }
      silence()
      if let previous = sampler { engine.detach(previous) }
      sampler = nil
      installedElectricURL = nil
      electricSource = "physical"
      for instrumentURL in targetInstruments where sampler == nil {
        let replacement = AVAudioUnitSampler()
        engine.attach(replacement)
        engine.connect(
          replacement,
          to: sourceMixer,
          fromBus: 0,
          toBus: AVAudioNodeBus(attackPlayers.count),
          format: nil
        )
        do {
          try replacement.loadInstrument(at: instrumentURL)
          replacement.overallGain = -5.0
          sampler = replacement
          installedElectricURL = instrumentURL
          electricSource = "installed"
        } catch {
          unavailableElectricURLs.insert(instrumentURL)
          engine.detach(replacement)
        }
      }
      configureToneChain(for: requested)
      loadedKey = "\(electricSource):\(requested)"
      sound = requested
      return
    }
    let desiredKey: String
    if requested == "custom" {
      desiredKey = "custom:\(customSoundFontPath ?? "")"
    } else {
      desiredKey = requested
    }
    guard requested != sound || (requested != "reference" && loadedKey != desiredKey) else { return }

    if requested != "reference" && loadedKey != desiredKey {
      let defaultMSB = UInt8(kAUSampler_DefaultMelodicBankMSB)
      let bankURL: URL
      let bankMSB: UInt8
      let bankLSB: UInt8
      let bankProgram: UInt8

      switch requested {
      case "custom":
        guard let customPath = customSoundFontPath, !customPath.isEmpty,
              FileManager.default.isReadableFile(atPath: customPath) else {
          throw Self.failure("Выберите файл SoundFont (.sf2) в настройках воспроизведения.")
        }
        let url = URL(fileURLWithPath: customPath)
        let (msb, lsb, prog) = Self.detectBestGuitarPreset(at: url)
        let probe = AVAudioUnitSampler()
        try probe.loadSoundBankInstrument(at: url, program: prog, bankMSB: msb, bankLSB: lsb)
        bankURL = url
        bankMSB = msb
        bankLSB = lsb
        bankProgram = prog
      case "acoustic":
        if let sf2 = Self.bundledSoundFontURL(named: "acoustic_steel.sf2") {
          bankURL = sf2
          bankMSB = defaultMSB
          bankLSB = 0
          bankProgram = 0
        } else {
          guard FileManager.default.isReadableFile(atPath: Self.systemBankURL.path) else {
            throw Self.failure("Гитарный банк звуков недоступен.")
          }
          bankURL = Self.systemBankURL
          bankMSB = defaultMSB
          bankLSB = 0
          bankProgram = 25
        }
      case "nylon":
        if let sf2 = Self.bundledSoundFontURL(named: "classical_nylon.sf2") {
          bankURL = sf2
          bankMSB = defaultMSB
          bankLSB = 0
          bankProgram = 0
        } else {
          guard FileManager.default.isReadableFile(atPath: Self.systemBankURL.path) else {
            throw Self.failure("Гитарный банк звуков недоступен.")
          }
          bankURL = Self.systemBankURL
          bankMSB = defaultMSB
          bankLSB = 0
          bankProgram = 24
        }
      default:
        throw Self.failure("Для этого тембра SoundFont не используется.")
      }

      silence()
      if engine.isInManualRenderingMode {
        engine.stop()
      } else if engine.isRunning {
        engine.pause()
      }
      if let previous = sampler { engine.detach(previous) }
      sampler = nil
      let replacement = AVAudioUnitSampler()
      engine.attach(replacement)
      engine.connect(
        replacement,
        to: sourceMixer,
        fromBus: 0,
        toBus: AVAudioNodeBus(attackPlayers.count),
        format: nil
      )
      do {
        try replacement.loadSoundBankInstrument(
          at: bankURL,
          program: bankProgram,
          bankMSB: bankMSB,
          bankLSB: bankLSB
        )
      } catch {
        engine.detach(replacement)
        loadedKey = nil
        throw error
      }
      configureToneChain(for: requested)
      sampler = replacement
      installedElectricURL = nil
      electricSource = "none"
      loadedKey = desiredKey
    } else {
      silence()
      if requested != "reference" {
        configureToneChain(for: requested)
      }
    }
    sound = requested
  }

  func play(
    notes: [Int],
    strings: [Int]? = nil,
    frets: [Int]? = nil,
    duration: Double,
    sound requested: String? = nil,
    stroke: String? = nil
  ) throws {
    if let requested { try select(sound: requested) }
    guard duration.isFinite else { throw Self.failure("Некорректная длительность ноты.") }
    let seconds = min(8, max(0.08, duration))
    let plan = Self.makeArticulationPlan(
      notes: notes,
      strings: strings,
      frets: frets,
      duration: seconds,
      sound: sound,
      stroke: stroke,
      take: performanceTake
    )
    // A written rest does not cut a preceding held note; each voice owns its end.
    guard !plan.isEmpty else { return }
    try ensureEngineRunning()
    if sound == "reference" {
      try playReference(plan.map(\.pitch), seconds: seconds, stroke: stroke)
      performanceTake &+= 1
      return
    }
    let electric = sound == "electric" || sound == "overdrive"
    if electric && sampler == nil {
      try playModeledElectric(plan)
      performanceTake &+= 1
      return
    }
    guard sampler != nil else { throw Self.failure("Гитарный тембр ещё не загружен.") }
    if !electric { playAttackLayer(plan) }

    for articulation in plan {
      let key = VoiceKey(midi: UInt8(articulation.pitch), channel: articulation.channel)
      stopVoices(on: key.channel)
      noteOns.removeValue(forKey: key)?.cancel()
      noteOffs.removeValue(forKey: key)?.cancel()
      voiceGeneration &+= 1
      let token = voiceGeneration
      voiceTokens[key] = token
      let onDelay = engine.isInManualRenderingMode ? 0 : articulation.delay

      let triggerNote = { [weak self] in
        guard let self, self.voiceTokens[key] == token else { return }
        self.triggerVoice(articulation, key: key, token: token)
      }

      if onDelay <= 0.0001 {
        triggerVoice(articulation, key: key, token: token)
      } else {
        let onItem = DispatchWorkItem(block: triggerNote)
        noteOns[key] = onItem
        DispatchQueue.main.asyncAfter(deadline: .now() + onDelay, execute: onItem)
      }

      let off = DispatchWorkItem { [weak self] in
        guard let self, self.voiceTokens[key] == token else { return }
        self.bendSettles.removeValue(forKey: key)?.cancel()
        self.sampler?.stopNote(key.midi, onChannel: key.channel)
        self.sampler?.sendPitchBend(8192, onChannel: key.channel)
        self.voiceTokens.removeValue(forKey: key)
        self.noteOffs.removeValue(forKey: key)
      }
      noteOffs[key] = off
      DispatchQueue.main.asyncAfter(
        deadline: .now() + onDelay + articulation.ringDuration,
        execute: off
      )
    }
    performanceTake &+= 1
  }

  func playClick(accent: Bool = false) throws {
    guard let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1) else {
      throw Self.failure("Не удалось настроить формат метронома.")
    }
    try ensureEngineRunning()
    let seconds = 0.032
    let frames = AVAudioFrameCount(seconds * format.sampleRate)
    guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames),
          let output = buffer.floatChannelData?[0] else {
      throw Self.failure("Не удалось подготовить клик метронома.")
    }
    buffer.frameLength = frames
    let primary = accent ? 1180.0 : 840.0
    let secondary = primary * 1.5
    let gain = accent ? 0.24 : 0.16
    for i in 0..<Int(frames) {
      let t = Double(i) / format.sampleRate
      let attack = min(1.0, t / 0.0015)
      let decay = exp(-120.0 * t)
      let sample = sin(2 * Double.pi * primary * t) + 0.35 * sin(2 * Double.pi * secondary * t)
      output[i] = Float(gain * attack * decay * sample)
    }
    clickPlayer.stop()
    clickPlayer.scheduleBuffer(buffer)
    clickPlayer.play()
  }

  func silence() {
    for start in physicalStarts.values { start.cancel() }
    physicalStarts.removeAll()
    physicalTokens.removeAll()
    for on in noteOns.values { on.cancel() }
    noteOns.removeAll()
    for off in noteOffs.values { off.cancel() }
    noteOffs.removeAll()
    for settle in bendSettles.values { settle.cancel() }
    bendSettles.removeAll()
    let activeKeys = Array(voiceTokens.keys)
    voiceTokens.removeAll()
    if let sampler {
      for key in activeKeys {
        sampler.stopNote(key.midi, onChannel: key.channel)
      }
      // Send All Sound Off (CC 120) and All Notes Off (CC 123) while the audio
      // unit is still initialized; never call sampler.reset(), which wipes the
      // loaded SoundFont/EXS instrument back to CoreAudio's default sine synth!
      for channel in UInt8(0)...UInt8(15) {
        sampler.sendPitchBend(8192, onChannel: channel)
        sampler.sendController(64, withValue: 0, onChannel: channel)
        sampler.sendController(120, withValue: 0, onChannel: channel)
        sampler.sendController(123, withValue: 0, onChannel: channel)
      }
    }
    // Pause (rather than stop) the live hardware graph: AVAudioEngine.stop()
    // uninitializes attached AVAudioUnitSamplers on macOS hardware IO and wipes
    // their loaded SoundFont/EXS bank back to a raw sine wave on restart!
    if engine.isInManualRenderingMode {
      engine.stop()
    } else if engine.isRunning {
      engine.pause()
    }
    player.stop()
    clickPlayer.stop()
    for attackPlayer in attackPlayers { attackPlayer.stop() }
    nextAttackPlayer = 0
    amp.reset()
    bodyEQ.reset()
    roomReverb.reset()
  }

  /// Extended Karplus-Strong physical plucked-string waveguide synthesis:
  /// excites a fractional-length string delay line with pick-filtered burst
  /// and soundhole comb reflection so the built-in reference preset plucks
  /// like a real vibrating string rather than a sine buzzer.
  private func playReference(_ pitches: [Int], seconds: Double, stroke: String?) throws {
    let sampleRate = 44100.0
    guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1) else {
      throw Self.failure("Не удалось настроить формат воспроизведения.")
    }
    let frames = AVAudioFrameCount(seconds * sampleRate)
    guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames),
          let output = buffer.floatChannelData?[0] else {
      throw Self.failure("Не удалось подготовить звук.")
    }
    buffer.frameLength = frames
    for i in 0..<Int(frames) { output[i] = 0 }

    let ordered = stroke == "up" ? pitches.sorted(by: >) : pitches.sorted()
    let strumSamples = ordered.count >= 2 ? Int(0.010 * sampleRate) : 0
    let norm = 0.24 / sqrt(Double(max(1, ordered.count)))

    for (sIdx, note) in ordered.enumerated() {
      let startFrame = min(max(0, Int(frames) - 64), sIdx * strumSamples)
      let freq = 440.0 * pow(2.0, Double(note - 69) / 12.0)
      let delayLen = max(8, Int((sampleRate / freq).rounded()))
      var ring = [Double](repeating: 0.0, count: delayLen)

      var rng: UInt64 = UInt64(bitPattern: Int64(note * 7919 + 104729))
      let combOffset = max(1, delayLen / 6)
      var rawBurst = [Double](repeating: 0.0, count: delayLen)
      var smooth = 0.0
      for k in 0..<delayLen {
        rng = rng &* 6364136223846793005 &+ 1442695040888963407
        let white = Double(Int64(bitPattern: rng) >> 33) / Double(1 << 30)
        smooth = 0.52 * smooth + 0.48 * white
        let fundamental = 0.35 * sin(2.0 * Double.pi * Double(k) / Double(delayLen))
        rawBurst[k] = smooth + fundamental
      }
      for k in 0..<delayLen {
        ring[k] = rawBurst[k] - 0.45 * rawBurst[(k + delayLen - combOffset) % delayLen]
      }

      let loss = min(0.9985, 0.9935 + 0.0042 * max(0.0, 1.0 - (freq - 80.0) / 900.0))
      let brightness = 0.36
      var cursor = 0
      var prev = 0.0
      var bodyLow = 0.0

      for i in startFrame..<Int(frames) {
        let cur = ring[cursor]
        let filtered = loss * ((1.0 - brightness) * cur + brightness * prev)
        prev = cur
        ring[cursor] = filtered
        cursor += 1
        if cursor >= delayLen { cursor = 0 }

        bodyLow = 0.965 * bodyLow + 0.035 * cur
        let releaseFade = min(1.0, Double(Int(frames) - i) / (0.025 * sampleRate))
        output[i] += Float((cur + 0.32 * bodyLow) * norm * releaseFade)
      }
    }

    player.stop()
    player.scheduleBuffer(buffer)
    player.play()
  }

  private static func failure(_ message: String) -> NSError {
    NSError(domain: "GuitarMelody.Playback", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
  }

  deinit {
    if let configurationObserver {
      NotificationCenter.default.removeObserver(configurationObserver)
    }
    for start in physicalStarts.values { start.cancel() }
    for on in noteOns.values { on.cancel() }
    for off in noteOffs.values { off.cancel() }
    for settle in bendSettles.values { settle.cancel() }
    engine.stop()
  }
}
