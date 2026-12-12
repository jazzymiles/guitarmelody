import 'dart:math' as math;

const standardGuitarTuning = <int>[64, 59, 55, 50, 45, 40];

String midiNoteName(int midi) {
  const names = [
    'C',
    'C♯',
    'D',
    'D♯',
    'E',
    'F',
    'F♯',
    'G',
    'G♯',
    'A',
    'A♯',
    'B',
  ];
  return '${names[midi % 12]}${midi ~/ 12 - 1}';
}

class TabNote {
  const TabNote({required this.string, required this.fret, required this.midi});
  final int string;
  final int fret;
  final int midi;
  String get name => midiNoteName(midi);
  Map<String, dynamic> toJson() => {
    'string': string,
    'fret': fret,
    'midi': midi,
  };
  factory TabNote.fromJson(Map<String, dynamic> json) => TabNote(
    string: (json['string'] as num).toInt(),
    fret: (json['fret'] as num).toInt(),
    midi: (json['midi'] as num).toInt(),
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is TabNote &&
          string == other.string &&
          fret == other.fret &&
          midi == other.midi;

  @override
  int get hashCode => Object.hash(string, fret, midi);
}

enum StrokeKind { none, down, up, arpeggio }

class TabEvent {
  const TabEvent({
    required this.beat,
    required this.duration,
    required this.measure,
    required this.notes,
    this.stroke = StrokeKind.none,
    this.suggestedStroke = false,
    this.chordName,
  });
  final double beat;
  final double duration;
  final int measure;
  final List<TabNote> notes;
  final StrokeKind stroke;
  final bool suggestedStroke;
  final String? chordName;

  bool isNoteMatched(
    int noteIndex, {
    required Set<int> matchedMidis,
    Set<int>? matchedIndices,
  }) {
    if (noteIndex < 0 || noteIndex >= notes.length) return false;
    if (matchedIndices != null && matchedIndices.isNotEmpty) {
      return matchedIndices.contains(noteIndex);
    }
    return matchedMidis.contains(notes[noteIndex].midi);
  }

  TabEvent copyWith({
    double? beat,
    double? duration,
    int? measure,
    List<TabNote>? notes,
    StrokeKind? stroke,
    bool? suggestedStroke,
    String? chordName,
    bool clearChordName = false,
  }) => TabEvent(
    beat: beat ?? this.beat,
    duration: duration ?? this.duration,
    measure: measure ?? this.measure,
    notes: notes ?? this.notes,
    stroke: stroke ?? this.stroke,
    suggestedStroke: suggestedStroke ?? this.suggestedStroke,
    chordName: clearChordName ? null : (chordName ?? this.chordName),
  );

  Map<String, dynamic> toJson() => {
    'beat': beat,
    'duration': duration,
    'measure': measure,
    'notes': notes.map((n) => n.toJson()).toList(),
    if (stroke != StrokeKind.none) 'stroke': stroke.name,
    if (stroke != StrokeKind.none && suggestedStroke) 'suggestedStroke': true,
    if (chordName != null && chordName!.isNotEmpty) 'chordName': chordName,
  };
  factory TabEvent.fromJson(Map<String, dynamic> json) {
    final rawStroke = json['stroke'] as String?;
    final parsedStroke = StrokeKind.values.firstWhere(
      (v) => v.name == rawStroke,
      orElse: () => StrokeKind.none,
    );
    return TabEvent(
      beat: (json['beat'] as num).toDouble(),
      duration: (json['duration'] as num).toDouble(),
      measure: (json['measure'] as num).toInt(),
      notes: (json['notes'] as List<dynamic>)
          .map(
            (n) => TabNote.fromJson(
              Map<String, dynamic>.from(n as Map<dynamic, dynamic>),
            ),
          )
          .toList(),
      stroke: parsedStroke,
      suggestedStroke: json['suggestedStroke'] == true,
      chordName: json['chordName'] as String?,
    );
  }
}

class TabTrack {
  const TabTrack({
    required this.id,
    required this.name,
    this.hasGeneratedName = false,
    this.tuning = standardGuitarTuning,
    required this.events,
    this.warnings = const [],
  });

  final String id;
  final String name;

