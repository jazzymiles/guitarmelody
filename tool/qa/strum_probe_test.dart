// Local diagnostic, run explicitly on macOS with a fully marked Guitar Pro
// rhythm track. No song data is included in the repository.
// STRUM_TAB=path/to/song.gpx flutter test -r expanded tool/qa/strum_probe_test.dart
// Set STRUM_BARS to change the eight-bar excerpt (under five minutes).
// REQUIRE_DIRECTION=1 requires correct arrows to outperform inverted ones.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:guitarmelody/models/chord_diagram.dart';
import 'package:guitarmelody/models/tab_score.dart';
import 'package:guitarmelody/services/audio_input.dart';
import 'package:guitarmelody/services/practice_controller.dart';
import 'package:guitarmelody/services/tab_importer.dart';

import '../../test/support/practice_harness.dart';

const _modes = [PracticeMode.wait, PracticeMode.rhythm];

StrokeKind _opposite(StrokeKind stroke) => switch (stroke) {
  StrokeKind.up => StrokeKind.down,
  StrokeKind.down => StrokeKind.up,
  _ => throw ArgumentError('An explicit direction is required'),
};

String _shape(TabEvent event) {
  final notes = [...event.notes]..sort((a, b) => b.string.compareTo(a.string));
  return notes.map((n) => '${n.string}:${n.midi}').join(',');
}

List<PitchReading> _packets(Object? json) => (json as List<dynamic>)
    .cast<Map<String, dynamic>>()
    .map(PitchReading.fromMap)
    .toList();

Future<void> _run(String program, List<String> args) async {
  final result = await Process.run(program, args);
  expect(result.exitCode, 0, reason: '${result.stdout}\n${result.stderr}');
  if (result.stdout.toString().isNotEmpty) stdout.write(result.stdout);
}

/// Swift already ran the real JavaScriptCore importer on this exact file.
/// Supply its response at the method channel and exercise Dart validation,
/// decoding and enrichment, in particular the distinction from suggested cues.
Future<TabScore> _load(File input, Directory data) async {
  final response = File('${data.path}/score.json').readAsStringSync();
  final raw = TabScore.fromJson(jsonDecode(response) as Map<String, dynamic>);
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(TabImporter.channel, (call) async {
    expect(call.method, 'parseGuitarPro');
    return response;
  });
  try {
    final score = await TabImporter().parse(
      input.readAsBytesSync(),
      filename: input.uri.pathSegments.last,
    );
    expect(score.events.map((e) => e.stroke), raw.events.map((e) => e.stroke));
    expect(score.events.any((e) => e.suggestedStroke), isFalse);
    expect(score.events.every((e) => e.notes.length > 1), isTrue);
    final down = score.events.where((e) => e.stroke == StrokeKind.down).length;
    final up = score.events.where((e) => e.stroke == StrokeKind.up).length;
    expect(down + up, score.events.length);
    expect(down, greaterThan(0));
    expect(up, greaterThan(0));
    stdout.writeln(
      '${input.path}, ${score.bpm} BPM, ${score.tracks.first.name}: '
      '$down down, $up up, 0 suggested',
    );
    return score;
  } finally {
    messenger.setMockMethodCallHandler(TabImporter.channel, null);
  }
}

typedef _Outcome = ({
  int hits,
  int mistakes,
  int right,
  int wrong,
  int unclear,
  int index,
  bool completed,
});

/// Diagnostic baseline, not part of the scoring algorithm. Count agreement
/// between first detected attacks on distinct target strings. Pitch list
/// order inside a frame gives no timing information.
StrokeKind? _attackOrder(List<TabNote> notes, List<PitchReading> packets) {
  final strings = {for (final n in notes) n.midi: n.string};
  if (strings.length != notes.length) return null;
  final first = <int, double>{};
  for (final frame in packets) {
    if (frame.timestamp > .100 + .135) break;
    for (final pitch in frame.pitches) {
      final string = strings[pitch.midi];
      if (string != null && pitch.confidence >= .48 && pitch.onset >= .38) {
        first.putIfAbsent(string, () => frame.timestamp);
      }
    }
  }
  final directions = <StrokeKind>{};
  for (final earlier in first.entries) {
    for (final later in first.entries) {
      if (earlier.value >= later.value) continue;
      directions.add(earlier.key > later.key ? StrokeKind.down : StrokeKind.up);
    }
  }
  return directions.length == 1 ? directions.single : null;
}

