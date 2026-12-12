import 'dart:convert';
import 'dart:math' as math;

import 'package:archive/archive.dart';
import 'package:flutter/services.dart';
import 'package:xml/xml.dart';

import '../models/chord_diagram.dart';
import '../models/tab_score.dart';
import 'midi_importer.dart';

class TabImportException implements Exception {
  const TabImportException(this.message);
  final String message;
  @override
  String toString() => message;
}

class TabImporter {
  static const supportedExtensions = [
    'gp',
    'gp3',
    'gp4',
    'gp5',
    'gpx',
    'txt',
    'tab',
    'musicxml',
    'xml',
    'mxl',
    'mid',
    'midi',
    'abc',
  ];
  static const maxFileBytes = 8000000;
  static const channel = MethodChannel('guitarmelody/import');
  static Future<String>? _alphaTabScript;
  static Future<String>? _adapterScript;

  Future<TabScore> parse(Uint8List bytes, {required String filename}) async {
    if (bytes.isEmpty) throw const TabImportException('Файл пуст.');
    if (bytes.length > maxFileBytes) {
      throw const TabImportException(
        'Файл больше 8 МБ. Выберите отдельную партию или меньший файл.',
      );
    }
    final dotIndex = filename.lastIndexOf('.');
    final extension = dotIndex >= 0
        ? filename.substring(dotIndex + 1).toLowerCase()
        : '';
    try {
      if (['gp', 'gp3', 'gp4', 'gp5', 'gpx'].contains(extension)) {
        // GP7/8 are ZIP files; validate declared sizes before passing to alphaTab.
        if (bytes.length > 4 && bytes[0] == 80 && bytes[1] == 75) {
          _checkZip(bytes);
        }
        final library = await (_alphaTabScript ??= rootBundle.loadString(
          'assets/importer/alphaTab.min.js',
        ));
        final adapter = await (_adapterScript ??= rootBundle.loadString(
          'assets/importer/normalize.js',
        ));
        final response = await channel.invokeMethod<String>('parseGuitarPro', {
          'bytes': bytes,
          'filename': filename,
          'library': library,
          'adapter': adapter,
        });
        if (response == null) {
          throw const TabImportException(
            'Не удалось прочитать Guitar Pro файл.',
          );
        }
        return _validated(
          TabScore.fromJson(jsonDecode(response) as Map<String, dynamic>),
        );
      }
      if (extension == 'txt' || extension == 'tab') {
        return parseText(decodeTextBytes(bytes), filename: filename);
      }
      if (extension == 'mxl') {
        return parseMusicXml(_unzipMusicXml(bytes), filename: filename);
      }
      if (extension == 'xml' || extension == 'musicxml') {
        return parseMusicXml(decodeTextBytes(bytes), filename: filename);
      }
      if (extension == 'mid' || extension == 'midi') {
        return _validated(
          MidiTabImporter.parse(bytes, filename: filename),
          enrich: false,
        );
      }
      if (extension == 'abc') {
        return _validated(
          AbcTabImporter.parse(decodeTextBytes(bytes), filename: filename),
          enrich: false,
        );
      }
      throw const TabImportException(
        'Поддерживаются Guitar Pro, MusicXML / MXL, MIDI (.mid), ABC и TXT / TAB.',
      );
    } on TabImportException {
      rethrow;
    } on FormatException catch (e) {
      throw TabImportException(e.message);
    } on PlatformException catch (e) {
      throw TabImportException(
        e.message ?? 'Не удалось прочитать Guitar Pro файл.',
      );
    } on MissingPluginException {
      throw const TabImportException(
        'Импорт Guitar Pro доступен в приложении для macOS.',
      );
    } catch (_) {
      throw const TabImportException(
        'Не удалось прочитать файл. Проверьте его формат и содержимое.',
      );
    }
  }

