import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guitarmelody/models/chord_diagram.dart';
import 'package:guitarmelody/models/tab_score.dart';
import 'package:guitarmelody/services/tab_importer.dart';

void main() {
  final importer = TabImporter();
  test('ASCII preserves two digit frets, chords and sequential systems', () {
    final score = importer.parseText('''Title: Test riff
BPM: 96
e|--10---12---| 
B|--10--------|
G|-----------|
D|-----------|
A|-----------|
E|-----------|

e|--0--------|
B|-----------|
G|-----------|
D|-----------|
A|-----------|
E|-----------|
''', filename: 'riff.txt');
    expect(score.title, 'Test riff');
    expect(score.bpm, 96);
    expect(score.events.length, 3);
    expect(score.events.first.notes.map((n) => n.fret), [10, 10]);
    expect(score.events[1].notes.single.midi, 76);
    expect(score.events.last.measure, 2);
    expect(score.events.last.beat, 4);
  });
  test('ASCII detects dropped D from low string label', () {
    final score = importer.parseText(
      'e|---|\nB|---|\nG|---|\nD|---|\nA|---|\nD|-0-|',
    );
    expect(score.tuning.last, 38);
    expect(score.events.single.notes.single.midi, 38);
  });
  test('malformed tab and invalid fret produce useful errors', () {
    expect(
      () => importer.parseText('not a guitar tab'),
      throwsA(isA<TabImportException>()),
    );
    expect(
      () => importer.parseText(
        'e|-99-|\nB|----|\nG|----|\nD|----|\nA|----|\nE|----|',
      ),
      throwsA(isA<TabImportException>()),
    );
  });
  test('MusicXML keeps positions and rests; infers unmarked positions', () {
    final score = importer.parseMusicXml(xmlFixture);
    expect(score.title, 'XML Exercise');
    expect(score.bpm, 100);
    expect(score.events.length, 2);
    expect(score.events.first.notes.single.string, 6);
    expect(score.events.first.notes.single.midi, 40);
    expect(score.events.last.beat, 2);
    expect(score.events.last.notes.single.string, 1);
    expect(score.events.last.notes.single.fret, 0);
  });
  test('MXL honors container rootfile and reads UTF16 XML', () async {
    final xmlBytes = <int>[
      255,
      254,
      for (final c in xmlFixture.codeUnits) ...[c & 255, c >> 8],
    ];
    final zip = Archive()
      ..add(
        ArchiveFile.string(
          'META-INF/container.xml',
          '<container><rootfiles><rootfile full-path="scores/guitar.musicxml"/></rootfiles></container>',
        ),
      )
      ..add(ArchiveFile('scores/guitar.musicxml', xmlBytes.length, xmlBytes));
    final score = await importer.parse(
      Uint8List.fromList(ZipEncoder().encode(zip)),
      filename: 'test.mxl',
    );
    expect(score.events.first.notes.single.midi, 40);
  });
  test('empty and unsupported imports fail without corrupting state', () async {
    await expectLater(
      importer.parse(Uint8List(0), filename: 'empty.txt'),
      throwsA(isA<TabImportException>()),
    );
    await expectLater(
      importer.parse(
        Uint8List.fromList(utf8.encode('test')),
        filename: 'x.pdf',
      ),
      throwsA(isA<TabImportException>()),
    );
  });
  test('models roundtrip complete score and all demos are playable', () {
    for (final score in demoScores) {
      final restored = TabScore.fromJson(
        jsonDecode(jsonEncode(score.toJson())) as Map<String, dynamic>,
      );
      expect(restored.events.length, score.events.length);
      expect(restored.totalBeats, greaterThan(0));
      expect(restored.tuning, standardGuitarTuning);
    }
  });

  test(
    'ASCII supports H string label, slides/harmonics/vibrato, and Windows-1251 bytes',
    () async {
      // "Название: Осень\nАвтор: Кино\n" in Windows-1251 followed by ASCII tab
      final cp1251Header = <int>[
        // "Название: Осень\n"
        0xCD, 0xE0, 0xE7, 0xE2, 0xE0, 0xED, 0xE8, 0xE5, 0x3A, 0x20,
        0xCE, 0xF1, 0xE5, 0xED, 0xFC, 0x0A,
      ];
      const asciiBody =
          'e|--[12]--|\n'
          'H|--5s7---|\n'
          'G|--7v----|\n'
          'D|--7^----|\n'
          'A|--------|\n'
          'E|--------|\n';
      final bytes = Uint8List.fromList([
        ...cp1251Header,
        ...asciiBody.codeUnits,
      ]);
      final score = await importer.parse(bytes, filename: 'autumn.tab');
      expect(score.title, 'Осень');
      expect(score.tuning, standardGuitarTuning);
      expect(score.events, isNotEmpty);
      expect(score.warnings.any((w) => w.contains('Приёмы')), isTrue);
    },
  );

  test(
    'MusicXML isolates tab staff in 2-staff part and applies capo without tuning list',
    () {
      const twoStaffXml = '''<?xml version="1.0" encoding="UTF-8"?>
<score-partwise version="4.0">
  <part-list><score-part id="P1"><part-name>Guitar</part-name></score-part></part-list>
  <part id="P1">
    <measure number="1">
      <attributes>
        <divisions>1</divisions>
        <staves>2</staves>
        <staff-details number="1"><staff-lines>5</staff-lines></staff-details>
        <staff-details number="2"><staff-lines>6</staff-lines><capo>2</capo></staff-details>
      </attributes>
      <note>
        <pitch><step>F</step><alter>1</alter><octave>4</octave></pitch>
        <duration>4</duration>
        <staff>1</staff>
      </note>
      <backup><duration>4</duration></backup>
      <note>
        <pitch><step>F</step><alter>1</alter><octave>4</octave></pitch>
        <duration>4</duration>
        <staff>2</staff>
        <notations><technical><string>2</string><fret>5</fret></technical></notations>
      </note>
    </measure>
  </part>
</score-partwise>''';
      final score = importer.parseMusicXml(twoStaffXml);
      expect(score.tuning.first, 66); // Standard E4 (64) + capo 2 = F#4 (66)
      expect(score.events, hasLength(1));
      expect(score.events.single.notes, hasLength(1));
      expect(score.events.single.notes.single.string, 2);
      expect(score.events.single.notes.single.fret, 5);
      expect(score.events.single.notes.single.midi, 66); // B3(59) + capo(2) + 5
      expect(
        score.warnings.any((w) => w.contains('подобрана автоматически')),
        isFalse,
      );
      expect(
        () => importer.parseMusicXml('<broken-xml'),
        throwsA(isA<TabImportException>()),
      );
    },
  );

  test(
    'MusicXML preserves multiple guitar parts, skips percussion, and switches tracks cleanly',
    () {
      const multiPartXml = '''<?xml version="1.0" encoding="UTF-8"?>
<score-partwise version="4.0">
  <work><work-title>Band Arrangement</work-title></work>
  <part-list>
    <score-part id="P1">
      <part-name>Drums</part-name>
      <midi-instrument id="P1-I1"><midi-channel>10</midi-channel></midi-instrument>
    </score-part>
    <score-part id="P2">
      <part-name>Ритм-гитара</part-name>
      <midi-instrument id="P2-I1"><midi-program>26</midi-program></midi-instrument>
    </score-part>
    <score-part id="P3">
      <part-name>Соло-гитара</part-name>
      <midi-instrument id="P3-I1"><midi-program>28</midi-program></midi-instrument>
    </score-part>
  </part-list>
  <part id="P1">
    <measure number="1">
      <direction><sound tempo="132"/></direction>
      <note><unpitched><display-step>C</display-step><display-octave>5</display-octave></unpitched><duration>4</duration></note>
    </measure>
  </part>
  <part id="P2">
    <measure number="1">
      <attributes><divisions>1</divisions></attributes>
      <note><pitch><step>E</step><octave>2</octave></pitch><duration>4</duration><notations><technical><string>6</string><fret>0</fret></technical></notations></note>
    </measure>
  </part>
  <part id="P3">
    <measure number="1">
      <attributes><divisions>1</divisions></attributes>
      <note><pitch><step>E</step><octave>5</octave></pitch><duration>4</duration><notations><technical><string>1</string><fret>12</fret></technical></notations></note>
    </measure>
  </part>
</score-partwise>''';
      final score = importer.parseMusicXml(multiPartXml);
      expect(score.bpm, 132); // Inherited from document-level direction in P1
      expect(score.hasMultipleTracks, isTrue);
      expect(score.tracks.map((t) => t.name), ['Ритм-гитара', 'Соло-гитара']);
      expect(score.events.single.notes.single.midi, 40);

      final switched = score.withTrack(1);
      expect(switched.selectedTrackIndex, 1);
      expect(switched.events.single.notes.single.midi, 76);

      final roundtrip = TabScore.fromJson(
        jsonDecode(jsonEncode(switched.toJson())) as Map<String, dynamic>,
      );
      expect(roundtrip.tracks, hasLength(2));
      expect(roundtrip.selectedTrackIndex, 1);
      expect(roundtrip.events.single.notes.single.midi, 76);
    },
  );

  test(
    'MusicXML handles 6/8 beatUnit, avoids chord string collisions, skips tied-stop notations, and resets backup voice attack',
    () {
      const compoundXml = '''<?xml version="1.0" encoding="UTF-8"?>
<score-partwise version="4.0">
  <work><work-title>Compound Polyphony</work-title></work>
  <part-list><score-part id="P1"><part-name>Guitar</part-name></score-part></part-list>
  <part id="P1">
    <measure number="1">
      <attributes>
        <divisions>2</divisions>
        <time><beats>6</beats><beat-type>8</beat-type></time>
      </attributes>
      <!-- Standard-notation dyad without <technical>: D3 (50) and F3 (53) must land on distinct strings -->
      <note><pitch><step>D</step><octave>3</octave></pitch><duration>3</duration><notations><tied type="start"/></notations></note>
      <note><chord/><pitch><step>F</step><octave>3</octave></pitch><duration>3</duration></note>
      <!-- Tied continuation marked only via <notations><tied type="stop"/> must not re-attack -->
      <note><pitch><step>D</step><octave>3</octave></pitch><duration>3</duration><notations><tied type="stop"/></notations></note>
      <!-- Second voice after <backup> starts at beat 0, not at previous voice's lastAttack -->
      <backup><duration>6</duration></backup>
      <note><pitch><step>E</step><octave>2</octave></pitch><duration>6</duration><notations><technical><string>6</string><fret>0</fret></technical></notations></note>
    </measure>
  </part>
</score-partwise>''';
      final score = importer.parseMusicXml(compoundXml);
      expect(score.beatsPerBar, 6);
      expect(score.beatUnit, 8);
      expect(score.measureQuarterBeats, 3.0);
      expect(score.events, hasLength(1));
      final notes = score.events.single.notes;
      expect(notes.map((n) => n.midi).toSet(), {40, 50, 53});
      // Every note in the simultaneous chord must occupy a distinct string.
      expect(notes.map((n) => n.string).toSet(), hasLength(3));
    },
  );

  test('ASCII tab supports baritone low-octave string labels (B1)', () {
    const baritoneTab = '''
B|-0-|
F#|-0-|
D|-0-|
A|-2-|
E|-2-|
B1|-0-|
''';
    final score = importer.parseText(baritoneTab, filename: 'baritone.txt');
    expect(score.tuning.last, 35); // B1 = MIDI 35
    expect(score.events.single.notes.last.midi, 35);
  });

  test(
    'MIDI (.mid) converts notes and chords to playable 6-string tab and ignores drum channel 10',
    () async {
      // Standard MIDI Format 1, 2 tracks, 480 ticks/quarter:
      // Track 0: tempo = 600,000 us (100 BPM), time signature = 3/4
      // Track 1: GM Nylon Guitar (ch 0, program 24) plays Em triad (E2=40, B2=47, E3=52, G3=55)
      //          followed by eighth notes E4 (64) and G4 (67); drum hit on ch 9 (note 36) ignored.
      final track0 = <int>[
        0x00, 0xFF, 0x51, 0x03, 0x09, 0x27, 0xC0, // Tempo 100 BPM
        0x00, 0xFF, 0x58, 0x04, 0x03, 0x02, 0x18, 0x08, // 3/4 meter
        0x00, 0xFF, 0x2F, 0x00, // End of track
      ];
      final track1 = <int>[
        0x00, 0xC0, 24, // Program 24: Nylon Guitar on ch 0
        // Beat 0: Em chord on ch 0 + kick drum on ch 9 (0x99)
        0x00, 0x90, 40, 90,
        0x00, 0x90, 47, 90,
        0x00, 0x90, 52, 90,
        0x00, 0x90, 55, 90,
        0x00, 0x99, 36, 100, // Percussion channel 10 -> must be ignored
        0x83, 0x60, 0x80, 40, 0, // delta 480 ticks (1 quarter)
        0x00, 0x80, 47, 0,
        0x00, 0x80, 52, 0,
        0x00, 0x80, 55, 0,
        0x00, 0x89, 36, 0,
        // Beat 1.0 (eighth note, 240 ticks = 0x81, 0x70): E4 (64)
        0x00, 0x90, 64, 85,
        0x81, 0x70, 0x80, 64, 0,
        // Beat 1.5 (eighth note, 240 ticks): G4 (67)
        0x00, 0x90, 67, 85,
        0x81, 0x70, 0x80, 67, 0,
        0x00, 0xFF, 0x2F, 0x00,
      ];
      List<int> u32(int v) => [
        (v >> 24) & 0xFF,
        (v >> 16) & 0xFF,
        (v >> 8) & 0xFF,
        v & 0xFF,
      ];
      final smf = Uint8List.fromList([
        ...ascii.encode('MThd'),
        ...u32(6),
        0x00, 0x01, // Format 1
        0x00, 0x02, // 2 tracks
        0x01, 0xE0, // 480 division
        ...ascii.encode('MTrk'),
        ...u32(track0.length),
        ...track0,
        ...ascii.encode('MTrk'),
        ...u32(track1.length),
        ...track1,
      ]);

      final score = await importer.parse(smf, filename: 'etude.mid');
      expect(score.bpm, 100);
      expect(score.beatsPerBar, 3);
      expect(score.beatUnit, 4);
      expect(score.events, hasLength(3));
      // First event is the 4-note Em chord; drum note 36 was excluded.
      expect(score.events.first.notes.map((n) => n.midi).toSet(), {
        40,
        47,
        52,
        55,
      });
      expect(
        score.events.first.notes.map((n) => n.string).toSet(),
        hasLength(4),
      );
      expect(score.events.first.chordName, 'Em');
      expect(score.events.first.stroke, StrokeKind.down);
      final chords = ChordAnalyzer.extractChords(score);
      expect(chords.map((c) => c.name), contains('Em'));
    },
  );

  test(
    'ABC (.abc) converts folk melody and chord symbols into tab and chord diagrams',
    () async {
      const abcSource = '''
X:1
T:Autumn Jig
M:6/8
L:1/8
Q:1/4=92
K:Am
"Am"A2B cBA | "G"G2A BAG | "C"c2d e2d | "E7"B3 A3 |]
''';
      final score = await importer.parse(
        Uint8List.fromList(utf8.encode(abcSource)),
        filename: 'autumn.abc',
      );
      expect(score.title, 'Autumn Jig');
      expect(score.bpm, 92);
      expect(score.beatsPerBar, 6);
      expect(score.beatUnit, 8);
      expect(score.events, isNotEmpty);
      expect(
        score.events.map((e) => e.chordName).whereType<String>().toSet(),
        containsAll(['Am', 'G', 'C', 'E7']),
      );
      final diagrams = ChordAnalyzer.extractChords(score);
      expect(
        diagrams.map((d) => d.name).toSet(),
        containsAll(['Am', 'G', 'C', 'E7']),
      );
    },
  );

  test(
    'downloaded MIDI/ABC and chord strumming files in /training parse cleanly when present',
    () async {
      final dir = Directory('training');
      if (!dir.existsSync()) return;
      for (final name in [
        '09_песня_на_аккордах_бой_и_перебор.musicxml',
        '10_bach_prelude_bwv846.mid',
        '11_joplin_the_entertainer.mid',
        '12_irish_jig_oneills.abc',
        '13_nottingham_reel_chords.abc',
      ]) {
        final file = File('${dir.path}/$name');
        if (!file.existsSync()) continue;
        final parsed = await importer.parse(
          await file.readAsBytes(),
          filename: name,
        );
        expect(parsed.events, isNotEmpty, reason: name);
        for (final e in parsed.events) {
          for (final n in e.notes) {
            expect(n.string, inInclusiveRange(1, 6), reason: name);
            expect(n.fret, inInclusiveRange(0, 24), reason: name);
          }
        }
        if (name.startsWith('09_')) {
          final chords = ChordAnalyzer.extractChords(parsed);
          expect(
            chords.map((c) => c.name).toSet(),
            containsAll(['Em', 'C', 'G', 'D', 'Am']),
          );
          expect(
            parsed.events.map((e) => e.stroke).toSet(),
            containsAll([StrokeKind.down, StrokeKind.up]),
          );
        }
        if (name.startsWith('13_')) {
          final chords = ChordAnalyzer.extractChords(parsed);
          expect(
            chords.map((c) => c.name).toSet(),
            containsAll(['D', 'Em', 'A', 'C', 'A7']),
          );
        }
      }
    },
  );

  test(
    'MIDI handles System Common/Real-Time bytes, SMPTE division, and UTF-8 Cyrillic track names',
    () async {
      final trackNameBytes = utf8.encode('Соло-гитара');
      final track = <int>[
        0x00, 0xFF, 0x03, trackNameBytes.length, ...trackNameBytes,
        0x00, 0xC0, 25, // Steel guitar
        0x00, 0xF2, 0x01, 0x02, // Song Position Pointer (2 data bytes)
        0x00, 0xF3, 0x04, // Song Select (1 data byte)
        0x00, 0x90, 64, 96, // Note On E4
        0x00,
        0xF8, // Real-Time Timing Clock (0 data bytes, preserves running status)
        0x78, 64, 0, // Running-status Note Off E4 after 120 ticks
        0x00, 0xFF, 0x2F, 0x00,
      ];
      List<int> u32(int v) => [
        (v >> 24) & 0xFF,
        (v >> 16) & 0xFF,
        (v >> 8) & 0xFF,
        v & 0xFF,
      ];
      final smf = Uint8List.fromList([
        ...ascii.encode('MThd'),
        ...u32(6),
        0x00, 0x00, // Format 0
        0x00, 0x01, // 1 track
        0xE7, 0x28, // SMPTE -25 fps, 40 ticks/frame => 500 ticks/quarter
        ...ascii.encode('MTrk'),
        ...u32(track.length),
        ...track,
      ]);
      final parsed = await importer.parse(smf, filename: 'smpte.mid');
      expect(parsed.tracks.single.name, 'Соло-гитара');
      expect(parsed.events, hasLength(1));
      expect(parsed.events.single.notes.single.midi, 64);
    },
  );

  test(
    'ABC aligns pickup measures on barlines, parses compound Q: tempo, modes, multi-slashes, and alternate endings',
    () async {
      const abc = '''
X:1
T:Modal Jig
M:6/8
L:1/8
Q:"Jig" 3/8=110
K:Ador
E | "Am"EAA ABd | [1 "G"BGG G2E :| [2 "Am"BAA A2z |]
''';
      final parsed = await importer.parse(
        Uint8List.fromList(utf8.encode(abc)),
        filename: 'modal.abc',
      );
      // 3/8 = 110 dotted quarters/min => 165 quarter-notes/min
      expect(parsed.bpm, 165);
      // Pickup note E is in measure 1; downbeat "Am" starts cleanly in measure 2
      expect(parsed.events.first.measure, 1);
      expect(parsed.events[1].measure, 2);
      expect(parsed.events[1].chordName, 'Am');
      // Ador has 1 sharp (F#), and [1 / [2 endings were treated as bar boundaries, not chords
      expect(parsed.events.last.measure, 4);
    },
  );

  test(
    'ChordAnalyzer preserves bar harmony across partial bass strums without double-counting occurrences',
    () {
      const emBassStrum = [
        TabNote(string: 6, fret: 0, midi: 40),
        TabNote(string: 5, fret: 2, midi: 47),
        TabNote(string: 4, fret: 2, midi: 52),
      ];
      final enriched = ChordAnalyzer.enrichEvents(const [
        TabEvent(
          beat: 0,
          duration: 1,
          measure: 1,
          notes: emBassStrum,
          chordName: 'Em',
        ),
        TabEvent(beat: 1, duration: 1, measure: 1, notes: emBassStrum),
      ]);
      expect(enriched[0].chordName, 'Em');
      expect(enriched[1].chordName, 'Em');

      final score = TabScore(
        id: 'chord-dedup',
        title: 'Dedup',
        artist: '',
        source: 'dedup.gp5',
        bpm: 90,
        events: enriched,
      );
      final chords = ChordAnalyzer.extractChords(score);
      expect(chords.single.name, 'Em');
      expect(chords.single.occurrences, 2);
      expect(chords.single.eventIndices, [0, 1]);
      expect(chords.single.voicedNotes, hasLength(3));
    },
  );

  test(
    'MusicXML with out-of-range note B1 opens cleanly and records a range warning instead of failing',
    () {
      const lowNoteXml = '''<?xml version="1.0" encoding="UTF-8"?>
<score-partwise version="4.0">
  <work><work-title>Low B1 Arrangement</work-title></work>
  <part-list><score-part id="P1"><part-name>Guitar</part-name></score-part></part-list>
  <part id="P1">
    <measure number="1">
      <attributes><divisions>1</divisions></attributes>
      <note><pitch><step>B</step><octave>1</octave></pitch><duration>2</duration></note>
      <note><pitch><step>E</step><octave>4</octave></pitch><duration>2</duration></note>
    </measure>
  </part>
</score-partwise>''';
      final score = importer.parseMusicXml(lowNoteXml);
      expect(score.events, hasLength(2));
      expect(
        score.warnings.any(
          (w) => w.contains('Нота B1 вне диапазона шестиструнной гитары'),
        ),
        isTrue,
      );
      expect(score.events.first.notes.single.string, inInclusiveRange(1, 6));
      expect(score.events.first.notes.single.fret, inInclusiveRange(0, 24));
    },
  );
}

const xmlFixture = '''<?xml version="1.0" encoding="UTF-8"?>
<score-partwise version="4.0"><work><work-title>XML Exercise</work-title></work>
<part-list><score-part id="P1"><part-name>Guitar</part-name></score-part></part-list>
<part id="P1"><measure number="1"><attributes><divisions>2</divisions><time><beats>4</beats><beat-type>4</beat-type></time></attributes>
<direction><sound tempo="100"/></direction>
<note><pitch><step>E</step><octave>2</octave></pitch><duration>2</duration><notations><technical><string>6</string><fret>0</fret></technical></notations></note>
<note><rest/><duration>2</duration></note>
<note><pitch><step>E</step><octave>4</octave></pitch><duration>4</duration></note>
</measure></part></score-partwise>''';
