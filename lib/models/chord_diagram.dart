import 'dart:math' as math;

import 'tab_score.dart';

class ChordVoicing {
  const ChordVoicing({
    required this.name,
    required this.frets,
    required this.midiNotes,
    this.tuning = standardGuitarTuning,
    this.occurrences = 1,
    this.eventIndices = const [],
    this.variantLabel,
    this.englishVariantLabel,
  });

  /// Display name such as `Am`, `Em`, `C`, `G`, `B7`, `D5`.
  final String name;

  /// Six entries ordered from 6th string (lowest, index 0) to 1st string
  /// (highest, index 5). `-1` means muted (`×`), `0` means open (`○`).
  final List<int> frets;

  /// Audition pitches from lowest to highest.
  final List<int> midiNotes;

  /// Six-string tuning ordered from 1st string (index 0) to 6th string (index 5).
  final List<int> tuning;

  /// Number of events/measures in the score where this chord appears.
  final int occurrences;

  /// Ordered event indices in `TabScore.events` where this chord occurs.
  final List<int> eventIndices;

  /// Optional human-readable position description (used in Chord Catalog).
  final String? variantLabel;
  final String? englishVariantLabel;

  int get baseFret {
    final positive = frets.where((f) => f > 0).toList();
    if (positive.isEmpty) return 1;
    final maxFret = positive.reduce(math.max);
    final minFret = positive.reduce(math.min);
    return maxFret <= 4 ? 1 : minFret;
  }

  int get fretSpanRows {
    final positive = frets.where((f) => f > 0).toList();
    if (positive.isEmpty) return 4;
    final maxFret = positive.reduce(math.max);
    return math.max(4, (maxFret - baseFret + 1).clamp(4, 6));
  }

  /// Detects a barre chord span `(fret, fromStringIndex, toStringIndex)` where
  /// string indices run `0` (6th string) .. `5` (1st string).
  ({int fret, int startString, int endString})? get barreSpan {
    final positive = frets.where((f) => f > 0).toList();
    if (positive.length < 3) return null;
    final minFret = positive.reduce(math.min);
    final matching = <int>[];
    for (var i = 0; i < frets.length; i++) {
      if (frets[i] == minFret) matching.add(i);
    }
    if (matching.length < 2) return null;
    final first = matching.first;
    final last = matching.last;
    if (last - first < 2) return null;
    for (var i = first; i <= last; i++) {
      if (frets[i] < minFret) return null;
    }
    return (fret: minFret, startString: first, endString: last);
  }

  /// Physical per-string notes ordered from lowest string (6) to highest (1).
  List<TabNote> get voicedNotes {
    final resolvedTuning = tuning.length == 6 ? tuning : standardGuitarTuning;
    final result = <TabNote>[];
    for (var i = 0; i < 6 && i < frets.length; i++) {
      final fret = frets[i];
      if (fret < 0) continue;
      final guitarString = 6 - i;
      final openMidi = resolvedTuning[guitarString - 1];
      result.add(
        TabNote(string: guitarString, fret: fret, midi: openMidi + fret),
      );
    }
    return result;
  }

  /// Screen-reader description of the 6-string fingering, base fret, and barre.
  String describeAccessibility({bool english = false}) {
    final resolvedTuning = tuning.length == 6 ? tuning : standardGuitarTuning;
    final parts = <String>[
      english ? 'Chord fingering for $name' : 'Аппликатура аккорда $name',
    ];
    final position = english ? englishVariantLabel : variantLabel;
    if (position != null && position.isNotEmpty) {
      parts.add(position);
    }
    if (baseFret > 1) {
      parts.add(
        english ? 'starting at fret $baseFret' : 'позиция с $baseFret-го лада',
      );
    }
    final barre = barreSpan;
    if (barre != null) {
      final fromStr = 6 - barre.startString;
      final toStr = 6 - barre.endString;
      parts.add(
        english
            ? 'barre at fret ${barre.fret} from string $fromStr to string $toStr'
            : 'баррэ на ${barre.fret}-м ладу со струны $fromStr до $toStr',
      );
    }
    final stringDescs = <String>[];
    for (var i = 0; i < 6 && i < frets.length; i++) {
      final guitarString = 6 - i;
      final fret = frets[i];
      if (fret < 0) {
        stringDescs.add(
          english
              ? 'string $guitarString muted'
              : '$guitarString-я струна заглушена',
        );
      } else if (fret == 0) {
        final note = midiNoteName(resolvedTuning[guitarString - 1]);
        stringDescs.add(
          english
              ? 'string $guitarString open ($note)'
              : '$guitarString-я открытая ($note)',
        );
      } else {
        final note = midiNoteName(resolvedTuning[guitarString - 1] + fret);
        stringDescs.add(
          english
              ? 'string $guitarString fret $fret ($note)'
              : '$guitarString-я лад $fret ($note)',
        );
      }
    }
    return '${parts.join(', ')}. ${stringDescs.join('; ')}.';
  }