  TabScore parseText(String text, {String filename = 'Табулатура.txt'}) {
    if (text.length > maxFileBytes) {
      throw const TabImportException('Слишком большой текст табулатуры.');
    }
    final lines = const LineSplitter().convert(text);
    final groups = <List<({String label, String tab})>>[];
    var pending = <({String label, String tab})>[];
    var droppedIncompleteGroup = false;
    final row = RegExp(
      r'^\s*([A-Ha-h](?:[#b♯♭])?[1-6]?)?\s*\|([\s\d\-–—~hpbrstvxX/\\().<>\[\]{}^=+,'
      "'"
      r'"|:*]+)$',
    );
    for (final line in lines) {
      final match = row.firstMatch(line);
      if (match == null) {
        if (pending.isNotEmpty && pending.length != 6) {
          droppedIncompleteGroup = true;
          pending = [];
        }
        continue;
      }
      pending.add((label: match.group(1) ?? '', tab: match.group(2)!));
      if (pending.length == 6) {
        groups.add(pending);
        pending = [];
      }
    }
    if (pending.isNotEmpty) droppedIncompleteGroup = true;
    if (groups.isEmpty) {
      throw const TabImportException(
        'Не найдены шесть строк табулатуры. Используйте строки e|, B|, G|, D|, A|, E| сверху вниз.',
      );
    }
    final tuning = <int>[];
    for (var i = 0; i < 6; i++) {
      tuning.add(_labelMidi(groups.first[i].label, standardGuitarTuning[i]));
    }
    for (final group in groups.skip(1)) {
      for (var i = 0; i < 6; i++) {
        if (_labelMidi(group[i].label, standardGuitarTuning[i]) != tuning[i]) {
          throw const TabImportException(
            'Строй меняется между строками табулатуры. Разделите файл на отдельные упражнения.',
          );
        }
      }
    }
    final events = <TabEvent>[];
    var currentBeat = 0.0;
    var measure = 1;
    for (final group in groups) {
      final rows = group.map((r) => r.tab.split('|')).toList();
      final segmentCount = rows.map((r) => r.length).reduce(math.max);
      for (var segment = 0; segment < segmentCount; segment++) {
        final columns = <int, List<TabNote>>{};
        var hasContent = false;
        for (var string = 0; string < 6; string++) {
          if (segment >= rows[string].length) continue;
          final part = rows[string][segment];
          if (part.trim().isNotEmpty) hasContent = true;
          for (final match in RegExp(r'\d{1,3}').allMatches(part)) {
            final fret = int.parse(match.group(0)!);
            if (fret > 36) {
              throw TabImportException(
                'Лад $fret вне диапазона 0–36. Проверьте выравнивание табов.',
              );
            }
            columns
                .putIfAbsent(match.start, () => [])
                .add(
                  TabNote(
                    string: string + 1,
                    fret: fret,
                    midi: tuning[string] + fret,
                  ),
                );
          }
        }
        if (!hasContent) continue;
        final sorted = columns.keys.toList()..sort();
        for (var n = 0; n < sorted.length; n++) {
          events.add(
            TabEvent(
              beat: currentBeat + n * .5,
              duration: .5,
              measure: measure,
              notes: columns[sorted[n]]!,
            ),
          );
        }
        currentBeat += math.max(4.0, sorted.length * .5);
        measure++;
      }
    }
    final title = _header(text, 'title|название') ?? _basename(filename);
    final bpm = int.tryParse(_header(text, 'tempo|bpm|темп') ?? '') ?? 80;
    final warnings = <String>[
      'В текстовых табах нет точного ритма: ноты идут восьмыми, такт — минимум 4 доли. Для точного ритма используйте Guitar Pro или MusicXML.',
    ];
    if (droppedIncompleteGroup) {
      warnings.add(
        'Некоторые неполные блоки строк (меньше 6 струн) были пропущены.',
      );
    }
    if (RegExp(
      r'[hpbrstvxX~/\\<>^\[\]]',
    ).hasMatch(groups.map((g) => g.map((r) => r.tab).join()).join())) {
      warnings.add(
        'Приёмы h/p, слайды, бенды и приглушение не оцениваются; распознаётся высота звучащих нот.',
      );
    }
    return _validated(
      TabScore(
        id: 'file-$filename',
        title: title,
        artist: _header(text, 'artist|автор') ?? '',
        source: filename,
        bpm: bpm.clamp(20, 300),
        tuning: tuning,
        events: events,
        warnings: warnings,
      ),
    );
  }

