import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import '../models/tab_score.dart';
import 'audio_input.dart';

enum PracticeMode { wait, rhythm, listen }

class PracticeController extends ChangeNotifier {
  PracticeController(this.audio, TabScore initial) : score = initial {
    tempo = score.bpm.toDouble();
    _resetSpeedTrainerDefaults(initial.bpm.toDouble());
    audio.addListener(_onAudio);
  }

  final AudioInput audio;
  TabScore score;
  PracticeMode mode = PracticeMode.wait;
  late double tempo;
  int index = 0;
  int correct = 0;
  int mistakes = 0;
  bool running = false;
  bool completed = false;
  bool loop = false;
  int loopStart = 0;
  int? loopEnd;
  bool speedTrainer = false;
  double speedTrainerStartTempo = 60;
  double speedTrainerTargetTempo = 100;
  int speedTrainerStep = 5;
  int _loopPassMistakes = 0;
  bool metronome = false;
  bool countIn = false;
  bool arpeggiateChords = false;
  int countInRemaining = 0;
  int countInTotal = 0;
  double noiseGate = 0.006;
  String? feedback;
  final Set<int> matched = {};
  final Set<int> matchedNoteIndices = {};
  Timer? _timer;
  Timer? _countInTimer;
  Timer? _metronomeTimer;
  int _metronomeBeat = 0;
  int? _lastPitch;
  int _stableFrames = 0;
  bool _armed = true;
  DateTime? _quietSince;
  double? _lastTimestamp;
  int? _lastWrong;
  int? _acceptedPitch;
  DateTime? _lastAcceptedAt;
  bool _disposed = false;
  bool _starting = false;
  int _startRequest = 0;
  final Stopwatch _stepWatch = Stopwatch();
  final List<DateTime> _tapTimes = [];
  double _stepTotalBeats = 0;
  double _stepElapsedBeats = 0;
  double _stepTempo = 80;

  static const _emptyEvent = TabEvent(
    beat: 0,
    duration: 1,
    measure: 1,
    notes: [],
  );

  bool get isCountingIn => countInRemaining > 0;
  bool get isStarting => _starting;
  bool get isSpeedTrainerActive => loop && speedTrainer;
  bool get usesGuitarInput =>
      mode == PracticeMode.wait || mode == PracticeMode.rhythm;
  bool get isTimedMode =>
      mode == PracticeMode.rhythm || mode == PracticeMode.listen;
  int get tapCount => _tapTimes.length;
  int get currentCountInBeat =>
      isCountingIn ? (countInTotal - countInRemaining + 1) : 0;
  TabEvent? get currentOrNull => score.events.isEmpty
      ? null
      : score.events[index.clamp(0, score.events.length - 1)];
  TabEvent get current => currentOrNull ?? _emptyEvent;
  int get endIndex => score.events.isEmpty
      ? 0
      : (loopEnd ?? score.events.length - 1).clamp(0, score.events.length - 1);
  int get _meterBeatIntervalMs =>
      (60000 * score.beatScale / tempo).round().clamp(60, 10000);
  double get progress => score.events.isEmpty
      ? 0
      : completed
      ? 1
      : score.events.length == 1
      ? 0
      : index.clamp(0, score.events.length - 1) / (score.events.length - 1);
  int get accuracy => correct + mistakes == 0
      ? 100
      : (100 * correct / (correct + mistakes)).round();

  bool isNoteMatched(int noteIndex) => current.isNoteMatched(
    noteIndex,
    matchedMidis: matched,
    matchedIndices: matchedNoteIndices,
  );

  List<TabNote> get completedNotes {
    if (!usesGuitarInput || score.events.isEmpty) return const [];
    final notes = current.notes;
    return [
      for (var i = 0; i < notes.length; i++)
        if (isNoteMatched(i)) notes[i],
    ];
  }

  List<TabNote> get remainingNotes {
    if (score.events.isEmpty) return const [];
    final notes = current.notes;
    return [
      for (var i = 0; i < notes.length; i++)
        if (!isNoteMatched(i)) notes[i],
    ];
  }