  /// 1-based index into [eventIndices] if [currentEventIndex] sits on this chord.
  int? activeOccurrenceNumber(int currentEventIndex) {
    final pos = eventIndices.indexOf(currentEventIndex);
    return pos >= 0 ? pos + 1 : null;
  }

  int? nextOccurrenceAfter(int currentEventIndex) {
    if (eventIndices.isEmpty) return null;
    for (final idx in eventIndices) {
      if (idx > currentEventIndex) return idx;
    }
    return eventIndices.first;
  }

  int? previousOccurrenceBefore(int currentEventIndex) {
    if (eventIndices.isEmpty) return null;
    for (var i = eventIndices.length - 1; i >= 0; i--) {
      if (eventIndices[i] < currentEventIndex) return eventIndices[i];
    }
    return eventIndices.last;
  }

  ChordVoicing withAddedOccurrence([int? eventIndex]) {
    final nextIndices = eventIndex == null
        ? eventIndices
        : (<int>{...eventIndices, eventIndex}.toList()..sort());
    return ChordVoicing(
      name: name,
      frets: frets,
      midiNotes: midiNotes,
      tuning: tuning,
      occurrences:
          eventIndex != null && nextIndices.length == eventIndices.length
          ? occurrences
          : occurrences + 1,
      eventIndices: nextIndices,
      variantLabel: variantLabel,
      englishVariantLabel: englishVariantLabel,
    );
  }
}

class ChordAnalyzer {
  static const _standardVoicings = <String, List<int>>{
    'C': [-1, 3, 2, 0, 1, 0],
    'Cmaj7': [-1, 3, 2, 0, 0, 0],
    'C7': [-1, 3, 2, 3, 1, 0],
    'D': [-1, -1, 0, 2, 3, 2],
    'Dm': [-1, -1, 0, 2, 3, 1],
    'D7': [-1, -1, 0, 2, 1, 2],
    'Dm7': [-1, -1, 0, 2, 1, 1],
    'E': [0, 2, 2, 1, 0, 0],
    'Em': [0, 2, 2, 0, 0, 0],
    'E7': [0, 2, 0, 1, 0, 0],
    'Em7': [0, 2, 2, 0, 3, 0],
    'F': [1, 3, 3, 2, 1, 1],
    'Fm': [1, 3, 3, 1, 1, 1],
    'F#m': [2, 4, 4, 2, 2, 2],
    'G': [3, 2, 0, 0, 0, 3],
    'G7': [3, 2, 0, 0, 0, 1],
    'A': [-1, 0, 2, 2, 2, 0],
    'Am': [-1, 0, 2, 2, 1, 0],
    'A7': [-1, 0, 2, 0, 2, 0],
    'Am7': [-1, 0, 2, 0, 1, 0],
    'B7': [-1, 2, 1, 2, 0, 2],
    'Bm': [-1, 2, 4, 4, 3, 2],
  };

  static const _standardOpenMidi = <int>[40, 45, 50, 55, 59, 64];

  static const _pitchClassNames = <String>[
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
    'B♭',
    'B',
  ];

