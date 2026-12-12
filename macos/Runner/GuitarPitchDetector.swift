import Accelerate
import Foundation

struct DetectedPitch {
  let frequency: Double
  let confidence: Double
}

struct PolyphonicPitchCandidate {
  let midi: Int
  let frequency: Double
  let cents: Double
  let confidence: Double
  let onset: Double
}

/// Reusable Accelerate (vDSP) workspace for O(N log N)
/// McLeod Normalized Square Difference Function (NSDF) pitch detection.
final class NSDFWorkspace {
  let maxFFTSize: Int
  private let maxLog2N: vDSP_Length
  private let setup: FFTSetup?
  private var padded: [Float]
  private var centered: [Float]
  private var real: [Float]
  private var imag: [Float]
  private var autocorr: [Float]
  private var prefixSq: [Double]
  private var nsdf: [Double]

  init(maxSamples: Int) {
    var fftN = 512
    while fftN < maxSamples * 2 { fftN <<= 1 }
    self.maxFFTSize = fftN
    self.maxLog2N = vDSP_Length(fftN.trailingZeroBitCount)
    self.setup = vDSP_create_fftsetup(maxLog2N, FFTRadix(kFFTRadix2))
    let half = fftN / 2
    self.padded = [Float](repeating: 0, count: fftN)
    self.centered = [Float](repeating: 0, count: maxSamples)
    self.real = [Float](repeating: 0, count: half)
    self.imag = [Float](repeating: 0, count: half)
    self.autocorr = [Float](repeating: 0, count: fftN)
    self.prefixSq = [Double](repeating: 0, count: maxSamples + 1)
    self.nsdf = [Double](repeating: 0, count: maxSamples + 2)
  }

  deinit {
    if let setup { vDSP_destroy_fftsetup(setup) }
  }

  func detect(
    _ samples: ArraySlice<Float>,
    sampleRate: Double,
    minFrequency: Double,
    maxFrequency: Double
  ) -> DetectedPitch? {
    let n = samples.count
    guard n >= 256, sampleRate.isFinite, sampleRate > 0, minFrequency > 0,
          maxFrequency.isFinite, maxFrequency > minFrequency, let setup else { return nil }

    var fftSize = 512
    while fftSize < n * 2 { fftSize <<= 1 }
    guard fftSize <= maxFFTSize, n <= centered.count else {
      return GuitarPitchDetector.detect(
        Array(samples),
        sampleRate: sampleRate,
        minFrequency: minFrequency,
        maxFrequency: maxFrequency
      )
    }
    let log2n = vDSP_Length(fftSize.trailingZeroBitCount)
    let halfN = fftSize / 2

    var mean: Float = 0
    samples.withUnsafeBufferPointer { sliceBuf in
      guard let base = sliceBuf.baseAddress else { return }
      vDSP_meanv(base, 1, &mean, vDSP_Length(n))
      var negMean = -mean
      vDSP_vsadd(base, 1, &negMean, &centered, 1, vDSP_Length(n))
    }

    var sumSq: Float = 0
    vDSP_svesq(centered, 1, &sumSq, vDSP_Length(n))
    let energy = Double(sumSq) / Double(n)
    guard energy > 0.0000004, energy.isFinite else { return nil }

    let maxTauLimit = Int(min(sampleRate / minFrequency, Double(n) * 0.78))
    let minTauLimit = max(2, Int(min(sampleRate / maxFrequency, Double(n))))
    guard maxTauLimit > minTauLimit + 1 else { return nil }

    for i in 0..<n { padded[i] = centered[i] }
    for i in n..<fftSize { padded[i] = 0 }

    real.withUnsafeMutableBufferPointer { realPtr in
      imag.withUnsafeMutableBufferPointer { imagPtr in
        var split = DSPSplitComplex(realp: realPtr.baseAddress!, imagp: imagPtr.baseAddress!)
        padded.withUnsafeBufferPointer { padPtr in
          padPtr.baseAddress!.withMemoryRebound(to: DSPComplex.self, capacity: halfN) { cPtr in
            vDSP_ctoz(cPtr, 2, &split, 1, vDSP_Length(halfN))
          }
        }
        vDSP_fft_zrip(setup, &split, 1, log2n, FFTDirection(FFT_FORWARD))
        split.realp[0] = split.realp[0] * split.realp[0]
        split.imagp[0] = split.imagp[0] * split.imagp[0]
        for k in 1..<halfN {
          let r = split.realp[k]
          let im = split.imagp[k]
          split.realp[k] = r * r + im * im
          split.imagp[k] = 0
        }
        vDSP_fft_zrip(setup, &split, 1, log2n, FFTDirection(FFT_INVERSE))
        autocorr.withUnsafeMutableBufferPointer { outPtr in
          outPtr.baseAddress!.withMemoryRebound(to: DSPComplex.self, capacity: halfN) { cOut in
            vDSP_ztoc(&split, 1, cOut, 2, vDSP_Length(halfN))
          }
        }
      }
    }

    let r0 = Double(autocorr[0])
    guard r0 > 0, r0.isFinite else { return nil }
    let totalSq = Double(sumSq)
    let scale = totalSq / r0

    prefixSq[0] = 0
    var running = 0.0
    for i in 0..<n {
      let v = Double(centered[i])
      running += v * v
      prefixSq[i + 1] = running
    }

    let safeUpper = min(maxTauLimit + 1, n - 2)
    guard safeUpper > minTauLimit else { return nil }

    for tau in 1...safeUpper {
      let rTau = Double(autocorr[tau]) * scale
      let mTau = prefixSq[n - tau] + (totalSq - prefixSq[tau])
      nsdf[tau] = mTau > 1e-12 ? max(-1.0, min(1.0, (2.0 * rTau) / mTau)) : 0.0
    }

    return GuitarPitchDetector.pickNSDFPeak(
      nsdf: nsdf,
      minTauLimit: minTauLimit,
      safeUpper: safeUpper,
      centered: centered,
      centeredCount: n,
      sampleRate: sampleRate,
      minFrequency: minFrequency,
      maxFrequency: maxFrequency,
      fftSetup: setup,
      maxLog2N: maxLog2N
    )
  }
}

