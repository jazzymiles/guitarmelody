import 'dart:math' as math;

import '../models/chord_diagram.dart';
import '../models/tab_score.dart';

class RawTimedNote {
  const RawTimedNote({
    required this.beat,
    required this.duration,
    required this.midi,
    this.measure,
    this.chordName,
  });

  final double beat;
  final double duration;
  final int midi;
  final int? measure;
  final String? chordName;
}

/// Maps abstract MIDI pitches onto ergonomic 6-string guitar positions.
class FretboardMapper {
  static const int maxTimelineMeasures = 50000;
  static const double maxTimelineBeats = 200000.0;

  /// Shift by whole octaves into a range at least one octave wide.
  /// Runtime is independent of the octave or transposition in the source.
  static int fitPitchToRange(int midi, int lowest, int highest) {
    if (midi < lowest) return lowest + (midi % 12 - lowest % 12) % 12;
    if (midi > highest) return highest - (highest % 12 - midi % 12) % 12;
    return midi;
  }

  static ({List<TabEvent> events, List<String> warnings}) mapNotesToTab(
    List<RawTimedNote> rawNotes, {
    required int beatsPerBar,
    required int beatUnit,
    List<int> tuning = standardGuitarTuning,
    int maxEvents = 20000,
  }) {
    final warnings = <String>[];
    if (rawNotes.isEmpty) {
      return (events: const <TabEvent>[], warnings: warnings);
    }

    for (final n in rawNotes) {
      if (!n.beat.isFinite ||
          n.beat < 0 ||
          n.beat > maxTimelineBeats ||
          !n.duration.isFinite ||
          n.duration <= 0) {
        throw const FormatException(
          'Повреждена временная шкала файла (превышен лимит длительности).',
        );
      }
    }

    // Keep the median near the comfortable center of the fretboard.
    final sortedPitches = rawNotes.map((n) => n.midi).toList()..sort();
    final median = sortedPitches[sortedPitches.length ~/ 2];
    final octaveShift = fitPitchToRange(median, 45, 78) - median;
    if (octaveShift != 0) {
      final octaves = (octaveShift / 12).round();
      warnings.add(
        'Партия перенесена на ${octaves.abs()} окт. ${octaves > 0 ? 'вверх' : 'вниз'} под диапазон гитары.',
      );
    }

    final sorted = [...rawNotes]..sort((a, b) => a.beat.compareTo(b.beat));

    // Group simultaneous attacks (within ~1/32 quarter-note = 0.035 beats).
    final groups = <List<RawTimedNote>>[];
    for (final note in sorted) {
      if (groups.isEmpty ||
          (note.beat - groups.last.first.beat).abs() > 0.035) {
        if (groups.length >= maxEvents) {
          throw FormatException(
            'Слишком длинная партия: максимум $maxEvents событий.',
          );
        }
        groups.add([note]);
      } else {
        groups.last.add(note);
      }
    }

    final measureBeats = beatsPerBar * (4.0 / (beatUnit > 0 ? beatUnit : 4));
    var handFret = 2.0;
    var clampedOutOfRange = false;
    var droppedChordVoice = false;
    final events = <TabEvent>[];

    for (final group in groups) {
      final beat = double.parse(group.first.beat.toStringAsFixed(5));
      final duration = group
          .map((n) => n.duration)
          .reduce(math.max)
          .clamp(0.0625, 16.0);
      final measure =
          group.first.measure ?? ((beat / measureBeats + 1e-6).floor() + 1);
      if (measure < 1 || measure > maxTimelineMeasures) {
        throw const FormatException(
          'Слишком большое число тактов в файле (максимум 50 000).',
        );
      }

      // Deduplicate MIDI pitches and sort low -> high (up to 6 strings).
      final uniqueMidis = <int>{};
      String? explicitChord;
      for (final item in group) {
        explicitChord ??= item.chordName;
        final shifted = item.midi + octaveShift;
        final pitch = fitPitchToRange(shifted, tuning.last, tuning.first + 24);
        if (pitch != shifted) clampedOutOfRange = true;
        uniqueMidis.add(pitch);
      }
      var targetMidis = uniqueMidis.toList()..sort();
      if (targetMidis.length > 6) {
        droppedChordVoice = true;
        // Keep bass root + top 5 voices so harmony & melody both survive.
        targetMidis = [
          targetMidis.first,
          ...targetMidis.sublist(targetMidis.length - 5),
        ];
      }

      final assigned = assignChordFingering(targetMidis, tuning, handFret);
      if (assigned.isEmpty) continue;
      if (assigned.length < targetMidis.length) {
        droppedChordVoice = true;
      }

      final fretted = assigned
          .where((n) => n.fret > 0)
          .map((n) => n.fret)
          .toList();
      if (fretted.isNotEmpty) {
        final avgFret = fretted.reduce((a, b) => a + b) / fretted.length;
        handFret = handFret * 0.45 + avgFret * 0.55;
      }

      events.add(
        TabEvent(
          beat: beat,
          duration: duration,
          measure: measure,
          notes: assigned,
          chordName: explicitChord,
        ),
      );
    }

    if (clampedOutOfRange) {
      warnings.add(
        'Отдельные крайние ноты приведены к диапазону шестиструнного грифа.',
      );
    }
    if (droppedChordVoice) {
      warnings.add(
        'В плотных аккордах часть голосов упрощена под физическую аппликатуру шести струн.',
      );
    }
    warnings.add('Аппликатура на грифе подобрана автоматически из высот нот.');

    final enriched = ChordAnalyzer.enrichEvents(
      events,
      beatsPerBar: beatsPerBar,
      beatUnit: beatUnit,
    );
    return (events: enriched, warnings: warnings);
  }

