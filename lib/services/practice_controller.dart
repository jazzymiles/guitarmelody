import 'dart:async';
import 'dart:math' as math;
import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';
import '../models/tab_score.dart';
import 'audio_input.dart';
import 'strum_detector.dart';

enum PracticeMode { wait, rhythm, listen }

class _PitchFrame {
  const _PitchFrame({
    required this.time,
    required this.candidates,
    required this.chroma,
    required this.polyphonic,
    required this.pastCooldown,
    required this.globalAttack,
  });

  final DateTime time;
  final Map<int, PitchCandidate> candidates;
  final List<double> chroma;
  final bool polyphonic;
  final bool pastCooldown;
  final bool globalAttack;
}

class _MissedRhythmStep {
  _MissedRhythmStep(
    this.event,
    this.boundary,
    Set<int> credited, {
    required this.wrapped,
  }) : credited = Set.of(credited);

  final TabEvent event;
  final DateTime boundary;
  final Set<int> credited;
  final bool wrapped;
}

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
  int correctStrokes = 0;
  int wrongStrokes = 0;
  int unclearStrokes = 0;
  StrokeKind? missedStroke;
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
  double? _lastTimestamp;
  DateTime? _streamOrigin;
  bool _sawPolyphonicInput = false;

  // Distinguish held strings from fresh attacks across steps.
  final Map<int, int> _pitchStreak = {};
  final Map<int, DateTime> _ringingPitches = {};
  final Set<int> _stepCarryoverPitches = {};
  final Set<int> _stepCarryoverPitchClasses = {};
  final Map<int, DateTime> _pendingPitchAttackAt = {};
  DateTime? _globalAttackAt;
  DateTime? _lastAcceptedAt;
  bool _lastHitWasChord = false;
  DateTime? _quietSince;
  int? _wrongStreakPitch;
  int _wrongStreakCount = 0;
  int? _lastWrong;

  // Only the two neighbouring rhythm steps may receive an off-beat hit.
  final Set<int> _preMatchedNextIndices = {};
  StrokeKind? _preMatchedStroke;
  bool _pendingForNext = false;
  _MissedRhythmStep? _recentMiss;
  bool _rejectedThisBeat = false;
  final _strum = StrumDetector();
  VoidCallback? _pendingStrum;
  Timer? _strumTimeout;

  bool _disposed = false;
  bool _starting = false;
  int _startRequest = 0;
  final Stopwatch _stepWatch = clock.stopwatch();
  final Stopwatch _timeline = clock.stopwatch();
  Duration _deadline = Duration.zero;
  Duration _stepTimerDuration = Duration.zero;
  DateTime? _stepAnchorTime;
  DateTime? _lastProcessedTime;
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
  StrokeKind? get expectedStroke => _requiredStroke(current);

  StrokeKind? _requiredStroke(TabEvent event) {
    if (!usesGuitarInput || !_wholeChord(event) || event.suggestedStroke) {
      return null;
    }
    return switch (event.stroke) {
      StrokeKind.up || StrokeKind.down => event.stroke,
      _ => null,
    };
  }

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
    correctStrokes = wrongStrokes = unclearStrokes = 0;
    feedback = null;
    _resetInput();
    if (notify) notifyListeners();
  }

  void _resetInput() {
    _clearStrum();
    _pendingForNext = false;
    missedStroke = null;
    _preMatchedStroke = null;
    _rejectedThisBeat = false;
    matched.clear();
    matchedNoteIndices.clear();
    _pitchStreak.clear();
    _ringingPitches.clear();
    _stepCarryoverPitches.clear();
    _stepCarryoverPitchClasses.clear();
    _pendingPitchAttackAt.clear();
    _globalAttackAt = null;
    _lastAcceptedAt = null;
    _lastHitWasChord = false;
    _quietSince = null;
    _resetWrongStreak();
    _lastWrong = null;
    _lastTimestamp = null;
    _streamOrigin = null;
    _sawPolyphonicInput = false;
    _preMatchedNextIndices.clear();
    _recentMiss = null;
    _stepAnchorTime = null;
    _lastProcessedTime = null;
  }

  void _prepareNextStep({required DateTime now, required Set<int> activeNow}) {
    // A timer tick is not a pluck. Keep the physical attack time across
    // beats, and never latch notes that were missed or released in silence.
    final justMatched = _rejectedThisBeat
        ? _stepCarryoverPitches.toSet()
        : matched.intersection(_stepCarryoverPitches);
    _rejectedThisBeat = false;
    matched.clear();
    matchedNoteIndices.clear();
    _stepCarryoverPitches
      ..clear()
      ..addAll(activeNow)
      ..addAll(justMatched);
    for (final entry in _ringingPitches.entries) {
      if (now.difference(entry.value).inMilliseconds <= 36 &&
          (_pitchStreak[entry.key] ?? 0) >= 2) {
        _stepCarryoverPitches.add(entry.key);
      }
    }
    _stepCarryoverPitchClasses.clear();
    if (_lastHitWasChord) {
      for (final m in justMatched) {
        _stepCarryoverPitchClasses.add(m % 12);
      }
    }
    _resetWrongStreak();
    _lastWrong = null;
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
        // Restart both clocks at the same musical position. Otherwise the
        // portion already played is counted twice in the next hit window.
        final elapsed = _elapsedInStep(_lastProcessedTime);
        _stepElapsedBeats += elapsed.inMicroseconds * _stepTempo / 60000000;
        _stepAnchorTime = _stepAnchorTime?.add(elapsed);
        final remainingBeats = (_stepTotalBeats - _stepElapsedBeats).clamp(
          0.0,
          _stepTotalBeats,
        );
        _scheduleStepTimer(remainingBeats * 60 / tempo, minMs: 16);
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
    final nextBefore = _nextRhythmIndex();
    loop = value;
    if (score.events.isEmpty) {
      if (notify) notifyListeners();
      return;
    }
    loopStart = (start ?? loopStart).clamp(0, score.events.length - 1);
    loopEnd = (end ?? endIndex).clamp(loopStart, score.events.length - 1);
    if (nextBefore != _nextRhythmIndex()) {
      if (_pendingForNext) _clearStrum();
      _pendingForNext = false;
      _preMatchedNextIndices.clear();
      _preMatchedStroke = null;
    }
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
    _clearStrum();
    _timeline.stop();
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
    correctStrokes = wrongStrokes = unclearStrokes = 0;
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
    _stepAnchorTime = _lastProcessedTime;
    _stepTotalBeats = beats;
    _stepElapsedBeats = 0;
    _scheduleStepTimer(seconds, minMs: 40);
  }

  void _scheduleStepTimer(double seconds, {required int minMs}) {
    // Keep an absolute musical deadline. Rounding every sixteenth to a
    // whole millisecond or accumulating callback latency drifts by a full
    // strum over a long song. A tempo change starts a new timeline.
    if (!_timeline.isRunning || _stepWatch.isRunning || !isTimedMode) {
      _timeline
        ..reset()
        ..start();
      _deadline = Duration.zero;
    }
    _timer?.cancel();
    _stepWatch
      ..reset()
      ..start();
    _stepTempo = tempo;
    _stepTimerDuration = Duration(
      microseconds: (seconds * 1e6).round().clamp(minMs * 1000, 600000000),
    );
    _deadline += _stepTimerDuration;
    final remaining = _deadline - _timeline.elapsed;
    // After a long OS stall, resume on this step instead of rushing through
    // all the skipped beats.
    if (remaining <= Duration.zero) {
      _timeline.reset();
      _deadline = _stepTimerDuration;
    }
    final delayMs = ((_deadline - _timeline.elapsed).inMicroseconds / 1000)
        .round();
    _timer = Timer(Duration(milliseconds: math.max(1, delayMs)), _advance);
  }

  int? _nextRhythmIndex() {
    if (score.events.isEmpty) return null;
    final end = loop ? endIndex : score.events.length - 1;
    if (index < end) return index + 1;
    if (loop) return loopStart;
    return null;
  }

  Duration _elapsedInStep(DateTime? now) {
    final wall = _stepWatch.elapsed;
    if (_stepAnchorTime == null || now == null) return wall;
    final recorded = now.difference(_stepAnchorTime!);
    return recorded > wall ? recorded : wall;
  }

  void _advance({DateTime? triggeredAt, Set<int> activeAtAdvance = const {}}) {
    // Resolve a chord at the boundary before treating its beat as missed.
    if (mode == PracticeMode.rhythm && !_pendingForNext) _pendingStrum?.call();
    _stepWatch
      ..stop()
      ..reset();
    if (!running || score.events.isEmpty) return;

    final now =
        triggeredAt ??
        _stepAnchorTime?.add(_stepTimerDuration) ??
        DateTime.now();
    _lastProcessedTime = now;
    final finishedEvent = current;

    if (mode == PracticeMode.rhythm &&
        !_rejectedThisBeat &&
        finishedEvent.notes.isNotEmpty &&
        matchedNoteIndices.length < finishedEvent.notes.length) {
      final missed = arpeggiateChords
          ? finishedEvent.notes.length - matchedNoteIndices.length
          : 1;
      mistakes += missed;
      _loopPassMistakes += missed;
      missedStroke = null;
      feedback = 'Мимо доли';
      _recentMiss = _MissedRhythmStep(
        finishedEvent,
        now,
        matchedNoteIndices,
        wrapped: loop && index >= endIndex,
      );
    } else {
      _recentMiss = null;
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
        _timeline.stop();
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

    _prepareNextStep(now: now, activeNow: activeAtAdvance);

    // Early hits are scored only once the cursor reaches their beat.
    if (_pendingForNext) {
      // The remaining string attacks can fall after the beat boundary.
      _pendingForNext = false;
      _preMatchedNextIndices.clear();
    } else if (mode == PracticeMode.rhythm &&
        _preMatchedNextIndices.isNotEmpty) {
      if (_gradeStroke(current, _preMatchedStroke)) {
        _creditCurrent(_preMatchedNextIndices);
        _stepCarryoverPitches.addAll(matched);
      }
      _preMatchedNextIndices.clear();
      _preMatchedStroke = null;
    }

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
    if (reading == null ||
        !reading.timestamp.isFinite ||
        (_lastTimestamp != null && reading.timestamp <= _lastTimestamp!)) {
      return;
    }
    _lastTimestamp = reading.timestamp;
    // The first few frames of a strum can precede spectral confirmation.
    _sawPolyphonicInput |= reading.supportsPolyphony;
    // EventChannel can deliver several hops in one batch. Their native
    // monotonic timestamps preserve pluck spacing even after a UI stall.
    final stamp = Duration(microseconds: (reading.timestamp * 1000000).round());
    _streamOrigin ??= DateTime.now().subtract(stamp);
    processPitch(
      now: _streamOrigin!.add(stamp),
      midi: reading.midi,
      rms: reading.rms,
      confidence: reading.confidence,
      attack: reading.attack,
      attackStrength: reading.attackStrength,
      pitches: reading.pitches,
      fundamentals: reading.fundamentals,
      spectralOnset: reading.spectralOnset,
      chroma: reading.chroma,
    );
  }

  /// Processes one detector hop. The same match rules apply to the active
  /// event and the two neighbouring rhythm windows.
  @visibleForTesting
  void processPitch({
    double? midi,
    required double rms,
    required double confidence,
    bool attack = false,
    double attackStrength = 0,
    List<PitchCandidate> pitches = const [],
    List<double> fundamentals = const [],
    double? spectralOnset,
    List<double> chroma = const [],
    DateTime? now,
  }) {
    if (!running || isCountingIn || !usesGuitarInput || score.events.isEmpty) {
      return;
    }
    final time = now ?? DateTime.now();
    _lastProcessedTime = time;
    _stepAnchorTime ??= time.subtract(_stepWatch.elapsed);
    if (_pendingStrum != null) {
      final elapsed = time.difference(_lastAcceptedAt!).inMilliseconds;
      if (elapsed < 85) _strum.observe(time, fundamentals, pitches);
      if (elapsed < 85 && !_strum.ready(time, _lastAcceptedAt!)) return;
      _pendingStrum!();
      if (!running || elapsed < 85) return;
    }
    if (!rms.isFinite || rms < noiseGate) {
      _observeQuiet(time);
      _strum.observe(time, fundamentals, const []);
      return;
    }
    _quietSince = null;

    final cooldown = _lastHitWasChord ? 105 : 85;
    final pastCooldown =
        _lastAcceptedAt == null ||
        time.difference(_lastAcceptedAt!).inMilliseconds >= cooldown;
    _strum.observe(
      time,
      fundamentals,
      pastCooldown ? pitches : const [],
      spectralOnset: spectralOnset,
      closeToPrevious: _recent(_lastAcceptedAt, time, 135),
    );
    final polyphonic = pitches.isNotEmpty || chroma.isNotEmpty;
    // A temporary dropout of secondary candidates must not turn a strum
    // into the single-pitch fallback of a monophonic source.
    _sawPolyphonicInput |= polyphonic;
    // A pick transient may precede the first pitched frame. Once it is
    // localized to a string it must not retrigger a different ringing string.
    final localized = pitches.any((p) => p.onset >= .38 && p.confidence >= .48);
    if (localized) {
      _globalAttackAt = null;
    } else if (attack && pastCooldown) {
      _globalAttackAt = time;
    }
    if (attack && pastCooldown) _lastWrong = null;
    final candidates = _collectCandidates(
      midi,
      confidence,
      pitches,
      polyphonic: polyphonic,
      primaryOnset: attack && pastCooldown && !_sawPolyphonicInput
          ? math.max(.45, attackStrength)
          : 0,
    );
    _pitchStreak.removeWhere((m, _) => !candidates.containsKey(m));
    if (candidates.isEmpty) {
      _resetWrongStreak();
      return;
    }
    for (final c in candidates.values) {
      _pitchStreak[c.midi] = (_pitchStreak[c.midi] ?? 0) + 1;
      _ringingPitches[c.midi] = time;
      if (c.onset >= .38 && pastCooldown) {
        _pendingPitchAttackAt[c.midi] = time;
      }
    }

    final frame = _PitchFrame(
      time: time,
      candidates: candidates,
      chroma: chroma,
      polyphonic: polyphonic,
      pastCooldown: pastCooldown,
      globalAttack: pastCooldown && _recent(_globalAttackAt, time, 150),
    );

    final hits = _rejectedThisBeat
        ? const <int>{}
        : _matchEvent(current, matchedNoteIndices, frame);
    if (hits.isNotEmpty) {
      _consumeAttack(current, hits, time, (observed) {
        if (_gradeStroke(current, observed)) {
          _creditCurrent(hits);
          if (mode == PracticeMode.wait &&
              matchedNoteIndices.length == current.notes.length) {
            _advance(
              triggeredAt: time,
              activeAtAdvance: candidates.keys.toSet(),
            );
            return;
          }
        }
        notifyListeners();
      });
      return;
    }
    if (mode == PracticeMode.rhythm &&
        (_rescueLateHit(frame) || _captureEarlyHit(frame))) {
      return;
    }
    if (!_rejectedThisBeat && current.notes.isNotEmpty) {
      _checkWrongPitch(midi, confidence, frame);
    }
  }

  void _observeQuiet(DateTime time) {
    _quietSince ??= time;
    _pitchStreak.clear();
    _resetWrongStreak();
    if (time.difference(_quietSince!).inMilliseconds < 90) return;
    _strum.reset();
    _stepCarryoverPitches.clear();
    _stepCarryoverPitchClasses.clear();
    _ringingPitches.clear();
    _pendingPitchAttackAt.clear();
    _globalAttackAt = null;
    _lastWrong = null;
  }

  Map<int, PitchCandidate> _collectCandidates(
    double? midi,
    double confidence,
    List<PitchCandidate> pitches, {
    required bool polyphonic,
    required double primaryOnset,
  }) {
    final result = <int, PitchCandidate>{};
    if (midi != null && midi.isFinite && confidence.isFinite) {
      final rounded = midi.round();
      final cents = (midi - rounded) * 100;
      final chord = _wholeChord(current);
      final minConfidence = polyphonic ? .54 : (chord ? .60 : .78);
      final maxCents = polyphonic ? 48.5 : (chord ? 48 : 45);
      if (confidence >= minConfidence && cents.abs() <= maxCents) {
        result[rounded] = PitchCandidate(
          midi: rounded,
          cents: cents,
          confidence: confidence,
          onset: primaryOnset,
        );
      }
    }
    for (final p in pitches) {
      if (!p.confidence.isFinite ||
          !p.cents.isFinite ||
          !p.onset.isFinite ||
          p.confidence < .48 ||
          p.cents.abs() > 49) {
        continue;
      }
      final existing = result[p.midi];
      result[p.midi] = existing == null
          ? p
          : PitchCandidate(
              midi: p.midi,
              cents: p.cents,
              confidence: math.max(existing.confidence, p.confidence),
              onset: math.max(existing.onset, p.onset),
            );
    }
    return result;
  }

  bool _recent(DateTime? at, DateTime now, int limitMs) =>
      at != null &&
      !at.isAfter(now) &&
      now.difference(at).inMilliseconds <= limitMs;

  bool _hasPitchAttack(int midi, _PitchFrame frame) =>
      frame.pastCooldown &&
      _recent(_pendingPitchAttackAt[midi], frame.time, 145);

  // Two voices a fifth apart can make the monophonic estimator report
  // their common fundamental. Keep a real, independently plucked bass.
  bool _isSharedSubharmonic(int midi, _PitchFrame frame) =>
      frame.candidates.containsKey(midi + 12) &&
      frame.candidates.containsKey(midi + 19) &&
      (frame.candidates[midi]?.onset ?? 0) < .38 &&
      !_hasPitchAttack(midi, frame);

  bool _isFresh(PitchCandidate c, _PitchFrame frame) {
    if (_isSharedSubharmonic(c.midi, frame)) return false;
    if (!_stepCarryoverPitches.contains(c.midi)) {
      // A strum can reveal additional strings over the next few hops.
      return !_lastHitWasChord || !_recent(_lastAcceptedAt, frame.time, 59);
    }
    // The global transient of another string can precede its own pitch by
    // several hops. Require a localized attack where HarmonicAnalyzer can
    // provide one (MIDI 35...96), and preserve the wider monophonic range.
    final canLocalize = _sawPolyphonicInput && c.midi >= 35 && c.midi <= 96;
    return _hasPitchAttack(c.midi, frame) ||
        (!canLocalize && frame.globalAttack && c.confidence >= .66);
  }

  bool _wholeChord(TabEvent event) =>
      event.notes.length > 1 && !arpeggiateChords;

  int _credits(TabEvent event, Set<int> hits) =>
      _wholeChord(event) ? 1 : hits.length;

  Set<int> _matchEvent(TabEvent event, Set<int> credited, _PitchFrame frame) {
    if (credited.length == event.notes.length) return const {};
    if (_wholeChord(event)) {
      if (!_matchesChord(event, frame)) return const {};
      return {for (var i = 0; i < event.notes.length; i++) i};
    }

    final hits = <int>{};
    final consumed = <int>{};
    for (var i = 0; i < event.notes.length; i++) {
      if (credited.contains(i)) continue;
      final midi = event.notes[i].midi;
      final c = frame.candidates[midi];
      // The same sounding pitch on two strings needs two separate plucks.
      if (c == null || !consumed.add(midi)) continue;
      final stable =
          (_pitchStreak[midi] ?? 0) >= 2 ||
          (frame.polyphonic && c.confidence >= .76 && c.onset >= .44);
      if (stable && _isFresh(c, frame)) hits.add(i);
    }
    return hits;
  }

  bool _matchesChord(TabEvent event, _PitchFrame frame) {
    final targets = {for (final n in event.notes) n.midi};
    final classes = {for (final m in targets) m % 12};
    if (!_sawPolyphonicInput) {
      // Older input sources only report a single dominant pitch.
      return frame.candidates.values.any(
        (c) =>
            (_pitchStreak[c.midi] ?? 0) >= 2 &&
            _isFresh(c, frame) &&
            (targets.contains(c.midi) ||
                (event.notes.length >= 3 && classes.contains(c.midi % 12))),
      );
    }

    if (!frame.pastCooldown) return false;
    // A held per-pitch pulse or a harmonic beating against a neighbour
    // must not create another stroke when there is no new transient.
    final checkTransient =
        _requiredStroke(event) != null && _strum.tracksTransients;
    if (checkTransient && _lastAcceptedAt != null && !_strum.hasTransient) {
      return false;
    }
    final exact = targets.where(frame.candidates.containsKey).toSet();
    if (exact.isEmpty) return false;
    final distinctClasses = {for (final m in exact) m % 12};
    final enoughExact =
        exact.length >= math.min(2, targets.length) &&
        distinctClasses.length >= math.min(2, classes.length);
    if (!enoughExact) {
      // Chroma can corroborate an octave substitution in a larger chord.
      // It also contains overtones, so it cannot supply a missing voice.
      if (event.notes.length < 3 ||
          classes.length < 2 ||
          frame.chroma.length != 12) {
        return false;
      }
      final confirmedClasses = {
        for (final m in frame.candidates.keys)
          if (classes.contains(m % 12) && frame.chroma[m % 12] >= .40) m % 12,
      };
      if (confirmedClasses.length < 2) return false;
    }
    return (checkTransient && _strum.hasTransient) ||
        frame.globalAttack ||
        exact.any(
          (m) =>
              _hasPitchAttack(m, frame) ||
              (!_stepCarryoverPitches.contains(m) &&
                  !_stepCarryoverPitchClasses.contains(m % 12) &&
                  (_pitchStreak[m] ?? 0) >= 2),
        );
  }

  void _creditCurrent(Set<int> hits) {
    matchedNoteIndices.addAll(hits);
    matched.addAll(hits.map((i) => current.notes[i].midi));
    correct += _credits(current, hits);
    feedback = 'Верно';
  }

  bool _gradeStroke(TabEvent event, StrokeKind? observed, {bool late = false}) {
    missedStroke = null;
    final required = _requiredStroke(event);
    if (required == null) return true;
    if (observed == null) {
      unclearStrokes++;
      return true;
    }
    if (observed == required) {
      correctStrokes++;
      return true;
    }
    wrongStrokes++;
    missedStroke = required;
    // A late hit already has one missed-beat penalty. In Rhythm an
    // on-time rejection also closes this beat, so it cannot be scored twice.
    if (!late) {
      mistakes++;
      _loopPassMistakes++;
      _rejectedThisBeat = mode == PracticeMode.rhythm;
    }
    feedback = mode == PracticeMode.wait ? 'Попробуйте ещё раз' : null;
    return false;
  }

  void _clearStrum() {
    _pendingStrum = null;
    _strumTimeout?.cancel();
    _strumTimeout = null;
    _strum.reset();
  }

  void _consumeAttack(
    TabEvent event,
    Set<int> hits,
    DateTime time,
    void Function(StrokeKind?) finish,
  ) {
    for (final i in hits) {
      _stepCarryoverPitches.add(event.notes[i].midi);
    }
    _lastAcceptedAt = time;
    _lastHitWasChord = _wholeChord(event);
    _globalAttackAt = null;
    _pendingPitchAttackAt.clear();
    _lastWrong = null;
    _resetWrongStreak();
    if (_requiredStroke(event) == null) {
      _strum.reset();
      finish(null);
      return;
    }
    void resolve() {
      final observed = _strum.direction(event.notes);
      _clearStrum();
      finish(observed);
    }

    if (_strum.ready(time, time)) {
      resolve();
      return;
    }
    // The chord can match before the last string sounds. Wait for the
    // remaining hops, retaining the original hit time for rhythm/cooldown.
    _pendingStrum = resolve;
    _strumTimeout = Timer(const Duration(milliseconds: 85), resolve);
  }

  bool _rescueLateHit(_PitchFrame frame) {
    final miss = _recentMiss;
    if (miss == null || !_recent(miss.boundary, frame.time, 70)) return false;
    final hits = _matchEvent(miss.event, miss.credited, frame);
    if (hits.isEmpty) return false;
    miss.credited.addAll(hits);
    if (miss.credited.length == miss.event.notes.length) _recentMiss = null;
    _consumeAttack(miss.event, hits, frame.time, (observed) {
      if (_gradeStroke(miss.event, observed, late: true)) {
        final credits = _credits(miss.event, hits);
        mistakes = math.max(0, mistakes - credits);
        if (!miss.wrapped) {
          _loopPassMistakes = math.max(0, _loopPassMistakes - credits);
        }
        correct += credits;
        feedback = 'Верно';
      }
      notifyListeners();
    });
    return true;
  }

  bool _captureEarlyHit(_PitchFrame frame) {
    if (!_stepWatch.isRunning) return false;
    final nextIndex = _nextRhythmIndex();
    if (nextIndex == null) return false;
    final hitCurrent =
        _rejectedThisBeat || matchedNoteIndices.length == current.notes.length;
    // At fast subdivisions the anticipation window must not span the
    // entire current beat.
    final earlyMs = math.min(
      hitCurrent ? 130 : 95,
      _stepTotalBeats * 30000 / tempo,
    );
    final remaining = _stepTimerDuration - _elapsedInStep(frame.time);
    if (remaining.inMicroseconds / 1000 > earlyMs) return false;
    final next = score.events[nextIndex];
    final hits = _matchEvent(next, _preMatchedNextIndices, frame);
    if (hits.isEmpty) return false;
    _preMatchedNextIndices.addAll(hits);
    _pendingForNext = true;
    _consumeAttack(next, hits, frame.time, (observed) {
      if (_pendingForNext) {
        _preMatchedStroke = observed;
        _pendingForNext = false;
      } else {
        if (_gradeStroke(next, observed)) {
          _creditCurrent(hits);
          _stepCarryoverPitches.addAll(matched);
        }
        notifyListeners();
      }
    });
    return true;
  }

  void _resetWrongStreak() {
    _wrongStreakPitch = null;
    _wrongStreakCount = 0;
  }

  void _checkWrongPitch(double? midi, double confidence, _PitchFrame frame) {
    if (midi == null ||
        !midi.isFinite ||
        !confidence.isFinite ||
        confidence < .80 ||
        (midi - midi.round()).abs() > .45) {
      _resetWrongStreak();
      return;
    }
    final pitch = midi.round();
    final isAttack = frame.globalAttack || _hasPitchAttack(pitch, frame);
    final ignoreOctave = _wholeChord(current) && current.notes.length >= 3;
    final isTarget = current.notes.any(
      (n) =>
          n.midi == pitch ||
          ((ignoreOctave || frame.candidates.containsKey(n.midi)) &&
              n.midi % 12 == pitch % 12),
    );
    if (isTarget ||
        _isSharedSubharmonic(pitch, frame) ||
        (_stepCarryoverPitches.contains(pitch) && !isAttack)) {
      _resetWrongStreak();
      return;
    }

    if (_wrongStreakPitch == pitch) {
      _wrongStreakCount++;
    } else {
      _wrongStreakPitch = pitch;
      _wrongStreakCount = 1;
    }
    final neededFrames = frame.polyphonic ? 4 : 2;
    if (_wrongStreakCount >= neededFrames &&
        (!frame.polyphonic || isAttack) &&
        pitch != _lastWrong) {
      _lastWrong = pitch;
      _globalAttackAt = null;
      missedStroke = null;
      mistakes++;
      _loopPassMistakes++;
      feedback = 'Попробуйте ещё раз';
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _clearStrum();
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