  TabScore parseMusicXml(String source, {String filename = 'Партия.musicxml'}) {
    final XmlDocument document;
    try {
      document = XmlDocument.parse(source);
    } on XmlException {
      throw const TabImportException(
        'Повреждён XML-документ. Проверьте файл MusicXML.',
      );
    }
    if (document.rootElement.name.local != 'score-partwise') {
      throw const TabImportException(
        'Нужен MusicXML формата score-partwise. Экспортируйте партитуру заново.',
      );
    }
    final rawParts = document.rootElement.findElements('part').toList();
    if (rawParts.isEmpty) {
      throw const TabImportException('В MusicXML нет партии.');
    }

    final partNames = <String, String>{};
    final percussionIds = <String>{};
    final guitarProgramIds = <String>{};
    final partList = document.rootElement.getElement('part-list');
    if (partList != null) {
      for (final scorePart in partList.findElements('score-part')) {
        final id = scorePart.getAttribute('id')?.trim() ?? '';
        if (id.isEmpty) continue;
        final name = _child(scorePart, 'part-name');
        if (name.isNotEmpty) partNames[id] = name;
        for (final midi in scorePart.findElements('midi-instrument')) {
          final ch = int.tryParse(_child(midi, 'midi-channel'));
          final prog = int.tryParse(_child(midi, 'midi-program'));
          if (ch == 10) percussionIds.add(id);
          if (prog != null && prog >= 25 && prog <= 32) {
            guitarProgramIds.add(id);
          }
        }
      }
    }

    final rankedParts = <({XmlElement part, int index, int rank})>[];
    for (var i = 0; i < rawParts.length; i++) {
      final part = rawParts[i];
      final id = part.getAttribute('id')?.trim() ?? '';
      final hasTab = part
          .findAllElements('technical')
          .any((t) => t.getElement('string') != null);
      final isPercussion = percussionIds.contains(id);
      if (isPercussion && rawParts.length > 1) continue;
      final rank =
          (hasTab ? 4 : 0) +
          (guitarProgramIds.contains(id) ? 2 : 0) +
          (isPercussion ? -4 : 0);
      rankedParts.add((part: part, index: i, rank: rank));
    }
    rankedParts.sort(
      (a, b) => b.rank != a.rank
          ? b.rank.compareTo(a.rank)
          : a.index.compareTo(b.index),
    );

    final fallbackTempo = _scanDocumentInitialTempo(rawParts);
    final parsedTracks =
        <
          ({
            String rawName,
            bool hasGeneratedName,
            List<int> tuning,
            List<TabEvent> events,
            List<String> warnings,
            int bpm,
            int beatsPerBar,
            int beatUnit,
          })
        >[];
    TabImportException? firstError;

    for (final entry in rankedParts) {
      final id = entry.part.getAttribute('id')?.trim() ?? '';
      final rawName = partNames[id] ?? 'Партия ${entry.index + 1}';
      try {
        final parsed = _parseMusicXmlPart(
          entry.part,
          rawName: rawName,
          hasGeneratedName: !partNames.containsKey(id),
          defaultTempo: fallbackTempo,
        );
        if (parsed.events.isNotEmpty && parsed.events.length <= 20000) {
          parsedTracks.add(parsed);
        } else if (parsed.events.length > 20000) {
          firstError ??= const TabImportException(
            'Слишком длинная партия: максимум 20 000 событий.',
          );
        }
      } on TabImportException catch (e) {
        firstError ??= e;
      }
    }

    if (parsedTracks.isEmpty) {
      throw firstError ??
          const TabImportException('В файле не найдены ноты для гитары.');
    }

    final nameCounts = <String, int>{};
    for (final t in parsedTracks) {
      nameCounts[t.rawName] = (nameCounts[t.rawName] ?? 0) + 1;
    }
    final seenNames = <String, int>{};
    final tracks = <TabTrack>[];
    for (var i = 0; i < parsedTracks.length; i++) {
      final item = parsedTracks[i];
      final seen = (seenNames[item.rawName] ?? 0) + 1;
      seenNames[item.rawName] = seen;
      final label = (nameCounts[item.rawName] ?? 0) > 1
          ? '${item.rawName} ($seen)'
          : item.rawName;
      tracks.add(
        TabTrack(
          id: 'track-$i',
          name: label,
          hasGeneratedName: item.hasGeneratedName,
          tuning: item.tuning,
          events: item.events,
          warnings: item.warnings,
        ),
      );
    }

    final primary = parsedTracks.first;
    final workTitle = document
        .findAllElements('work-title')
        .firstOrNull
        ?.innerText
        .trim();
    final movementTitle = document
        .findAllElements('movement-title')
        .firstOrNull
        ?.innerText
        .trim();
    final composer =
        document
            .findAllElements('creator')
            .where((e) => e.getAttribute('type') == 'composer')
            .firstOrNull
            ?.innerText
            .trim() ??
        '';
    return _validated(
      TabScore(
        id: 'file-$filename',
        title: (workTitle?.isNotEmpty ?? false)
            ? workTitle!
            : (movementTitle?.isNotEmpty ?? false)
            ? movementTitle!
            : _basename(filename),
        artist: composer,
        source: filename,
        bpm: primary.bpm,
        beatsPerBar: primary.beatsPerBar,
        beatUnit: primary.beatUnit,
        tuning: tracks.first.tuning,
        events: tracks.first.events,
        warnings: tracks.first.warnings,
        tracks: tracks,
        selectedTrackIndex: 0,
      ),
    );
  }

