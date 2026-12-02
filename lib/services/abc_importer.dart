import 'dart:math' as math;

import '../models/tab_score.dart';
import 'fretboard_mapper.dart';

/// ABC music notation (`.abc`) importer and guitar tablature converter.
class AbcTabImporter {
  static const _basePitch = <String, int>{
    'C': 60,
    'D': 62,
    'E': 64,
    'F': 65,
    'G': 67,
    'A': 69,
    'B': 71,
  };

  static const _sharpOrder = <String>['F', 'C', 'G', 'D', 'A', 'E', 'B'];
  static const _flatOrder = <String>['B', 'E', 'A', 'D', 'G', 'C', 'F'];

  static const _tonicFifths = <String, int>{
    'F': -1,
    'C': 0,
    'G': 1,
    'D': 2,
    'A': 3,
    'E': 4,
    'B': 5,
  };

  static ({Set<String> sharps, Set<String> flats}) _parseKeySignature(
    String rawKey,
  ) {
    final cleaned = rawKey.trim();
    if (cleaned.isEmpty || cleaned.toUpperCase() == 'NONE') {
      return (sharps: const <String>{}, flats: const <String>{});
    }
    final match = RegExp(
      r'^([A-Ga-g])([#b♯♭]?)\s*([A-Za-z]*)',
    ).firstMatch(cleaned);
    if (match == null) {
      return (sharps: const <String>{}, flats: const <String>{});
    }
    final tonic = match.group(1)!.toUpperCase();
    final accidental = match.group(2)!;
    final rawMode = match.group(3)!.toLowerCase();

    var fifths = _tonicFifths[tonic] ?? 0;
    if (accidental == '#' || accidental == '♯') fifths += 7;
    if (accidental == 'b' || accidental == '♭') fifths -= 7;

    if (rawMode == 'm' ||
        rawMode.startsWith('min') ||
        rawMode.startsWith('aeo')) {
      fifths -= 3;
    } else if (rawMode.startsWith('dor')) {
      fifths -= 2;
    } else if (rawMode.startsWith('mix')) {
      fifths -= 1;
    } else if (rawMode.startsWith('phr')) {
      fifths -= 4;
    } else if (rawMode.startsWith('loc')) {
      fifths -= 5;
    } else if (rawMode.startsWith('lyd')) {
      fifths += 1;
    }

    if (fifths > 0) {
      return (
        sharps: _sharpOrder.take(fifths.clamp(0, 7)).toSet(),
        flats: const <String>{},
      );
    }
    if (fifths < 0) {
      return (
        sharps: const <String>{},
        flats: _flatOrder.take((-fifths).clamp(0, 7)).toSet(),
      );
    }
    return (sharps: const <String>{}, flats: const <String>{});
  }

  static int? _parseAbcTempo(String val) {
    final unquoted = val.replaceAll(RegExp(r'"[^"]*"'), '').trim();
    if (unquoted.isEmpty) return null;
    final ratioMatch = RegExp(
      r'(\d+)\s*/\s*(\d+)\s*=\s*(\d+)',
    ).firstMatch(unquoted);
    if (ratioMatch != null) {
      final num = double.tryParse(ratioMatch.group(1)!);
      final den = double.tryParse(ratioMatch.group(2)!);
      final count = double.tryParse(ratioMatch.group(3)!);
      if (num != null && den != null && den > 0 && count != null && count > 0) {
        final quarterBpm = count * (num / den) * 4.0;
        return quarterBpm.round().clamp(20, 300);
      }
    }
    final plain = int.tryParse(unquoted.split('=').last.trim());
    if (plain != null && plain > 0) {
      return plain.clamp(20, 300);
    }
    return null;
  }