/// High-precision guitar pitch and harmonic analyzer backed by Apple Accelerate (vDSP).
///
/// Covers 30 Hz – 4500 Hz (MIDI 24..108, including drop/baritone tunings and upper harmonics)
/// without boxcar decimation aliasing.
enum GuitarPitchDetector {
  static let minSupportedFrequency: Double = 30.0
  static let maxSupportedFrequency: Double = 4500.0

  static func detect(
    _ samples: [Float],
    sampleRate: Double,
    minFrequency: Double = minSupportedFrequency,
    maxFrequency: Double = maxSupportedFrequency
  ) -> DetectedPitch? {
    guard samples.count >= 256, sampleRate > 0, maxFrequency > minFrequency else { return nil }
    let workspace = NSDFWorkspace(maxSamples: samples.count)
    return workspace.detect(
      samples[0..<samples.count],
      sampleRate: sampleRate,
      minFrequency: minFrequency,
      maxFrequency: maxFrequency
    )
  }

  fileprivate static func pickNSDFPeak(
    nsdf: [Double],
    minTauLimit: Int,
    safeUpper: Int,
    centered: [Float],
    centeredCount: Int,
    sampleRate: Double,
    minFrequency: Double,
    maxFrequency: Double,
    fftSetup: FFTSetup,
    maxLog2N: vDSP_Length
  ) -> DetectedPitch? {
    struct LobePeak {
      let tau: Int
      let value: Double
    }
    var peaks = [LobePeak]()
    var tau = minTauLimit
    while tau < safeUpper && nsdf[tau] > 0 && nsdf[tau] >= nsdf[tau + 1] {
      if tau > minTauLimit || nsdf[tau - 1] >= nsdf[tau] {
        tau += 1
      } else {
        break
      }
    }

    while tau < safeUpper {
      while tau < safeUpper && nsdf[tau] <= 0 { tau += 1 }
      if tau >= safeUpper { break }
      var bestTau = tau
      var bestVal = nsdf[tau]
      while tau < safeUpper && nsdf[tau] > 0 {
        if nsdf[tau] > bestVal {
          bestVal = nsdf[tau]
          bestTau = tau
        }
        tau += 1
      }
      // A lobe still rising at the search boundary is not a period.
      if bestVal >= nsdf[bestTau - 1] && bestVal > nsdf[bestTau + 1] {
        peaks.append(LobePeak(tau: bestTau, value: bestVal))
      }
    }

    if peaks.isEmpty {
      var t = max(2, minTauLimit)
      while t < safeUpper {
        if nsdf[t] > 0.35 && nsdf[t] >= nsdf[t - 1] && nsdf[t] > nsdf[t + 1] {
          peaks.append(LobePeak(tau: t, value: nsdf[t]))
        }
        t += 1
      }
    }

    guard let globalMax = peaks.map(\.value).max(), globalMax >= 0.42 else { return nil }
    let threshold = max(0.42, globalMax * 0.86)
    guard let chosen = peaks.first(where: { $0.value >= threshold }) else { return nil }

    let idx = chosen.tau
    var refinedTau = Double(idx)
    var refinedPeak = chosen.value
    if idx > 1 && idx < safeUpper {
      let left = nsdf[idx - 1]
      let mid = nsdf[idx]
      let right = nsdf[idx + 1]
      let denom = 2.0 * (2.0 * mid - left - right)
      if abs(denom) > 1e-9 {
        let delta = max(-0.5, min(0.5, (right - left) / denom))
        refinedTau += delta
        refinedPeak = min(1.0, mid + 0.25 * (right - left) * delta)
      }
    }

    guard refinedTau > 0 else { return nil }
    var frequency = sampleRate / refinedTau

    if frequency > 900.0,
       let spectralFreq = refineHighFrequencyPeak(
         centered: centered,
         centeredCount: centeredCount,
         sampleRate: sampleRate,
         approxFrequency: frequency,
         fftSetup: fftSetup,
         maxLog2N: maxLog2N
       ) {
      let gridDelta = abs(sampleRate / spectralFreq - Double(idx))
      if refinedTau < 28.0 && gridDelta > 0.05 {
        // Compensate discrete integer-lag sampling loss on ultra-high fundamentals (>1600 Hz)
        // when narrowband FFT confirms a clean periodic line.
        let cosLoss = cos(2.0 * Double.pi * min(0.5, gridDelta) / max(6.0, refinedTau) * 1.8)
        refinedPeak = min(0.99, refinedPeak / max(0.76, cosLoss))
      }
      frequency = spectralFreq
    }

    guard frequency >= minFrequency, frequency <= maxFrequency else { return nil }
    let clarity = max(0.0, min(1.0, refinedPeak))
    guard clarity >= 0.46 else { return nil }
    return DetectedPitch(frequency: frequency, confidence: clarity)
  }