  /// Only localize fallback labels. A file can contain an identical name.
  final bool hasGeneratedName;
  final List<int> tuning;
  final List<TabEvent> events;
  final List<String> warnings;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    if (hasGeneratedName) 'hasGeneratedName': true,
    'tuning': tuning,
    'events': events.map((e) => e.toJson()).toList(),
    'warnings': warnings,
  };

  factory TabTrack.fromJson(Map<String, dynamic> json) => TabTrack(
    id: json['id'] as String? ?? 'track-0',
    name: json['name'] as String? ?? 'Партия',
    hasGeneratedName: json['name'] == null || json['hasGeneratedName'] == true,
    tuning: (json['tuning'] as List<dynamic>? ?? standardGuitarTuning)
        .map((n) => (n as num).toInt())
        .toList(),
    events: (json['events'] as List<dynamic>)
        .map(
          (e) => TabEvent.fromJson(
            Map<String, dynamic>.from(e as Map<dynamic, dynamic>),
          ),
        )
        .toList(),
    warnings: (json['warnings'] as List<dynamic>? ?? const <dynamic>[])
        .cast<String>(),
  );
}

class TabScore {
  const TabScore({
    required this.id,
    required this.title,
    required this.artist,
    this.hasGeneratedArtist = false,
    required this.source,
    required this.bpm,
    this.beatsPerBar = 4,
    this.beatUnit = 4,
    this.tuning = standardGuitarTuning,
    required this.events,
    this.warnings = const [],
    this.tracks = const [],
    this.selectedTrackIndex = 0,
  });
  final String id;
  final String title;
  final String artist;
  final bool hasGeneratedArtist;
  final String source;
  final int bpm;
  final int beatsPerBar;
  final int beatUnit;
  final List<int> tuning;
  final List<TabEvent> events;
  final List<String> warnings;
  final List<TabTrack> tracks;
  final int selectedTrackIndex;

  bool get hasMultipleTracks => tracks.length > 1;
  TabTrack? get activeTrack => tracks.isEmpty
      ? null
      : tracks[selectedTrackIndex.clamp(0, tracks.length - 1)];
  double get beatScale => 4.0 / (beatUnit > 0 ? beatUnit : 4);
  double get measureQuarterBeats => beatsPerBar * beatScale;
  double get totalBeats =>
      events.fold(0.0, (v, e) => math.max(v, e.beat + e.duration));
  int get measureCount => events.fold(0, (v, e) => math.max(v, e.measure));

  TabScore copyWith({
    String? id,
    String? title,
    String? artist,
    String? source,
    int? bpm,
    int? beatsPerBar,
    int? beatUnit,
    List<int>? tuning,
    List<TabEvent>? events,
    List<String>? warnings,
    List<TabTrack>? tracks,
    int? selectedTrackIndex,
  }) => TabScore(
    id: id ?? this.id,
    title: title ?? this.title,
    artist: artist ?? this.artist,
    hasGeneratedArtist: artist == null && hasGeneratedArtist,
    source: source ?? this.source,
    bpm: bpm ?? this.bpm,
    beatsPerBar: beatsPerBar ?? this.beatsPerBar,
    beatUnit: beatUnit ?? this.beatUnit,
    tuning: tuning ?? this.tuning,
    events: events ?? this.events,
    warnings: warnings ?? this.warnings,
    tracks: tracks ?? this.tracks,
    selectedTrackIndex: selectedTrackIndex ?? this.selectedTrackIndex,
  );

