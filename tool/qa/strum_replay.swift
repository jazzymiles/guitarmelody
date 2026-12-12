// Offline comparison of annotated strums and the same fingerings swept in reverse.
// Run from the repository root. No microphone, audio engine or output device is used.
import AVFoundation
import Foundation

private struct Score: Decodable {
  let bpm: Double
  let events: [Event]
}

private struct Event: Decodable {
  struct Note: Decodable {
    let string, fret, midi: Int
  }

  let notes: [Note]
  let beat, duration: Double
  let measure: Int
  let stroke: String

  var isStrum: Bool {
    notes.count >= 2 && (stroke == "up" || stroke == "down")
  }

  var key: String {
    notes.sorted { $0.string > $1.string }
      .map { "\($0.string):\($0.midi)" }.joined(separator: ",")
  }

  func plan(played: String, beatSeconds: Double, take: UInt64) throws -> [GuitarPlayback.Articulation] {
    let voices = GuitarPlayback.makeArticulationPlan(
      notes: notes.map(\.midi), strings: notes.map(\.string), frets: notes.map(\.fret),
      duration: min(8, max(0.08, duration * beatSeconds)), sound: "electric",
      stroke: played, take: take
    )
    if isStrum {
      let expected = notes.sorted { played == "down" ? $0.string > $1.string : $0.string < $1.string }
      guard voices.count == expected.count,
            zip(voices, expected).allSatisfy({ voice, note in
              voice.string == note.string && voice.fret == note.fret && voice.pitch == note.midi
            }),
            zip(voices, voices.dropFirst()).allSatisfy({ $0.delay < $1.delay })
      else { throw Failure("Incorrect \(played) playback in bar \(measure) for \(key)") }
    }
    return voices
  }
}

private struct Failure: Error, CustomStringConvertible {
  let description: String
  init(_ message: String) { description = message }
}

@main
struct StrumReplay {
  private static let rate = 44_100.0
  private static let lead = 0.100
  private static let tail = 0.240

  private static func frames(_ seconds: Double) -> Int { Int((seconds * rate).rounded()) }

  // Work backwards so each string stops ringing when that same string is picked
  // again. Keep the same take number for both performances of every event.
  private static func render(
    _ events: [Event], beatSeconds: Double, isolated: String? = nil, reverse: Bool = false
  ) throws -> [[String: Any]] {
    guard let last = events.last else { throw Failure("No playable events in the excerpt") }
    let length = isolated == nil ? (last.beat + last.duration) * beatSeconds : 0
    guard length.isFinite && length >= 0 && length < 300 else { throw Failure("Invalid timeline") }
    var mix = [Float](repeating: 0, count: frames(lead + length + tail))
    var nextAttack = [UInt8: Int]()
    for (index, event) in events.enumerated().reversed() {
      let start = isolated == nil ? event.beat * beatSeconds : 0
      let flip = reverse && event.isStrum
      let played = isolated ?? (flip ? (event.stroke == "down" ? "up" : "down") : event.stroke)
      let take = UInt64(index)
      for voice in try event.plan(played: played, beatSeconds: beatSeconds, take: take) {
        let offset = frames(lead + start + voice.delay)
        let stop = nextAttack[voice.channel] ?? mix.count
        guard offset >= 0, offset < stop,
              let buffer = GuitarPlayback.renderModeledElectricVoice(
                articulation: voice, sound: "electric", take: take,
                voiceCount: event.notes.count, includeDelay: false, sampleRate: rate
              ), let samples = buffer.floatChannelData?[0]
        else { throw Failure("Could not render bar \(event.measure) for \(event.key)") }
        let count = min(Int(buffer.frameLength), stop - offset)
        let fade = frames(0.002)
        for i in 0..<count {
          mix[offset + i] += samples[i] * min(1, Float(stop - offset - i) / Float(fade))
        }
        nextAttack[voice.channel] = offset
      }
    }
    let detector = PitchStreamProcessor(sampleRate: rate)
    var packets = [[String: Any]]()
    var origin: Double?
    for start in stride(from: 0, to: mix.count, by: 512) {
      let end = min(start + 512, mix.count)
      for var packet in detector.appendAll(Array(mix[start..<end])) {
        // Replace wall-clock uptime by the frame end time on the sample clock.
        guard let time = packet["timestamp"] as? Double else { throw Failure("Missing frame time") }
        let base = origin ?? (time - 2048 / rate)
        origin = base
        packet["timestamp"] = Double(frames(time - base)) / rate
        packets.append(packet)
      }
    }
    return packets
  }

  private static func run(input: URL, output: URL, bars: Int) throws {
    let bytes = try Data(contentsOf: input)
    guard bytes.count <= 8_000_000 else { throw Failure("Tab exceeds the app's 8 MB input limit") }
    let json = try GuitarProImporter.parse(
      data: bytes, filename: input.lastPathComponent,
      library: String(contentsOfFile: "assets/importer/alphaTab.min.js", encoding: .utf8),
      adapter: String(contentsOfFile: "assets/importer/normalize.js", encoding: .utf8)
    ).get()
    let data = Data(json.utf8)
    let score = try JSONDecoder().decode(Score.self, from: data)
    try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
    try data.write(to: output.appendingPathComponent("score.json"), options: .atomic)

    let beatSeconds = 60 / score.bpm
    let strums = score.events.filter(\.isStrum)
    guard !strums.isEmpty else { throw Failure("No explicit multi-string strums on the first track") }
    var keys = Set<String>()
    var lines = Data()
    for (index, event) in strums.enumerated() {
      _ = try event.plan(played: event.stroke, beatSeconds: beatSeconds, take: UInt64(index))
      guard keys.insert(event.key).inserted else { continue }
      for played in ["down", "up"] {
        let packets = try render([event], beatSeconds: beatSeconds, isolated: played)
        let row: [String: Any] = ["key": event.key, "played": played, "packets": packets]
        lines.append(try JSONSerialization.data(withJSONObject: row, options: .sortedKeys))
        lines.append(10)
      }
    }
    try lines.write(to: output.appendingPathComponent("isolated.jsonl"), options: .atomic)
    let down = strums.filter { $0.stroke == "down" }.count
    print("Playback order verified for \(strums.count) strums (\(down) down, \(strums.count - down) up)")
    print("Synthetic guitar at \(Int(rate)) Hz, 512-sample chunks, \(keys.count) fingerings × 2 directions")
    let excerpt = score.events.filter { $0.measure <= bars }
    for name in ["written", "reversed"] {
      let packets = try render(excerpt, beatSeconds: beatSeconds, reverse: name == "reversed")
      let encoded = try JSONSerialization.data(withJSONObject: packets, options: .sortedKeys)
      try encoded.write(to: output.appendingPathComponent(name + ".json"), options: .atomic)
      print("\(name): \(excerpt.count) events, \(excerpt.filter(\.isStrum).count) marked strums, \(score.bpm) BPM, \(packets.count) frames")
    }
  }

  static func main() {
    let args = CommandLine.arguments
    do {
      guard args.count == 4, let bars = Int(args[3]), bars > 0 else {
        throw Failure("Usage: strum-replay <tab.gp> <output-directory> <bars>")
      }
      try run(input: URL(fileURLWithPath: args[1]), output: URL(fileURLWithPath: args[2]), bars: bars)
    } catch {
      FileHandle.standardError.write(Data("Strum replay failed: \(error)\n".utf8))
      exit(1)
    }
  }
}
