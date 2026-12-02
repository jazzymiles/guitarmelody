#!/usr/bin/env python3
"""Run the production Swift pitch detector against deterministic synthesized audio.

No audio permissions, hardware, simulator or Flutter app is needed.
"""
import pathlib
import subprocess
import tempfile

root = pathlib.Path(__file__).resolve().parents[2]
detector_swift = root / 'macos/Runner/GuitarPitchDetector.swift'
checks = r'''
func tone(_ frequency: Double, sampleRate: Double, harmonics: Bool = false) -> [Float] {
  return (0..<Int(sampleRate * 0.085)).map { index in
    let phase = 2 * Double.pi * frequency * Double(index) / sampleRate
    let signal = harmonics ? 0.5 * sin(phase) + 0.7 * sin(2 * phase) + 0.2 * sin(3 * phase) : sin(phase)
    return Float(0.18 * signal)
  }
}
var checked = 0
for rate in [44100.0, 48000.0, 96000.0] {
  for note in [36, 40, 45, 50, 55, 59, 64, 69, 76, 83] {
    let expected = 440 * pow(2, Double(note - 69) / 12)
    for harmonics in [false, true] {
      guard let result = GuitarPitchDetector.detect(tone(expected, sampleRate: rate, harmonics: harmonics), sampleRate: rate) else {
        fatalError("Missing pitch \(note) at \(rate), harmonics=\(harmonics)")
      }
      let cents = abs(1200 * log2(result.frequency / expected))
      precondition(cents < 14, "Pitch \(note) error \(cents) cents at \(rate)")
      precondition(result.confidence > 0.8)
      checked += 1
    }
  }
}
precondition(GuitarPitchDetector.detect([Float](repeating: 0, count: 4096), sampleRate: 48000) == nil)
precondition(GuitarPitchDetector.detect([Float](repeating: 0.2, count: 4096), sampleRate: 48000) == nil)
var seed: UInt64 = 42
let noise: [Float] = (0..<4096).map { _ in
  seed = seed &* 6364136223846793005 &+ 1
  return Float(Double(seed >> 32) / Double(UInt32.max) - 0.5) * 0.1
}
precondition(GuitarPitchDetector.detect(noise, sampleRate: 48000) == nil)
print("Pitch detector: \(checked) tonal cases + silence/DC/noise passed")
'''
with tempfile.TemporaryDirectory(prefix='guitarmelody-pitch-') as directory:
    swift = pathlib.Path(directory) / 'main.swift'
    swift.write_text('import Foundation\n' + checks)
    executable = pathlib.Path(directory) / 'pitch-check'
    subprocess.run(['xcrun', 'swiftc', '-O', str(detector_swift), str(swift), '-o', str(executable)], check=True)
    subprocess.run([str(executable)], check=True)