  private static func refineHighFrequencyPeak(
    centered: [Float],
    centeredCount: Int,
    sampleRate: Double,
    approxFrequency: Double,
    fftSetup: FFTSetup,
    maxLog2N: vDSP_Length
  ) -> Double? {
    var fftSize = 512
    let len = min(centeredCount, 4096)
    while fftSize < len { fftSize <<= 1 }
    let log2n = vDSP_Length(fftSize.trailingZeroBitCount)
    guard log2n <= maxLog2N else { return nil }

    var windowed = [Float](repeating: 0, count: fftSize)
    let useCount = min(centeredCount, fftSize)
    let startOffset = centeredCount - useCount
    var hann = [Float](repeating: 0, count: useCount)
    vDSP_hann_window(&hann, vDSP_Length(useCount), Int32(vDSP_HANN_NORM))
    centered.withUnsafeBufferPointer { src in
      vDSP_vmul(src.baseAddress! + startOffset, 1, hann, 1, &windowed, 1, vDSP_Length(useCount))
    }

    let halfN = fftSize / 2
    var real = [Float](repeating: 0, count: halfN)
    var imag = [Float](repeating: 0, count: halfN)
    var mags = [Float](repeating: 0, count: halfN)
    real.withUnsafeMutableBufferPointer { rPtr in
      imag.withUnsafeMutableBufferPointer { iPtr in
        var split = DSPSplitComplex(realp: rPtr.baseAddress!, imagp: iPtr.baseAddress!)
        windowed.withUnsafeBufferPointer { wPtr in
          wPtr.baseAddress!.withMemoryRebound(to: DSPComplex.self, capacity: halfN) { cPtr in
            vDSP_ctoz(cPtr, 2, &split, 1, vDSP_Length(halfN))
          }
        }
        vDSP_fft_zrip(fftSetup, &split, 1, log2n, FFTDirection(FFT_FORWARD))
        split.imagp[0] = 0
        vDSP_zvabs(&split, 1, &mags, 1, vDSP_Length(halfN))
      }
    }

    let binHz = sampleRate / Double(fftSize)
    let minBin = max(2, Int(floor(approxFrequency * 0.975 / binHz)))
    let maxBin = min(halfN - 3, Int(ceil(approxFrequency * 1.025 / binHz)))
    guard maxBin >= minBin else { return nil }

    var bestBin = minBin
    var bestMag = mags[minBin]
    for b in minBin...maxBin where mags[b] > bestMag {
      bestMag = mags[b]
      bestBin = b
    }
    guard bestMag > 1e-5 else { return nil }

    let a = log(Double(max(1e-9, mags[bestBin - 1])))
    let b = log(Double(max(1e-9, mags[bestBin])))
    let c = log(Double(max(1e-9, mags[bestBin + 1])))
    let denom = 2.0 * (2.0 * b - a - c)
    var delta = 0.0
    if abs(denom) > 1e-9 {
      delta = max(-0.5, min(0.5, (c - a) / denom))
    }
    return (Double(bestBin) + delta) * binHz
  }
}

/// Real-time low-latency (~16 ms hop) multi-resolution guitar stream analyzer.
final class PitchStreamProcessor {
  private let sampleRate: Double
  private let streamOrigin: Double
  private let hopSamples: Int
  private let fastWindowSize: Int
  private let longWindowSize: Int
  private let fastFFTSize: Int
  private let longFFTSize: Int
  private let maxHistorySamples: Int

  private let fastLog2N: vDSP_Length
  private let longLog2N: vDSP_Length
  private let fastFFT: FFTSetup?
  private let longFFT: FFTSetup?
  private let fastHann: [Float]
  private let longHann: [Float]
  private let nsdfWorkspace: NSDFWorkspace

  private var history = [Float]()
  private var samplesUntilFrame: Int
  private var processedSamples = 0

  // Spectral flux & energy onset state
  private var prevLogSpec1: [Float]
  private var prevLogSpec2: [Float]
  private var prevRawFlux = 0.0
  private var fluxHistory = [Double](repeating: 0, count: 14)
  private var fluxCursor = 0
  private var previousRMS = 0.0
  private var prevRMS2 = 0.0
  private var lastOnsetTime = -1.0
  private let harmonics: HarmonicAnalyzer
  private var previousCandidates = Set<Int>()

  // Reusable FFT buffers with 2x zero padding.
  private var fastPadded: [Float]
  private var fastReal: [Float]
  private var fastImag: [Float]
  private var fastMags: [Float]
  private var longPadded: [Float]
  private var longReal: [Float]
  private var longImag: [Float]
  private var longMags: [Float]