  TabScore withTrack(int index) {
    if (tracks.isEmpty) return this;
    final clamped = index.clamp(0, tracks.length - 1);
    final track = tracks[clamped];
    return copyWith(
      selectedTrackIndex: clamped,
      tuning: track.tuning,
      events: track.events,
      warnings: track.warnings,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'artist': artist,
    if (hasGeneratedArtist) 'hasGeneratedArtist': true,
    'source': source,
    'bpm': bpm,
    'beatsPerBar': beatsPerBar,
    'beatUnit': beatUnit,
    'tuning': tuning,
    'events': events.map((e) => e.toJson()).toList(),
    'warnings': warnings,
    if (tracks.isNotEmpty) 'tracks': tracks.map((t) => t.toJson()).toList(),
    if (tracks.isNotEmpty) 'selectedTrackIndex': selectedTrackIndex,
  };
  factory TabScore.fromJson(Map<String, dynamic> json) => TabScore(
    id: json['id'] as String,
    title: json['title'] as String,
    artist: json['artist'] as String? ?? '',
    hasGeneratedArtist: json['hasGeneratedArtist'] == true,
    source: json['source'] as String? ?? '',
    bpm: (json['bpm'] as num).toInt(),
    beatsPerBar: (json['beatsPerBar'] as num?)?.toInt() ?? 4,
    beatUnit: (json['beatUnit'] as num?)?.toInt() ?? 4,
    tuning: (json['tuning'] as List<dynamic>? ?? standardGuitarTuning)
        .map((n) => (n as num).toInt())
        .toList(),
    events: (json['events'] as List<dynamic>)
        .map(
          (e) => TabEvent.fromJson(
            Map<String, dynamic>.from(e as Map<dynamic, dynamic>),
          ),
        )
        .toList(),
    warnings: (json['warnings'] as List<dynamic>? ?? const <dynamic>[])
        .cast<String>(),
    tracks: (json['tracks'] as List<dynamic>? ?? const <dynamic>[])
        .map(
          (t) => TabTrack.fromJson(
            Map<String, dynamic>.from(t as Map<dynamic, dynamic>),
          ),
        )
        .toList(),
    selectedTrackIndex: (json['selectedTrackIndex'] as num?)?.toInt() ?? 0,
  );
}

TabScore _exercise(
  String id,
  String title,
  String subtitle,
  List<(int, int)> positions, {
  int bpm = 80,
  double duration = 1,
}) => TabScore(
  id: id,
  title: title,
  artist: subtitle,
  source: 'Упражнение GuitarMelody',
  bpm: bpm,
  events: [
    for (var i = 0; i < positions.length; i++)
      TabEvent(
        beat: i * duration,
        duration: duration,
        measure: (i * duration / 4).floor() + 1,
        notes: [
          TabNote(
            string: positions[i].$1,
            fret: positions[i].$2,
            midi: standardGuitarTuning[positions[i].$1 - 1] + positions[i].$2,
          ),
        ],
      ),
  ],
);

final demoScores = <TabScore>[
  _exercise(
    'open-strings',
    'Знакомство со струнами',
    'Открытые струны · первые шаги',
    [
      (6, 0),
      (5, 0),
      (4, 0),
      (3, 0),
      (2, 0),
      (1, 0),
      (2, 0),
      (3, 0),
      (4, 0),
      (5, 0),
      (6, 0),
      (6, 0),
    ],
    bpm: 72,
  ),
  _exercise(
    'minor-pentatonic',
    'Малая пентатоника',
    'Ля минор · V позиция',
    [
      (6, 5),
      (6, 8),
      (5, 5),
      (5, 7),
      (4, 5),
      (4, 7),
      (3, 5),
      (3, 7),
      (2, 5),
      (2, 8),
      (1, 5),
      (1, 8),
      (1, 5),
      (2, 8),
      (2, 5),
      (3, 7),
      (3, 5),
      (4, 7),
      (4, 5),
      (5, 7),
      (5, 5),
      (6, 8),
      (6, 5),
      (6, 5),
    ],
    bpm: 84,
    duration: .5,
  ),
  _exercise(
    'evening-arpeggio',
    'Вечерний перебор',
    'Ми минор · ровные восьмые',
    [
      (6, 0),
      (3, 0),
      (2, 0),
      (1, 0),
      (2, 0),
      (3, 0),
      (4, 2),
      (3, 0),
      (5, 3),
      (3, 0),
      (2, 1),
      (1, 0),
      (2, 1),
      (3, 0),
      (4, 2),
      (3, 0),
      (5, 0),
      (3, 2),
      (2, 1),
      (1, 0),
      (2, 1),
      (3, 2),
      (4, 2),
      (3, 2),
      (6, 0),
      (3, 0),
      (2, 0),
      (1, 0),
      (2, 0),
      (3, 0),
      (4, 2),
      (6, 0),
    ],
    bpm: 76,
    duration: .5,
  ),
];