  static const _templates = <({String suffix, Set<int> intervals, int bonus})>[
    (suffix: '', intervals: {0, 4, 7}, bonus: 6),
    (suffix: 'm', intervals: {0, 3, 7}, bonus: 6),
    (suffix: '7', intervals: {0, 4, 7, 10}, bonus: 5),
    (suffix: '7', intervals: {0, 4, 10}, bonus: 3),
    (suffix: 'm7', intervals: {0, 3, 7, 10}, bonus: 5),
    (suffix: 'm7', intervals: {0, 3, 10}, bonus: 3),
    (suffix: 'maj7', intervals: {0, 4, 7, 11}, bonus: 5),
    (suffix: 'sus4', intervals: {0, 5, 7}, bonus: 4),
    (suffix: 'sus2', intervals: {0, 2, 7}, bonus: 4),
    (suffix: 'add9', intervals: {0, 2, 4, 7}, bonus: 4),
    (suffix: 'dim', intervals: {0, 3, 6}, bonus: 3),
    (suffix: '5', intervals: {0, 7}, bonus: 4),
  ];

  /// Recognizes the chord name for a simultaneous or arpeggiated set of notes.
  static String? inferChordName(List<TabNote> notes) {
    if (notes.length < 2) return null;
    final sorted = [...notes]..sort((a, b) => a.midi.compareTo(b.midi));
    final pitchClasses = sorted.map((n) => n.midi % 12).toSet();
    if (pitchClasses.length < 2) return null;

    final bassPc = sorted.first.midi % 12;
    String? bestName;
    var bestScore = -999;

    for (final root in pitchClasses) {
      final rel = {for (final pc in pitchClasses) (pc - root + 12) % 12};
      for (final tpl in _templates) {
        if (tpl.intervals.length == 2 && pitchClasses.length > 2) continue;
        final matched = rel.intersection(tpl.intervals).length;
        final extra = rel.difference(tpl.intervals).length;
        final missing = tpl.intervals.difference(rel).length;
        if (missing > 0) continue;
        var score = matched * 10 - extra * 6 + tpl.bonus;
        if (root == bassPc) score += 8;
        if (score > bestScore) {
          bestScore = score;
          final rootName = _pitchClassNames[root];
          bestName = root == bassPc || tpl.suffix == '5'
              ? '$rootName${tpl.suffix}'
              : '$rootName${tpl.suffix}/${_pitchClassNames[bassPc]}';
        }
      }
    }
    return bestName;
  }

  static bool _isStrum(TabEvent event) =>
      event.stroke != StrokeKind.arpeggio &&
      (event.notes.length >= 3 ||
          (event.notes.length == 2 &&
              (event.notes.first.string - event.notes.last.string).abs() < 3));

  /// Detect the hand's subdivision from chord onsets within one bar.
  /// A single syncopation, triplets or a run of melody notes are insufficient
  /// evidence to change the offbeat eighths from upstrokes to downstrokes.
  static bool _usesSixteenths(List<TabEvent> events, int start) {
    final bar = events[start].measure;
    int? previous;
    final offbeats = <int>{};
    for (var i = start; i < events.length && events[i].measure == bar; i++) {
      final event = events[i];
      if (!_isStrum(event)) continue;
      final position = event.beat * 4;
      if (!position.isFinite) return false;
      final slot = position.round();
      // Allow small MIDI timing deviations (up to 1/6 of a sixteenth).
      if ((position - slot).abs() > 1 / 6) return false;
      if (previous != null && slot == previous + 1) {
        // Two adjacent gaps around one upstroke count as one piece of evidence.
        offbeats.add(slot.isOdd ? slot : previous);
      }
      previous = slot;
    }
    return offbeats.length >= 2;
  }