  init(sampleRate: Double) {
    self.sampleRate = sampleRate
    self.streamOrigin = ProcessInfo.processInfo.systemUptime
    self.hopSamples = max(256, Int((sampleRate * 0.016).rounded()))

    var fastN = 1024
    while Double(fastN) < sampleRate * 0.040 { fastN <<= 1 }
    self.fastWindowSize = fastN
    self.fastFFTSize = fastN * 2
    self.samplesUntilFrame = fastN

    // Two fast windows give 93 ms at 44.1 kHz and 85 ms at 48/96 kHz.
    // Rounding 86 ms up to a power of two would double the latter.
    let longN = fastN * 2
    self.longWindowSize = longN
    self.longFFTSize = longN * 2
    self.harmonics = HarmonicAnalyzer(sampleRate: sampleRate, fastFFTSize: fastN * 2)

    self.maxHistorySamples = max(longN, Int(sampleRate * 0.135))
    self.nsdfWorkspace = NSDFWorkspace(maxSamples: maxHistorySamples)

    self.fastLog2N = vDSP_Length(fastFFTSize.trailingZeroBitCount)
    self.longLog2N = vDSP_Length(longFFTSize.trailingZeroBitCount)
    self.fastFFT = vDSP_create_fftsetup(fastLog2N, FFTRadix(kFFTRadix2))
    self.longFFT = vDSP_create_fftsetup(longLog2N, FFTRadix(kFFTRadix2))

    var fh = [Float](repeating: 0, count: fastN)
    vDSP_hann_window(&fh, vDSP_Length(fastN), Int32(vDSP_HANN_NORM))
    self.fastHann = fh

    var lh = [Float](repeating: 0, count: longN)
    vDSP_hann_window(&lh, vDSP_Length(longN), Int32(vDSP_HANN_NORM))
    self.longHann = lh

    let fastHalf = fastFFTSize / 2
    let longHalf = longFFTSize / 2
    self.prevLogSpec1 = [Float](repeating: 0, count: fastHalf)
    self.prevLogSpec2 = [Float](repeating: 0, count: fastHalf)
    self.fastPadded = [Float](repeating: 0, count: fastFFTSize)
    self.fastReal = [Float](repeating: 0, count: fastHalf)
    self.fastImag = [Float](repeating: 0, count: fastHalf)
    self.fastMags = [Float](repeating: 0, count: fastHalf)
    self.longPadded = [Float](repeating: 0, count: longFFTSize)
    self.longReal = [Float](repeating: 0, count: longHalf)
    self.longImag = [Float](repeating: 0, count: longHalf)
    self.longMags = [Float](repeating: 0, count: longHalf)
    self.history.reserveCapacity(maxHistorySamples + hopSamples * 4)
  }

  deinit {
    if let fastFFT { vDSP_destroy_fftsetup(fastFFT) }
    if let longFFT { vDSP_destroy_fftsetup(longFFT) }
  }

  func appendAll(_ incoming: [Float]) -> [[String: Any]] {
    var packets = [[String: Any]]()
    var offset = 0
    while offset < incoming.count {
      // CoreAudio buffers need not divide the hop. Consume exactly the
      // missing samples so the analysis grid is independent of tap size.
      let count = min(samplesUntilFrame, incoming.count - offset)
      history.append(contentsOf: incoming[offset..<(offset + count)])
      offset += count
      processedSamples += count
      samplesUntilFrame -= count
      if samplesUntilFrame == 0 {
        if history.count > maxHistorySamples {
          history.removeFirst(history.count - maxHistorySamples)
        }
        packets.append(analyzeFrame())
        samplesUntilFrame = hopSamples
      }
    }
    return packets
  }

