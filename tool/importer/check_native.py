"""Exercise the exact shipped JavaScriptCore importer without launching the UI.
Run on macOS: python3 tool/importer/check_native.py
"""
from pathlib import Path
import json
import subprocess
import tempfile

root = Path(__file__).resolve().parents[2]
importer_swift = root / 'macos/Runner/GuitarProImporter.swift'
harness = '''
let root = ROOT
let library = try String(contentsOfFile: root + "/assets/importer/alphaTab.min.js", encoding: .utf8)
let adapter = try String(contentsOfFile: root + "/assets/importer/normalize.js", encoding: .utf8)
let bytes = try Data(contentsOf: URL(fileURLWithPath: root + "/test/fixtures/exercise.gp"))
let result = GuitarProImporter.parse(data: bytes, filename: "exercise.gp", library: library, adapter: adapter)
switch result {
case .success(let json):
  let parsed = try JSONSerialization.jsonObject(with: Data(json.utf8)) as! [String: Any]
  let events = parsed["events"] as! [[String: Any]]
  precondition(events.count == 5)
  precondition(parsed["bpm"] as! Int == 90)
  precondition(parsed["beatUnit"] as! Int == 4)
  let first = (events[0]["notes"] as! [[String: Any]])[0]
  precondition(first["midi"] as! Int == 40 && first["string"] as! Int == 6)
  let second = (events[1]["notes"] as! [[String: Any]])[0]
  precondition(second["midi"] as! Int == 76 && second["fret"] as! Int == 12)
  precondition((events[2]["notes"] as! [[String: Any]]).count == 3)
case .failure(let error): fatalError(error.localizedDescription)
}

let invalid = GuitarProImporter.parse(data: Data([0, 1, 2, 3]), filename: "broken.gp", library: library, adapter: adapter)
if case .success = invalid { fatalError("Corrupt input accepted") }

// Synthesize a minimal GP4 score with Windows-1251 Cyrillic metadata and two 6-string guitar tracks.
func makeSyntheticCp1251MultiTrackGp4() -> Data {
  var d = Data()
  func u8(_ v: UInt8) { d.append(v) }
  func i32(_ v: Int32) {
    var le = v.littleEndian
    withUnsafeBytes(of: &le) { d.append(contentsOf: $0) }
  }
  func gpVersion(_ s: String) {
    let raw = Array(s.utf8)
    u8(UInt8(raw.count))
    d.append(contentsOf: raw)
    if raw.count < 30 { d.append(contentsOf: [UInt8](repeating: 0, count: 30 - raw.count)) }
  }
  func gpIntByteString(_ bytes: [UInt8]) {
    i32(Int32(bytes.count + 1))
    u8(UInt8(bytes.count))
    d.append(contentsOf: bytes)
  }
  func gpFixedString(_ bytes: [UInt8], capacity: Int) {
    let clipped = Array(bytes.prefix(capacity))
    u8(UInt8(clipped.count))
    d.append(contentsOf: clipped)
    if clipped.count < capacity {
      d.append(contentsOf: [UInt8](repeating: 0, count: capacity - clipped.count))
    }
  }

  gpVersion("FICHIER GUITAR PRO v4.06")
  // "Этюд" (0xDD 0xF2 0xFE 0xE4) & "Студия" (0xD1 0xF2 0xF3 0xE4 0xE8 0xFF) in Windows-1251
  gpIntByteString([0xDD, 0xF2, 0xFE, 0xE4])          // title
  gpIntByteString([])                                // subtitle
  gpIntByteString([0xD1, 0xF2, 0xF3, 0xE4, 0xE8, 0xFF]) // artist
  gpIntByteString([])                                // album
  gpIntByteString([])                                // author
  gpIntByteString([])                                // copyright
  gpIntByteString([])                                // tab
  gpIntByteString([])                                // instructions
  i32(0)                                             // notice lines
  u8(0)                                              // triplet feel
  i32(0)                                             // lyrics track
  for _ in 0..<5 { i32(0); i32(0) }                  // 5 empty lyric chunks
  i32(108)                                           // tempo BPM
  i32(0)                                             // key
  u8(0)                                              // octave
  for ch in 0..<64 {                                 // 64 MIDI channels (12 bytes each)
    i32(ch == 0 ? 25 : 24)
    u8(8); u8(8); u8(0); u8(0); u8(0); u8(0); u8(0); u8(0)
  }
  i32(1)                                             // 1 measure
  i32(2)                                             // 2 tracks

  // Measure header 1: 4/4
  u8(0x03)                                           // numerator + denominator flags
  u8(4)
  u8(4)

  // Two 6-string guitar tracks
  let standardTuning: [Int32] = [64, 59, 55, 50, 45, 40]
  for t in 0..<2 {
    u8(0)                                            // flags (not percussion)
    let nameBytes = Array((t == 0 ? "Соло" : "Ритм").data(using: .windowsCP1251)!)
    gpFixedString(nameBytes, capacity: 40)
    i32(6)                                           // 6 strings
    for s in 0..<7 { i32(s < 6 ? standardTuning[s] : 0) }
    i32(1)                                           // port
    i32(Int32(t + 1))                                // channel (1-based, != 10)
    i32(Int32(t + 2))                                // effect channel
    i32(24)                                          // frets
    i32(0)                                           // capo
    u8(52); u8(121); u8(209); u8(0)                  // color RGBA
  }

  // Track 1, Measure 1: one quarter note on string 1 fret 5 (A4 = 69)
  i32(1)                                             // 1 beat
  u8(0)                                              // beat flags
  u8(0)                                              // quarter duration (0)
  u8(0x40)                                           // string mask: top string (bit 6)
  u8(0x20)                                           // note flags: has note type + fret
  u8(1)                                              // normal note
  u8(5)                                              // fret 5

  // Track 2, Measure 1: one quarter note on string 6 fret 0 (E2 = 40)
  i32(1)
  u8(0)
  u8(0)
  u8(0x02)                                           // string mask: 6th string (bit 1)
  u8(0x20)
  u8(1)
  u8(0)

  return d
}

let cp1251MultiBytes = makeSyntheticCp1251MultiTrackGp4()
switch GuitarProImporter.parse(data: cp1251MultiBytes, filename: "etude.gp4", library: library, adapter: adapter) {
case .success(let cpJson):
  let cpParsed = try JSONSerialization.jsonObject(with: Data(cpJson.utf8)) as! [String: Any]
  precondition(cpParsed["title"] as? String == "Этюд", "Expected Cyrillic title from CP1251 GP4")
  precondition(cpParsed["artist"] as? String == "Студия", "Expected Cyrillic artist from CP1251 GP4")
  let tracks = cpParsed["tracks"] as? [[String: Any]] ?? []
  precondition(tracks.count == 2, "Expected 2 playable guitar tracks in GP4")
  for t in tracks {
    precondition((t["events"] as? [[String: Any]] ?? []).count == 1, "Each exported track must have events")
  }
case .failure(let error):
  fatalError("CP1251 multi-track GP4 import failed: \\(error.localizedDescription)")
}

let session = GuitarProImporter()
guard case .success = session.parseCached(data: bytes, filename: "exercise.gp", library: library, adapter: adapter) else {
  fatalError("Cached session first parse failed")
}
if case .success = session.parseCached(data: Data([9, 9, 9]), filename: "bad.gp", library: library, adapter: adapter) {
  fatalError("Cached session accepted corrupt file")
}
guard case .success = session.parseCached(data: cp1251MultiBytes, filename: "etude.gp4", library: library, adapter: adapter) else {
  fatalError("Cached session recovery after corrupt file failed")
}
print("Native Guitar Pro import passed: pitches, frets, chords, tempo, CP1251 metadata, multi-track, cached session, corrupt file.")
'''.replace('ROOT', json.dumps(str(root)))
with tempfile.TemporaryDirectory(prefix='guitarmelody-import-') as folder:
    path = Path(folder) / 'main.swift'
    executable = Path(folder) / 'import-check'
    path.write_text('import Foundation\nimport JavaScriptCore\n' + harness)
    subprocess.run(['xcrun', 'swiftc', str(importer_swift), str(path), '-o', str(executable)], check=True)
    subprocess.run([str(executable)], check=True)
