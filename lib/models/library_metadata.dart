import 'tab_score.dart';

class ScorePracticeSettings {
  const ScorePracticeSettings({
    this.tempo,
    this.beatsPerBar,
    this.beatUnit,
    this.loop = false,
    this.loopStart = 0,
    this.loopEnd,
    this.trackIndex = 0,
    this.speedTrainer = false,
    this.speedTrainerStartTempo,
    this.speedTrainerTargetTempo,
    this.speedTrainerStep = 5,
  });

  final double? tempo;
  final int? beatsPerBar;
  final int? beatUnit;
  final bool loop;
  final int loopStart;
  final int? loopEnd;
  final int trackIndex;
  final bool speedTrainer;
  final double? speedTrainerStartTempo;
  final double? speedTrainerTargetTempo;
  final int speedTrainerStep;

  bool get isDefault =>
      tempo == null &&
      beatsPerBar == null &&
      beatUnit == null &&
      !loop &&
      loopStart == 0 &&
      loopEnd == null &&
      trackIndex == 0 &&
      !speedTrainer &&
      speedTrainerStartTempo == null &&
      speedTrainerTargetTempo == null &&
      speedTrainerStep == 5;

  ScorePracticeSettings copyWith({
    double? tempo,
    bool clearTempo = false,
    int? beatsPerBar,
    bool clearBeatsPerBar = false,
    int? beatUnit,
    bool clearBeatUnit = false,
    bool? loop,
    int? loopStart,
    int? loopEnd,
    bool clearLoopEnd = false,
    int? trackIndex,
    bool? speedTrainer,
    double? speedTrainerStartTempo,
    bool clearSpeedTrainerStartTempo = false,
    double? speedTrainerTargetTempo,
    bool clearSpeedTrainerTargetTempo = false,
    int? speedTrainerStep,
  }) => ScorePracticeSettings(
    tempo: clearTempo ? null : (tempo ?? this.tempo),
    beatsPerBar: clearBeatsPerBar ? null : (beatsPerBar ?? this.beatsPerBar),
    beatUnit: clearBeatUnit ? null : (beatUnit ?? this.beatUnit),
    loop: loop ?? this.loop,
    loopStart: loopStart ?? this.loopStart,
    loopEnd: clearLoopEnd ? null : (loopEnd ?? this.loopEnd),
    trackIndex: trackIndex ?? this.trackIndex,
    speedTrainer: speedTrainer ?? this.speedTrainer,
    speedTrainerStartTempo: clearSpeedTrainerStartTempo
        ? null
        : (speedTrainerStartTempo ?? this.speedTrainerStartTempo),
    speedTrainerTargetTempo: clearSpeedTrainerTargetTempo
        ? null
        : (speedTrainerTargetTempo ?? this.speedTrainerTargetTempo),
    speedTrainerStep: speedTrainerStep ?? this.speedTrainerStep,
  );

  Map<String, dynamic> toJson() => {
    if (tempo != null) 'tempo': tempo,
    if (beatsPerBar != null) 'beatsPerBar': beatsPerBar,
    if (beatUnit != null) 'beatUnit': beatUnit,
    if (loop) 'loop': loop,
    if (loopStart != 0) 'loopStart': loopStart,
    if (loopEnd != null) 'loopEnd': loopEnd,
    if (trackIndex != 0) 'trackIndex': trackIndex,
    if (speedTrainer) 'speedTrainer': speedTrainer,
    if (speedTrainerStartTempo != null)
      'speedTrainerStartTempo': speedTrainerStartTempo,
    if (speedTrainerTargetTempo != null)
      'speedTrainerTargetTempo': speedTrainerTargetTempo,
    if (speedTrainerStep != 5) 'speedTrainerStep': speedTrainerStep,
  };

