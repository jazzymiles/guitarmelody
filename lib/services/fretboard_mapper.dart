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

    // Fit median pitch into playable guitar range (E2=40 .. C6=84).
    final sortedPitches = rawNotes.map((n) => n.midi).toList()..sort();
    final median = sortedPitches[sortedPitches.length ~/ 2];
    var octaveShift = 0;
    while (median + octaveShift < 45) {
      octaveShift += 12;
    }
    while (median + octaveShift > 78) {
      octaveShift -= 12;
    }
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
        groups.add([note]);
      } else {
        groups.last.add(note);
      }
      if (groups.length >= maxEvents) break;
    }

    final measureBeats = beatsPerBar * (4.0 / (beatUnit > 0 ? beatUnit : 4));
    var handFret = 2.0;
    var clampedOutOfRange = false;
    final events = <TabEvent>[];

    for (final group in groups) {
      final beat = double.parse(group.first.beat.toStringAsFixed(5));
      final duration = group
          .map((n) => n.duration)
          .reduce(math.max)
          .clamp(0.0625, 16.0);
      final measure =
          group.first.measure ?? ((beat / measureBeats + 1e-6).floor() + 1);

      // Deduplicate MIDI pitches and sort low -> high (up to 6 strings).
      final uniqueMidis = <int>{};
      String? explicitChord;
      for (final item in group) {
        explicitChord ??= item.chordName;
        var pitch = item.midi + octaveShift;
        while (pitch < tuning.last) {
          pitch += 12;
          clampedOutOfRange = true;
        }
        while (pitch > tuning.first + 24) {
          pitch -= 12;
          clampedOutOfRange = true;
        }
        uniqueMidis.add(pitch);
      }
      var targetMidis = uniqueMidis.toList()..sort();
      if (targetMidis.length > 6) {
        // Keep bass root + top 5 voices so harmony & melody both survive.
        targetMidis = [
          targetMidis.first,
          ...targetMidis.sublist(targetMidis.length - 5),
        ];
      }

      final assigned = _assignChordFingering(targetMidis, tuning, handFret);
      if (assigned.isEmpty) continue;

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
    warnings.add('Аппликатура на грифе подобрана автоматически из высот нот.');

    final enriched = ChordAnalyzer.enrichEvents(
      events,
      beatsPerBar: beatsPerBar,
      beatUnit: beatUnit,
    );
    return (events: enriched, warnings: warnings);
  }

  static List<TabNote> _assignChordFingering(
    List<int> sortedMidis,
    List<int> tuning,
    double handFret,
  ) {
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
      if (costSoFar >= bestCost) return;
      if (idx >= sortedMidis.length) {
        if (current.length > bestNotes.length ||
            (current.length == bestNotes.length && costSoFar < bestCost)) {
          bestCost = costSoFar;
          bestNotes = List<TabNote>.of(current);
        }
        return;
      }

      final midi = sortedMidis[idx];
      var placedAny = false;
      // Iterate strings from 6 (index 5) to 1 (index 0)
      for (var sIdx = 5; sIdx >= 0; sIdx--) {
        if ((usedMask & (1 << sIdx)) != 0) continue;
        final fret = midi - tuning[sIdx];
        if (fret < 0 || fret > 24) continue;

        final nextMin = fret > 0 ? math.min(minPosFret, fret) : minPosFret;
        final nextMax = fret > 0 ? math.max(maxPosFret, fret) : maxPosFret;
        final span = nextMax >= nextMin ? (nextMax - nextMin) : 0;
        if (span > 5) continue;

        placedAny = true;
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

      // If a dense piano chord has one unplayable inner voice, allow skipping it.
      if (!placedAny && sortedMidis.length > 1) {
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