  void _resetSpeedTrainerDefaults(double baseBpm) {
    final target = baseBpm.clamp(30.0, 240.0);
    final start = (target * 0.7).roundToDouble().clamp(30.0, target);
    speedTrainer = false;
    speedTrainerStartTempo = start;
    speedTrainerTargetTempo = target;
    speedTrainerStep = 5;
    _loopPassMistakes = 0;
  }

  void updateScoreMetadata(TabScore updated) {
    if (identical(score, updated)) return;
    score = updated;
    notifyListeners();
  }

  void load(TabScore value, {bool notify = true}) {
    pause(notify: false);
    score = value;
    tempo = value.bpm.toDouble();
    _resetSpeedTrainerDefaults(value.bpm.toDouble());
    index = 0;
    loop = false;
    loopStart = 0;
    loopEnd = null;
    completed = false;
    correct = mistakes = 0;
    feedback = null;
    _resetInput();
    if (notify) notifyListeners();
  }

  void _resetInput() {
    matched.clear();
    matchedNoteIndices.clear();
    _lastPitch = null;
    _stableFrames = 0;
    _armed = true;
    _quietSince = null;
    _lastWrong = null;
    _acceptedPitch = null;
    _lastAcceptedAt = null;
    _lastTimestamp = null;
  }

  void setNoiseGate(double value) {
    final clamped = value.clamp(0.001, 0.05);
    if (noiseGate == clamped) return;
    noiseGate = clamped;
    notifyListeners();
  }

  void setMode(PracticeMode value) {
    pause();
    mode = value;
    _resetInput();
    feedback = null;
    notifyListeners();
  }

  void setMetronome(bool value) {
    if (metronome == value) return;
    metronome = value;
    if (!metronome) {
      _metronomeTimer?.cancel();
      _metronomeTimer = null;
    } else if (running && !isCountingIn) {
      _startMetronome();
    }
    notifyListeners();
  }

  void setCountIn(bool value) {
    if (countIn == value) return;
    countIn = value;
    notifyListeners();
  }

  void setArpeggiateChords(bool value) {
    if (arpeggiateChords == value) return;
    arpeggiateChords = value;
    _resetInput();
    feedback = null;
    notifyListeners();
  }

  void seekToMeasure(int targetMeasure, {bool notify = true}) {
    if (score.events.isEmpty) return;
    final clamped = targetMeasure.clamp(1, score.measureCount);
    var eventIdx = score.events.indexWhere((e) => e.measure >= clamped);
    if (eventIdx == -1) eventIdx = score.events.length - 1;
    if (eventIdx == index) return;
    seek(eventIdx, notify: notify);
  }

  void setTempo(double value, {bool notify = true}) =>
      _applyTempo(value, notify: notify);

  void registerTapTempo([DateTime? now]) {
    final t = now ?? DateTime.now();
    if (_tapTimes.isNotEmpty &&
        t.difference(_tapTimes.last).inMilliseconds > 2200) {
      _tapTimes.clear();
    }
    _tapTimes.add(t);
    if (_tapTimes.length > 6) {
      _tapTimes.removeAt(0);
    }
    if (_tapTimes.length >= 2) {
      final totalMs =
          _tapTimes.last.difference(_tapTimes.first).inMicroseconds / 1000.0;
      final avgMs = totalMs / (_tapTimes.length - 1);
      if (avgMs > 0) {
        _applyTempo((60000.0 / avgMs).roundToDouble());
        return;
      }
    }
    notifyListeners();
  }

  void setTimeSignature(int beatsPerBar, int beatUnit) {
    final cleanBeats = beatsPerBar.clamp(1, 12);
    final cleanUnit = const [2, 4, 8, 16].contains(beatUnit) ? beatUnit : 4;
    if (score.beatsPerBar == cleanBeats && score.beatUnit == cleanUnit) return;
    score = score.copyWith(beatsPerBar: cleanBeats, beatUnit: cleanUnit);
    if (running && isCountingIn) {
      _scheduleNextCountInBeat();
    } else if (running && metronome) {
      _startMetronome();
    }
    notifyListeners();
  }

