#!/usr/bin/env python3
"""Run the production Swift pitch & polyphonic onset detector against deterministic synthesized audio.

Verifies:
- Standard guitar fundamentals & weak-fundamental harmonic tones across 44.1 / 48 / 96 kHz
- Extended baritone / high-fret range MIDI 24 (32.7 Hz) .. MIDI 108 (4186 Hz)
- Polyphonic chord extraction & chromagram on simultaneous guitar chords
- Fast 150 ms repeated-note onset tracking & let-ring open-string separation
- Silence, DC offset, and broadband noise rejection
"""
import pathlib
import subprocess
import tempfile

root = pathlib.Path(__file__).resolve().parents[2]
detector_swift = root / 'macos/Runner/GuitarPitchDetector.swift'
checks = r'''
func tone(_ frequency: Double, sampleRate: Double, seconds: Double = 0.085, harmonics: Bool = false) -> [Float] {
  return (0..<Int(sampleRate * seconds)).map { index in
    let phase = 2 * Double.pi * frequency * Double(index) / sampleRate
    let signal = harmonics ? 0.5 * sin(phase) + 0.7 * sin(2 * phase) + 0.2 * sin(3 * phase) : sin(phase)
    return Float(0.18 * signal)
  }
}

var checked = 0
for rate in [44100.0, 48000.0, 96000.0] {
  for note in [24, 31, 35, 36, 40, 45, 50, 55, 59, 64, 69, 76, 83, 90, 96, 100, 108] {
    let expected = 440 * pow(2, Double(note - 69) / 12)
    let windowSec = note < 31 ? 0.14 : 0.085
    for harmonics in [false, true] {
      if harmonics && expected * 3.0 >= rate * 0.48 { continue }
      guard let result = GuitarPitchDetector.detect(
        tone(expected, sampleRate: rate, seconds: windowSec, harmonics: harmonics),
        sampleRate: rate
      ) else {
        fatalError("Missing pitch \(note) (\(expected) Hz) at \(rate), harmonics=\(harmonics)")
      }
      let cents = abs(1200 * log2(result.frequency / expected))
      precondition(cents < 14, "Pitch \(note) error \(cents) cents at \(rate)")
      precondition(result.confidence > 0.8, "Low confidence \(result.confidence) for note \(note) at \(rate) harm=\(harmonics)")
      checked += 1
    }
  }
}

// Polyphonic chord + let-ring stream verification
let sr = 48000.0
let stream = PitchStreamProcessor(sampleRate: sr)
_ = stream.appendAll([Float](repeating: 0, count: Int(sr * 0.06)))
let chordMidis = [40, 47, 52, 55, 59, 64] // Open Em chord
let chordSamples = Int(sr * 0.22)
var chordAudio = [Float](repeating: 0, count: chordSamples)
for i in 0..<chordSamples {
  let t = Double(i) / sr
  let env = min(1.0, t / 0.004) * exp(-2.2 * t)
  var sum = 0.0
  for m in chordMidis {
    let f = 440.0 * pow(2.0, Double(m - 69) / 12.0)
    sum += 0.55 * sin(2 * .pi * f * t) + 0.35 * sin(4 * .pi * f * t) + 0.18 * sin(6 * .pi * f * t)
  }
  chordAudio[i] = Float(0.06 * env * sum)
}
let packets = stream.appendAll(chordAudio)
precondition(!packets.isEmpty, "Stream emitted no packets")
let sawAttack = packets.contains { ($0["attack"] as? Bool) == true }
precondition(sawAttack, "Chord attack not detected")
if let lastPkt = packets.last,
   let chroma = lastPkt["chroma"] as? [Double],
   let pitches = lastPkt["pitches"] as? [[String: Any]] {
  precondition(pitches.count >= 2, "Expected polyphonic candidates for Em chord, got \(pitches.count)")
  // E=4, G=7, B=11 must stand out in the 12-bin chromagram
  precondition(chroma[4] > 0.45 && chroma[7] > 0.35 && chroma[11] > 0.35, "Em chroma missing chord tones: \(chroma)")
} else {
  fatalError("Missing polyphonic pitches/chroma in stream output")
}

precondition(GuitarPitchDetector.detect([Float](repeating: 0, count: 4096), sampleRate: 48000) == nil)
precondition(GuitarPitchDetector.detect([Float](repeating: 0.2, count: 4096), sampleRate: 48000) == nil)
var seed: UInt64 = 42
let noise: [Float] = (0..<4096).map { _ in
  seed = seed &* 6364136223846793005 &+ 1
  return Float(Double(seed >> 32) / Double(UInt32.max) - 0.5) * 0.1
}
precondition(GuitarPitchDetector.detect(noise, sampleRate: 48000) == nil)
print("Pitch detector: \(checked) tonal cases (MIDI 24..108) + polyphonic Em stream + silence/DC/noise passed")
// Unlike static NSDF, live processing also has a spectral fallback. Test
// negative controls through the whole chain, including at a low Nyquist rate.
func replay(_ audio: [Float], rate: Double, chunk: Int) -> [[String: Any]] {
  let processor = PitchStreamProcessor(sampleRate: rate)
  var packets = [[String: Any]]()
  for offset in stride(from: 0, to: audio.count, by: chunk) {
    packets += processor.appendAll(Array(audio[offset..<min(audio.count, offset + chunk)]))
  }
  return packets
}

func plucks(_ notes: [Int], rate: Double, letRing: Bool) -> [Float] {
  var audio = [Float](repeating: 0, count: Int((0.3 + 0.15 * Double(notes.count)) * rate))
  for (j, midi) in notes.enumerated() {
    let start = Int(0.15 * Double(j + 1) * rate)
    let stop = letRing || j == notes.count - 1 ? audio.count : start + Int(0.135 * rate)
    let hz = 440 * exp2(Double(midi - 69) / 12)
    for i in start..<stop {
      let time = Double(i - start) / rate
      let phase = 2 * Double.pi * hz * time
      let env = min(1, time / 0.003) * exp(-3 * time)
      let signal = 0.55 * sin(phase) + 0.35 * sin(2 * phase) + 0.18 * sin(3 * phase)
      audio[i] += Float(0.15 * env * signal)
    }
  }
  return audio
}

func localizedAttacks(_ packets: [[String: Any]], midi: Int) -> [Double] {
  let first = packets.first!["timestamp"] as! Double
  return packets.compactMap { packet in
    let pitches = packet["pitches"] as? [[String: Any]] ?? []
    let detected = pitches.contains {
      $0["midi"] as? Int == midi && ($0["onset"] as! Double) >= 0.38 && ($0["confidence"] as! Double) >= 0.48
    }
    return detected ? (packet["timestamp"] as! Double) - first : nil
  }
}

for rate in [16000.0, 44100.0, 48000.0, 96000.0] {
  let random: [Float] = (0..<Int(rate * 0.5)).map { _ in
    seed = seed &* 6364136223846793005 &+ 1
    return Float(Double(seed >> 32) / Double(UInt32.max) - 0.5) * 0.1
  }
  for signal in [random, [Float](repeating: 0.2, count: random.count)] {
    let frames = replay(signal, rate: rate, chunk: 512)
    precondition(!frames.isEmpty && frames.allSatisfy {
      $0["midi"] == nil && $0["pitches"] == nil
    }, "Live spectral fallback emitted pitches on DC/noise at \(rate)")
  }

  let riff = plucks([40, 47, 55, 59, 64], rate: rate, letRing: true)
  let frames = replay(riff, rate: rate, chunk: 512)
  let bulk = replay(riff, rate: rate, chunk: riff.count)
  precondition(frames.count == bulk.count)
  let hop = Double(max(256, Int((rate * 0.016).rounded()))) / rate
  for i in frames.indices {
    var a = frames[i], b = bulk[i]
    let stamp = a.removeValue(forKey: "timestamp") as! Double
    b.removeValue(forKey: "timestamp")
    let elapsed = stamp - (frames[0]["timestamp"] as! Double)
    precondition(abs(elapsed - Double(i) * hop) < 1e-6)
    precondition(NSDictionary(dictionary: a).isEqual(to: b), "Chunk-dependent pitch at \(rate)")
  }
  if rate < 44100 { continue }

  for (j, midi) in [40, 47, 55, 59, 64].enumerated() {
    let times = localizedAttacks(frames, midi: midi)
    let start = 0.15 * Double(j + 1)
    // Timestamps here are relative to the first full short window.
    precondition(times.contains { abs($0 - start) < 0.065 }, "Missing let-ring note \(midi) at \(rate)")
    if midi == 40 {
      precondition(times.allSatisfy { $0 < 0.25 }, "Upper notes retriggered the bass at \(rate)")
    }
  }

  for midi in [40, 59] {
    let repeated = plucks([midi, midi, midi, midi], rate: rate, letRing: false)
    let notes = replay(repeated, rate: rate, chunk: 512)
    let times = localizedAttacks(notes, midi: midi)
    for j in 1...4 {
      precondition(times.contains { abs($0 - Double(j) * 0.15) < 0.065 },
                   "Missing repeated pluck \(j) of \(midi) at \(rate)")
    }
  }

  for midi in [38, 40, 43, 45] {
    let hz = 440 * exp2(Double(midi - 69) / 12)
    let steady = tone(hz, sampleRate: rate, seconds: 0.32, harmonics: true)
    let readings = replay(steady, rate: rate, chunk: 512)
    precondition(readings.suffix(10).allSatisfy {
      abs(($0["midi"] as? Double ?? 0) - Double(midi)) < 0.14
    }, "Bass note \(midi) drifted at \(rate)")
    precondition(readings.filter { $0["attack"] as? Bool == true }.count == 1, "Double attack on sustain")
  }
}
print("Live stream: 16/44.1/48/96 kHz, chunk invariance, noise, bass, re-plucks and let-ring passed")
'''
with tempfile.TemporaryDirectory(prefix='guitarmelody-pitch-') as directory:
    swift = pathlib.Path(directory) / 'main.swift'
    swift.write_text('import Foundation\n' + checks)
    executable = pathlib.Path(directory) / 'pitch-check'
    subprocess.run(['xcrun', 'swiftc', '-O', str(detector_swift), str(swift), '-o', str(executable)], check=True)
    subprocess.run([str(executable)], check=True)
