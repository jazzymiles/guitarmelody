import 'package:flutter_test/flutter_test.dart';
import 'package:guitarmelody/models/tab_score.dart';
import 'package:guitarmelody/services/audio_input.dart';
import 'package:guitarmelody/services/practice_controller.dart';

import 'support/practice_harness.dart';

const down = TabEvent(
  beat: 0,
  duration: 1,
  measure: 1,
  stroke: StrokeKind.down,
  notes: [
    TabNote(string: 3, fret: 0, midi: 55),
    TabNote(string: 5, fret: 2, midi: 47),
    TabNote(string: 4, fret: 2, midi: 52),
  ],
);
final up = down.copyWith(stroke: StrokeKind.up);
const bass = PitchCandidate(midi: 47, confidence: .9, onset: .9);
const middle = PitchCandidate(midi: 52, confidence: .9, onset: .9);
const treble = PitchCandidate(midi: 55, confidence: .9, onset: .9);
final origin = DateTime.utc(2026);

Future<PracticeController> start(
  List<TabEvent> events, {
  PracticeMode mode = PracticeMode.wait,
}) async {
  final audio = FakeAudioInput();
  final tab = score([]).copyWith(events: events);
  final practice = PracticeController(audio, tab)..setMode(mode);
  addTearDown(audio.dispose);
  addTearDown(practice.dispose);
  await practice.toggle();
  return practice;
}

void frame(
  PracticeController p,
  int ms,
  List<PitchCandidate> notes, {
  List<int>? ringing,
  double? attack,
}) {
  final levels = List.filled(62, 0.0);
  for (final m in ringing ?? const <int>[]) {
    levels[m - 35] = .02;
  }
  p.processPitch(
    rms: ringing?.isEmpty == true ? 0 : .10,
    confidence: .99,
    pitches: notes,
    now: origin.add(Duration(milliseconds: ms)),
    fundamentals: ringing == null ? const [] : levels,
    spectralOnset: attack,
  );
}

// The validated pitches appear together. Only the earlier short-window
// measurements reveal which of the strings was played first.
void sweep(PracticeController p, int ms, {bool upwards = false}) {
  final order = upwards ? [55, 52, 47] : [47, 52, 55];
  frame(p, ms - 16, [], ringing: [], attack: 0);
  frame(p, ms, [], ringing: order.take(1).toList(), attack: .8);
  frame(
    p,
    ms + 16,
    [middle, bass, treble],
    ringing: order.take(2).toList(),
    attack: .4,
  );
  frame(p, ms + 32, [treble, bass, middle], ringing: order, attack: 0);
  frame(p, ms + 64, [middle, treble, bass], ringing: order, attack: 0);
}