  void _applyTempo(
    double value, {
    bool notify = true,
    bool immediateMetronomeClick = false,
  }) {
    final nextTempo = value.clamp(30.0, 240.0);
    final prevIntervalMs = _meterBeatIntervalMs;
    tempo = nextTempo;
    if (running && isCountingIn) {
      _scheduleNextCountInBeat();
    } else if (running) {
      if (metronome &&
          (immediateMetronomeClick || _meterBeatIntervalMs != prevIntervalMs)) {
        _startMetronome(immediateFirstClick: immediateMetronomeClick);
      }
      if (score.events.isNotEmpty &&
          (isTimedMode || current.notes.isEmpty) &&
          _stepWatch.isRunning) {
        final elapsedSeconds = _stepWatch.elapsedMicroseconds / 1000000;
        _stepElapsedBeats += elapsedSeconds * _stepTempo / 60;
        _stepWatch
          ..reset()
          ..start();
        _stepTempo = tempo;
        final remainingBeats = (_stepTotalBeats - _stepElapsedBeats).clamp(
          0.0,
          _stepTotalBeats,
        );
        _timer?.cancel();
        _timer = Timer(
          Duration(
            milliseconds: (remainingBeats * 60000 / tempo).round().clamp(
              16,
              600000,
            ),
          ),
          _advance,
        );
      }
    }
    if (notify) notifyListeners();
  }

  void configureSpeedTrainer({
    required bool enabled,
    double? startTempo,
    double? targetTempo,
    int? step,
    bool applyStartTempo = true,
    bool notify = true,
  }) {
    final resolvedStart = (startTempo ?? speedTrainerStartTempo).clamp(
      30.0,
      240.0,
    );
    final resolvedTarget = (targetTempo ?? speedTrainerTargetTempo).clamp(
      resolvedStart,
      240.0,
    );
    speedTrainer = enabled;
    speedTrainerStartTempo = resolvedStart;
    speedTrainerTargetTempo = resolvedTarget;
    speedTrainerStep = (step ?? speedTrainerStep).clamp(1, 30);
    _loopPassMistakes = 0;
    if (enabled && loop && applyStartTempo) {
      _applyTempo(resolvedStart, notify: notify);
      return;
    }
    if (notify) notifyListeners();
  }

  void setLoop(bool value, {int? start, int? end, bool notify = true}) {
    loop = value;
    if (score.events.isEmpty) {
      if (notify) notifyListeners();
      return;
    }
    loopStart = (start ?? loopStart).clamp(0, score.events.length - 1);
    loopEnd = (end ?? endIndex).clamp(loopStart, score.events.length - 1);
    if (loop && (index < loopStart || index > endIndex)) {
      seek(loopStart, notify: notify);
      return;
    }
    if (notify) notifyListeners();
  }

  Future<void> toggle() async {
    if (_disposed || score.events.isEmpty) {
      return;
    }
    if (running || _starting) {
      pause();
      return;
    }
    final request = ++_startRequest;
    if (audio.isChangingPlaybackSound) {
      await audio.pendingSoundSwitch;
      if (_disposed || request != _startRequest) return;
    }
    if (completed || (loop && (index < loopStart || index > endIndex))) {
      index = loop ? loopStart : 0;
      completed = false;
    }
    if (usesGuitarInput && !audio.isRunning) {
      _starting = true;
      notifyListeners();
      await audio.start(
        deviceId: audio.selectedDeviceId,
        channel: audio.channel,
      );
      if (_disposed || request != _startRequest) return;
      _starting = false;
      if (!audio.isRunning) {
        notifyListeners();
        return;
      }
    }
    _resetInput();
    _loopPassMistakes = 0;
    feedback = null;
    running = true;
    if (countIn) {
      _beginCountIn();
      return;
    }
    notifyListeners();
    _startSessionPlayback();
  }

  void _beginCountIn() {
    final beats = score.beatsPerBar.clamp(1, 12);
    countInTotal = beats;
    countInRemaining = beats;
    feedback = 'Отсчёт: 1 из $beats';
    notifyListeners();
    unawaited(audio.playClick(accent: true));
    _scheduleNextCountInBeat();
  }