  private func analyzeFrame() -> [String: Any] {
    let timeSec = Double(processedSamples) / sampleRate
    let histCount = history.count
    let fastSlice = history[(histCount - fastWindowSize)..<histCount]

    var fastSq: Float = 0
    fastSlice.withUnsafeBufferPointer { buf in
      if let base = buf.baseAddress {
        vDSP_svesq(base, 1, &fastSq, vDSP_Length(fastWindowSize))
      }
    }
    let rms = sqrt(Double(fastSq) / Double(fastWindowSize))
    var peak: Float = 0
    fastSlice.withUnsafeBufferPointer { buf in
      if let base = buf.baseAddress {
        vDSP_maxmgv(base, 1, &peak, vDSP_Length(fastWindowSize))
      }
    }

    // Zero-padded Hann spectra
    computeZeroPaddedSpectrum(
      samples: fastSlice,
      window: fastHann,
      fftSize: fastFFTSize,
      setup: fastFFT,
      log2n: fastLog2N,
      padded: &fastPadded,
      real: &fastReal,
      imag: &fastImag,
      mags: &fastMags
    )

    let hasLong = histCount >= longWindowSize
    if hasLong {
      let longSlice = history[(histCount - longWindowSize)..<histCount]
      computeZeroPaddedSpectrum(
        samples: longSlice,
        window: longHann,
        fftSize: longFFTSize,
        setup: longFFT,
        log2n: longLog2N,
        padded: &longPadded,
        real: &longReal,
        imag: &longImag,
        mags: &longMags
      )
    }

    let onsetScore = evaluateOnset(fastRMS: rms)
    prevRMS2 = previousRMS
    previousRMS = rms

    // Include open bass strings in the short window, including drop D.
    var primaryPitch: DetectedPitch?
    if rms > 0.0008 {
      let fastPitch = nsdfWorkspace.detect(
        fastSlice,
        sampleRate: sampleRate,
        minFrequency: 55.0,
        maxFrequency: GuitarPitchDetector.maxSupportedFrequency
      )
      if let fp = fastPitch, fp.confidence >= 0.74 {
        primaryPitch = fp
      } else {
        let fullSlice = history[0..<histCount]
        let longPitch = nsdfWorkspace.detect(
          fullSlice,
          sampleRate: sampleRate,
          minFrequency: GuitarPitchDetector.minSupportedFrequency,
          maxFrequency: GuitarPitchDetector.maxSupportedFrequency
        )
        if let lp = longPitch {
          if let fp = fastPitch, fp.confidence > lp.confidence + 0.08 {
            primaryPitch = fp
          } else {
            primaryPitch = lp
          }
        } else {
          primaryPitch = fastPitch
        }
      }
    }

    // The short window tracks attacks. The long one separates chord tones.
    let (candidates, chroma) = harmonics.analyze(
      fast: fastMags, long: hasLong ? longMags : nil,
      rms: rms, globalOnset: onsetScore, time: timeSec
    )
    // A single short transient can light up several adjacent tones before
    // the long-window spectrum settles. Require a second observation.
    let polyCandidates = candidates.filter { candidate in
      previousCandidates.contains(candidate.midi) && candidate.confidence >= 0.48
    }
    previousCandidates = Set(candidates.map(\.midi))
    let pitchAttack = polyCandidates.map(\.onset).max() ?? 0
    let attack = (onsetScore >= 0.38 || pitchAttack >= 0.56) && timeSec - lastOnsetTime >= 0.105
    if attack { lastOnsetTime = timeSec }

    var resolvedFrequency = primaryPitch?.frequency
    var resolvedConfidence = primaryPitch?.confidence ?? 0
    // A polyphonic waveform can have a convincing common period an
    // octave or more below any actual string. Prefer a supported peak.
    if let top = polyCandidates.first {
      let agrees = resolvedFrequency.map { f in
        polyCandidates.contains { abs(log2($0.frequency / f)) < 0.045 }
      } ?? false
      if !agrees && resolvedConfidence < 0.88 && top.confidence > 0.54 {
        resolvedFrequency = top.frequency
        resolvedConfidence = top.confidence
      }
    }

    if polyCandidates.isEmpty && resolvedConfidence < 0.74 {
      resolvedFrequency = nil
      resolvedConfidence = 0
    }

    var value: [String: Any] = [
      "supportsPolyphony": true,
      "fundamentals": harmonics.fundamentals,
      "spectralOnset": onsetScore,
      "rms": rms,
      "peak": Double(peak),
      "confidence": resolvedConfidence,
      "attack": attack,
      "attackStrength": attack ? max(onsetScore, pitchAttack) : onsetScore,
      "timestamp": streamOrigin + timeSec,
    ]

    if let freq = resolvedFrequency, freq > 0 {
      let midi = 69.0 + 12.0 * log2(freq / 440.0)
      value["frequency"] = freq
      value["midi"] = midi
      value["cents"] = (midi - midi.rounded()) * 100.0
    }

    if !polyCandidates.isEmpty {
      value["pitches"] = polyCandidates.map { cand in
        [
          "midi": cand.midi,
          "cents": cand.cents,
          "confidence": cand.confidence,
          "onset": cand.onset,
        ] as [String: Any]
      }
      value["chroma"] = chroma
    }

    return value
  }

  private func computeZeroPaddedSpectrum(
    samples: ArraySlice<Float>,
    window: [Float],
    fftSize: Int,
    setup: FFTSetup?,
    log2n: vDSP_Length,
    padded: inout [Float],
    real: inout [Float],
    imag: inout [Float],
    mags: inout [Float]
  ) {
    let winN = window.count
    let halfN = fftSize / 2
    guard let setup, samples.count >= winN else { return }

    var mean: Float = 0
    samples.withUnsafeBufferPointer { sBuf in
      guard let base = sBuf.baseAddress else { return }
      vDSP_meanv(base, 1, &mean, vDSP_Length(winN))
      var negMean = -mean
      vDSP_vsadd(base, 1, &negMean, &padded, 1, vDSP_Length(winN))
    }
    vDSP_vmul(padded, 1, window, 1, &padded, 1, vDSP_Length(winN))
    for i in winN..<fftSize { padded[i] = 0 }

    real.withUnsafeMutableBufferPointer { rPtr in
      imag.withUnsafeMutableBufferPointer { iPtr in
        var split = DSPSplitComplex(realp: rPtr.baseAddress!, imagp: iPtr.baseAddress!)
        padded.withUnsafeBufferPointer { wPtr in
          wPtr.baseAddress!.withMemoryRebound(to: DSPComplex.self, capacity: halfN) { cPtr in
            vDSP_ctoz(cPtr, 2, &split, 1, vDSP_Length(halfN))
          }
        }
        vDSP_fft_zrip(setup, &split, 1, log2n, FFTDirection(FFT_FORWARD))
        split.imagp[0] = 0
        vDSP_zvabs(&split, 1, &mags, 1, vDSP_Length(halfN))
      }
    }
    var normFactor = Float(1.0 / Double(winN))
    vDSP_vsmul(mags, 1, &normFactor, &mags, 1, vDSP_Length(halfN))
  }