void main() {
  test(
    'Wait rejects the reverse sweep once and accepts a fresh retry',
    () async {
      final p = await start([down]);
      expect(p.expectedStroke, StrokeKind.down);
      sweep(p, 32, upwards: true);
      expect((p.correct, p.mistakes, p.wrongStrokes), (0, 1, 1));
      expect(p.missedStroke, StrokeKind.down);
      expect(p.matchedNoteIndices, isEmpty);
      expect(p.running, isTrue);
      // Sustained resonance with another held pitch pulse is not a retry.
      for (final time in [176, 208, 260]) {
        frame(p, time, [bass, treble], ringing: [47, 52, 55], attack: 0);
      }
      expect((p.correct, p.unclearStrokes), (0, 0));
      sweep(p, 360);
      expect((p.correct, p.correctStrokes, p.wrongStrokes), (1, 1, 1));
      expect(p.completed, isTrue);
      expect(p.missedStroke, isNull);
      p.restart();
      expect((p.correctStrokes, p.wrongStrokes, p.unclearStrokes), (0, 0, 0));
    },
  );

  test(
    'onsets on separate hops follow physical strings even in a crossed voicing',
    () async {
      final p = await start([
        up.copyWith(
          notes: const [
            TabNote(string: 5, fret: 10, midi: 55),
            TabNote(string: 4, fret: 2, midi: 52),
          ],
        ),
      ]);
      frame(p, 0, [middle]);
      frame(p, 16, [treble, middle]);
      expect((p.correct, p.correctStrokes), (1, 1));
    },
  );

  test(
    'ambiguous simultaneous notes give chord credit only in either order',
    () async {
      for (final notes in [
        [treble, bass],
        [bass, treble],
      ]) {
        final p = await start([up]);
        frame(p, 0, notes);
        expect((p.correct, p.mistakes, p.unclearStrokes), (1, 0, 1));
        expect((p.correctStrokes, p.wrongStrokes), (0, 0));
        p.load(score([]).copyWith(events: [down]));
        expect(p.unclearStrokes, 0);
      }
    },
  );

  test(
    'no direction grading on suggestions, arpeggios or unmarked chords',
    () async {
      for (final e in [
        down.copyWith(suggestedStroke: true),
        down.copyWith(stroke: StrokeKind.none),
        down.copyWith(stroke: StrokeKind.arpeggio),
      ]) {
        final p = await start([e]);
        expect(p.expectedStroke, isNull);
        sweep(p, 32, upwards: true);
        expect(p.correct, 1);
        expect((p.correctStrokes, p.wrongStrokes, p.unclearStrokes), (0, 0, 0));
      }
      final p = await start([down]);
      p.setArpeggiateChords(true);
      expect(p.expectedStroke, isNull);
      p.setArpeggiateChords(false);
      p.setMode(PracticeMode.listen);
      expect(p.expectedStroke, isNull);
      p.load(
        score([]).copyWith(
          events: [
            down.copyWith(notes: [down.notes.first]),
          ],
        ),
      );
      p.setMode(PracticeMode.wait);
      expect(p.expectedStroke, isNull);
    },
  );

  testWidgets('Rhythm does not charge a second miss at the boundary', (
    tester,
  ) async {
    final p = await start([up], mode: PracticeMode.rhythm);
    sweep(p, 32);
    expect((p.mistakes, p.wrongStrokes), (1, 1));
    await tester.pump(const Duration(milliseconds: 510));
    expect(p.completed, isTrue);
    expect((p.mistakes, p.correct, p.wrongStrokes), (1, 0, 1));
    expect(p.missedStroke, StrokeKind.up);
  });

  testWidgets('a late hit only cancels the previous miss for a valid sweep', (
    tester,
  ) async {
    for (final reverse in [true, false]) {
      final p = await start([
        down,
        down.copyWith(beat: 1, notes: []),
      ], mode: PracticeMode.rhythm);
      frame(p, 0, []);
      await tester.pump(const Duration(milliseconds: 501));
      expect(p.mistakes, 1);
      sweep(p, 520, upwards: reverse);
      expect((
        p.correct,
        p.mistakes,
        p.wrongStrokes,
      ), reverse ? (0, 1, 1) : (1, 0, 0));
      p.pause();
    }
  });

  testWidgets('an early chord can finish its sweep across a beat boundary', (
    tester,
  ) async {
    final p = await start([
      down.copyWith(notes: []),
      up.copyWith(beat: 1),
    ], mode: PracticeMode.rhythm);
    frame(p, 0, []);
    await tester.pump(const Duration(milliseconds: 496));
    frame(p, 450, [], ringing: [], attack: 0);
    frame(p, 480, [], ringing: [47], attack: .9);
    frame(p, 496, [bass, middle], ringing: [47, 52], attack: .45);
    await tester.pump(const Duration(milliseconds: 5));
    expect(p.index, 1);
    expect((p.correct, p.unclearStrokes), (0, 0));
    frame(p, 512, [bass, middle, treble], ringing: [47, 52, 55], attack: 0);
    frame(p, 544, [bass, middle, treble], ringing: [47, 52, 55], attack: 0);
    await tester.pump(const Duration(milliseconds: 500));
    expect((p.correct, p.mistakes, p.wrongStrokes), (0, 1, 1));
  });

  testWidgets('pausing discards deferred stroke callbacks', (tester) async {
    final p = await start([down]);
    frame(p, 0, [], ringing: [55], attack: .8);
    frame(p, 16, [middle, treble], ringing: [55, 52], attack: .2);
    p.pause();
    await tester.pump(const Duration(milliseconds: 100));
    expect((p.correct, p.mistakes, p.unclearStrokes), (0, 0, 0));
  });

  testWidgets('a long run of sixteenths stays on the absolute beat', (
    tester,
  ) async {
    final p = await start([
      for (var i = 0; i < 1000; i++) down.copyWith(beat: i / 4, duration: .25),
    ], mode: PracticeMode.rhythm);
    p.setTempo(88);
    final last = (999 * 15000 / 88).round();
    await tester.pump(Duration(milliseconds: last - 2));
    expect(p.index, 998);
    await tester.pump(const Duration(milliseconds: 4));
    expect(p.index, 999);
    expect(p.completed, isFalse);
    p.pause();
  });
}
