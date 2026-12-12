import 'dart:async';

import 'package:guitarmelody/models/tab_score.dart';
import 'package:guitarmelody/services/audio_input.dart';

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
    emitReading(
      PitchReading(
        midi: midi,
        rms: .1,
        peak: .2,
        confidence: .99,
        timestamp: timestamp,
      ),
    );
  }

  void emitReading(PitchReading value) {
    reading = value;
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