  private func evaluateOnset(fastRMS: Double) -> Double {
    let halfN = fastMags.count
    let binHz = sampleRate / Double(fastFFTSize)
    let minBin = max(2, Int(70.0 / binHz))
    let midBin = min(halfN - 2, Int(360.0 / binHz))
    let highBin = min(halfN - 2, Int(1350.0 / binHz))
    let maxBin = min(halfN - 2, Int(4800.0 / binHz))

    var curLog = [Float](repeating: 0, count: halfN)
    let gamma: Float = 55.0
    for k in minBin...maxBin {
      curLog[k] = log1pf(gamma * fastMags[k])
    }

    var lowFlux = 0.0
    var midFlux = 0.0
    var highFlux = 0.0
    if minBin < maxBin {
      for k in minBin...maxBin {
        let ref = max(prevLogSpec2[k - 1], max(prevLogSpec2[k], prevLogSpec2[k + 1]))
        let diff = Double(curLog[k] - ref)
        if diff > 0 {
          if k < midBin {
            lowFlux += diff
          } else if k < highBin {
            midFlux += diff
          } else {
            highFlux += diff
          }
        }
      }
    }

    prevLogSpec2 = prevLogSpec1
    prevLogSpec1 = curLog

    let lowBins = Double(max(1, midBin - minBin))
    let midBins = Double(max(1, highBin - midBin))
    let highBins = Double(max(1, maxBin - highBin))
    let rawFlux = 0.25 * (lowFlux / lowBins) + 0.42 * (midFlux / midBins) + 0.55 * (highFlux / highBins)

    let sortedHist = fluxHistory.sorted()
    let medianFlux = sortedHist[sortedHist.count / 2]
    fluxHistory[fluxCursor] = rawFlux
    fluxCursor = (fluxCursor + 1) % fluxHistory.count
    defer { prevRawFlux = rawFlux }

    guard fastRMS > 0.0014 else { return 0.0 }

    // Suppress decaying tails and multi-string beating.
    let isRisingFlux = rawFlux >= prevRawFlux * 0.94
    let excessFlux = isRisingFlux ? max(0.0, rawFlux - max(0.020, medianFlux * 1.50)) : 0.0
    let fluxScore = min(1.0, excessFlux / 0.092)

    let refRMS = max(0.0012, min(previousRMS, prevRMS2))
    let rmsRatio = fastRMS / refRMS
    let rmsRising = fastRMS > previousRMS * 1.10
    // Pure RMS modulation without spectral flux is multi-string acoustic beating, not a pick attack
    // (unless emerging from near-silence refRMS < 0.0032).
    let hasFluxConfirmation = fluxScore >= 0.16 || refRMS < 0.0032
    let rmsScore = (rmsRising && rmsRatio > 1.34 && hasFluxConfirmation)
      ? min(1.0, (rmsRatio - 1.30) / 0.58)
      : 0.0

    return min(1.0, max(fluxScore, rmsScore * 0.80 + fluxScore * 0.32))
  }
}

/// Track the fundamental separately so a bass pluck is visible even if an
/// upper string is already supplying much of its harmonic energy.
private struct PitchEnvelope {
  private struct Band {
    var envelope = 0.0
    var previous = 0.0
    var earlier = 0.0

    mutating func update(_ value: Double, floor: Double, decay: Double) -> (ratio: Double, step: Double) {
      let ref = max(floor, envelope)
      let before = earlier > 0 ? max(floor, min(earlier, ref)) : ref
      envelope = max(value, decay * envelope + (1 - decay) * value)
      earlier = previous
      previous = value
      return (value / ref, value / before)
    }
  }

  private var total = Band()
  private var fundamental = Band()
  private var bright = Band()
  private var lastOnset = -1.0
  private var held = 0.0

