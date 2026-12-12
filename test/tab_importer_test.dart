import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guitarmelody/models/chord_catalog.dart';
import 'package:guitarmelody/models/chord_diagram.dart';
import 'package:guitarmelody/models/tab_score.dart';
import 'package:guitarmelody/services/fretboard_mapper.dart';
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
  test(
    'MusicXML rejects invalid octaves and folds transposed notes by pitch class',
    () {
      final malformed = xmlFixture.replaceFirst(
        '<octave>4</octave>',
        '<octave>1000000</octave>',
      );
      expect(
        () => importer.parseMusicXml(malformed),
        throwsA(isA<TabImportException>()),
      );

      for (final (shift, expected) in [(1000000, 88), (-1000000, 40)]) {
        final transposed = xmlFixture.replaceFirst(
          '</attributes>',
          '<transpose><octave-change>$shift</octave-change></transpose></attributes>',
        );
        final score = importer.parseMusicXml(transposed);
        expect(score.events.last.notes.single.midi, expected);
      }
    },
  );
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

  test(
    'MIDI rejects 0x0FFFFFFF delta-time timeline bombs before allocating measures (C01)',
    () async {
      final track = <int>[
        0x00, 0x90, 64, 96, // Note On E4 at tick 0
        0x78, 0x80, 64, 0, // Note Off at tick 120
        0xFF, 0xFF, 0xFF, 0x7F, 0x90, 67, 96, // Delta = 268,435,455 ticks!
        0x78, 0x80, 67, 0,
        0x00, 0xFF, 0x2F, 0x00,
      ];
      List<int> u32(int v) => [
        (v >> 24) & 0xFF,
        (v >> 16) & 0xFF,
        (v >> 8) & 0xFF,
        v & 0xFF,
      ];
      final bomb = Uint8List.fromList([
        ...ascii.encode('MThd'),
        ...u32(6),
        0x00, 0x00,
        0x00, 0x01,
        0x00, 0x01, // 1 tick per quarter => >67 million measures!
        ...ascii.encode('MTrk'),
        ...u32(track.length),
        ...track,
      ]);
      await expectLater(
        importer.parse(bomb, filename: 'bomb.mid'),
        throwsA(isA<TabImportException>()),
      );
    },
  );

  test(
    'MIDI uses 120 BPM SMF default, warns on tempo changes, and computes exact SMPTE real-time beats (C08, C09)',
    () async {
      List<int> u32(int v) => [
        (v >> 24) & 0xFF,
        (v >> 16) & 0xFF,
        (v >> 8) & 0xFF,
        v & 0xFF,
      ];

      // 1. No SetTempo => SMF standard 120 BPM.
      final noTempoTrack = <int>[
        0x00, 0x90, 64, 90,
        0x83, 0x60, 0x80, 64, 0, // 480 ticks
        0x00, 0xFF, 0x2F, 0x00,
      ];
      final noTempoSmf = Uint8List.fromList([
        ...ascii.encode('MThd'),
        ...u32(6),
        0x00, 0x00,
        0x00, 0x01,
        0x01, 0xE0, // 480 TPQ
        ...ascii.encode('MTrk'),
        ...u32(noTempoTrack.length),
        ...noTempoTrack,
      ]);
      final defaultTempoScore = await importer.parse(
        noTempoSmf,
        filename: 'default_tempo.mid',
      );
      expect(defaultTempoScore.bpm, 120);

      // 2. SMPTE -25 fps * 40 ticks/frame = 1000 ticks/sec.
      // With SetTempo = 1,000,000 us (60 BPM => 1 beat = 1.0 sec) followed by a second SetTempo,
      // 480 ticks = 0.48 sec = 0.48 beats at 60 BPM (NOT 480/500 = 0.96!).
      final smpteTrack = <int>[
        0x00, 0xFF, 0x51, 0x03, 0x0F, 0x42, 0x40, // 60 BPM (1,000,000 us)
        0x00, 0x90, 64, 90,
        0x83, 0x60, 0x80, 64, 0, // 480 SMPTE ticks = 0.48 s
        0x00, 0xFF, 0x51, 0x03, 0x07, 0xA1, 0x20, // Second tempo: 120 BPM
        0x00, 0x90, 67, 90,
        0x83, 0x60, 0x80, 67, 0,
        0x00, 0xFF, 0x2F, 0x00,
      ];
      final smpteSmf = Uint8List.fromList([
        ...ascii.encode('MThd'),
        ...u32(6),
        0x00, 0x00,
        0x00, 0x01,
        0xE7, 0x28, // -25 fps, 40 subframes
        ...ascii.encode('MTrk'),
        ...u32(smpteTrack.length),
        ...smpteTrack,
      ]);
      final smpteScore = await importer.parse(
        smpteSmf,
        filename: 'smpte_exact.mid',
      );
      expect(smpteScore.bpm, 60);
      expect(smpteScore.events.first.duration, closeTo(0.48, 0.005));
      expect(smpteScore.events[1].beat, closeTo(0.48, 0.005));
      expect(smpteScore.warnings.any((w) => w.contains('смены темпа')), isTrue);
    },
  );

  test(
    'ABC supports chord multipliers, broken rhythms, triplets, grace notes, inline fields, and ties (C02)',
    () async {
      const abc = '''
X:1
T:Sequential Syntax Check
M:4/4
L:1/4
K:C
[CEG]2 {g}A>B | (3cde C-C | F [K:G] F2 z |]
''';
      final score = await importer.parse(
        Uint8List.fromList(utf8.encode(abc)),
        filename: 'syntax.abc',
      );
      // Measure 1: [CEG]2 (beat 0, dur 2.0), {g} skipped, A> (beat 2.0, dur 1.5), B (beat 3.5, dur 0.5)
      expect(score.events[0].beat, closeTo(0.0, 1e-4));
      expect(score.events[0].duration, closeTo(2.0, 1e-4));
      expect(score.events[0].notes.length, 3);

      expect(score.events[1].beat, closeTo(2.0, 1e-4));
      expect(score.events[1].duration, closeTo(1.5, 1e-4));
      expect(score.events[1].notes.single.midi, 69); // A4

      expect(score.events[2].beat, closeTo(3.5, 1e-4));
      expect(score.events[2].duration, closeTo(0.5, 1e-4));
      expect(score.events[2].notes.single.midi, 71); // B4

      // Measure 2: (3cde => 3 notes occupying 2.0 beats total (beats 4.0, 4.6667, 5.3333),
      // followed by tied C-C merged into a single 2.0-beat attack at beat 6.0!
      expect(score.events[3].beat, closeTo(4.0, 1e-4));
      expect(score.events[4].beat, closeTo(4.6667, 1e-3));
      expect(score.events[5].beat, closeTo(5.3333, 1e-3));
      expect(score.events[6].beat, closeTo(6.0, 1e-3));
      expect(score.events[6].duration, closeTo(2.0, 1e-3));
      expect(score.events[6].notes.single.midi, 60); // C4 tied

      // Measure 3: F natural in C major (MIDI 65) at beat 8.0, then inline [K:G] turns F into F# (MIDI 66)
      // at beat 9.0 without inserting any spurious G note!
      expect(score.events, hasLength(9));
      expect(score.events[7].beat, closeTo(8.0, 1e-3));
      expect(score.events[7].notes.single.midi, 65); // F4
      expect(score.events[8].beat, closeTo(9.0, 1e-3));
      expect(score.events[8].notes.single.midi, 66); // F#4
      expect(score.warnings.any((w) => w.contains('Форшлаги')), isTrue);
    },
  );

  test('ABC applies key and length changes only to following notes', () async {
    const abc = '''
X:1
M:4/4
Q:1/4=90
L:1/4
K:C
F |
K:G
L:1/8
M:3/4
Q:1/4=120
F G |
''';
    final score = await importer.parse(
      utf8.encode(abc),
      filename: 'changes.abc',
    );
    expect(score.events.map((e) => e.notes.single.midi), [65, 66, 67]);
    expect(score.events.map((e) => e.beat), [0, 1, 1.5]);
    expect(score.events.map((e) => e.duration), [1, .5, .5]);
    expect(score.bpm, 90);
    expect(score.beatsPerBar, 4);
    expect(score.warnings.any((w) => w.contains('начальный темп')), isTrue);
    expect(score.warnings.any((w) => w.contains('начальный размер')), isTrue);
  });

  test(
    'ABC broken rhythm modifies the preceding rest or tied segment only',
    () async {
      const abc = '''
X:1
L:1/4
K:C
z>C D z>E | F-F>G |
''';
      final score = await importer.parse(
        utf8.encode(abc),
        filename: 'rests.abc',
      );
      expect(score.events.map((e) => e.beat), [1.5, 2, 4.5, 5, 7.5]);
      expect(score.events.map((e) => e.duration), [.5, 1, .5, 2.5, .5]);
    },
  );

  test('the event limit counts complete chords and rejects a later attack', () {
    const chord = [
      RawTimedNote(beat: 0, duration: 1, midi: 60),
      RawTimedNote(beat: 0, duration: 1, midi: 64),
      RawTimedNote(beat: 0, duration: 1, midi: 67),
    ];
    List<TabEvent> map(List<RawTimedNote> notes) =>
        FretboardMapper.mapNotesToTab(
          notes,
          beatsPerBar: 4,
          beatUnit: 4,
          maxEvents: 1,
        ).events;
    expect(map(chord).single.notes.map((n) => n.midi).toSet(), {60, 64, 67});
    expect(
      () => map([...chord, const RawTimedNote(beat: 1, duration: 1, midi: 69)]),
      throwsA(isA<FormatException>()),
    );
  });

  test(
    'FretboardMapper preserves all 5 voices in wide voicings and MusicXML prevents string-6 collisions (C06, C07)',
    () {
      // C06: 5-voice chord [45, 50, 62, 74, 76] must retain all 5 voices on 5 distinct strings.
      final mapped = FretboardMapper.mapNotesToTab(
        const [
          RawTimedNote(beat: 0, duration: 1, midi: 45),
          RawTimedNote(beat: 0, duration: 1, midi: 50),
          RawTimedNote(beat: 0, duration: 1, midi: 62),
          RawTimedNote(beat: 0, duration: 1, midi: 74),
          RawTimedNote(beat: 0, duration: 1, midi: 76),
        ],
        beatsPerBar: 4,
        beatUnit: 4,
      );
      final notes = mapped.events.single.notes;
      expect(notes, hasLength(5));
      expect(notes.map((n) => n.midi).toSet(), {45, 50, 62, 74, 76});
      expect(notes.map((n) => n.string).toSet(), hasLength(5));

      // C07: MusicXML simultaneous E2 (40) and F2 (41) without <technical> can only fit one note on string 6;
      // it must never emit two notes assigned to the same string!
      const lowDyadXml = '''<?xml version="1.0" encoding="UTF-8"?>
<score-partwise version="4.0">
  <part-list><score-part id="P1"><part-name>Guitar</part-name></score-part></part-list>
  <part id="P1">
    <measure number="1">
      <attributes><divisions>1</divisions></attributes>
      <note><pitch><step>E</step><octave>2</octave></pitch><duration>4</duration></note>
      <note><chord/><pitch><step>F</step><octave>2</octave></pitch><duration>4</duration></note>
    </measure>
  </part>
</score-partwise>''';
      final xmlScore = importer.parseMusicXml(lowDyadXml);
      final chordNotes = xmlScore.events.single.notes;
      expect(chordNotes.map((n) => n.string).toSet().length, chordNotes.length);
    },
  );

  test(
    'ChordCatalog voicings satisfy strict harmonic interval invariants including Dadd9 (C13)',
    () {
      const allowedBySuffix = <String, Set<int>>{
        '': {0, 4, 7},
        'm': {0, 3, 7},
        '7': {0, 4, 7, 10},
        'm7': {0, 3, 7, 10},
        'maj7': {0, 4, 7, 11},
        'sus2': {0, 2, 7},
        'sus4': {0, 5, 7},
        'add9': {0, 2, 4, 7},
        '5': {0, 7},
        '6': {0, 4, 7, 9},
        'm6': {0, 3, 7, 9},
        '9': {0, 2, 4, 7, 10},
        'dim': {0, 3, 6},
      };
      const requiredBySuffix = <String, Set<int>>{
        '': {0, 4},
        'm': {0, 3},
        '7': {0, 4, 10},
        'm7': {0, 3, 10},
        'maj7': {0, 4, 11},
        'sus2': {0, 2, 7},
        'sus4': {0, 5, 7},
        'add9': {0, 2, 4},
        '5': {0, 7},
        '6': {0, 4, 9},
        'm6': {0, 3, 9},
        '9': {0, 2, 4, 10},
        'dim': {0, 3, 6},
      };

      final dAdd9 = ChordCatalog.all.singleWhere((e) => e.name == 'Dadd9');
      expect(dAdd9.variants, isNotEmpty);

      for (final entry in ChordCatalog.all) {
        final allowed = allowedBySuffix[entry.suffix]!;
        final required = requiredBySuffix[entry.suffix]!;
        for (final variant in entry.variants) {
          final intervals = {
            for (final midi in variant.midiNotes)
              ((midi - entry.rootPitchClass) % 12 + 12) % 12,
          };
          expect(
            allowed.containsAll(intervals),
            isTrue,
            reason:
                '${entry.name} (${variant.variantLabel}) has invalid intervals $intervals',
          );
          expect(
            intervals.containsAll(required),
            isTrue,
            reason:
                '${entry.name} (${variant.variantLabel}) missing required intervals $required in $intervals',
          );
        }
      }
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