  static int? _extractDirectionTempo(XmlElement direction) {
    final sound = direction.getElement('sound');
    var tempo = double.tryParse(sound?.getAttribute('tempo') ?? '');
    final metronome = direction.findAllElements('metronome').firstOrNull;
    if (tempo == null && metronome != null) {
      tempo = double.tryParse(_child(metronome, 'per-minute'));
      const units = {
        'whole': 4.0,
        'half': 2.0,
        'quarter': 1.0,
        'eighth': .5,
        '16th': .25,
      };
      if (tempo != null) {
        tempo *=
            (units[_child(metronome, 'beat-unit')] ?? 1) *
            (metronome.getElement('beat-unit-dot') == null ? 1 : 1.5);
      }
    }
    if (tempo != null && tempo > 0) {
      return tempo.round().clamp(20, 300);
    }
    return null;
  }

  static int _scanDocumentInitialTempo(List<XmlElement> parts) {
    for (final part in parts) {
      for (final direction in part.findAllElements('direction')) {
        final tempo = _extractDirectionTempo(direction);
        if (tempo != null) return tempo;
      }
    }
    return 80;
  }

  static ({
    String rawName,
    bool hasGeneratedName,
    List<int> tuning,
    List<TabEvent> events,
    List<String> warnings,
    int bpm,
    int beatsPerBar,
    int beatUnit,
  })
  _parseMusicXmlPart(
    XmlElement part, {
    required String rawName,
    required bool hasGeneratedName,
    required int defaultTempo,
  }) {
    final warnings = <String>[];
    // Guitar parts exported as Standard Notation + Tab (<staves>2</staves>)
    // carry duplicate notes across staves; isolate the tablature staff if present.
    var tabStaff = part
        .findAllElements('note')
        .where(
          (n) => n
              .findAllElements('technical')
              .any((t) => t.getElement('string') != null),
        )
        .map((n) => _child(n, 'staff'))
        .where((s) => s.isNotEmpty)
        .firstOrNull;
    final allStaffDetails = part.findAllElements('staff-details').toList();
    tabStaff ??= allStaffDetails
        .where((d) => d.getElement('staff-tuning') != null)
        .map((d) => d.getAttribute('number')?.trim() ?? '')
        .where((s) => s.isNotEmpty)
        .firstOrNull;
    final staffDetails =
        (tabStaff == null
            ? null
            : allStaffDetails
                  .where((d) => d.getAttribute('number')?.trim() == tabStaff)
                  .firstOrNull) ??
        allStaffDetails
            .where(
              (d) =>
                  d.getElement('staff-tuning') != null ||
                  d.getElement('capo') != null,
            )
            .firstOrNull ??
        allStaffDetails.firstOrNull;
    final tuning = standardGuitarTuning.toList();
    var capo = 0;
    if (staffDetails != null) {
      final staffLines = int.tryParse(_child(staffDetails, 'staff-lines'));
      final tuningEntries = staffDetails.findElements('staff-tuning').toList();
      if (tuningEntries.isNotEmpty && staffLines != null && staffLines != 6) {
        warnings.add('Партия адаптирована под шестиструнную гитару.');
      }
      capo = (int.tryParse(_child(staffDetails, 'capo')) ?? 0).clamp(0, 24);
      final effectiveLines = (staffLines != null && staffLines > 0)
          ? math.min(6, staffLines)
          : 6;
      for (final t in tuningEntries) {
        final line = int.tryParse(t.getAttribute('line') ?? '');
        if (line != null && line >= 1 && line <= effectiveLines) {
          tuning[6 - line] = _xmlPitch(t, 'tuning-');
        }
      }
    }
    if (capo > 0) {
      for (var i = 0; i < 6; i++) {
        tuning[i] += capo;
      }
      warnings.add('Каподастр на $capo-м ладу; лады отсчитываются от него.');
    }
    var divisions = 1.0;
    var beatsPerBar = 4;
    var beatUnit = 4;
    var meterDuration = 4.0;
    var initialTempo = defaultTempo;
    var tempoSet = false;
    var base = 0.0;
    var transposition = 0;
    final merged = <double, TabEvent>{};
    final outOfRangeNotes = <String>{};
    var inferredPositions = false;
    var adaptedStringCollision = false;
    var techniques = false;
    var tieWarning = false;
    final minOpenMidi = tuning.reduce(math.min);
    final maxOpenMidi = tuning.reduce(math.max);
    final measures = part.findElements('measure').toList();
    for (var mi = 0; mi < measures.length; mi++) {
      final measure = measures[mi];
      var cursor = 0.0;
      var lastAttack = 0.0;
      var usedDuration = 0.0;
      for (final element in measure.childElements) {
        switch (element.name.local) {
          case 'attributes':
            final d = double.tryParse(_child(element, 'divisions'));
            if (d != null && d > 0) divisions = d;
            final time = element.getElement('time');
            if (time != null) {
              final count = int.tryParse(_child(time, 'beats'));
              final unit = int.tryParse(_child(time, 'beat-type'));
              if (count != null && unit != null && count > 0 && unit > 0) {
                if (mi == 0) {
                  beatsPerBar = count;
                  beatUnit = unit;
                }
                meterDuration = count * 4 / unit;
              }
            }
            final transpose = element.getElement('transpose');
            if (transpose != null) {
              transposition =
                  (int.tryParse(_child(transpose, 'chromatic')) ?? 0) +
                  12 * (int.tryParse(_child(transpose, 'octave-change')) ?? 0);
            }
          case 'direction':
            final tempo = _extractDirectionTempo(element);
            if (tempo != null) {
              if (!tempoSet) {
                initialTempo = tempo;
                tempoSet = true;
              } else if (tempo != initialTempo) {
                warnings.add(
                  'Смены темпа внутри пьесы пока не воспроизводятся.',
                );
              }
            }
          case 'backup':
            cursor = math.max(
              0,
              cursor -
                  (double.tryParse(_child(element, 'duration')) ?? 0) /
                      divisions,
            );
            lastAttack = cursor;
          case 'forward':
            cursor +=
                (double.tryParse(_child(element, 'duration')) ?? 0) / divisions;
            lastAttack = cursor;
            usedDuration = math.max(usedDuration, cursor);
          case 'note':
            final noteStaff = _child(element, 'staff');
            final onOtherStaff =
                tabStaff != null &&
                noteStaff.isNotEmpty &&
                noteStaff != tabStaff;
            if (element.getElement('grace') != null) {
              if (!onOtherStaff) techniques = true;
              continue;
            }
            final duration =
                (double.tryParse(_child(element, 'duration')) ?? divisions) /
                divisions;
            if (duration <= 0) continue;
            final chord = element.getElement('chord') != null;
            final start = chord ? lastAttack : cursor;
            if (!chord) {
              lastAttack = cursor;
              cursor += duration;
            }
            usedDuration = math.max(usedDuration, start + duration);
            if (onOtherStaff || element.getElement('rest') != null) continue;
            if (element
                    .findElements('tie')
                    .any((t) => t.getAttribute('type') == 'stop') ||
                element
                    .findAllElements('tied')
                    .any((t) => t.getAttribute('type') == 'stop')) {
              tieWarning = true;
              continue;
            }
            final pitch = element.getElement('pitch');
            if (pitch == null) {
              techniques = true;
              continue;
            }
            final at = double.parse((base + start).toStringAsFixed(7));
            final existing = merged[at];
            final writtenMidi = _xmlPitch(pitch, '') + transposition;
            final technical = element.findAllElements('technical').firstOrNull;
            var string = int.tryParse(
              technical == null ? '' : _child(technical, 'string'),
            );
            var fret = int.tryParse(
              technical == null ? '' : _child(technical, 'fret'),
            );
            if (string != null &&
                fret != null &&
                (string < 1 || string > 6 || fret < 0 || fret > 36)) {
              outOfRangeNotes.add(midiNoteName(writtenMidi));
              string = null;
              fret = null;
            }
            if (string == null || fret == null) {
              inferredPositions = true;
              var targetMidi = writtenMidi;
              var candidates = <(int, int)>[];
              for (var s = 0; s < 6; s++) {
                final f = targetMidi - tuning[s];
                if (f >= 0 && f <= 24) candidates.add((s + 1, f));
              }
              if (candidates.isEmpty) {
                for (var s = 0; s < 6; s++) {
                  final f = targetMidi - tuning[s];
                  if (f >= 0 && f <= 36) candidates.add((s + 1, f));
                }
              }
              if (candidates.isEmpty) {
                outOfRangeNotes.add(midiNoteName(writtenMidi));
                targetMidi = FretboardMapper.fitPitchToRange(
                  writtenMidi,
                  minOpenMidi,
                  maxOpenMidi + 24,
                );
                for (var s = 0; s < 6; s++) {
                  final f = targetMidi - tuning[s];
                  if (f >= 0 && f <= 24) candidates.add((s + 1, f));
                }
              }
              if (candidates.isEmpty) continue;
              final usedStrings = {
                for (final n in existing?.notes ?? const <TabNote>[]) n.string,
              };
              final available = candidates
                  .where((c) => !usedStrings.contains(c.$1))
                  .toList();
              if (available.isNotEmpty) {
                available.sort((a, b) => a.$2.compareTo(b.$2));
                string = available.first.$1;
                fret = available.first.$2;
              } else {
                // Re-solve the entire chord across all 6 strings so greedy earlier picks
                // don't block a valid full voicing; if physically impossible (e.g. E2+F2),
                // transpose the colliding note by an octave onto a free string.
                final prevNotes = existing?.notes ?? const <TabNote>[];
                final combinedMidis = <int>{
                  ...prevNotes.map((n) => n.midi),
                  targetMidi,
                }.toList()..sort();
                final solved = FretboardMapper.assignChordFingering(
                  combinedMidis,
                  tuning,
                  2.0,
                );
                if (solved.length == combinedMidis.length) {
                  merged[at] = TabEvent(
                    beat: at,
                    duration: math.max(duration, existing?.duration ?? 0),
                    measure: mi + 1,
                    notes: solved,
                  );
                  continue;
                }
                adaptedStringCollision = true;
                int? altString;
                int? altFret;
                for (final shift in const [12, 24, -12]) {
                  final shifted = targetMidi + shift;
                  for (var s = 0; s < 6; s++) {
                    if (usedStrings.contains(s + 1)) continue;
                    final f = shifted - tuning[s];
                    if (f >= 0 && f <= 24) {
                      altString = s + 1;
                      altFret = f;
                      break;
                    }
                  }
                  if (altString != null) break;
                }
                if (altString == null || altFret == null) continue;
                string = altString;
                fret = altFret;
              }
            }
            final note = TabNote(
              string: string,
              fret: fret,
              midi: tuning[string - 1] + fret,
            );
            final notes = [...?existing?.notes];
            if (notes.any(
              (n) => n.string == note.string && n.fret == note.fret,
            )) {
              // Exact duplicate string/fret in multi-voice staff: already present.
            } else if (notes.any((n) => n.string == note.string)) {
              adaptedStringCollision = true;
            } else {
              notes.add(note);
            }
            merged[at] = TabEvent(
              beat: at,
              duration: math.max(duration, existing?.duration ?? 0),
              measure: mi + 1,
              notes: notes,
            );
          case 'barline':
            if (element.getElement('repeat') != null ||
                element.getElement('ending') != null) {
              warnings.add(
                'Повторы и вольты показаны в порядке записи; переходы пока не выполняются.',
              );
            }
        }
      }
      base += measure.getAttribute('implicit') == 'yes' && usedDuration > 0
          ? usedDuration
          : math.max(meterDuration, usedDuration);
    }
    if (inferredPositions) {
      warnings.add(
        'Для нот без номера струны аппликатура подобрана автоматически.',
      );
    }
    if (adaptedStringCollision) {
      warnings.add(
        'Неисполнимое совпадение двух нот на одной струне адаптировано под шестиструнный гриф.',
      );
    }
    if (techniques) {
      warnings.add('Форшлаги и специальные приёмы не оцениваются.');
    }
    if (tieWarning) {
      warnings.add(
        'Связанные ноты требуют только первую атаку; длительность удержания не оценивается.',
      );
    }
    if (outOfRangeNotes.isNotEmpty) {
      if (outOfRangeNotes.length == 1) {
        warnings.insert(
          0,
          'Нота ${outOfRangeNotes.first} вне диапазона шестиструнной гитары — перенесена в рабочий регистр.',
        );
      } else {
        final preview = outOfRangeNotes.take(4).join(', ');
        final more = outOfRangeNotes.length > 4 ? ' и др.' : '';
        warnings.insert(
          0,
          'Ноты вне диапазона шестиструнной гитары ($preview$more) перенесены в рабочий регистр.',
        );
      }
    }
    final events = merged.values.toList()
      ..sort((a, b) => a.beat.compareTo(b.beat));
    return (
      rawName: rawName,
      hasGeneratedName: hasGeneratedName,
      tuning: tuning,
      events: events,
      warnings: warnings.toSet().toList(),
      bpm: initialTempo,
      beatsPerBar: beatsPerBar,
      beatUnit: beatUnit,
    );
  }