  mutating func update(energy: Double, base: Double, globalOnset: Double, time: Double) -> Double {
    let high = energy - base
    let rising = energy >= total.previous * 1.02 && energy > total.earlier * 1.21
    let bassRise = base > 0.00022 && base >= fundamental.previous * 1.04 && base > fundamental.earlier * 1.32
    let highRise = high >= bright.previous * 1.04 && high > bright.earlier * 1.28
    let all = total.update(energy, floor: 0.00038, decay: 0.915)
    let low = fundamental.update(base, floor: 0.00018, decay: 0.910)
    let upper = bright.update(high, floor: 0.00022, decay: 0.892)

    var strength = 0.0
    if energy > 0.00050 {
      if rising && all.ratio > 1.18 && all.step > 1.25 && low.step > 1.25 && low.ratio > 1.12 {
        strength = min(1, (all.ratio - 1.13) / 0.65)
      }
      if bassRise && low.ratio > 1.28 && low.step > 1.40 {
        strength = max(strength, 0.96 * min(1, (low.ratio - 1.20) / 0.75))
      }
      if highRise && upper.ratio > 1.24 && upper.step > 1.35 && low.step > 1.25 && low.ratio > 1.12 {
        strength = max(strength, 0.95 * min(1, (upper.ratio - 1.18) / 0.75))
      }
      // A short mute can end before the slow envelope has decayed.
      // A rebound in both the fundamental and total energy distinguishes
      // that second pick from an upper harmonic of a different string.
      if rising && bassRise && low.step > 1.65 && all.step > 1.55 && low.ratio > 0.65 {
        strength = max(strength, 0.70)
      }
      if globalOnset >= 0.30 && (rising || bassRise) && low.step > 1.30 && low.ratio > 0.85 {
        strength = max(strength, 0.46, globalOnset * 0.94)
      }
    }

    // Hold the pulse while the long-window pitch stabilizes, then disarm
    // through the initial swell of the string.
    if time - lastOnset <= 0.070 {
      held = max(held, strength)
      return held * 0.92
    }
    guard time - lastOnset >= 0.105, strength >= 0.38 else { return 0 }
    lastOnset = time
    held = strength
    return strength
  }
}

private struct Partial {
  let number: Int
  let frequency: Double
  let weight: Double
  let fastBins: ClosedRange<Int>
  let energyBins: ClosedRange<Int>
  let longBins: ClosedRange<Int>

  init(number: Int, fundamental: Double, stiffness: Double, binHz: Double, halfSize: Int) {
    self.number = number
    let h = Double(number)
    frequency = fundamental * h * sqrt(1 + stiffness * h * h)
    weight = pow(h, -0.60)
    let center = frequency / binHz
    // Bound the search at Nyquist, including for low-rate USB interfaces.
    func bins(_ center: Double, limit: Int) -> ClosedRange<Int> {
      let lower = max(2, min(limit, Int(floor(center * 0.972))))
      return lower...max(lower, min(limit, Int(ceil(center * 1.030))))
    }
    let nearest = max(2, min(halfSize - 2, Int(center.rounded())))
    let lo = min(nearest, max(2, Int(ceil(center * 0.976))))
    let hi = max(nearest, min(halfSize - 2, Int(floor(center * 1.024))))
    energyBins = lo...hi
    fastBins = bins(center, limit: halfSize - 2)
    longBins = bins(center * 2, limit: 2 * halfSize - 2)
  }
}

/// One spectral peak may explain several pitches. Match it once per partial
/// and re-score the remaining pitches as each string is removed from the mix.
private final class HarmonicAnalyzer {
  // The short FFT sees each string rise before long-window pitch validation.
  // Preserve those relative levels (MIDI 35...96), including quiet hops.
  private(set) var fundamentals = [Double](repeating: 0, count: 62)

  private struct Voice {
    let midi: Int
    let fundamental: Double
    let partials: [Partial]
    var envelope = PitchEnvelope()
    var onset = 0.0
    var cents = 0.0
    var salience = 0.0
    var matches = [Int](repeating: 0, count: 7)
  }

  private let fastBinHz: Double
  private var voices = [Voice]()
  private var residual: [Double]
  private var frequency: [Double]
  private var prefix: [Double]
  private var silent = true

  init(sampleRate: Double, fastFFTSize: Int) {
    fastBinHz = sampleRate / Double(fastFFTSize)
    residual = [Double](repeating: 0, count: fastFFTSize)
    frequency = [Double](repeating: 0, count: fastFFTSize)
    prefix = [Double](repeating: 0, count: fastFFTSize + 1)
    for midi in 35...96 {
      let f0 = 440 * exp2(Double(midi - 69) / 12)
      var partials = [Partial]()
      for h in 1...7 {
        let partial = Partial(
          number: h, fundamental: f0, stiffness: midi < 52 ? 0.00014 : 0.00005,
          binHz: fastBinHz, halfSize: fastFFTSize / 2
        )
        guard partial.frequency < min(5000, sampleRate / 2 - 2 * fastBinHz) else { break }
        partials.append(partial)
      }
      if !partials.isEmpty {
        voices.append(Voice(midi: midi, fundamental: f0, partials: partials))
      }
    }
  }

  func analyze(
    fast: [Float], long: [Float]?, rms: Double, globalOnset: Double, time: Double
  ) -> ([PolyphonicPitchCandidate], [Double]) {
    var chroma = [Double](repeating: 0, count: 12)
    guard rms > 0.001 else {
      if !silent {
        for i in voices.indices { voices[i].envelope = PitchEnvelope() }
        fundamentals = [Double](repeating: 0, count: fundamentals.count)
        silent = true
      }
      return ([], chroma)
    }
    silent = false
    let spectrum = long ?? fast
    let binHz = long == nil ? fastBinHz : fastBinHz / 2
    let tonal = findPeaks(spectrum, binHz: binHz)
    for i in voices.indices {
      fundamentals[voices[i].midi - 35] = Self.measure(&voices[i], fast: fast, long: long != nil, peaks: frequency,
                   strengths: residual, globalOnset: globalOnset, time: time)
      let pc = voices[i].midi % 12
      chroma[pc] = max(chroma[pc], voices[i].salience)
    }
    guard tonal else { return ([], chroma) }
    if let peak = chroma.max(), peak > 0 {
      for pc in chroma.indices { chroma[pc] /= peak }
    }
    return (extractVoices(), chroma)
  }