  void _scheduleNextCountInBeat() {
    _countInTimer?.cancel();
    final intervalMs = _meterBeatIntervalMs;
    _countInTimer = Timer(Duration(milliseconds: intervalMs), () {
      if (!running || !isCountingIn) return;
      countInRemaining--;
      if (countInRemaining > 0) {
        feedback = 'Отсчёт: $currentCountInBeat из $countInTotal';
        notifyListeners();
        unawaited(audio.playClick(accent: false));
        _scheduleNextCountInBeat();
        return;
      }
      countInTotal = 0;
      feedback = null;
      _resetInput();
      notifyListeners();
      _startSessionPlayback();
    });
  }

  void _startMetronome({bool immediateFirstClick = false}) {
    _metronomeTimer?.cancel();
    _metronomeTimer = null;
    if (!running || !metronome || isCountingIn) return;
    final barBeats = score.beatsPerBar.clamp(1, 12);
    if (immediateFirstClick) {
      final beatInBar = score.events.isEmpty
          ? 0
          : (current.beat / score.beatScale).round().clamp(0, 1 << 20) %
                barBeats;
      unawaited(audio.playClick(accent: beatInBar == 0));
      _metronomeBeat = (beatInBar + 1) % barBeats;
    } else {
      _metronomeBeat = _metronomeBeat % barBeats;
    }
    final intervalMs = _meterBeatIntervalMs;
    _metronomeTimer = Timer.periodic(Duration(milliseconds: intervalMs), (_) {
      if (!running || !metronome || isCountingIn) return;
      unawaited(audio.playClick(accent: _metronomeBeat == 0));
      _metronomeBeat = (_metronomeBeat + 1) % barBeats;
    });
  }

  void _startSessionPlayback() {
    if (score.events.isEmpty) return;
    if (metronome) {
      _startMetronome(immediateFirstClick: true);
    }
    if (mode == PracticeMode.listen) {
      _playCurrent();
    } else if (mode == PracticeMode.rhythm) {
      _scheduleRhythmCurrent();
    } else if (mode == PracticeMode.wait && current.notes.isEmpty) {
      _scheduleRest();
    }
  }

  void pause({bool notify = true}) {
    final wasStarting = _starting;
    final wasActive =
        running ||
        _timer != null ||
        _countInTimer != null ||
        _metronomeTimer != null;
    ++_startRequest;
    _starting = false;
    running = false;
    countInRemaining = 0;
    countInTotal = 0;
    _stepWatch
      ..stop()
      ..reset();
    _timer?.cancel();
    _timer = null;
    _countInTimer?.cancel();
    _countInTimer = null;
    _metronomeTimer?.cancel();
    _metronomeTimer = null;
    if (wasStarting && audio.isStarting) {
      unawaited(audio.stop());
    }
    if (wasActive || notify) {
      unawaited(audio.silencePlayback());
    }
    if (notify) notifyListeners();
  }

  void seek(int target, {bool notify = true}) {
    if (score.events.isEmpty) return;
    final resume = running;
    final countingIn = isCountingIn;
    pause(notify: false);
    index = target.clamp(0, score.events.length - 1);
    completed = false;
    _loopPassMistakes = 0;
    feedback = null;
    _resetInput();
    if (resume) {
      running = true;
      if (countingIn) {
        _beginCountIn();
        return;
      }
      _startSessionPlayback();
    }
    if (notify) notifyListeners();
  }

  void restart() {
    pause();
    index = loop ? loopStart : 0;
    if (isSpeedTrainerActive) {
      tempo = speedTrainerStartTempo;
    }
    completed = false;
    correct = mistakes = 0;
    _loopPassMistakes = 0;
    feedback = null;
    _resetInput();
    notifyListeners();
  }

