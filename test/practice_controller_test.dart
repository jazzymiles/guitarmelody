import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:guitarmelody/models/tab_score.dart';
import 'package:guitarmelody/services/audio_input.dart';
import 'package:guitarmelody/services/practice_controller.dart';

class FakeAudioInput extends AudioInput {
  FakeAudioInput() {
    isRunning = true;
  }
  Completer<void>? startGate;
  final played = <List<int>>[];
  final clicks = <bool>[];
  int silenceCount = 0;

  @override
  Future<void> start({String? deviceId, int channel = 0}) async {
    await startGate?.future;
    isRunning = true;
    notifyListeners();
  }

  @override
  Future<void> playNotes(List<int> midi, {double duration = .4}) async {
    played.add(midi);
  }

  @override
  Future<void> playClick({bool accent = false}) async {
    clicks.add(accent);
  }

  @override
  Future<void> silencePlayback() async {
    silenceCount++;
  }

  @override
  Future<void> stop() async {
    isRunning = false;
  }

  void emit(double midi, double timestamp) {
    reading = PitchReading(
      midi: midi,
      rms: .1,
      peak: .2,
      confidence: .99,
      timestamp: timestamp,
    );
    notifyListeners();
  }
}

TabScore score(List<List<int>> pitches, {double duration = 1}) => TabScore(
  id: 'test',
  title: 'Test',
  artist: '',
  source: 'Test',
  bpm: 120,
  events: [
    for (var i = 0; i < pitches.length; i++)
      TabEvent(
        beat: i * duration,
        duration: duration,
        measure: 1,
        notes: [
          for (final pitch in pitches[i])
            TabNote(string: 1, fret: pitch - 64, midi: pitch),
        ],
      ),
  ],
);

void frame(
  PracticeController controller,
  double? midi,
  int milliseconds, {
  double rms = .1,
  double confidence = .99,
  bool attack = false,
}) {
  controller.processPitch(
    midi: midi,
    rms: rms,
    confidence: confidence,
    attack: attack,
    now: DateTime(2026).add(Duration(milliseconds: milliseconds)),
  );
}

void main() {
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
}