  static String _child(XmlElement element, String name) =>
      element.getElement(name)?.innerText.trim() ?? '';
  static int _xmlPitch(XmlElement element, String prefix) {
    const steps = {'C': 0, 'D': 2, 'E': 4, 'F': 5, 'G': 7, 'A': 9, 'B': 11};
    final step = steps[_child(element, '${prefix}step')];
    final octave = int.tryParse(_child(element, '${prefix}octave'));
    final alter = double.tryParse(_child(element, '${prefix}alter')) ?? 0;
    if (octave == null || octave < 0 || octave > 9) {
      throw const TabImportException(
        'В MusicXML номер октавы должен быть от 0 до 9.',
      );
    }
    if (step == null || !alter.isFinite || alter != alter.roundToDouble()) {
      throw const TabImportException(
        'Не поддерживается дробная высота ноты или повреждено описание строя.',
      );
    }
    return (octave + 1) * 12 + step + alter.toInt();
  }

  static int _labelMidi(String label, int reference) {
    if (label.isEmpty) return reference;
    final m = RegExp(r'^([A-Ha-h])([#b♯♭]?)([1-6]?)$').firstMatch(label)!;
    const steps = {
      'C': 0,
      'D': 2,
      'E': 4,
      'F': 5,
      'G': 7,
      'A': 9,
      'B': 11,
      'H': 11,
    };
    final accidental = m.group(2);
    final pitch =
        steps[m.group(1)!.toUpperCase()]! +
        (accidental == '#' || accidental == '♯'
            ? 1
            : accidental == 'b' || accidental == '♭'
            ? -1
            : 0);
    final octave = int.tryParse(m.group(3)!);
    if (octave != null) return (octave + 1) * 12 + pitch;
    return reference + ((pitch - reference + 6) % 12) - 6;
  }