  void _playCurrent() {
    if (!running || score.events.isEmpty) return;
    final end = loop ? endIndex : score.events.length - 1;
    final beats = index < end
        ? math.max(0.0, score.events[index + 1].beat - current.beat)
        : current.duration;
    final seconds = beats * 60 / tempo;
    unawaited(
      audio.playGuitarEvent(
        current.notes.map((n) => n.midi).toList(),
        duration: (current.duration * 60 / tempo).clamp(0.08, 8),
        stroke: current.stroke == StrokeKind.none ? null : current.stroke.name,
        strings: current.notes.map((n) => n.string).toList(),
        frets: current.notes.map((n) => n.fret).toList(),
      ),
    );
    _startStepTimer(beats, seconds);
  }

  void _scheduleRhythmCurrent() {
    if (!running || score.events.isEmpty) return;
    final end = loop ? endIndex : score.events.length - 1;
    final beats = index < end
        ? math.max(0.0, score.events[index + 1].beat - current.beat)
        : current.duration;
    _startStepTimer(beats, beats * 60 / tempo);
  }

  void _scheduleRest() {
    _startStepTimer(current.duration, current.duration * 60 / tempo);
  }

  void _startStepTimer(double beats, double seconds) {
    _timer?.cancel();
    _stepWatch
      ..reset()
      ..start();
    _stepTotalBeats = beats;
    _stepElapsedBeats = 0;
    _stepTempo = tempo;
    _timer = Timer(
      Duration(milliseconds: (seconds * 1000).round().clamp(40, 600000)),
      _advance,
    );
  }

  void _advance() {
    _stepWatch
      ..stop()
      ..reset();
    if (!running || score.events.isEmpty) return;
    if (mode == PracticeMode.rhythm &&
        current.notes.isNotEmpty &&
        matchedNoteIndices.length < current.notes.length) {
      final missed = arpeggiateChords
          ? current.notes.length - matchedNoteIndices.length
          : 1;
      mistakes += missed;
      _loopPassMistakes += missed;
      feedback = 'Мимо доли';
    }
    final end = loop ? endIndex : score.events.length - 1;
    if (index >= end) {
      if (loop) {
        index = loopStart;
        var tempoUpdated = false;
        if (speedTrainer && tempo < speedTrainerTargetTempo) {
          final cleanPass =
              mode == PracticeMode.listen || _loopPassMistakes == 0;
          if (cleanPass) {
            final nextTempo = (tempo + speedTrainerStep).clamp(
              30.0,
              speedTrainerTargetTempo,
            );
            _applyTempo(
              nextTempo,
              notify: false,
              immediateMetronomeClick: true,
            );
            tempoUpdated = true;
            feedback = nextTempo >= speedTrainerTargetTempo
                ? 'Цель достигнута: ${nextTempo.round()} BPM'
                : 'Чистый проход! Темп ${nextTempo.round()} BPM';
          } else {
            feedback = 'Закрепим ${tempo.round()} BPM без ошибок';
          }
        }
        if (!tempoUpdated && metronome && isTimedMode) {
          _startMetronome(immediateFirstClick: true);
        }
        _loopPassMistakes = 0;
      } else {
        completed = true;
        running = false;
        _metronomeTimer?.cancel();
        _metronomeTimer = null;
        feedback = 'Готово! Можно сыграть ещё раз.';
        unawaited(audio.silencePlayback());
        notifyListeners();
        return;
      }
    } else {
      index++;
    }
    matched.clear();
    matchedNoteIndices.clear();
    _lastWrong = null;
    notifyListeners();
    if (mode == PracticeMode.listen) {
      _playCurrent();
    } else if (mode == PracticeMode.rhythm) {
      _scheduleRhythmCurrent();
    } else if (mode == PracticeMode.wait && current.notes.isEmpty) {
      _scheduleRest();
    }
  }

  void _onAudio() {
    if (!running || !usesGuitarInput) return;
    if (!audio.isRunning) {
      pause();
      return;
    }
    final reading = audio.reading;
    if (reading == null || reading.timestamp == _lastTimestamp) return;
    _lastTimestamp = reading.timestamp;
    processPitch(
      midi: reading.midi,
      rms: reading.rms,
      confidence: reading.confidence,
      attack: reading.attack,
    );
  }

