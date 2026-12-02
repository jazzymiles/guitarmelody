import Foundation

struct DetectedPitch {
  let frequency: Double
  let confidence: Double
}

/// YIN's cumulative mean normalized difference, followed by sub-sample refinement.
/// It intentionally detects one fundamental, not simultaneous guitar chords.
enum GuitarPitchDetector {
  static func detect(_ samples: [Float], sampleRate: Double) -> DetectedPitch? {
    guard samples.count >= 512, sampleRate > 0 else { return nil }
    let stride = max(1, Int(sampleRate / 12000))
    var reduced = [Double]()
    reduced.reserveCapacity(samples.count / stride)
    // Averaging before decimation suppresses high-frequency noise and harmonics.
    for i in Swift.stride(from: 0, to: samples.count - stride + 1, by: stride) {
      var total = 0.0
      for j in 0..<stride { total += Double(samples[i + j]) }
      reduced.append(total / Double(stride))
    }
    let rate = sampleRate / Double(stride)
    let maxTau = min(Int(rate / 65), reduced.count / 2 - 1)
    let minTau = max(2, Int(rate / 1400))
    guard maxTau > minTau else { return nil }
    let window = reduced.count - maxTau
    let mean = reduced.reduce(0, +) / Double(reduced.count)
    let energy = reduced.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(reduced.count)
    guard energy > 0.0000005 else { return nil }
    var difference = [Double](repeating: 0, count: maxTau + 1)
    var normalized = [Double](repeating: 1, count: maxTau + 1)
    var cumulative = 0.0
    for tau in 1...maxTau {
      var value = 0.0
      for index in 0..<window {
        let delta = reduced[index] - reduced[index + tau]
        value += delta * delta
      }
      difference[tau] = value
      cumulative += value
      normalized[tau] = cumulative > 0 ? value * Double(tau) / cumulative : 1
    }
    var tau = minTau
    var candidate: Int?
    while tau < maxTau {
      if normalized[tau] < 0.16 {
        while tau + 1 <= maxTau && normalized[tau + 1] < normalized[tau] { tau += 1 }
        candidate = tau
        break
      }
      tau += 1
    }
    guard let index = candidate else { return nil }
    var refined = Double(index)
    if index > 1 && index < maxTau {
      let left = normalized[index - 1], middle = normalized[index], right = normalized[index + 1]
      let divisor = 2 * (2 * middle - left - right)
      if abs(divisor) > 0.0000001 {
        refined += max(-0.5, min(0.5, (right - left) / divisor))
      }
    }
    let frequency = rate / refined
    guard frequency >= 65, frequency <= 1400 else { return nil }
    return DetectedPitch(frequency: frequency, confidence: max(0, min(1, 1 - normalized[index])))
  }
}

final class PitchStreamProcessor {
  private let sampleRate: Double
  private var samples = [Float]()
  private var elapsedSamples = 0
  private var previousEnergy = 0.0
  private var lastAttack = -1.0
  private var attackPending = false
  private var processedSamples = 0

  init(sampleRate: Double) { self.sampleRate = sampleRate }

  func append(_ incoming: [Float]) -> [String: Any]? {
    guard !incoming.isEmpty else { return nil }
    processedSamples += incoming.count
    let instantRMS = sqrt(incoming.reduce(0.0) { $0 + Double($1) * Double($1) } / Double(incoming.count))
    let time = Double(processedSamples) / sampleRate
    if instantRMS > 0.0015 && instantRMS > max(0.001, previousEnergy) * 1.65 && time - lastAttack > 0.11 {
      attackPending = true
      lastAttack = time
    }
    previousEnergy = previousEnergy * 0.65 + instantRMS * 0.35
    samples.append(contentsOf: incoming)
    // At least ~85 ms captures several cycles of the lowest supported notes.
    let frameCount = max(2048, Int(sampleRate * 0.085))
    if samples.count > frameCount { samples.removeFirst(samples.count - frameCount) }
    elapsedSamples += incoming.count
    guard samples.count >= frameCount, elapsedSamples >= Int(sampleRate / 20) else { return nil }
    elapsedSamples = 0
    let rms = sqrt(samples.reduce(0.0) { $0 + Double($1) * Double($1) } / Double(samples.count))
    let peak = samples.reduce(Float(0)) { max($0, abs($1)) }
    let pitch = GuitarPitchDetector.detect(samples, sampleRate: sampleRate)
    var value: [String: Any] = [
      "rms": rms,
      "peak": Double(peak),
      "confidence": pitch?.confidence ?? 0,
      "attack": attackPending,
      "timestamp": ProcessInfo.processInfo.systemUptime,
    ]
    if let pitch = pitch {
      let midi = 69 + 12 * log2(pitch.frequency / 440)
      value["frequency"] = pitch.frequency
      value["midi"] = midi
      value["cents"] = (midi - midi.rounded()) * 100
    }
    attackPending = false
    return value
  }
}