  static String? _header(String text, String names) => RegExp(
    '^(?:$names)\\s*:\\s*(.+)\$',
    multiLine: true,
    caseSensitive: false,
  ).firstMatch(text)?.group(1)?.trim();
  static String _basename(String filename) {
    final base = filename.replaceAll(RegExp(r'^.*[/\\]'), '');
    final stripped = base.replaceFirst(RegExp(r'\.[^.]+$'), '').trim();
    return stripped.isEmpty ? base : stripped;
  }

  static const _cp1251High = <int>[
    0x0402, 0x0403, 0x201A, 0x0453, 0x201E, 0x2026, 0x2020, 0x2021, // 80-87
    0x20AC, 0x2030, 0x0409, 0x2039, 0x040A, 0x040C, 0x040B, 0x040F, // 88-8F
    0x0452, 0x2018, 0x2019, 0x201C, 0x201D, 0x2022, 0x2013, 0x2014, // 90-97
    0xFFFD, 0x2122, 0x0459, 0x203A, 0x045A, 0x045C, 0x045B, 0x045F, // 98-9F
    0x00A0, 0x040E, 0x045E, 0x0408, 0x00A4, 0x0490, 0x00A6, 0x00A7, // A0-A7
    0x0401, 0x00A9, 0x0404, 0x00AB, 0x00AC, 0x00AD, 0x00AE, 0x0407, // A8-AF
    0x00B0, 0x00B1, 0x0406, 0x0456, 0x0491, 0x00B5, 0x00B6, 0x00B7, // B0-B7
    0x0451, 0x2116, 0x0454, 0x00BB, 0x0458, 0x0405, 0x0455, 0x0457, // B8-BF
  ];