  /// Stable, pitched frames count as a note. Sustaining a note never completes
  /// the next identical target without a release or a new physical attack.
  @visibleForTesting
  void processPitch({
    double? midi,
    required double rms,
    required double confidence,
    bool attack = false,
    DateTime? now,
  }) {
    if (!running || isCountingIn || !usesGuitarInput || score.events.isEmpty) {
      return;
    }
    final time = now ?? DateTime.now();
    // Only actual silence releases the latch. Pitch-detection uncertainty can
    // happen while a string is still ringing and must not create a new note.
    if (rms < noiseGate) {
      _quietSince ??= time;
      _lastPitch = null;
      _stableFrames = 0;
      if (time.difference(_quietSince!).inMilliseconds >= 120) {
        _armed = true;
        _lastWrong = null;
      }
      return;
    }
    // An attack may arrive on the noisy initial frame. Keep it latched until
    // pitch is stable, but ignore duplicated attack reports from one pluck.
    if (attack &&
        (_lastAcceptedAt == null ||
            time.difference(_lastAcceptedAt!).inMilliseconds >= 100)) {
      _armed = true;
      _lastWrong = null;
    }
    _quietSince = null;
    final isChordEvent = current.notes.length > 1;
    final minConfidence = isChordEvent && !arpeggiateChords ? 0.62 : 0.80;
    if (midi == null || !midi.isFinite || confidence < minConfidence) {
      _lastPitch = null;
      _stableFrames = 0;
      return;
    }
    final pitch = midi.round();
    final maxCentsDeviation = isChordEvent && !arpeggiateChords ? 0.46 : 0.40;
    if ((midi - pitch).abs() > maxCentsDeviation) {
      _lastPitch = null;
      _stableFrames = 0;
      return;
    }
    if (pitch != _lastPitch) {
      _lastPitch = pitch;
      _stableFrames = 1;
    } else {
      _stableFrames++;
    }
    if (current.notes.isEmpty || _stableFrames < 2) return;
    // A genuinely stable different pitch also identifies a new played note.
    if (pitch != _acceptedPitch) _armed = true;
    if (!_armed) return;
    _armed = false;
    _acceptedPitch = pitch;
    _lastAcceptedAt = time;

    if (isChordEvent && !arpeggiateChords) {
      final chordMatch = current.notes.any(
        (n) =>
            n.midi == pitch ||
            (current.notes.length >= 3 && (n.midi % 12) == (pitch % 12)),
      );
      if (chordMatch) {
        if (matchedNoteIndices.length < current.notes.length) {
          for (var i = 0; i < current.notes.length; i++) {
            matchedNoteIndices.add(i);
            matched.add(current.notes[i].midi);
          }
          _lastWrong = null;
          correct++;
          feedback = 'Верно';
          if (mode == PracticeMode.wait) {
            _advance();
          } else {
            notifyListeners();
          }
        }
      } else if (confidence >= 0.80 && pitch != _lastWrong) {
        _lastWrong = pitch;
        mistakes++;
        _loopPassMistakes++;
        feedback = 'Попробуйте ещё раз';
        notifyListeners();
      }
      return;
    }

    var unmatchedIndex = -1;
    for (var i = 0; i < current.notes.length; i++) {
      if (current.notes[i].midi == pitch && !matchedNoteIndices.contains(i)) {
        unmatchedIndex = i;
        break;
      }
    }
    if (unmatchedIndex != -1) {
      matchedNoteIndices.add(unmatchedIndex);
      matched.add(pitch);
      _lastWrong = null;
      correct++;
      feedback = 'Верно';
      if (mode == PracticeMode.wait &&
          matchedNoteIndices.length >= current.notes.length) {
        _advance();
      } else {
        notifyListeners();
      }
    } else if (!matched.contains(pitch) && pitch != _lastWrong) {
      _lastWrong = pitch;
      mistakes++;
      _loopPassMistakes++;
      feedback = 'Попробуйте ещё раз';
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    ++_startRequest;
    _timer?.cancel();
    _countInTimer?.cancel();
    _metronomeTimer?.cancel();
    audio.removeListener(_onAudio);
    unawaited(audio.silencePlayback());
    super.dispose();
  }
}