  /// Adds inferred `chordName` and right-hand `stroke` (`↓` / `↑` / `⌇`)
  /// to events that do not already carry explicit annotations.
  static List<TabEvent> enrichEvents(
    List<TabEvent> events, {
    int beatsPerBar = 4,
    int beatUnit = 4,
  }) {
    if (events.isEmpty) return events;
    final beatScale = 4.0 / (beatUnit > 0 ? beatUnit : 4);
    final result = <TabEvent>[];
    String? activeChordInBar;
    int? activeBar;
    var sixteenths = false;

    for (var i = 0; i < events.length; i++) {
      final e = events[i];
      if (e.measure != activeBar) {
        activeBar = e.measure;
        activeChordInBar = null;
        sixteenths =
            beatUnit == 4 &&
            beatsPerBar >= 2 &&
            beatsPerBar <= 4 &&
            _usesSixteenths(events, i);
      }

      final explicitChord = e.chordName?.trim();
      var chord = (explicitChord != null && explicitChord.isNotEmpty)
          ? explicitChord
          : null;
      if (chord == null && e.notes.length >= 2) {
        // Prefer 3+ note full chords, or power chords (root+fifth) on 2 strings.
        final candidate = inferChordName(e.notes);
        if (candidate != null &&
            (e.notes.length >= 3 || candidate.endsWith('5'))) {
          // Avoid splitting an active triad/seventh bar into a bare 5th voicing
          // when an octave-doubled bass strum omits the third.
          if (candidate.endsWith('5') &&
              activeChordInBar != null &&
              !activeChordInBar.endsWith('5') &&
              activeChordInBar.startsWith(
                candidate.substring(0, candidate.length - 1),
              )) {
            chord = activeChordInBar;
          } else {
            chord = candidate;
          }
        }
      }
      if (chord != null) {
        activeChordInBar = chord;
      }

      var stroke = e.stroke;
      var suggested = e.suggestedStroke;
      if (stroke == StrokeKind.none && e.notes.isNotEmpty) {
        suggested = true;
        final beatUnits = e.beat / beatScale;
        final frac = (beatUnits - beatUnits.roundToDouble()).abs();
        final onMainPulse = frac < 0.12;
        if (_isStrum(e)) {
          // Keep the hand moving through rests instead of alternating by index.
          final down = sixteenths ? (e.beat * 4).round().isEven : onMainPulse;
          stroke = down ? StrokeKind.down : StrokeKind.up;
        } else if (e.notes.length == 2) {
          stroke = StrokeKind.arpeggio;
        } else {
          // Single-note picking / arpeggio: show subtle alternate or string-travel direction.
          final prev = i > 0 ? events[i - 1] : null;
          if (prev != null &&
              prev.notes.length == 1 &&
              prev.measure == e.measure &&
              prev.notes.single.string != e.notes.single.string) {
            // String 6 -> 1 is physically downward toward the floor (↓).
            stroke = e.notes.single.string < prev.notes.single.string
                ? StrokeKind.down
                : StrokeKind.up;
          } else {
            stroke = onMainPulse ? StrokeKind.down : StrokeKind.up;
          }
        }
      }

      result.add(
        e.copyWith(
          stroke: stroke,
          suggestedStroke: suggested,
          chordName: chord,
        ),
      );
    }
    return result;
  }

  static List<TabEvent>? _cachedEvents;
  static List<int>? _cachedTuning;
  static List<ChordVoicing>? _cachedChords;

