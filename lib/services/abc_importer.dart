import 'dart:math' as math;

import '../models/tab_score.dart';
import 'fretboard_mapper.dart';

class _MutableAbcEvent {
  _MutableAbcEvent({
    required this.beat,
    required this.duration,
    required this.midis,
    required this.measure,
    this.chordName,
    this.tiedAfter = false,
  });

  double beat;
  double duration;
  final List<int> midis;
  final int measure;
  final String? chordName;
  bool tiedAfter;
}

/// ABC music notation (`.abc`) importer and guitar tablature converter.
///
/// Supports standard ABC 2.1 rhythmic & harmonic constructs including chord
/// multipliers (`[CEG]2`), broken rhythms (`C>D`, `C<D`), tuplets (`(3CDE`),
/// grace notes (`{c}C`), inline fields (`[K:G]`, `[L:1/16]`, `[M:3/4]`), and ties (`C-C`).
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

  static double _parseMultiplier(String suffix) {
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
    final extraWarnings = <String>{};

    void applyHeaderField(String tag, String val, {required bool isInline}) {
      switch (tag) {
        case 'T':
          if (!isInline) title ??= val;
        case 'C':
          if (!isInline) composer ??= val;
        case 'M':
          int? count;
          int? unit;
          if (val == 'C') {
            count = 4;
            unit = 4;
          } else if (val == 'C|') {
            count = 2;
            unit = 2;
          } else {
            final parts = val.split('/');
            if (parts.length == 2) {
              count = int.tryParse(parts[0].trim());
              unit = int.tryParse(parts[1].trim());
            }
          }
          if (count == null || count <= 0 || unit == null || unit <= 0) return;
          if (isInline) {
            if (count != beatsPerBar || unit != beatUnit) {
              extraWarnings.add(
                'При смене размера в ABC сохраняется начальный размер.',
              );
            }
            return;
          }
          beatsPerBar = count;
          beatUnit = unit;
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
          if (parsedTempo == null || parsedTempo == bpm) return;
          if (isInline) {
            extraWarnings.add(
              'При смене темпа в ABC сохраняется начальный темп.',
            );
          } else {
            bpm = parsedTempo;
          }
        case 'K':
          keySpec = val;
      }
    }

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
        if (tag == 'W') continue; // Skip lyric lines
        // A field on its own line in the tune body takes effect at that
        // position, just like its inline form, e.g. [K:G].
        if (bodyLines.isNotEmpty && const {'K', 'L', 'M', 'Q'}.contains(tag)) {
          bodyLines.add('[$tag:$val]');
        } else {
          applyHeaderField(tag, val, isInline: false);
        }
        continue;
      }
      bodyLines.add(line);
    }

    final body = bodyLines.join(' ');
    var (:sharps, :flats) = _parseKeySignature(keySpec);
    final events = <_MutableAbcEvent>[];
    var cursorBeat = 0.0;
    var currentMeasure = 1;
    var hasEventsInMeasure = false;
    String? pendingChordName;
    var barAccidentals = <String, int>{};

    var tupletRemaining = 0;
    var tupletFactor = 1.0;
    _MutableAbcEvent? lastAttack;
    var lastSegmentDuration = 0.0;
    double? nextBrokenMultiplier;
    var hadGraceNotes = false;
    var hadTies = false;

    int? resolvePitch(String acc, String letter, String octMarks) {
      final lower = letter.toLowerCase();
      if (lower == 'z' || lower == 'x') return null;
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
      return midi + alter;
    }

    void emitEvent(List<int> midis, double baseDur, bool hasTrailingTie) {
      var dur = baseDur;
      if (tupletRemaining > 0) {
        dur *= tupletFactor;
        tupletRemaining--;
      }
      if (nextBrokenMultiplier != null) {
        dur *= nextBrokenMultiplier!;
        nextBrokenMultiplier = null;
      }
      hasEventsInMeasure = true;
      lastSegmentDuration = dur;
      if (midis.isEmpty) {
        lastAttack = null;
        cursorBeat += dur;
        return;
      }

      // If previous event had a tie `-` and shares pitches with this event,
      // extend the tied note(s) instead of creating a second physical attack!
      final prev = lastAttack;
      if (prev != null && prev.tiedAfter) {
        final prevSet = prev.midis.toSet();
        final remainingNew = midis.where((m) => !prevSet.contains(m)).toList();
        if (remainingNew.length < midis.length) {
          hadTies = true;
          prev.duration += dur;
          prev.tiedAfter = hasTrailingTie;
          if (remainingNew.isEmpty) {
            cursorBeat += dur;
            return;
          }
          midis = remainingNew;
        } else {
          prev.tiedAfter = false;
        }
      }

      events.add(
        _MutableAbcEvent(
          beat: cursorBeat,
          duration: dur,
          midis: midis,
          measure: currentMeasure,
          chordName: pendingChordName,
          tiedAfter: hasTrailingTie,
        ),
      );
      lastAttack = events.last;
      pendingChordName = null;
      cursorBeat += dur;
    }

    // Sequential scanner covering all ABC 2.1 body constructs in order:
    final tokenRegex = RegExp(
      r'![^!]*!' // 0: !decoration! (skip)
      r'|"([^"]*)"' // 1: "ChordSymbol"
      r'|\[([A-Za-z]):([^\]]*)\]' // 2, 3: Inline field [K:G], [L:1/8], [M:3/4]
      r'|\{[^}]*\}' // Grace notes {c} or {/g}
      r'|\((\d+)(?::(\d*))?(?::(\d*))?' // 4, 5, 6: Tuplet (3 or (p:q:r
      r'|(\|\[?\d+|\[\d+|\|[:|\d]*|:\|+)' // 7: Barline / alternate ending
      r'|(\[(?=[_^\=A-Ga-g\s]*[A-Ga-g])[_^\=A-Ga-g,\x27\d/\s]+\])(\d*(?:/+\d*)?)(-?)' // 8, 9, 10: Chord [CEG]2-
      r'|([_^\=]*)([A-Ga-gzZxX])([,\x27]*)(\d*(?:/+\d*)?)(-?)' // 11..15: Single note/rest C2-
      r'|([><]+)' // 16: Broken rhythm > >> < <<
      r'|(-)', // 17: Standalone tie after whitespace/chord
    );

    final subNoteRegex = RegExp(
      r'([_^\=]*)([A-Ga-g])([,\x27]*)(\d*(?:/+\d*)?)(-?)',
    );

    for (final m in tokenRegex.allMatches(body)) {
      final full = m.group(0)!;
      if (full.startsWith('!')) {
        continue;
      }
      if (m.group(1) != null) {
        final sym = m.group(1)!.trim();
        if (sym.isNotEmpty && !sym.startsWith('^') && !sym.startsWith('_')) {
          pendingChordName = sym;
        }
        continue;
      }
      if (m.group(2) != null) {
        final tag = m.group(2)!.toUpperCase();
        final val = m.group(3)!.trim();
        applyHeaderField(tag, val, isInline: true);
        if (tag == 'K') {
          final parsedKey = _parseKeySignature(keySpec);
          sharps = parsedKey.sharps;
          flats = parsedKey.flats;
          barAccidentals = {};
        }
        continue;
      }
      if (full.startsWith('{')) {
        hadGraceNotes = true;
        continue;
      }
      if (m.group(4) != null) {
        final p = int.tryParse(m.group(4)!) ?? 3;
        final qRaw = m.group(5);
        final rRaw = m.group(6);
        final int defaultQ;
        if (p == 2 || p == 4 || p == 8) {
          defaultQ = 3;
        } else if (p == 3 || p == 6) {
          defaultQ = 2;
        } else {
          defaultQ = (beatsPerBar % 3 == 0 && beatUnit == 8) ? 3 : 2;
        }
        final q = (qRaw != null && qRaw.isNotEmpty)
            ? (int.tryParse(qRaw) ?? defaultQ)
            : defaultQ;
        final r = (rRaw != null && rRaw.isNotEmpty)
            ? (int.tryParse(rRaw) ?? p)
            : p;
        if (p > 0 && q > 0 && r > 0) {
          tupletFactor = q / p;
          tupletRemaining = r;
        }
        continue;
      }
      if (m.group(7) != null) {
        barAccidentals = {};
        if (hasEventsInMeasure) {
          currentMeasure++;
          hasEventsInMeasure = false;
        }
        continue;
      }
      if (m.group(8) != null) {
        final inner = m.group(8)!.substring(1, m.group(8)!.length - 1);
        final outerMult = _parseMultiplier(m.group(9) ?? '');
        var trailingTie = (m.group(10) ?? '').isNotEmpty;
        final chordMidis = <int>[];
        var maxInnerMult = 0.0;
        for (final sn in subNoteRegex.allMatches(inner)) {
          final midi = resolvePitch(sn.group(1)!, sn.group(2)!, sn.group(3)!);
          final innerMult = _parseMultiplier(sn.group(4)!);
          if ((sn.group(5) ?? '').isNotEmpty) trailingTie = true;
          maxInnerMult = math.max(maxInnerMult, innerMult);
          if (midi != null) chordMidis.add(midi);
        }
        if (maxInnerMult <= 0) maxInnerMult = 1.0;
        emitEvent(
          chordMidis,
          defaultNoteQuarterLen * maxInnerMult * outerMult,
          trailingTie,
        );
        continue;
      }
      if (m.group(12) != null) {
        final midi = resolvePitch(
          m.group(11) ?? '',
          m.group(12)!,
          m.group(13) ?? '',
        );
        final mult = _parseMultiplier(m.group(14) ?? '');
        final trailingTie = (m.group(15) ?? '').isNotEmpty;
        emitEvent(
          midi == null ? const <int>[] : <int>[midi],
          defaultNoteQuarterLen * mult,
          trailingTie,
        );
        continue;
      }
      if (m.group(16) != null) {
        final brk = m.group(16)!;
        final n = brk.length.clamp(1, 3);
        final frac = math.pow(0.5, n).toDouble();
        final firstMult = brk.startsWith('>') ? (2.0 - frac) : frac;
        final secondMult = brk.startsWith('>') ? frac : (2.0 - frac);
        if (hasEventsInMeasure) {
          // A rest only moves the cursor. For a merged tie adjust the last
          // segment, leaving the preceding notes' durations unchanged.
          final delta = lastSegmentDuration * (firstMult - 1);
          lastAttack?.duration += delta;
          lastSegmentDuration += delta;
          cursorBeat += delta;
          nextBrokenMultiplier = secondMult;
        }
        continue;
      }
      if (m.group(17) != null) {
        lastAttack?.tiedAfter = true;
      }
    }

    final rawNotes = <RawTimedNote>[];
    for (final ev in events) {
      for (var i = 0; i < ev.midis.length; i++) {
        rawNotes.add(
          RawTimedNote(
            beat: ev.beat,
            duration: ev.duration,
            midi: ev.midis[i],
            measure: ev.measure,
            chordName: i == 0 ? ev.chordName : null,
          ),
        );
      }
    }

    if (rawNotes.isEmpty) {
      throw const FormatException('В ABC-файле не найдены ноты.');
    }

    if (hadGraceNotes) {
      extraWarnings.add(
        'Форшлаги и украшения ABC упрощены при построении табулатуры.',
      );
    }
    if (hadTies) {
      extraWarnings.add('Связанные ноты объединены в одну атаку.');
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
      hasGeneratedArtist: composer == null,
      source: filename,
      bpm: bpm,
      beatsPerBar: beatsPerBar,
      beatUnit: beatUnit,
      events: mapped.events,
      warnings: [
        'Импортировано из нотации ABC: табулатура построена автоматически.',
        ...extraWarnings,
        ...mapped.warnings,
      ],
    );
  }
}