  /// Assigns a sorted list of simultaneous MIDI pitches to distinct strings (1..6),
  /// strictly maximizing the number of placed voices first and minimizing hand cost second.
  static List<TabNote> assignChordFingering(
    List<int> sortedMidis,
    List<int> tuning,
    double handFret, {
    int maxFret = 24,
    int maxSpan = 5,
  }) {
    var bestNotes = <TabNote>[];
    var bestCost = double.infinity;

    void search(
      int idx,
      int usedMask,
      List<TabNote> current,
      int minPosFret,
      int maxPosFret,
      double costSoFar,
    ) {
      final maxAchievable = current.length + (sortedMidis.length - idx);
      // Lexicographic pruning: NEVER prune a branch that can place MORE voices
      // than bestNotes, even if its ergonomic cost is higher!
      if (maxAchievable < bestNotes.length) return;
      if (maxAchievable == bestNotes.length && costSoFar >= bestCost) return;

      if (idx >= sortedMidis.length) {
        if (current.length > bestNotes.length ||
            (current.length == bestNotes.length && costSoFar < bestCost)) {
          bestCost = costSoFar;
          bestNotes = List<TabNote>.of(current);
        }
        return;
      }

      final midi = sortedMidis[idx];
      // Iterate strings from 6 (index 5) to 1 (index 0)
      for (var sIdx = 5; sIdx >= 0; sIdx--) {
        if ((usedMask & (1 << sIdx)) != 0) continue;
        final fret = midi - tuning[sIdx];
        if (fret < 0 || fret > maxFret) continue;

        final nextMin = fret > 0 ? math.min(minPosFret, fret) : minPosFret;
        final nextMax = fret > 0 ? math.max(maxPosFret, fret) : maxPosFret;
        final span = nextMax >= nextMin ? (nextMax - nextMin) : 0;
        if (span > maxSpan) continue;

        final moveCost = fret == 0 ? 0.35 : (fret - handFret).abs() * 1.15;
        final highFretCost = fret * 0.22;
        final spanCost = span * 0.9;
        current.add(TabNote(string: sIdx + 1, fret: fret, midi: midi));
        search(
          idx + 1,
          usedMask | (1 << sIdx),
          current,
          nextMin,
          nextMax,
          costSoFar + moveCost + highFretCost + spanCost,
        );
        current.removeLast();
      }

      // Allow skipping an unplayable voice only when no full voicing can beat bestNotes.
      if (sortedMidis.length > 1) {
        search(
          idx + 1,
          usedMask,
          current,
          minPosFret,
          maxPosFret,
          costSoFar + 18,
        );
      }
    }

    search(0, 0, <TabNote>[], 99, 0, 0.0);
    bestNotes.sort((a, b) => b.string.compareTo(a.string));
    return bestNotes;
  }
}