  factory ScorePracticeSettings.fromJson(Map<dynamic, dynamic> raw) {
    double? numVal(Object? v) =>
        v is num && v.toDouble().isFinite ? v.toDouble() : null;
    int? intVal(Object? v) =>
        v is num && v.toDouble().isFinite ? v.toInt() : null;
    return ScorePracticeSettings(
      tempo: numVal(raw['tempo']),
      beatsPerBar: intVal(raw['beatsPerBar']),
      beatUnit: intVal(raw['beatUnit']),
      loop: raw['loop'] == true,
      loopStart: intVal(raw['loopStart']) ?? 0,
      loopEnd: intVal(raw['loopEnd']),
      trackIndex: intVal(raw['trackIndex']) ?? 0,
      speedTrainer: raw['speedTrainer'] == true,
      speedTrainerStartTempo: numVal(raw['speedTrainerStartTempo']),
      speedTrainerTargetTempo: numVal(raw['speedTrainerTargetTempo']),
      speedTrainerStep: (intVal(raw['speedTrainerStep']) ?? 5).clamp(1, 30),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ScorePracticeSettings &&
          tempo == other.tempo &&
          beatsPerBar == other.beatsPerBar &&
          beatUnit == other.beatUnit &&
          loop == other.loop &&
          loopStart == other.loopStart &&
          loopEnd == other.loopEnd &&
          trackIndex == other.trackIndex &&
          speedTrainer == other.speedTrainer &&
          speedTrainerStartTempo == other.speedTrainerStartTempo &&
          speedTrainerTargetTempo == other.speedTrainerTargetTempo &&
          speedTrainerStep == other.speedTrainerStep;

  @override
  int get hashCode => Object.hash(
    tempo,
    beatsPerBar,
    beatUnit,
    loop,
    loopStart,
    loopEnd,
    trackIndex,
    speedTrainer,
    speedTrainerStartTempo,
    speedTrainerTargetTempo,
    speedTrainerStep,
  );
}

/// Display names, removals, and per-piece practice settings belong to the
/// library, never to source tab files. A removed score can be restored without
/// reimporting or rewriting its file.
class LibraryMetadata {
  LibraryMetadata({
    Map<String, String>? titles,
    Set<String>? hiddenIds,
    Map<String, ScorePracticeSettings>? scoreSettings,
  }) : titles = Map.of(titles ?? const {}),
       hiddenIds = Set.of(hiddenIds ?? const {}),
       scoreSettings = Map.of(scoreSettings ?? const {});

  final Map<String, String> titles;
  final Set<String> hiddenIds;
  final Map<String, ScorePracticeSettings> scoreSettings;

  factory LibraryMetadata.fromPreferences(Map<String, dynamic> preferences) {
    final titles = <String, String>{};
    final rawTitles = preferences['libraryTitles'];
    if (rawTitles is Map<dynamic, dynamic>) {
      for (final entry in rawTitles.entries) {
        if (entry.key is String && entry.value is String) {
          final title = (entry.value as String).trim();
          if (title.isNotEmpty) titles[entry.key as String] = title;
        }
      }
    }
    final parsedSettings = <String, ScorePracticeSettings>{};
    final rawSettings = preferences['scoreSettings'];
    if (rawSettings is Map<dynamic, dynamic>) {
      for (final entry in rawSettings.entries) {
        if (entry.key is String && entry.value is Map<dynamic, dynamic>) {
          final value = ScorePracticeSettings.fromJson(
            entry.value as Map<dynamic, dynamic>,
          );
          if (!value.isDefault) parsedSettings[entry.key as String] = value;
        }
      }
    }
    final hidden = preferences['hiddenScores'];
    return LibraryMetadata(
      titles: titles,
      hiddenIds: hidden is List<dynamic>
          ? hidden.whereType<String>().toSet()
          : {},
      scoreSettings: parsedSettings,
    );
  }

  Map<String, dynamic> toPreferences() => {
    'libraryTitles': Map<String, String>.of(titles),
    'hiddenScores': hiddenIds.toList()..sort(),
    if (scoreSettings.isNotEmpty)
      'scoreSettings': {
        for (final entry in scoreSettings.entries)
          if (!entry.value.isDefault) entry.key: entry.value.toJson(),
      },
  };

  String titleFor(TabScore score) => titles[score.id] ?? score.title;
  bool isHidden(String id) => hiddenIds.contains(id);
  ScorePracticeSettings settingsFor(String id) =>
      scoreSettings[id] ?? const ScorePracticeSettings();

  void saveScoreSettings(String id, ScorePracticeSettings settings) {
    if (settings.isDefault) {
      scoreSettings.remove(id);
    } else {
      scoreSettings[id] = settings;
    }
  }

  void selectTrack(String id, int trackIndex) {
    final current = settingsFor(id);
    if (current.trackIndex == trackIndex) return;
    saveScoreSettings(
      id,
      current.copyWith(
        trackIndex: trackIndex,
        loop: false,
        loopStart: 0,
        clearLoopEnd: true,
      ),
    );
  }

  void rename(String id, String title) {
    final clean = title.trim();
    if (clean.isEmpty) return;
    titles[id] = clean;
  }

  void hide(String id) => hiddenIds.add(id);
  void restore(String id) => hiddenIds.remove(id);

  TabScore displayScore(TabScore score) {
    final saved = settingsFor(score.id);
    var resolved = score.hasMultipleTracks
        ? score.withTrack(saved.trackIndex)
        : score;
    final title = titleFor(resolved);
    final nextBeats = saved.beatsPerBar ?? resolved.beatsPerBar;
    final nextUnit = saved.beatUnit ?? resolved.beatUnit;
    if (title == resolved.title &&
        nextBeats == resolved.beatsPerBar &&
        nextUnit == resolved.beatUnit) {
      return resolved;
    }
    return resolved.copyWith(
      title: title,
      beatsPerBar: nextBeats,
      beatUnit: nextUnit,
    );
  }
}
