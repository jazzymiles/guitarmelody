// Replay little-endian 16-bit mono PCM through the same stream API as the input tap.
// The end of the current input buffer is the earliest delivery time for its packets.
import Foundation

@main
struct PitchReplay {
  static func main() {
    let rate = Double(CommandLine.arguments[1])!
    let json = CommandLine.arguments.contains("--json")
    let processor = PitchStreamProcessor(sampleRate: rate)
    let samples = FileHandle.standardInput.readDataToEndOfFile().withUnsafeBytes {
      $0.bindMemory(to: Int16.self).map { Float(Int16(littleEndian: $0)) / 32768 }
    }
    for start in stride(from: 0, to: samples.count, by: 512) {
      let end = min(start + 512, samples.count)
      for packet in processor.appendAll(Array(samples[start..<end])) {
        if json {
          let data = try! JSONSerialization.data(withJSONObject: packet)
          print(String(decoding: data, as: UTF8.self))
          continue
        }
        let pitches = packet["pitches"] as? [[String: Any]] ?? []
        var row = [
          String(Double(end) / rate),
          String(packet["rms"] as! Double),
          String(packet["midi"] as? Double ?? -1),
          String(packet["confidence"] as! Double),
          packet["attack"] as? Bool == true ? "1" : "0",
        ]
        for pitch in pitches {
          row.append(String(pitch["midi"] as! Int))
          row.append(String(pitch["cents"] as! Double))
          row.append(String(pitch["confidence"] as! Double))
          row.append(String(pitch["onset"] as! Double))
        }
        print(row.joined(separator: " "))
      }
    }
  }
}