  // Reject broadband input before normalization. Otherwise every noise
  // window has a "strongest note" even with no periodic component.
  private func findPeaks(_ mags: [Float], binHz: Double) -> Bool {
    let end = min(mags.count - 2, Int(5200 / binHz))
    guard end > 12 else { return false }
    let floor = max(0.00004, mags[2...end].sorted()[end / 2] * 5)
    for k in 0..<mags.count {
      prefix[k + 1] = prefix[k] + Double(mags[k])
    }

    var maxStrength = 0.0
    for k in 2...end {
      residual[k] = 0
      guard mags[k] >= floor, mags[k] > mags[k - 1], mags[k] >= mags[k + 1] else { continue }
      let radius = max(4, k / 5)
      let lo = max(1, k - radius)
      let hi = min(mags.count - 1, k + radius)
      let mean = (prefix[hi + 1] - prefix[lo]) / Double(hi - lo + 1)
      residual[k] = Double(mags[k]) / pow(mean + 0.00016, 0.38)
      maxStrength = max(maxStrength, residual[k])

      let left = log(max(1e-9, Double(mags[k - 1])))
      let mid = log(Double(mags[k]))
      let right = log(max(1e-9, Double(mags[k + 1])))
      let d = 2 * (2 * mid - left - right)
      let delta = d > 1e-9 ? (right - left) / d : 0
      frequency[k] = (Double(k) + delta) * binHz
    }
    guard maxStrength > 0 else { return false }
    for k in 2...end { residual[k] /= maxStrength }
    return true
  }

  private static func measure(
    _ voice: inout Voice, fast: [Float], long: Bool, peaks: [Double],
    strengths: [Double], globalOnset: Double, time: Double
  ) -> Double {
    var energy = 0.0, base = 0.0
    var centsSum = 0.0, weightSum = 0.0
    var salience = 0.0
    var support = 0
    for p in voice.partials {
      let amplitude = Double(fast[p.energyBins].max() ?? 0) * p.weight
      energy += amplitude
      if p.number == 1 { base = amplitude }

      var best = 0
      var cents = 0.0
      for b in long ? p.longBins : p.fastBins where strengths[b] > max(0.13, strengths[best]) {
        // Test the interpolated frequency before crediting ANY support,
        // including the chromagram and residual extraction.
        let error = 1200 * log2(peaks[b] / p.frequency)
        if abs(error) <= 49 {
          best = b
          cents = error
        }
      }
      voice.matches[p.number - 1] = best
      guard best != 0 else { continue }
      let weight = strengths[best] * p.weight
      salience += weight
      if p.number <= 4 && strengths[best] > 0.18 { support += 1 }
      if p.number <= 3 {
        centsSum += cents * weight
        weightSum += weight
      }
    }
    voice.onset = voice.envelope.update(energy: energy, base: base, globalOnset: globalOnset, time: time)
    voice.cents = weightSum > 0 ? centsSum / weightSum : 0
    voice.salience = support >= 2 || (voice.midi >= 79 && support >= 1) ? salience : 0
    return base
  }

  private func extractVoices() -> [PolyphonicPitchCandidate] {
    var chosen = Set<Int>()
    var result = [PolyphonicPitchCandidate]()
    for _ in 0..<6 {
      var best: Int?
      var highest = 0.0
      for i in voices.indices where !chosen.contains(voices[i].midi) {
        let voice = voices[i]
        let midi = voice.midi
        var strength = 0.0, support = 0
        for p in voice.partials {
          let value = residual[voice.matches[p.number - 1]]
          guard value > 0.12 else { continue }
          strength += value * p.weight
          if p.number <= 4 && value > 0.17 { support += 1 }
        }
        let base = residual[voice.matches[0]]
        let overtone = chosen.contains(midi - 12) || chosen.contains(midi - 24) || chosen.contains(midi - 19)
        guard base > 0.15 || support >= 3 else { continue }
        if overtone {
          guard support >= 2, base >= 0.28 else { continue }
          strength *= 0.8
        }
        let score = (0.80 * strength + 0.50 * base) * (1 + 0.18 * voice.onset)
        if score > highest {
          best = i
          highest = score
        }
      }
      guard let best, highest >= (result.isEmpty ? 0.48 : 0.54) else { break }
      let voice = voices[best]
      chosen.insert(voice.midi)
      result.append(PolyphonicPitchCandidate(
        midi: voice.midi, frequency: voice.fundamental * exp2(voice.cents / 1200),
        cents: voice.cents, confidence: max(0.45, min(0.99, highest / 1.27)), onset: voice.onset
      ))
      for bin in voice.matches where bin > 0 { residual[bin] *= 0.12 }
    }
    result.sort { $0.confidence + 0.50 * $0.onset > $1.confidence + 0.50 * $1.onset }
    return result
  }
}