  static String decodeTextBytes(List<int> bytes) {
    if (bytes.length >= 2 &&
        ((bytes[0] == 255 && bytes[1] == 254) ||
            (bytes[0] == 254 && bytes[1] == 255))) {
      final little = bytes[0] == 255;
      if (bytes.length.isOdd) {
        throw const TabImportException('Повреждённая кодировка UTF-16.');
      }
      return String.fromCharCodes([
        for (var i = 2; i < bytes.length; i += 2)
          little
              ? bytes[i] | (bytes[i + 1] << 8)
              : (bytes[i] << 8) | bytes[i + 1],
      ]).replaceFirst('\uFEFF', '');
    }
    try {
      return utf8.decode(bytes).replaceFirst('\uFEFF', '');
    } on FormatException {
      return String.fromCharCodes([
        for (final b in bytes)
          if (b < 0x80)
            b
          else if (b >= 0xC0)
            0x0410 + (b - 0xC0)
          else
            _cp1251High[b - 0x80],
      ]);
    }
  }

  static void _checkZip(Uint8List bytes) {
    final directory = ZipDirectory()..read(InputMemoryStream(bytes));
    if (directory.fileHeaders.length > 256) {
      throw const TabImportException('В архиве слишком много файлов.');
    }
    var total = 0;
    for (final header in directory.fileHeaders) {
      if (header.uncompressedSize < 0 || header.uncompressedSize > 16000000) {
        throw const TabImportException(
          'Слишком большой распакованный архив (лимит 32 МБ).',
        );
      }
      total += header.uncompressedSize;
      if (total > 32000000) {
        throw const TabImportException(
          'Слишком большой распакованный архив (лимит 32 МБ).',
        );
      }
    }
  }