/// The input is audio-derived detector packets only. Never pass the intended
/// direction from the renderer to the scorer as an observed direction.
Future<_Outcome> _play(
  TabScore score,
  PracticeMode mode,
  List<PitchReading> packets, {
  WidgetTester? clock,
}) async {
  final input = FakeAudioInput();
  final practice = PracticeController(input, score)..setMode(mode);
  try {
    await practice.toggle();
    var elapsed = Duration.zero;
    for (final frame in packets) {
      // The renderer uses 100 ms of preroll. Start rhythm beat 1 at the
      // first pluck, not at the start of the preroll.
      if (clock != null && mode == PracticeMode.rhythm) {
        if (frame.timestamp < .100) continue;
        final time = Duration(
          microseconds: ((frame.timestamp - .100) * 1e6).round(),
        );
        if (time > elapsed) {
          await clock.pump(time - elapsed);
          elapsed = time;
        }
      }
      input.emitReading(frame);
    }
    if (clock != null && mode == PracticeMode.rhythm) {
      await clock.pump(const Duration(seconds: 2));
      expect(practice.completed, isTrue);
    }
    return (
      hits: practice.correct,
      mistakes: practice.mistakes,
      right: practice.correctStrokes,
      wrong: practice.wrongStrokes,
      unclear: practice.unclearStrokes,
      index: practice.index,
      completed: practice.completed,
    );
  } finally {
    practice.dispose();
    input.dispose();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final path = Platform.environment['STRUM_TAB'];
  final bars = int.parse(Platform.environment['STRUM_BARS'] ?? '8');
  final strict = Platform.environment['REQUIRE_DIRECTION'] == '1';
  if (path == null || !Platform.isMacOS) {
    test(
      'strum probe',
      () {},
      skip: 'Set STRUM_TAB to a local Guitar Pro file on macOS.',
    );
    return;
  }
  late Directory temp;
  late TabScore score;
  setUpAll(() async {
    final input = File(path);
    expect(input.lengthSync(), inInclusiveRange(1, TabImporter.maxFileBytes));
    temp = await Directory.systemTemp.createTemp('gm-strum-');
    addTearDown(() => temp.delete(recursive: true));
    final executable = '${temp.path}/strum-replay';
    await _run('xcrun', [
      'swiftc',
      '-O',
      'macos/Runner/GuitarProImporter.swift',
      'macos/Runner/GuitarPlayback.swift',
      'macos/Runner/GuitarPitchDetector.swift',
      'tool/qa/strum_replay.swift',
      '-o',
      executable,
    ]);
    await _run(executable, [input.absolute.path, temp.path, bars.toString()]);
    score = await _load(input, temp);
  });

  test('compare suggested directions with held-out explicit markings', () {
    final hidden = [
      for (final e in score.events) e.copyWith(stroke: StrokeKind.none),
    ];
    final inferred = ChordAnalyzer.enrichEvents(
      hidden,
      beatsPerBar: score.beatsPerBar,
      beatUnit: score.beatUnit,
    );
    expect(inferred.every((e) => e.suggestedStroke), isTrue);
    var same = 0, gridSame = 0;
    for (final (i, event) in score.events.indexed) {
      if (event.stroke == inferred[i].stroke) same++;
      // Comparison only. A 16th-note hand motion is not universal.
      final grid = (event.beat * 4).round().isEven
          ? StrokeKind.down
          : StrokeKind.up;
      if (event.stroke == grid) gridSame++;
    }
    stdout.writeln(
      'After hiding arrows: app guesses $same/${hidden.length}, '
      'alternating sixteenths $gridSame/${hidden.length}',
    );
  });

  test('compare each isolated sound against both possible target arrows', () async {
    final lines = File('${temp.path}/isolated.jsonl').readAsLinesSync();
    final shapes = {for (final e in score.events) _shape(e): e};
    final samples = <(String, StrokeKind), List<PitchReading>>{};
    for (final line in lines) {
      final row = jsonDecode(line) as Map<String, dynamic>;
      final played = StrokeKind.values.byName(row['played'] as String);
      samples[(row['key'] as String, played)] = _packets(row['packets']);
    }
    expect(samples.length, shapes.length * 2);
    var right = 0, wrong = 0, unknown = 0;
    for (final sample in samples.entries) {
      final (key, played) = sample.key;
      final estimate = _attackOrder(shapes[key]!.notes, sample.value);
      if (estimate == null) {
        unknown++;
      } else if (estimate == played) {
        right++;
      } else {
        wrong++;
      }
    }
    stdout.writeln(
      'Offline attack order only: $right correct, $wrong wrong, $unknown unknown',
    );
    final insensitive = <String>[];
    for (final mode in _modes) {
      for (final played in [StrokeKind.down, StrokeKind.up]) {
        var accepted = 0, reversed = 0, different = 0;
        var right = 0, wrong = 0, unclear = 0;
        for (final shape in shapes.entries) {
          final frames = samples[(shape.key, played)]!;
          expect(frames.any((f) => f.rms > .006), isTrue);
          // Independent one-chord trials remove carry-over and rhythmic
          // alignment as confounders. Deliver all hops in one batch.
          Future<_Outcome> trial(StrokeKind target) => _play(
            score.copyWith(
              events: [
                shape.value.copyWith(
                  beat: 0,
                  measure: 1,
                  duration: 1,
                  stroke: target,
                ),
              ],
            ),
            mode,
            frames,
          );
          final match = await trial(played);
          final flipped = await trial(_opposite(played));
          if (shape.key == shapes.keys.first) {
            final lead = frames
                .where((frame) => frame.timestamp < .100)
                .toList();
            expect(lead, isNotEmpty);
            final silence = await _play(
              score.copyWith(events: [shape.value]),
              mode,
              lead,
            );
            expect(silence.hits, 0);
          }
          expect(match.right, flipped.wrong);
          expect(match.wrong, flipped.right);
          expect(match.unclear, flipped.unclear);
          expect(
            match.right + match.wrong + match.unclear,
            lessThanOrEqualTo(1),
          );
          right += match.right;
          wrong += match.wrong;
          unclear += match.unclear;
          accepted += match.hits;
          reversed += flipped.hits;
          if (match != flipped) different++;
        }
        expect(
          accepted,
          greaterThan(0),
          reason: 'No positive control registered.',
        );
        stdout.writeln(
          '${mode.name} played ${played.name}: '
          'accepted $accepted/${shapes.length}, opposite target $reversed/${shapes.length}, '
          'changed outcomes $different, direction $right correct, $wrong wrong, $unclear unclear',
        );
        if (accepted <= reversed) {
          insensitive.add('${mode.name}/${played.name}');
        }
      }
    }
    if (insensitive.isNotEmpty) {
      stdout.writeln(
        'No scoring advantage for correct direction: $insensitive',
      );
    }
    if (strict) {
      expect(
        insensitive,
        isEmpty,
        reason: 'Correct strokes should outperform reversed strokes.',
      );
    }
  });

  testWidgets(
    'compare continuous playback and inverted targets at score tempo',
    (tester) async {
      final events = score.events.where((e) => e.measure <= bars).toList();
      final original = score.copyWith(events: events);
      final flipped = score.copyWith(
        events: [
          for (final event in events)
            event.copyWith(stroke: _opposite(event.stroke)),
        ],
      );
      for (final mode in _modes) {
        for (final take in ['written', 'reversed']) {
          final frames = _packets(
            jsonDecode(File('${temp.path}/$take.json').readAsStringSync()),
          );
          expect(frames, isNotEmpty);
          final actual = await _play(original, mode, frames, clock: tester);
          final inverted = await _play(flipped, mode, frames, clock: tester);
          stdout.writeln(
            '${mode.name} audio $take (${events.length} strokes): '
            'original arrows $actual, inverted arrows $inverted',
          );
          // Wait stops on a wrong stroke, so a continuous take drifts
          // away from its target. Only Rhythm stays aligned to the score.
          if (strict && mode == PracticeMode.rhythm) {
            final matching = take == 'written' ? actual : inverted;
            final opposite = take == 'written' ? inverted : actual;
            expect(matching.hits, greaterThan(opposite.hits));
            expect(matching.right, greaterThan(matching.wrong));
            expect(
              matching.right + matching.wrong + matching.unclear,
              lessThanOrEqualTo(events.length),
            );
          }
        }
      }
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );
}
