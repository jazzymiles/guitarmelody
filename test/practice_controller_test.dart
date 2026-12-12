import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:guitarmelody/models/tab_score.dart';
import 'package:guitarmelody/services/audio_input.dart';
import 'package:guitarmelody/services/practice_controller.dart';

import 'support/practice_harness.dart';

void frame(
  PracticeController controller,
  double? midi,
  int milliseconds, {
  double rms = .1,
  double confidence = .99,
  bool attack = false,
  List<PitchCandidate> pitches = const [],
  List<double> chroma = const [],
}) {
  controller.processPitch(
    midi: midi,
    rms: rms,
    confidence: confidence,
    attack: attack,
    pitches: pitches,
    chroma: chroma,
    now: DateTime(2026).add(Duration(milliseconds: milliseconds)),
  );
}

void main() {
  const pluckedE = PitchCandidate(midi: 64, confidence: .9, onset: .8);
  const ringingE = PitchCandidate(midi: 64, confidence: .9);
  const pluckedG = PitchCandidate(midi: 67, confidence: .9, onset: .8);

  test(
    'a different string attack cannot re-trigger a louder held note',
    () async {
      final audio = FakeAudioInput();
      final controller = PracticeController(
        audio,
        score([
          [64],
          [64],
        ]),
      );
      addTearDown(controller.dispose);
      addTearDown(audio.dispose);
      await controller.toggle();
      frame(controller, 64, 0, attack: true, pitches: [pluckedE]);
      frame(controller, 64, 160, attack: true, pitches: [ringingE, pluckedG]);
      frame(controller, 64, 176, pitches: [ringingE]);
      expect(controller.correct, 1);
      // The global transient may also arrive one hop before G is localized.
      frame(controller, 64, 320, attack: true, pitches: [ringingE]);
      frame(controller, 64, 336, pitches: [ringingE, pluckedG]);
      expect(controller.correct, 1);
      frame(controller, 64, 480, attack: true, pitches: [pluckedE]);
      expect(controller.completed, isTrue);
    },
  );

  test('a stale unpitched transient cannot re-trigger a held note', () async {
    final audio = FakeAudioInput();
    final controller = PracticeController(
      audio,
      score([
        [64],
        [64],
      ]),
    );
    addTearDown(controller.dispose);
    addTearDown(audio.dispose);
    await controller.toggle();
    frame(controller, 64, 0);
    frame(controller, 64, 40);
    frame(controller, null, 180, attack: true);
    frame(controller, 64, 430);
    frame(controller, 64, 460);
    expect(controller.correct, 1);
  });

  test('a polyphonic repeat needs its own onset or a quiet interval', () async {
    final audio = FakeAudioInput();
    final controller = PracticeController(
      audio,
      score([
        [64],
        [64],
        [64],
      ]),
    );
    addTearDown(controller.dispose);
    addTearDown(audio.dispose);
    await controller.toggle();
    frame(controller, 64, 0, attack: true, pitches: [pluckedE]);
    // On a string change the old note may remain dominant for several hops.
    frame(controller, 64, 160, attack: true, pitches: [ringingE]);
    for (final t in [176, 192, 208]) {
      frame(controller, 64, t, pitches: [ringingE]);
    }
    frame(controller, 67, 224, pitches: [ringingE, pluckedG]);
    expect(controller.correct, 1);
    // Losing the polyphonic candidates briefly does not change the source.
    frame(controller, 64, 352, attack: true);
    frame(controller, 64, 368);
    expect(controller.correct, 1);
    frame(controller, 64, 400, pitches: [pluckedE]);
    expect(controller.correct, 2);
    frame(controller, null, 480, rms: 0);
    frame(controller, null, 592, rms: 0);
    frame(controller, 64, 624, pitches: [ringingE]);
    frame(controller, 64, 640, pitches: [ringingE]);
    expect(controller.completed, isTrue);
    expect(controller.correct, 3);
  });

  test('a stable wrong octave without its target is a real mistake', () async {
    final audio = FakeAudioInput();
    final controller = PracticeController(
      audio,
      score([
        [52],
      ]),
    );
    addTearDown(controller.dispose);
    addTearDown(audio.dispose);
    await controller.toggle();
    frame(controller, 64, 0, attack: true, pitches: [pluckedE]);
    for (final t in [16, 32, 48, 64]) {
      frame(controller, 64, t, pitches: [ringingE]);
    }
    expect(controller.mistakes, 1);
    expect(controller.correct, 0);
    frame(controller, 52, 200);
    frame(controller, 52, 216);
    expect(controller.completed, isTrue);
  });

  test(
    'repeats outside the polyphonic range can use a monophonic attack',
    () async {
      for (final note in [34, 97]) {
        final audio = FakeAudioInput();
        final controller = PracticeController(
          audio,
          score([
            [note],
            [note],
          ]),
        );
        addTearDown(controller.dispose);
        addTearDown(audio.dispose);
        await controller.toggle();
        frame(controller, note.toDouble(), 0, chroma: List.filled(12, 0));
        frame(controller, note.toDouble(), 16);
        frame(controller, note.toDouble(), 160);
        expect(controller.correct, 1);
        frame(controller, note.toDouble(), 176, attack: true);
        expect(controller.completed, isTrue);
      }
    },
  );

  test(
    'a fifth does not imply a lower bass, but an independent bass attack counts',
    () async {
      const fifth = [
        PitchCandidate(midi: 52, confidence: .96),
        PitchCandidate(midi: 59, confidence: .94),
      ];
      for (final target in [40, 55]) {
        final audio = FakeAudioInput();
        final controller = PracticeController(
          audio,
          score([
            [target],
          ]),
        );
        addTearDown(controller.dispose);
        addTearDown(audio.dispose);
        await controller.toggle();
        for (final t in [0, 16, 32, 48, 64]) {
          frame(controller, 40, t, attack: t == 0, pitches: fifth);
        }
        expect(controller.correct, 0);
        expect(controller.mistakes, 0);
        frame(
          controller,
          40,
          160,
          attack: true,
          pitches: const [
            ...fifth,
            PitchCandidate(midi: 40, confidence: .9, onset: .82),
          ],
        );
        for (final t in [176, 192, 208]) {
          frame(controller, 40, t, pitches: fifth);
        }
        expect(controller.correct, target == 40 ? 1 : 0);
        expect(controller.mistakes, target == 40 ? 0 : 1);
      }
    },
  );

  test(
    'batched native packets retain the interval between repeated plucks',
    () async {
      final audio = FakeAudioInput();
      final controller = PracticeController(
        audio,
        score([
          [64],
          [64],
        ]),
      );
      addTearDown(controller.dispose);
      addTearDown(audio.dispose);
      await controller.toggle();
      for (final stamp in [3.0, 3.016, 3.160]) {
        audio.emitReading(
          PitchReading(
            midi: 64,
            rms: .1,
            peak: .2,
            confidence: .9,
            timestamp: stamp,
            attack: true,
            pitches: const [pluckedE],
          ),
        );
      }
      expect(controller.completed, isTrue);
      expect(controller.correct, 2);
    },
  );

  test(
    'polyphonic dyads need both voices, and chord harmonics need independent pitches',
    () async {
      final audio = FakeAudioInput();
      final controller = PracticeController(
        audio,
        score([
          [64, 67],
          [52, 64, 67],
        ]),
      );
      addTearDown(controller.dispose);
      addTearDown(audio.dispose);
      await controller.toggle();
      frame(controller, 64, 0, attack: true, pitches: [pluckedE]);
      frame(controller, 64, 16, pitches: [ringingE]);
      frame(controller, 64, 32); // A frame with no secondary candidates.
      expect(controller.correct, 0);
      frame(controller, 67, 160, attack: true, pitches: [ringingE, pluckedG]);
      expect(controller.correct, 1);
      final chroma = List<double>.filled(12, 0)
        ..[4] = 1
        ..[7] = .7;
      frame(
        controller,
        64,
        320,
        attack: true,
        pitches: [pluckedE],
        chroma: chroma,
      );
      expect(controller.correct, 1);
      frame(
        controller,
        67,
        480,
        attack: true,
        pitches: [ringingE, pluckedG],
        chroma: chroma,
      );
      expect(controller.completed, isTrue);
    },
  );

  testWidgets(
    'a fast subdivision cannot pre-credit a pitch from the start of the beat',
    (tester) async {
      final audio = FakeAudioInput();
      final controller = PracticeController(
        audio,
        score([
          [64],
          [67],
        ], duration: .25),
      )..setMode(PracticeMode.rhythm);
      addTearDown(controller.dispose);
      addTearDown(audio.dispose);
      await controller.toggle();
      frame(controller, 64, 0, attack: true, pitches: [pluckedE]);
      frame(controller, 67, 16, pitches: [pluckedG]);
      await tester.pump(const Duration(milliseconds: 125));
      expect(controller.correct, 1);
      expect(controller.index, 1);
      controller.pause();
    },
  );

  testWidgets(
    'a mid-beat tempo change moves the timer and early window together',
    (tester) async {
      final audio = FakeAudioInput();
      final controller = PracticeController(
        audio,
        score([
          [64],
          [67],
        ]),
      )..setMode(PracticeMode.rhythm);
      addTearDown(controller.dispose);
      addTearDown(audio.dispose);
      await controller.toggle();
      frame(controller, 64, 0, attack: true, pitches: [pluckedE]);
      await tester.pump(const Duration(milliseconds: 200));
      frame(controller, 64, 200, pitches: [ringingE]);
      controller.setTempo(60); // 0.6 beats remain at 1000 ms per beat.
      await tester.pump(const Duration(milliseconds: 500));
      frame(controller, 67, 700, attack: true, pitches: [pluckedG]);
      expect(controller.index, 0);
      await tester.pump(const Duration(milliseconds: 110));
      expect(controller.index, 1);
      expect(controller.correct, 2);
      controller.pause();
    },
  );

  test(
    'stale packets are ignored and a new session can restart its native clock',
    () async {
      final audio = FakeAudioInput();
      final controller = PracticeController(
        audio,
        score([
          [64],
          [67],
        ]),
      );
      addTearDown(controller.dispose);
      addTearDown(audio.dispose);
      await controller.toggle();
      audio.emit(64, 3.2);
      audio.emit(64, 3.2);
      audio.emit(64, 3.1);
      expect(controller.index, 0);
      audio.emit(64, 3.216);
      expect(controller.index, 1);
      controller.pause();
      await controller.toggle();
      audio.emit(67, .1);
      audio.emit(67, .116);
      expect(controller.completed, isTrue);
    },
  );

  testWidgets(
    'a repeated note or chord played on the beat is eligible immediately',
    (tester) async {
      for (final notes in [
        [64],
        [64, 67],
      ]) {
        final audio = FakeAudioInput();
        final controller = PracticeController(audio, score([notes, notes]))
          ..setMode(PracticeMode.rhythm);
        addTearDown(controller.dispose);
        addTearDown(audio.dispose);
        await controller.toggle();
        final pluck = [pluckedE, if (notes.length > 1) pluckedG];
        frame(controller, 64, 0, attack: true, pitches: pluck);
        await tester.pump(const Duration(milliseconds: 500));
        frame(controller, 64, 500, attack: true, pitches: pluck);
        expect(controller.correct, 2);
        controller.pause();
      }
    },
  );

  testWidgets('early and late single tones do not validate an entire chord', (
    tester,
  ) async {
    final audio = FakeAudioInput();
    final controller = PracticeController(
      audio,
      score([
        [60],
        [64, 67],
        [69],
      ]),
    )..setMode(PracticeMode.rhythm);
    addTearDown(controller.dispose);
    addTearDown(audio.dispose);
    await controller.toggle();
    frame(controller, 60, 0);
    frame(controller, 60, 20);
    frame(controller, 64, 450, attack: true, pitches: [pluckedE]);
    await tester.pump(const Duration(milliseconds: 500));
    expect(controller.correct, 1);
    await tester.pump(const Duration(milliseconds: 500));
    expect(controller.mistakes, 1);
    frame(controller, 64, 1010, attack: true, pitches: [pluckedE]);
    frame(controller, 64, 1026, pitches: [ringingE]);
    expect(controller.mistakes, 1);
    frame(controller, 67, 1042, pitches: [ringingE, pluckedG]);
    expect(controller.mistakes, 0);
    expect(controller.correct, 2);
    controller.pause();
  });

  testWidgets(
    'an early pluck earns one unison credit and its tail is not a mistake',
    (tester) async {
      final audio = FakeAudioInput();
      final controller =
          PracticeController(
              audio,
              score([
                [60],
                [64, 64],
              ]),
            )
            ..setMode(PracticeMode.rhythm)
            ..setArpeggiateChords(true);
      addTearDown(controller.dispose);
      addTearDown(audio.dispose);
      await controller.toggle();
      frame(controller, 60, 0);
      frame(controller, 60, 20);
      frame(controller, 64, 400, attack: true, pitches: [pluckedE]);
      for (var t = 416; t < 500; t += 16) {
        frame(controller, 64, t, pitches: [ringingE]);
      }
      await tester.pump(const Duration(milliseconds: 500));
      expect(controller.mistakes, 0);
      expect(controller.matchedNoteIndices, {0});
      expect(controller.correct, 2);
      frame(controller, 64, 550, attack: true, pitches: [pluckedE]);
      expect(controller.correct, 3);
      controller.pause();
    },
  );

  testWidgets(
    'late arpeggio rescue only removes penalties for newly played notes',
    (tester) async {
      final audio = FakeAudioInput();
      final controller =
          PracticeController(
              audio,
              score([
                [60, 64, 67],
                [69],
              ]),
            )
            ..setMode(PracticeMode.rhythm)
            ..setArpeggiateChords(true);
      addTearDown(controller.dispose);
      addTearDown(audio.dispose);
      await controller.toggle();
      frame(controller, 60, 0);
      frame(controller, 60, 20);
      await tester.pump(const Duration(milliseconds: 500));
      expect(controller.mistakes, 2);
      frame(controller, 60, 510);
      frame(controller, 60, 526);
      expect(controller.mistakes, 2);
      frame(controller, 64, 542, attack: true, pitches: [pluckedE]);
      expect(controller.mistakes, 1);
      expect(controller.correct, 2);
      controller.pause();
    },
  );

  test(
    'repeated notes need silence or a new attack, not pitch jitter',
    () async {
      final audio = FakeAudioInput();
      final controller = PracticeController(
        audio,
        score([
          [64],
          [64],
          [64],
          [67],
        ]),
      );
      addTearDown(controller.dispose);
      addTearDown(audio.dispose);
      await controller.toggle();
      frame(controller, 64, 0);
      frame(controller, 64, 50);
      expect(controller.index, 1);
      frame(controller, 64, 100, attack: true); // Same pluck, too soon.
      frame(controller, 65, 150); // One bad frame does not release the latch.
      frame(controller, 64, 200);
      frame(controller, 64, 250);
      frame(controller, null, 300, confidence: .2);
      frame(controller, null, 500, confidence: .2); // Still loud, not silence.
      frame(controller, 64, 550);
      frame(controller, 64, 600);
      expect(controller.index, 1);
      frame(controller, null, 650, rms: 0);
      frame(controller, null, 800, rms: 0);
      frame(controller, 64, 850);
      frame(controller, 64, 900);
      expect(controller.index, 2);
      frame(controller, null, 1050, confidence: .2, attack: true);
      frame(controller, 64, 1100);
      frame(controller, 64, 1150);
      expect(controller.index, 3);
      expect(controller.correct, 3);
    },
  );

  test(
    'by default chords match as whole chords without forcing string-by-string arpeggiation',
    () async {
      final audio = FakeAudioInput();
      final controller = PracticeController(
        audio,
        score([
          [40, 47, 52],
          [64],
        ]),
      );
      addTearDown(controller.dispose);
      addTearDown(audio.dispose);
      expect(controller.arpeggiateChords, isFalse);
      await controller.toggle();

      // Strumming the Em chord (even with moderate polyphonic confidence 0.68) completes the chord immediately!
      frame(controller, 40, 0, confidence: 0.68);
      frame(controller, 40, 45, confidence: 0.68);
      expect(controller.index, 1);
      expect(controller.correct, 1);
    },
  );

  test(
    'wrong pitches stay put and chord pitches are matched sequentially when arpeggiateChords option is enabled',
    () async {
      final audio = FakeAudioInput();
      final controller = PracticeController(
        audio,
        score([
          [60, 64],
          [64],
        ]),
      )..setArpeggiateChords(true);
      addTearDown(controller.dispose);
      addTearDown(audio.dispose);
      await controller.toggle();
      frame(controller, 65, 0);
      frame(controller, 65, 50);
      frame(controller, 65, 100);
      expect(controller.mistakes, 1);
      expect(controller.index, 0);
      frame(controller, 60, 150);
      frame(controller, 60, 200);
      expect(controller.matched, {60});
      frame(controller, 64, 250);
      frame(controller, 64, 300);
      expect(controller.index, 1);
      frame(controller, 64, 350);
      frame(controller, 64, 400);
      expect(controller.completed, isFalse);
      frame(controller, 64, 500, attack: true);
      expect(controller.completed, isTrue);
      expect(controller.correct, 3);
    },
  );

  testWidgets('silence during a rest releases the next identical note', (
    tester,
  ) async {
    final audio = FakeAudioInput();
    final controller = PracticeController(
      audio,
      score([
        [64],
        [],
        [64],
      ], duration: .25),
    );
    await controller.toggle();
    frame(controller, 64, 0);
    frame(controller, 64, 50);
    expect(controller.index, 1);
    frame(controller, null, 100, rms: 0);
    frame(controller, null, 250, rms: 0);
    await tester.pump(const Duration(milliseconds: 126));
    expect(controller.index, 2);
    frame(controller, 64, 300);
    frame(controller, 64, 350);
    expect(controller.completed, isTrue);
    controller.dispose();
    audio.dispose();
  });

  testWidgets(
    'listening ignores input; seeking and pause cancel previous timers',
    (tester) async {
      final audio = FakeAudioInput();
      final controller = PracticeController(
        audio,
        score([
          [64],
          [65],
          [67],
          [69],
        ]),
      );
      controller.setMode(PracticeMode.listen);
      await controller.toggle();
      expect(audio.played, [
        [64],
      ]);
      audio.emit(64, 1);
      audio.emit(64, 2);
      expect(controller.correct, 0);
      await tester.pump(const Duration(milliseconds: 250));
      controller.seek(2);
      expect(audio.played.last, [67]);
      await tester.pump(const Duration(milliseconds: 250));
      expect(controller.index, 2); // The canceled old timer cannot advance it.
      await tester.pump(const Duration(milliseconds: 251));
      expect(controller.index, 3);
      controller.pause();
      await tester.pump(const Duration(seconds: 2));
      expect(controller.index, 3);
      expect(controller.completed, isFalse);
      expect(controller.running, isFalse);
      controller.dispose();
      audio.dispose();
    },
  );

  test('pause and load cancel a pending permission or input start', () async {
    final audio = FakeAudioInput()..isRunning = false;
    audio.startGate = Completer<void>();
    final controller = PracticeController(
      audio,
      score([
        [64],
      ]),
    );
    addTearDown(controller.dispose);
    addTearDown(audio.dispose);
    final starting = controller.toggle();
    controller.pause();
    controller.load(
      score([
        [67],
      ]),
    );
    audio.startGate!.complete();
    await starting;
    expect(controller.running, isFalse);
    expect(controller.current.notes.single.midi, 67);
    expect(controller.correct, 0);
  });

  test('disposing during input startup cannot restart the session', () async {
    final audio = FakeAudioInput()..isRunning = false;
    audio.startGate = Completer<void>();
    final controller = PracticeController(
      audio,
      score([
        [64],
      ]),
    );
    final starting = controller.toggle();
    controller.dispose();
    audio.startGate!.complete();
    await starting;
    expect(controller.running, isFalse);
    audio.dispose();
  });

  testWidgets(
    'live tempo adjustments reschedule without retriggering active note',
    (tester) async {
      final audio = FakeAudioInput();
      final controller = PracticeController(
        audio,
        score([
          [64],
          [67],
        ]),
      );
      controller.setMode(PracticeMode.listen);
      await controller.toggle();
      expect(audio.played.length, 1);
      // Dragging the BPM slider multiple times must not machine-gun playNotes.
      controller.setTempo(90);
      controller.setTempo(100);
      controller.setTempo(120);
      expect(audio.played.length, 1);
      await tester.pump(const Duration(milliseconds: 550));
      expect(controller.index, 1);
      expect(audio.played.length, 2);
      expect(controller.progress, 1.0);
      controller.dispose();
      audio.dispose();
    },
  );

  testWidgets(
    'count-in ticks one bar ignoring stray pitch noise, then starts metronome and playback',
    (tester) async {
      final audio = FakeAudioInput();
      final controller = PracticeController(
        audio,
        score([
          [64],
          [67],
        ]), // 120 BPM => 500 ms per beat, 4 beats per bar
      );
      controller.setCountIn(true);
      controller.setMetronome(true);
      await controller.toggle();

      expect(controller.running, isTrue);
      expect(controller.isCountingIn, isTrue);
      expect(controller.currentCountInBeat, 1);
      expect(audio.clicks, [true]); // Accented beat 1 of count-in

      // Stray pitch input during count-in must be ignored without mistakes.
      frame(controller, 65, 50);
      frame(controller, 65, 100);
      expect(controller.mistakes, 0);
      expect(controller.index, 0);

      // Advance through all 4 beats of the 4/4 count-in bar (4 * 500 ms = 2.0 s).
      await tester.pump(const Duration(milliseconds: 500));
      expect(controller.currentCountInBeat, 2);
      await tester.pump(const Duration(milliseconds: 500));
      expect(controller.currentCountInBeat, 3);
      await tester.pump(const Duration(milliseconds: 500));
      expect(controller.currentCountInBeat, 4);
      await tester.pump(const Duration(milliseconds: 500));
      expect(controller.isCountingIn, isFalse);
      // 4 count-in clicks (T, F, F, F) + immediate accented beat 1 of bar 1 (T)
      expect(audio.clicks, [true, false, false, false, true]);

      // Now real guitar input advances the score.
      frame(controller, 64, 1600);
      frame(controller, 64, 1650);
      expect(controller.index, 1);

      controller.pause();
      expect(controller.isCountingIn, isFalse);
      controller.dispose();
      audio.dispose();
    },
  );

  test(
    'unison chord requires separate plucks for each string and updates remainingNotes accurately',
    () async {
      final audio = FakeAudioInput();
      const unisonScore = TabScore(
        id: 'unison',
        title: 'Unison Chord',
        artist: '',
        source: 'Test',
        bpm: 100,
        events: [
          TabEvent(
            beat: 0,
            duration: 1,
            measure: 1,
            notes: [
              TabNote(string: 2, fret: 5, midi: 64),
              TabNote(string: 1, fret: 0, midi: 64),
            ],
          ),
          TabEvent(
            beat: 1,
            duration: 1,
            measure: 1,
            notes: [TabNote(string: 1, fret: 3, midi: 67)],
          ),
        ],
      );
      final controller = PracticeController(audio, unisonScore)
        ..setArpeggiateChords(true);
      addTearDown(controller.dispose);
      addTearDown(audio.dispose);
      await controller.toggle();

      // First E4 pluck marks only the first string of the unison chord.
      frame(controller, 64, 0);
      frame(controller, 64, 40);
      expect(controller.index, 0);
      expect(controller.correct, 1);
      expect(controller.matchedNoteIndices, {0});
      expect(controller.remainingNotes.single.string, 1);

      // Sustaining E4 without release or new attack must not complete string 1.
      frame(controller, 64, 90);
      frame(controller, 64, 140);
      expect(controller.index, 0);
      expect(controller.correct, 1);

      // Second physical pluck on open E4 completes the chord and advances.
      frame(controller, 64, 260, attack: true);
      frame(controller, 64, 300);
      expect(controller.index, 1);
      expect(controller.correct, 2);
      expect(controller.matchedNoteIndices, isEmpty);
    },
  );

  testWidgets(
    'compound 6/8 meter uses eighth-note interval for count-in and seeking mid-count-in restarts count-in',
    (tester) async {
      final audio = FakeAudioInput();
      const waltzScore = TabScore(
        id: 'compound-6-8',
        title: 'Compound 6/8',
        artist: '',
        source: 'Test',
        bpm: 120, // Quarter = 120 BPM => eighth note = 250 ms
        beatsPerBar: 6,
        beatUnit: 8,
        events: [
          TabEvent(
            beat: 0,
            duration: 1.5,
            measure: 1,
            notes: [TabNote(string: 1, fret: 0, midi: 64)],
          ),
          TabEvent(
            beat: 1.5,
            duration: 1.5,
            measure: 1,
            notes: [TabNote(string: 1, fret: 3, midi: 67)],
          ),
        ],
      );
      final controller = PracticeController(audio, waltzScore);
      controller.setMode(PracticeMode.listen);
      controller.setCountIn(true);
      await controller.toggle();

      expect(controller.isCountingIn, isTrue);
      expect(controller.countInTotal, 6);
      expect(controller.currentCountInBeat, 1);
      await tester.pump(const Duration(milliseconds: 250));
      expect(controller.currentCountInBeat, 2);

      // Seeking while still in count-in must restart count-in cleanly rather
      // than abruptly firing note playback before the player is ready.
      controller.seek(1);
      expect(controller.index, 1);
      expect(controller.isCountingIn, isTrue);
      expect(controller.currentCountInBeat, 1);
      expect(audio.played, isEmpty);

      // Complete all 6 eighth-note beats (6 * 250 ms = 1500 ms).
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 250));
      }
      expect(controller.isCountingIn, isFalse);
      expect(audio.played, [
        [67],
      ]);

      controller.pause();
      controller.dispose();
      audio.dispose();
    },
  );

  test(
    'speed trainer increases BPM only after clean A–B loop passes, caps at target, and resets on restart',
    () async {
      final audio = FakeAudioInput();
      final controller = PracticeController(
        audio,
        score([
          [64],
          [67],
        ]),
      );
      addTearDown(controller.dispose);
      addTearDown(audio.dispose);

      controller.setLoop(true, start: 0, end: 1);
      controller.configureSpeedTrainer(
        enabled: true,
        startTempo: 70,
        targetTempo: 80,
        step: 5,
      );
      expect(controller.isSpeedTrainerActive, isTrue);
      expect(controller.tempo, 70);

      await controller.toggle();

      // Pass 1 has a mistake on event 0 -> loop wraps, BPM stays at 70.
      frame(controller, 65, 0);
      frame(controller, 65, 40);
      expect(controller.mistakes, 1);
      frame(controller, 64, 120);
      frame(controller, 64, 160);
      expect(controller.index, 1);
      frame(controller, 67, 240);
      frame(controller, 67, 280);
      expect(controller.index, 0);
      expect(controller.tempo, 70);
      expect(controller.feedback, contains('Закрепим 70 BPM'));

      // Pass 2 is clean -> BPM advances from 70 to 75.
      frame(controller, 64, 400);
      frame(controller, 64, 440);
      frame(controller, 67, 520);
      frame(controller, 67, 560);
      expect(controller.index, 0);
      expect(controller.tempo, 75);
      expect(controller.feedback, contains('75 BPM'));

      // Pass 3 is clean -> BPM reaches target 80.
      frame(controller, 64, 700);
      frame(controller, 64, 740);
      frame(controller, 67, 820);
      frame(controller, 67, 860);
      expect(controller.index, 0);
      expect(controller.tempo, 80);
      expect(controller.feedback, contains('Цель достигнута: 80 BPM'));

      // Pass 4 is clean -> BPM stays capped at 80.
      frame(controller, 64, 1000);
      frame(controller, 64, 1040);
      frame(controller, 67, 1120);
      frame(controller, 67, 1160);
      expect(controller.tempo, 80);

      // Restarting resets back to starting BPM (70).
      controller.restart();
      expect(controller.tempo, 70);
    },
  );

  testWidgets(
    'rhythm BPM mode advances strictly on beat timer while scoring live guitar hits and missed beats',
    (tester) async {
      final audio = FakeAudioInput();
      final controller = PracticeController(
        audio,
        score([
          [64],
          [67],
          [69],
        ]), // 120 BPM => 500 ms per quarter-beat event
      );
      controller.setMode(PracticeMode.rhythm);
      await controller.toggle();
      expect(controller.running, isTrue);
      expect(controller.usesGuitarInput, isTrue);
      expect(controller.isTimedMode, isTrue);

      // Event 0 (64): player hits 64 at 120 ms -> scored immediately, but step waits for beat timer!
      frame(controller, 64, 120);
      frame(controller, 64, 160);
      expect(controller.correct, 1);
      expect(controller.index, 0);

      // At 500 ms the beat timer advances to event 1 without counting a mistake.
      await tester.pump(const Duration(milliseconds: 520));
      expect(controller.index, 1);
      expect(controller.mistakes, 0);

      // Event 1 (67): player stays silent -> when beat expires at +500 ms, missed note increments mistakes.
      await tester.pump(const Duration(milliseconds: 520));
      expect(controller.index, 2);
      expect(controller.mistakes, 1);

      controller.pause();
      controller.dispose();
      audio.dispose();
    },
  );

  test(
    'registerTapTempo computes BPM from tap intervals and setTimeSignature updates meter',
    () {
      final audio = FakeAudioInput();
      final controller = PracticeController(
        audio,
        score([
          [64],
        ]),
      );
      addTearDown(controller.dispose);
      addTearDown(audio.dispose);

      final t0 = DateTime(2026, 12, 1, 12, 0, 0);
      controller.registerTapTempo(t0);
      // 600 ms interval => 100 BPM
      controller.registerTapTempo(t0.add(const Duration(milliseconds: 600)));
      expect(controller.tempo, 100);
      controller.registerTapTempo(t0.add(const Duration(milliseconds: 1200)));
      expect(controller.tempo, 100);

      // Pause > 2.2s starts a fresh tap sequence (400 ms => 150 BPM).
      final t1 = t0.add(const Duration(seconds: 4));
      controller.registerTapTempo(t1);
      controller.registerTapTempo(t1.add(const Duration(milliseconds: 400)));
      expect(controller.tempo, 150);

      controller.setTimeSignature(5, 4);
      expect(controller.score.beatsPerBar, 5);
      expect(controller.score.beatUnit, 4);
      controller.setCountIn(true);
      controller.toggle();
      expect(controller.countInTotal, 5);
      controller.pause();
    },
  );

  test(
    'empty score is safe and wrong pitch after a matched chord note is recorded again',
    () async {
      final audio = FakeAudioInput();
      const emptyScore = TabScore(
        id: 'empty',
        title: 'Empty',
        artist: '',
        source: 'Test',
        bpm: 90,
        events: [],
      );
      final emptyController = PracticeController(audio, emptyScore);
      expect(emptyController.current.notes, isEmpty);
      expect(emptyController.remainingNotes, isEmpty);
      expect(emptyController.completedNotes, isEmpty);
      expect(emptyController.progress, 0);
      await emptyController.toggle();
      expect(emptyController.running, isFalse);
      emptyController.dispose();

      final chordController = PracticeController(
        audio,
        score([
          [60, 64],
        ]),
      )..setArpeggiateChords(true);
      addTearDown(chordController.dispose);
      addTearDown(audio.dispose);
      await chordController.toggle();

      // Wrong note 65 -> 1st mistake
      frame(chordController, 65, 0);
      frame(chordController, 65, 40);
      expect(chordController.mistakes, 1);
      expect(chordController.feedback, 'Попробуйте ещё раз');

      // Correct first chord tone 60 -> clears _lastWrong
      frame(chordController, 60, 120);
      frame(chordController, 60, 160);
      expect(chordController.correct, 1);
      expect(chordController.feedback, 'Верно');

      // Playing wrong note 65 again must not stay stuck on "Верно"
      frame(chordController, 65, 240);
      frame(chordController, 65, 280);
      expect(chordController.mistakes, 2);
      expect(chordController.feedback, 'Попробуйте ещё раз');
    },
  );

  test(
    'let-ring open strings (fret 0) never block fretted arpeggio notes and never ghost-skip the next open 0',
    () async {
      final audio = FakeAudioInput();
      // Classic let-ring arpeggio: open E4 (64) -> fretted C4 (60) -> open E4 (64) -> repeated G3 (55 -> open 0 55)
      final controller = PracticeController(
        audio,
        score([
          [64],
          [60],
          [64],
          [55],
          [55],
        ]),
      );
      addTearDown(controller.dispose);
      addTearDown(audio.dispose);
      await controller.toggle();

      DateTime t(int ms) => DateTime(2026).add(Duration(milliseconds: ms));

      // Beat 1: pluck open E4 (64)
      controller.processPitch(
        midi: 64,
        rms: 0.12,
        confidence: 0.92,
        attack: true,
        attackStrength: 0.80,
        pitches: const [
          PitchCandidate(midi: 64, confidence: 0.92, onset: 0.80),
        ],
        now: t(0),
      );
      expect(controller.index, 1);

      // Beat 2 (+150 ms): open E4 (64) is STILL louder as primary mono pitch,
      // while fretted C4 (60) is freshly plucked in polyphonic candidates!
      controller.processPitch(
        midi: 64,
        rms: 0.14,
        confidence: 0.88,
        pitches: const [
          PitchCandidate(midi: 64, confidence: 0.86, onset: 0.0),
          PitchCandidate(midi: 60, confidence: 0.79, onset: 0.74),
        ],
        now: t(150),
      );
      // C4 (60) advances immediately to Beat 3 (open E4 = 64) with 0 false mistakes!
      expect(controller.index, 2);
      expect(controller.mistakes, 0);

      // Still inside Beat 2 decay (+166 ms, +190 ms, +240 ms): open E4 (64) is still ringing
      // from Beat 1 with onset=0.0 — MUST NOT ghost-skip Beat 3 (open 0)!
      for (final ms in [166, 190, 240]) {
        controller.processPitch(
          midi: 64,
          rms: 0.11,
          confidence: 0.90,
          pitches: const [
            PitchCandidate(midi: 64, confidence: 0.88, onset: 0.0),
            PitchCandidate(midi: 60, confidence: 0.72, onset: 0.0),
          ],
          now: t(ms),
        );
      }
      expect(controller.index, 2);

      // Beat 3 (+300 ms): guitarist actually plucks open E4 (64) again -> immediate advance!
      controller.processPitch(
        midi: 64,
        rms: 0.14,
        confidence: 0.93,
        attack: true,
        attackStrength: 0.78,
        pitches: const [
          PitchCandidate(midi: 64, confidence: 0.93, onset: 0.78),
        ],
        now: t(300),
      );
      expect(controller.index, 3);

      // Beat 4 (+450 ms): G3 on 4th string fret 5 (MIDI 55)
      controller.processPitch(
        midi: 55,
        rms: 0.13,
        confidence: 0.91,
        attack: true,
        pitches: const [
          PitchCandidate(midi: 55, confidence: 0.91, onset: 0.76),
        ],
        now: t(450),
      );
      expect(controller.index, 4);

      // Beat 5 (+600 ms = 150 ms 16th-note spacing, no silence!): open G3 string 0 (same MIDI 55)
      controller.processPitch(
        midi: 55,
        rms: 0.13,
        confidence: 0.90,
        attack: true,
        pitches: const [
          PitchCandidate(midi: 55, confidence: 0.90, onset: 0.72),
        ],
        now: t(600),
      );
      expect(controller.completed, isTrue);
      expect(controller.mistakes, 0);
    },
  );

  test(
    'polyphonic chords verify multi-tone harmony without skipping shared-tone chords, and fingerstyle dyads match simultaneously',
    () async {
      final audio = FakeAudioInput();
      // Em [40, 47, 52, 55, 59, 64] -> G [43, 47, 50, 55, 59, 67] share B (47/59) and G (55)!
      final chordController = PracticeController(
        audio,
        score([
          [40, 47, 52, 55, 59, 64],
          [43, 47, 50, 55, 59, 67],
        ]),
      );
      addTearDown(chordController.dispose);
      addTearDown(audio.dispose);
      await chordController.toggle();

      DateTime t(int ms) => DateTime(2026).add(Duration(milliseconds: ms));

      // Strum Em
      final emChroma = List<double>.filled(12, 0)
        ..[4] = 1.0
        ..[7] = 0.82
        ..[11] = 0.78;
      chordController.processPitch(
        midi: 40,
        rms: 0.16,
        confidence: 0.84,
        attack: true,
        pitches: const [
          PitchCandidate(midi: 40, confidence: 0.88, onset: 0.82),
          PitchCandidate(midi: 52, confidence: 0.78, onset: 0.65),
          PitchCandidate(midi: 55, confidence: 0.74, onset: 0.60),
          PitchCandidate(midi: 59, confidence: 0.71, onset: 0.58),
        ],
        chroma: emChroma,
        now: t(0),
      );
      expect(chordController.index, 1);

      // Em keeps ringing at +160 ms (shared tones 47, 55, 59 still active, onset=0) -> must NOT ghost-skip G!
      chordController.processPitch(
        midi: 40,
        rms: 0.12,
        confidence: 0.82,
        pitches: const [
          PitchCandidate(midi: 40, confidence: 0.82, onset: 0.0),
          PitchCandidate(midi: 47, confidence: 0.76, onset: 0.0),
          PitchCandidate(midi: 55, confidence: 0.74, onset: 0.0),
          PitchCandidate(midi: 59, confidence: 0.70, onset: 0.0),
        ],
        chroma: emChroma,
        now: t(160),
      );
      expect(chordController.index, 1);

      // Strum G at +350 ms -> completes!
      final gChroma = List<double>.filled(12, 0)
        ..[7] = 1.0
        ..[11] = 0.85
        ..[2] = 0.80;
      chordController.processPitch(
        midi: 43,
        rms: 0.16,
        confidence: 0.86,
        attack: true,
        pitches: const [
          PitchCandidate(midi: 43, confidence: 0.88, onset: 0.84),
          PitchCandidate(midi: 50, confidence: 0.77, onset: 0.68),
          PitchCandidate(midi: 55, confidence: 0.75, onset: 0.61),
        ],
        chroma: gChroma,
        now: t(350),
      );
      expect(chordController.completed, isTrue);

      // Simultaneous fingerstyle pinch (A2=45 + C4=60) when arpeggiateChords is true matches both voices at once!
      final pinchController = PracticeController(
        audio,
        score([
          [45, 60],
        ]),
      )..setArpeggiateChords(true);
      addTearDown(pinchController.dispose);
      await pinchController.toggle();
      pinchController.processPitch(
        midi: 45,
        rms: 0.14,
        confidence: 0.88,
        attack: true,
        pitches: const [
          PitchCandidate(midi: 45, confidence: 0.88, onset: 0.80),
          PitchCandidate(midi: 60, confidence: 0.81, onset: 0.76),
        ],
        now: t(500),
      );
      expect(pinchController.completed, isTrue);
      expect(pinchController.correct, 2);
    },
  );

  testWidgets(
    'rhythm mode supports early-hit anticipation and late-hit grace rescue around beat boundaries',
    (tester) async {
      final audio = FakeAudioInput();
      final controller = PracticeController(
        audio,
        score([
          [64],
          [67],
          [69],
        ]), // 120 BPM => 500 ms per beat
      );
      controller.setMode(PracticeMode.rhythm);
      await controller.toggle();

      DateTime t(int ms) => DateTime(2026).add(Duration(milliseconds: ms));

      // Beat 0 (64): hit right on time
      controller.processPitch(midi: 64, rms: 0.1, confidence: 0.95, now: t(0));
      controller.processPitch(midi: 64, rms: 0.1, confidence: 0.95, now: t(20));
      expect(controller.correct, 1);

      // Advance 430 ms (70 ms BEFORE Beat 1 boundary!): player anticipates Beat 1 (67) slightly early!
      await tester.pump(const Duration(milliseconds: 430));
      controller.processPitch(
        midi: 67,
        rms: 0.12,
        confidence: 0.95,
        attack: true,
        pitches: const [
          PitchCandidate(midi: 67, confidence: 0.95, onset: 0.80),
        ],
        now: t(430),
      );
      // Must NOT penalize a wrong note on Beat 0!
      expect(controller.mistakes, 0);

      // Cross Beat 1 boundary (+80 ms => 510 ms total): Beat 1 is already pre-credited!
      await tester.pump(const Duration(milliseconds: 80));
      expect(controller.index, 1);
      expect(controller.correct, 2);
      expect(controller.mistakes, 0);

      // Now test late rescue: seek to Beat 1 (67), let its 500 ms timer expire, then deliver 67 20 ms late!
      controller.seek(1);
      controller.processPitch(
        midi: null,
        rms: 0.001,
        confidence: 0,
        now: t(1000),
      );
      await tester.pump(const Duration(milliseconds: 505));
      expect(controller.index, 2);
      expect(controller.mistakes, 1); // Marked missed at 1500 ms
      // 20 ms late frames of 67 arrive within the 70 ms grace window -> rescues the missed beat!
      controller.processPitch(
        midi: 67,
        rms: 0.1,
        confidence: 0.95,
        now: t(1520),
      );
      controller.processPitch(
        midi: 67,
        rms: 0.1,
        confidence: 0.95,
        now: t(1536),
      );
      expect(controller.mistakes, 0);
      expect(controller.feedback, 'Верно');

      controller.pause();
      controller.dispose();
      audio.dispose();
    },
  );
}