  static String _unzipMusicXml(Uint8List bytes) {
    _checkZip(bytes);
    final archive = ZipDecoder().decodeBytes(bytes);
    final container = archive.find('META-INF/container.xml');
    String? path;
    if (container != null) {
      final containerBytes = container.content;
      if (containerBytes.length > 16000000) {
        throw const TabImportException(
          'Слишком большой распакованный архив (лимит 32 МБ).',
        );
      }
      final xml = XmlDocument.parse(decodeTextBytes(containerBytes));
      path = xml
          .findAllElements('rootfile')
          .firstOrNull
          ?.getAttribute('full-path');
    }
    final file = path != null
        ? archive.find(path)
        : archive.files
              .where(
                (f) =>
                    f.isFile &&
                    !f.name.startsWith('META-INF/') &&
                    (f.name.toLowerCase().endsWith('.xml') ||
                        f.name.toLowerCase().endsWith('.musicxml')),
              )
              .firstOrNull;
    if (file == null) {
      throw const TabImportException('В MXL не найдена партитура MusicXML.');
    }
    if (file.size < 0 || file.size > 16000000) {
      throw const TabImportException(
        'Слишком большой распакованный архив (лимит 32 МБ).',
      );
    }
    final content = file.content;
    if (content.length > 16000000) {
      throw const TabImportException(
        'Слишком большой распакованный архив (лимит 32 МБ).',
      );
    }
    return decodeTextBytes(content);
  }

  static void _validateTrackData(List<int> tuning, List<TabEvent> events) {
    if (events.isEmpty) {
      throw const TabImportException('В файле не найдены ноты для гитары.');
    }
    if (events.length > 20000) {
      throw const TabImportException(
        'Слишком длинная партия: максимум 20 000 событий.',
      );
    }
    if (tuning.length != 6 || tuning.any((n) => n < 24 || n > 90)) {
      throw const TabImportException(
        'Поддерживается строй шестиструнной гитары.',
      );
    }
    for (final event in events) {
      if (!event.beat.isFinite ||
          event.beat < 0 ||
          event.beat > FretboardMapper.maxTimelineBeats ||
          !event.duration.isFinite ||
          event.duration <= 0 ||
          event.duration > 1024 ||
          event.measure < 1 ||
          event.measure > FretboardMapper.maxTimelineMeasures) {
        throw const TabImportException(
          'Некорректный ритм или слишком длинная временная шкала в файле.',
        );
      }
      final seenStrings = <int, int>{};
      for (final n in event.notes) {
        if (n.string < 1 ||
            n.string > 6 ||
            n.fret < 0 ||
            n.fret > 36 ||
            n.midi < 24 ||
            n.midi > 127) {
          throw const TabImportException(
            'В файле есть ноты вне диапазона гитары.',
          );
        }
        final prevFret = seenStrings[n.string];
        if (prevFret != null && prevFret != n.fret) {
          throw const TabImportException(
            'В одном аккорде обнаружены две разные ноты на одной струне.',
          );
        }
        seenStrings[n.string] = n.fret;
      }
    }
  }

  static List<String> _appendRangeWarnings(
    List<TabEvent> events,
    List<String> existing,
  ) {
    final hasSupersonic = events.any((e) => e.notes.any((n) => n.midi > 108));
    if (!hasSupersonic) return existing;
    const msg =
        'Отдельные сверхвысокие ноты (выше C8) выходят за диапазон распознавания — используйте режим прослушивания.';
    if (existing.contains(msg)) return existing;
    return [msg, ...existing];
  }

  static TabScore _validated(TabScore score, {bool enrich = true}) {
    _validateTrackData(score.tuning, score.events);
    for (final track in score.tracks) {
      _validateTrackData(track.tuning, track.events);
    }
    final topWarnings = _appendRangeWarnings(score.events, score.warnings);
    if (!enrich) {
      return score.copyWith(
        warnings: topWarnings,
        tracks: [
          for (final track in score.tracks)
            TabTrack(
              id: track.id,
              name: track.name,
              hasGeneratedName: track.hasGeneratedName,
              tuning: track.tuning,
              events: track.events,
              warnings: _appendRangeWarnings(track.events, track.warnings),
            ),
        ],
      );
    }
    final enrichedMain = ChordAnalyzer.enrichEvents(
      score.events,
      beatsPerBar: score.beatsPerBar,
      beatUnit: score.beatUnit,
    );
    final enrichedTracks = [
      for (final track in score.tracks)
        TabTrack(
          id: track.id,
          name: track.name,
          hasGeneratedName: track.hasGeneratedName,
          tuning: track.tuning,
          events: ChordAnalyzer.enrichEvents(
            track.events,
            beatsPerBar: score.beatsPerBar,
            beatUnit: score.beatUnit,
          ),
          warnings: _appendRangeWarnings(track.events, track.warnings),
        ),
    ];
    return score.copyWith(
      events: enrichedMain,
      warnings: topWarnings,
      tracks: enrichedTracks,
    );
  }
}