  static TabScore parse(String source, {required String filename}) {
    String? title;
    String? composer;
    var beatsPerBar = 4;
    var beatUnit = 4;
    var defaultNoteQuarterLen = 0.5; // 1/8 note = 0.5 quarter-beats
    var explicitDefaultLen = false;
    var bpm = 100;
    var keySpec = 'C';
    final bodyLines = <String>[];

    for (final rawLine in source.split(RegExp(r'\r?\n'))) {
      var line = rawLine.split('%').first.trim();
      if (line.endsWith(r'\')) {
        line = line.substring(0, line.length - 1).trimRight();
      }
      if (line.isEmpty) continue;
      final header = RegExp(r'^([A-Za-z]):\s*(.*)$').firstMatch(line);
      if (header != null) {
        final tag = header.group(1)!.toUpperCase();
        final val = header.group(2)!.trim();
        if (tag == 'X' && bodyLines.isNotEmpty) break;
        switch (tag) {
          case 'T':
            title ??= val;
          case 'C':
            composer ??= val;
          case 'M':
            if (val == 'C') {
              beatsPerBar = 4;
              beatUnit = 4;
            } else if (val == 'C|') {
              beatsPerBar = 2;
              beatUnit = 2;
            } else {
              final parts = val.split('/');
              if (parts.length == 2) {
                beatsPerBar = int.tryParse(parts[0].trim()) ?? 4;
                beatUnit = int.tryParse(parts[1].trim()) ?? 4;
              }
            }
            if (!explicitDefaultLen) {
              defaultNoteQuarterLen = (beatsPerBar / beatUnit) < 0.75
                  ? 0.25
                  : 0.5;
            }
          case 'L':
            final parts = val.split('/');
            if (parts.length == 2) {
              final n = double.tryParse(parts[0].trim());
              final d = double.tryParse(parts[1].trim());
              if (n != null && d != null && d > 0) {
                defaultNoteQuarterLen = (n / d) * 4.0;
                explicitDefaultLen = true;
              }
            }
          case 'Q':
            final parsedTempo = _parseAbcTempo(val);
            if (parsedTempo != null) bpm = parsedTempo;
          case 'K':
            keySpec = val;
        }
        continue;
      }
      bodyLines.add(line);
    }

    final body = bodyLines.join(' ');
    final (:sharps, :flats) = _parseKeySignature(keySpec);
    final rawNotes = <RawTimedNote>[];
    var cursorBeat = 0.0;
    var currentMeasure = 1;
    var hasEventsInMeasure = false;
    String? pendingChordName;
    var barAccidentals = <String, int>{};

    final tokenRegex = RegExp(
      r'"([^"]+)"|(\|\[?\d+|\[\d+|\|[:|\d]*|:\|+)|(\[(?=[_^\=A-Ga-g\s]*[A-Ga-g])[_^\=A-Ga-g,\x27\d/\s]+\])|([_^\=]*[A-Ga-gzZxX][,\x27]*\d*(?:/+\d*)?)',
    );

    double parseMultiplier(String suffix) {
      if (suffix.isEmpty) return 1.0;
      if (!suffix.contains('/')) {
        return double.tryParse(suffix) ?? 1.0;
      }
      final parts = suffix.split('/');
      final slashCount = parts.length - 1;
      final num = parts[0].isEmpty ? 1.0 : (double.tryParse(parts[0]) ?? 1.0);
      final den = parts.last.isNotEmpty
          ? (double.tryParse(parts.last) ?? 2.0)
          : math.pow(2.0, slashCount).toDouble();
      return den > 0 ? num / den : 1.0;
    }

    (int? midi, double mult) parseSinglePitch(String token) {
      final m = RegExp(
        r'^([_^\=]*)([A-Ga-gzZxX])([,\x27]*)(\d*(?:/+\d*)?)$',
      ).firstMatch(token);
      if (m == null) return (null, 1.0);
      final acc = m.group(1)!;
      final letter = m.group(2)!;
      final octMarks = m.group(3)!;
      final mult = parseMultiplier(m.group(4)!);
      final lower = letter.toLowerCase();
      if (lower == 'z' || lower == 'x') return (null, mult);

      final upper = letter.toUpperCase();
      var midi = _basePitch[upper]! + (letter == upper ? 0 : 12);
      for (final ch in octMarks.split('')) {
        if (ch == ',') midi -= 12;
        if (ch == "'") midi += 12;
      }
      if (acc.isNotEmpty) {
        if (acc == '=') {
          barAccidentals[upper] = 0;
        } else if (acc.startsWith('^')) {
          barAccidentals[upper] = acc.length;
        } else if (acc.startsWith('_')) {
          barAccidentals[upper] = -acc.length;
        }
      }
      final alter = barAccidentals.containsKey(upper)
          ? barAccidentals[upper]!
          : sharps.contains(upper)
          ? 1
          : flats.contains(upper)
          ? -1
          : 0;
      return (midi + alter, mult);
    }

    for (final match in tokenRegex.allMatches(body)) {
      if (match.group(1) != null) {
        pendingChordName = match.group(1)!.trim();
        continue;
      }
      if (match.group(2) != null) {
        barAccidentals = {};
        if (hasEventsInMeasure) {
          currentMeasure++;
          hasEventsInMeasure = false;
        }
        continue;
      }
      if (match.group(3) != null) {
        final inner = match.group(3)!.substring(1, match.group(3)!.length - 1);
        final subNotes = RegExp(
          r'[_^\=]*[A-Ga-g][,\x27]*\d*(?:/+\d*)?',
        ).allMatches(inner);
        var maxDur = 0.0;
        var firstInChord = true;
        for (final sn in subNotes) {
          final (midi, mult) = parseSinglePitch(sn.group(0)!);
          final dur = defaultNoteQuarterLen * mult;
          maxDur = math.max(maxDur, dur);
          if (midi != null) {
            rawNotes.add(
              RawTimedNote(
                beat: cursorBeat,
                duration: dur,
                midi: midi,
                measure: currentMeasure,
                chordName: firstInChord ? pendingChordName : null,
              ),
            );
            firstInChord = false;
            hasEventsInMeasure = true;
          }
        }
        if (maxDur <= 0) maxDur = defaultNoteQuarterLen;
        pendingChordName = null;
        cursorBeat += maxDur;
        continue;
      }
      if (match.group(4) != null) {
        final (midi, mult) = parseSinglePitch(match.group(4)!);
        final dur = defaultNoteQuarterLen * mult;
        hasEventsInMeasure = true;
        if (midi != null) {
          rawNotes.add(
            RawTimedNote(
              beat: cursorBeat,
              duration: dur,
              midi: midi,
              measure: currentMeasure,
              chordName: pendingChordName,
            ),
          );
          pendingChordName = null;
        }
        cursorBeat += dur;
      }
    }

    if (rawNotes.isEmpty) {
      throw const FormatException('В ABC-файле не найдены ноты.');
    }

    final mapped = FretboardMapper.mapNotesToTab(
      rawNotes,
      beatsPerBar: beatsPerBar,
      beatUnit: beatUnit,
    );
    final fallbackTitle = filename.replaceAll(RegExp(r'\.[^.]+$'), '');
    return TabScore(
      id: 'file-$filename',
      title: (title?.isNotEmpty ?? false) ? title! : fallbackTitle,
      artist: composer ?? 'Перевод из ABC',
      source: filename,
      bpm: bpm,
      beatsPerBar: beatsPerBar,
      beatUnit: beatUnit,
      events: mapped.events,
      warnings: [
        'Импортировано из нотации ABC: табулатура построена автоматически.',
        ...mapped.warnings,
      ],
    );
  }
}
