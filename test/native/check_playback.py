#!/usr/bin/env python3
"""Render production guitar presets offline; no device, microphone, or simulator.

Also checks pause/switch silence and the repeated-note timer ownership regression.
"""
import pathlib
import os
import subprocess
import tempfile

root = pathlib.Path(__file__).resolve().parents[2]
playback_swift = root / 'macos/Runner/GuitarPlayback.swift'
checks = r'''
let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 2)!
func render(_ playback: GuitarPlayback, seconds: Double) throws -> [Float] {
  let engine = playback.engine
  let output = AVAudioPCMBuffer(pcmFormat: engine.manualRenderingFormat, frameCapacity: 4096)!
  var values = [Float]()
  var remaining = Int(seconds * format.sampleRate)
  var retries = 0
  while remaining > 0 {
    let count = AVAudioFrameCount(min(remaining, 4096))
    switch try engine.renderOffline(count, to: output) {
    case .success:
      values.append(contentsOf: UnsafeBufferPointer(start: output.floatChannelData![0], count: Int(output.frameLength)))
      remaining -= Int(output.frameLength)
    case .cannotDoInCurrentContext:
      retries += 1
      precondition(retries < 10)
    default: fatalError("Offline renderer failed")
    }
  }
  return values
}
func rms(_ values: [Float]) -> Double {
  sqrt(values.reduce(0.0) { $0 + Double($1) * Double($1) } / Double(values.count))
}
func estimatePitch(_ values: [Float], expected: Double, sampleRate: Double = 44100) -> Double {
  let start = min(values.count - 1, Int(0.08 * sampleRate))
  let end = min(values.count, Int(0.45 * sampleRate))
  let window = Array(values[start..<end])
  let mean = window.reduce(0.0) { $0 + Double($1) } / Double(window.count)
  let centered = window.map { Double($0) - mean }
  let minLag = Int(sampleRate / (expected * 1.04))
  let maxLag = Int(sampleRate / (expected * 0.96))
  var correlations = [Double]()
  for lag in minLag...maxLag {
    var xy = 0.0, xx = 0.0, yy = 0.0
    for index in 0..<(centered.count - lag) {
      let a = centered[index], b = centered[index + lag]
      xy += a * b; xx += a * a; yy += b * b
    }
    correlations.append(xy / max(0.0000000001, sqrt(xx * yy)))
  }
  let best = correlations.indices.max(by: { correlations[$0] < correlations[$1] })!
  var lag = Double(minLag + best)
  if best > 0 && best + 1 < correlations.count {
    let before = correlations[best - 1], center = correlations[best], after = correlations[best + 1]
    let denominator = before - 2 * center + after
    if abs(denominator) > 0.000000001 {
      lag += 0.5 * (before - after) / denominator
    }
  }
  return sampleRate / lag
}
func correlation(_ lhs: ArraySlice<Float>, _ rhs: ArraySlice<Float>) -> Double {
  precondition(lhs.count == rhs.count && !lhs.isEmpty)
  let left = lhs.map(Double.init), right = rhs.map(Double.init)
  let lm = left.reduce(0, +) / Double(left.count)
  let rm = right.reduce(0, +) / Double(right.count)
  var xy = 0.0, xx = 0.0, yy = 0.0
  for index in left.indices {
    let a = left[index] - lm, b = right[index] - rm
    xy += a * b; xx += a * a; yy += b * b
  }
  return xy / max(0.0000000001, sqrt(xx * yy))
}
let playback = GuitarPlayback(useInstalledElectricSamples: false)

// Guitar identity survives the Flutter/native bridge: ordering follows the
// physical strings and an equal-pitch unison remains two independent voices.
let downPlan = GuitarPlayback.makeArticulationPlan(
  notes: [64, 40, 64], strings: [1, 6, 2], frets: [0, 0, 5],
  duration: 0.18, sound: "electric", stroke: "down", take: 0
)
precondition(downPlan.count == 3)
precondition(downPlan.map { $0.string! } == [6, 2, 1], "Downstroke must run low to high")
precondition(downPlan[1].pitch == downPlan[2].pitch)
precondition(downPlan[1].channel != downPlan[2].channel, "Unison voices collapsed")
precondition(downPlan[1].delay > 0.006 && downPlan[2].delay > downPlan[1].delay)
precondition(downPlan.allSatisfy { $0.ringDuration >= 0.40 && $0.ringDuration < 0.50 })

let upPlan = GuitarPlayback.makeArticulationPlan(
  notes: [40, 59, 64], strings: [6, 2, 1], frets: [0, 0, 0],
  duration: 0.4, sound: "electric", stroke: "up", take: 0
)
precondition(upPlan.map { $0.string! } == [1, 2, 6], "Upstroke must run high to low")
let arpeggioPlan = GuitarPlayback.makeArticulationPlan(
  notes: [40, 45, 50], strings: [6, 5, 4], frets: [0, 0, 0],
  duration: 0.4, sound: "acoustic", stroke: "arpeggio", take: 0
)
precondition(arpeggioPlan[1].delay > 0.018 && arpeggioPlan[2].delay > 0.040)
let secondTake = GuitarPlayback.makeArticulationPlan(
  notes: [64, 40, 64], strings: [1, 6, 2], frets: [0, 0, 5],
  duration: 0.18, sound: "electric", stroke: "down", take: 1
)
precondition(zip(downPlan, secondTake).contains { pair in
  pair.0.velocity != pair.1.velocity || pair.0.initialPitchBend != pair.1.initialPitchBend
}, "Repeated attacks must not be cloned")

for voice in [(40, 6, 0), (52, 4, 2), (64, 2, 5), (76, 1, 12), (88, 1, 24)] {
  let articulation = GuitarPlayback.Articulation(
    pitch: voice.0, string: voice.1, fret: voice.2,
    channel: UInt8(voice.1 - 1), delay: 0, velocity: 94,
    ringDuration: 0.8, initialPitchBend: 8192
  )
  let buffer = GuitarPlayback.renderModeledElectricVoice(
    articulation: articulation, sound: "electric", take: 3, voiceCount: 1
  )!
  let samples = Array(UnsafeBufferPointer(
    start: buffer.floatChannelData![0], count: Int(buffer.frameLength)
  ))
  precondition(samples.allSatisfy { $0.isFinite })
  precondition(samples.map { abs($0) }.max()! < 0.949, "Raw physical voice clips")
  let expected = 440.0 * pow(2.0, Double(voice.0 - 69) / 12.0)
  let measured = estimatePitch(samples, expected: expected)
  let cents = 1200 * log2(measured / expected)
  precondition(abs(cents) < 6, "Model pitch \(voice) is off by \(cents) cents")
  print("physical MIDI \(voice.0): \(cents) cents")
}
let modelArticulation = GuitarPlayback.Articulation(
  pitch: 52, string: 4, fret: 2, channel: 3, delay: 0,
  velocity: 94, ringDuration: 1.2, initialPitchBend: 8192
)
func modelSamples(take: UInt64) -> [Float] {
  let buffer = GuitarPlayback.renderModeledElectricVoice(
    articulation: modelArticulation, sound: "electric", take: take, voiceCount: 1
  )!
  return Array(UnsafeBufferPointer(
    start: buffer.floatChannelData![0], count: Int(buffer.frameLength)
  ))
}
let modelA = modelSamples(take: 11)
let modelARepeat = modelSamples(take: 11)
let modelB = modelSamples(take: 12)
precondition(modelA == modelARepeat, "Identical physical seed is not deterministic")
let attackFrames = Int(0.05 * 44100)
let attackCorrelation = correlation(
  modelA[0..<attackFrames], modelB[0..<attackFrames]
)
precondition(attackCorrelation < 0.985, "Physical attacks are cloned: \(attackCorrelation)")
let early = rms(Array(modelA[Int(0.10 * 44100)..<Int(0.20 * 44100)]))
let late = rms(Array(modelA[Int(0.90 * 44100)..<Int(1.00 * 44100)]))
let decayRatio = early / max(0.0000001, late)
print("physical variation correlation \(attackCorrelation), decay \(early) → \(late), ratio \(decayRatio)")
precondition(
  decayRatio > 2 && decayRatio < 20,
  "Physical string decay is implausible"
)
let releaseEnd = modelA.count
let released = rms(Array(modelA[
  (releaseEnd - Int(0.12 * 44100))..<(releaseEnd - Int(0.04 * 44100))
]))
precondition(released < late * 0.10, "Physical note has no controlled release")

let highArticulation = GuitarPlayback.Articulation(
  pitch: 127, string: 1, fret: 63, channel: 0, delay: 0,
  velocity: 100, ringDuration: 0.2, initialPitchBend: 8192
)
let highBuffer = GuitarPlayback.renderModeledElectricVoice(
  articulation: highArticulation, sound: "electric", take: 1, voiceCount: 1
)!
let highSamples = Array(UnsafeBufferPointer(
  start: highBuffer.floatChannelData![0], count: Int(highBuffer.frameLength)
))
precondition(highSamples.allSatisfy { $0.isFinite }, "High MIDI physical voice is unstable")
precondition(rms(highSamples) > 0.0001, "High MIDI physical voice is silent")
precondition(highSamples.map { abs($0) }.max()! < 0.949, "High MIDI physical voice clips")

let timingPlan = GuitarPlayback.makeArticulationPlan(
  notes: [40, 47, 52, 55, 59, 64],
  strings: [6, 5, 4, 3, 2, 1], frets: [0, 2, 2, 0, 0, 0],
  duration: 0.8, sound: "electric", stroke: "down", take: 4
)
let timingStart = CFAbsoluteTimeGetCurrent()
for articulation in timingPlan {
  precondition(GuitarPlayback.renderModeledElectricVoice(
    articulation: articulation, sound: "electric", take: 4,
    voiceCount: timingPlan.count, includeDelay: false
  ) != nil)
}
let timingElapsed = CFAbsoluteTimeGetCurrent() - timingStart
print("physical six-string render: \(timingElapsed) seconds")
precondition(timingElapsed < 2.0, "Physical chord rendering is too slow")

try playback.select(sound: "electric")
precondition(
  playback.electricSource == "physical",
  "Deterministic fallback unexpectedly loaded an external instrument"
)
try playback.select(sound: "acoustic")
try playback.engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: 4096)
var fingerprints = [String: [Float]]()
for sound in ["acoustic", "nylon", "electric", "overdrive", "reference"] {
  try playback.play(notes: [40, 47, 52, 55, 59, 64], duration: 0.8, sound: sound, stroke: "down")
  let samples = try render(playback, seconds: 0.35)
  precondition(samples.allSatisfy { $0.isFinite })
  let level = rms(samples)
  let peak = samples.map { abs($0) }.max()!
  precondition(level > 0.003, "\(sound) is silent: \(level)")
  precondition(peak <= 1, "\(sound) clips: \(peak)")
  fingerprints[sound] = samples
  playback.silence()
  precondition(!playback.engine.isRunning, "Pause must stop rendering before resetting voices")
  // Restart the renderer to prove that old sample and reverb tails cannot reappear.
  try playback.engine.start()
  let tail = try render(playback, seconds: 0.10)
  precondition(rms(Array(tail.suffix(2048))) < 0.00001, "\(sound) survives stop")
  print("\(sound): RMS \(level), peak \(peak), stop silent")
}
for pair in [("acoustic", "nylon"), ("acoustic", "electric"), ("electric", "overdrive"), ("nylon", "electric"), ("acoustic", "reference")] {
  let lhs = fingerprints[pair.0]!, rhs = fingerprints[pair.1]!
  let difference = zip(lhs, rhs).map { $0 - $1 }
  precondition(rms(difference) > 0.005, "Presets \(pair) sound identical")
}
// High-velocity electric chords must keep output headroom across the
// deterministic humanization cycle.
for sound in ["electric", "overdrive"] {
  var worstPeak = 0.0
  for take in 0..<12 {
    let openPosition = take.isMultiple(of: 2)
    let chord = openPosition ? [40, 47, 52, 55, 59, 64] : [45, 52, 57, 61, 64, 69]
    let chordFrets = openPosition ? [0, 2, 2, 0, 0, 0] : [5, 7, 7, 6, 5, 5]
    try playback.play(
      notes: chord, strings: [6, 5, 4, 3, 2, 1], frets: chordFrets,
      duration: 0.25, sound: sound, stroke: take.isMultiple(of: 3) ? "up" : "down"
    )
    let stress = try render(playback, seconds: 0.14)
    precondition(stress.allSatisfy { $0.isFinite })
    let takePeak = Double(stress.map { abs($0) }.max()!)
    precondition(rms(stress) > 0.005 && takePeak > 0.05)
    worstPeak = max(worstPeak, takePeak)
    playback.silence()
    try playback.engine.start()
  }
  precondition(worstPeak < 0.95, "\(sound) loses output headroom: \(worstPeak)")
  print("\(sound): 12-take stress peak \(worstPeak)")
}

// When GarageBand/Logic's optional multi-layer Strat library is installed,
// exercise the same sandbox-readable source used by the app. CI without it
// continues to validate the deterministic physical fallback above.
let sampledPlayback = GuitarPlayback()
try sampledPlayback.select(sound: "electric")
if sampledPlayback.electricSource == "installed" {
  try sampledPlayback.engine.enableManualRenderingMode(
    .offline, format: format, maximumFrameCount: 4096
  )
  var installedFingerprints = [String: [Float]]()
  for sound in ["electric", "overdrive"] {
    try sampledPlayback.play(
      notes: [40, 47, 52, 55, 59, 64],
      strings: [6, 5, 4, 3, 2, 1], frets: [0, 2, 2, 0, 0, 0],
      duration: 0.8, sound: sound, stroke: "down"
    )
    let values = try render(sampledPlayback, seconds: 0.35)
    let level = rms(values), peak = values.map { abs($0) }.max()!
    print("installed \(sound): RMS \(level), peak \(peak)")
    precondition(level > 0.003 && peak < 0.98)
    installedFingerprints[sound] = values
    sampledPlayback.silence()
    try sampledPlayback.engine.start()
  }
  let difference = zip(
    installedFingerprints["electric"]!, installedFingerprints["overdrive"]!
  ).map { $0 - $1 }
  precondition(rms(difference) > 0.005, "Installed clean and drive sound identical")
  for sound in ["electric", "overdrive"] {
    var worstPeak = 0.0
    for take in 0..<12 {
      try sampledPlayback.play(
        notes: take.isMultiple(of: 2)
          ? [40, 47, 52, 55, 59, 64]
          : [45, 52, 57, 61, 64, 69],
        strings: [6, 5, 4, 3, 2, 1],
        frets: take.isMultiple(of: 2) ? [0, 2, 2, 0, 0, 0] : [5, 7, 7, 6, 5, 5],
        duration: 0.25, sound: sound,
        stroke: take.isMultiple(of: 3) ? "up" : "down"
      )
      let values = try render(sampledPlayback, seconds: 0.14)
      precondition(values.allSatisfy { $0.isFinite })
      let takePeak = Double(values.map { abs($0) }.max()!)
      precondition(rms(values) > 0.005 && takePeak > 0.05)
      worstPeak = max(worstPeak, takePeak)
      sampledPlayback.silence()
      try sampledPlayback.engine.start()
    }
    precondition(worstPeak < 0.95, "Installed \(sound) loses headroom: \(worstPeak)")
    print("installed \(sound): 12-take stress peak \(worstPeak)")
  }
}
// Custom SoundFont (.sf2) validation and playback
let customSf2Path = FileManager.default.currentDirectoryPath + "/assets/soundfonts/classical_nylon.sf2"
if FileManager.default.isReadableFile(atPath: customSf2Path) {
  try playback.validateAndSetCustomSoundFont(path: customSf2Path)
  try playback.play(notes: [45, 52, 57, 60, 64], duration: 0.6, sound: "custom", stroke: "up")
  let customSamples = try render(playback, seconds: 0.25)
  precondition(rms(customSamples) > 0.005 && customSamples.map { abs($0) }.max()! <= 1.0, "Custom SF2 failed")
  playback.silence()
}
// The first note's timer must not truncate a rearticulation of the same pitch.
try playback.play(notes: [52], duration: 0.08, sound: "acoustic")
_ = try render(playback, seconds: 0.02)
try playback.play(notes: [52], duration: 0.6)
RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.14))
let repeated = try render(playback, seconds: 0.12)
precondition(rms(repeated) > 0.003, "Stale note-off cut repeated note")
playback.silence()
// Switching to a new sound also cancels old timer ownership.
try playback.play(notes: [52], duration: 0.08, sound: "acoustic")
_ = try render(playback, seconds: 0.02)
try playback.play(notes: [52], duration: 0.6, sound: "electric")
RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.14))
let switched = try render(playback, seconds: 0.12)
precondition(rms(switched) > 0.003, "Old timbre timer cut new timbre")
playback.silence()
// Metronome click renders cleanly and does not cut off an active reference note.
try playback.play(notes: [52], duration: 0.6, sound: "reference")
_ = try render(playback, seconds: 0.05)
try playback.playClick(accent: true)
let clickAndNote = try render(playback, seconds: 0.20)
precondition(rms(Array(clickAndNote.suffix(4096))) > 0.002, "Metronome click cut sustained reference note")
playback.silence()

// Live hardware AVAudioEngine regression: silence() and preset roundtrips must
// never uninitialize AVAudioUnitSampler back to CoreAudio's raw sine synth!
let livePlayback = GuitarPlayback()
var liveCaptured = [Float]()
let liveLock = NSLock()
let liveFmt = livePlayback.engine.mainMixerNode.outputFormat(forBus: 0)
if liveFmt.sampleRate > 0 && liveFmt.channelCount > 0 {
  livePlayback.engine.mainMixerNode.installTap(onBus: 0, bufferSize: 1024, format: liveFmt) { buf, _ in
    if let ch = buf.floatChannelData?[0] {
      liveLock.lock()
      liveCaptured.append(contentsOf: UnsafeBufferPointer(start: ch, count: Int(buf.frameLength)))
      liveLock.unlock()
    }
  }
  for step in ["acoustic", "acoustic", "reference", "acoustic", "nylon", "nylon"] {
    liveLock.lock(); liveCaptured.removeAll(); liveLock.unlock()
    try livePlayback.play(notes: [40, 47, 52, 55, 59, 64], duration: 0.30, sound: step, stroke: "down")
    RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.20))
    livePlayback.silence()
    liveLock.lock(); let snap = liveCaptured; liveLock.unlock()
    if snap.count > 2000 {
      var zc = 0
      for i in 1..<snap.count {
        if (snap[i - 1] <= 0 && snap[i] > 0) || (snap[i - 1] >= 0 && snap[i] < 0) { zc += 1 }
      }
      let zcHz = Double(zc) / 2.0 / (Double(snap.count) / liveFmt.sampleRate)
      precondition(zcHz > 280, "Live \(step) reset to sine synth after silence(): zcHz=\(zcHz)")
    }
  }
  livePlayback.engine.mainMixerNode.removeTap(onBus: 0)
}
print("Playback: distinct amp/cab presets, string-aware articulation, metronome, clean pause and voice ownership passed")
'''
with tempfile.TemporaryDirectory(prefix='guitarmelody-playback-') as directory:
    swift = pathlib.Path(directory) / 'main.swift'
    swift.write_text('import Foundation\nimport AVFoundation\nimport AudioToolbox\n' + checks)
    executable = pathlib.Path(directory) / 'playback-check'
    optimization = os.environ.get('SWIFT_PLAYBACK_OPT', '-O')
    subprocess.run(['xcrun', 'swiftc', optimization, str(playback_swift), str(swift), '-o', str(executable)], check=True)
    subprocess.run([str(executable)], check=True)