  /// Extracts all unique chord diagrams used in [score] (both strummed chords
  /// and broken-chord arpeggio measures).
  static List<ChordVoicing> extractChords(TabScore score) {
    if (identical(_cachedEvents, score.events) &&
        identical(_cachedTuning, score.tuning) &&
        _cachedChords != null) {
      return _cachedChords!;
    }
    final byName = <String, ChordVoicing>{};
    final scoreTuning = score.tuning.length == 6
        ? score.tuning
        : standardGuitarTuning;

    void recordNotes(
      List<TabNote> notes, {
      String? explicitName,
      required int eventIndex,
    }) {
      if (notes.length < 2) return;
      // Keep one fret per string (prefer first note on a string in a bar).
      final perString = <int, TabNote>{};
      for (final n in notes) {
        if (n.string < 1 || n.string > 6) continue;
        perString.putIfAbsent(n.string, () => n);
      }
      if (perString.length < 2) return;
      final cleanNotes = perString.values.toList();
      final name = (explicitName != null && explicitName.trim().isNotEmpty)
          ? explicitName.trim()
          : inferChordName(cleanNotes);
      if (name == null) return;
      if (cleanNotes.length == 2 &&
          !name.endsWith('5') &&
          explicitName == null) {
        return;
      }

      final frets = List<int>.filled(6, -1);
      for (final entry in perString.entries) {
        // entry.key: 6 (lowest) -> index 0; 1 (highest) -> index 5
        frets[6 - entry.key] = entry.value.fret;
      }
      final midis = cleanNotes.map((n) => n.midi).toSet().toList()..sort();

      final prev = byName[name];
      if (prev == null) {
        byName[name] = ChordVoicing(
          name: name,
          frets: frets,
          midiNotes: midis,
          tuning: scoreTuning,
          occurrences: 1,
          eventIndices: [eventIndex],
        );
      } else {
        // Prefer voicings with more strings populated for the diagram.
        final prevStrings = prev.frets.where((f) => f >= 0).length;
        final nextStrings = frets.where((f) => f >= 0).length;
        final mergedIndices = <int>{...prev.eventIndices, eventIndex}.toList()
          ..sort();
        byName[name] = ChordVoicing(
          name: name,
          frets: nextStrings > prevStrings ? frets : prev.frets,
          midiNotes: nextStrings > prevStrings ? midis : prev.midiNotes,
          tuning: scoreTuning,
          occurrences: mergedIndices.length,
          eventIndices: mergedIndices,
        );
      }
    }

    // 1. Direct strummed chords on events
    for (var i = 0; i < score.events.length; i++) {
      final e = score.events[i];
      if (e.notes.length >= 2) {
        recordNotes(e.notes, explicitName: e.chordName, eventIndex: i);
      }
    }

    // 2. Broken-chord / arpeggio harmony per measure (when a bar has single-note arpeggios across >= 3 strings)
    final byMeasure = <int, List<({int index, TabEvent event})>>{};
    for (var i = 0; i < score.events.length; i++) {
      final e = score.events[i];
      if (e.notes.isNotEmpty) {
        byMeasure.putIfAbsent(e.measure, () => []).add((index: i, event: e));
      }
    }
    for (final barEntries in byMeasure.values) {
      if (barEntries.any((entry) => entry.event.notes.length >= 3)) continue;
      final distinctStrings = <int, TabNote>{};
      var stringConflict = false;
      for (final entry in barEntries) {
        for (final n in entry.event.notes) {
          final prev = distinctStrings[n.string];
          if (prev != null && prev.fret != n.fret) {
            stringConflict = true;
          } else {
            distinctStrings[n.string] = n;
          }
        }
      }
      if (!stringConflict && distinctStrings.length >= 3) {
        recordNotes(
          distinctStrings.values.toList(),
          eventIndex: barEntries.first.index,
        );
      }
    }

    // 3. Explicit chord symbols on single-note / lead-sheet events using standard guitar voicings
    for (var evIdx = 0; evIdx < score.events.length; evIdx++) {
      final e = score.events[evIdx];
      if (e.notes.length >= 2) continue;
      final raw = e.chordName?.trim();
      if (raw == null || raw.isEmpty) continue;
      final clean = raw.split('/').first.trim();
      final frets = _standardVoicings[raw] ?? _standardVoicings[clean];
      if (frets == null) continue;
      final key = _standardVoicings.containsKey(raw) ? raw : clean;
      final existing = byName[key];
      if (existing == null) {
        final midis = <int>[];
        for (var s = 0; s < 6; s++) {
          if (frets[s] >= 0) midis.add(_standardOpenMidi[s] + frets[s]);
        }
        byName[key] = ChordVoicing(
          name: key,
          frets: frets,
          midiNotes: midis,
          occurrences: 1,
          eventIndices: [evIdx],
        );
      } else {
        byName[key] = existing.withAddedOccurrence(evIdx);
      }
    }

    final extracted = List<ChordVoicing>.unmodifiable(byName.values);
    _cachedEvents = score.events;
    _cachedTuning = score.tuning;
    _cachedChords = extracted;
    return extracted;
  }
}
