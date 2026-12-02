import 'dart:math' as math;
import 'dart:typed_data';

import '../models/tab_score.dart';
import 'fretboard_mapper.dart';
import 'tab_importer.dart';

export 'abc_importer.dart';
export 'fretboard_mapper.dart';

/// Binary Standard MIDI File (`.mid` / `.midi`) importer.
class MidiTabImporter {
  static TabScore parse(Uint8List bytes, {required String filename}) {
    if (bytes.length < 18 ||
        bytes[0] != 0x4D ||
        bytes[1] != 0x54 ||
        bytes[2] != 0x68 ||
        bytes[3] != 0x64) {
      throw const FormatException('Повреждён заголовок MIDI-файла (MThd).');
    }
    final data = ByteData.sublistView(bytes);
    final headerLen = data.getUint32(4);
    final trackCount = data.getUint16(10);
    final division = data.getInt16(12);
    final double ticksPerQuarter;
    if (division > 0) {
      ticksPerQuarter = division.toDouble();
    } else {
      final fps = -(division >> 8);
      final ticksPerFrame = division & 0xFF;
      final ticksPerSec = fps * ticksPerFrame;
      ticksPerQuarter = ticksPerSec > 0 ? ticksPerSec / 2.0 : 480.0;
    }

    var pos = 8 + headerLen;
    var bpm = 110;
    var tempoFound = false;
    var beatsPerBar = 4;
    var beatUnit = 4;
    var meterFound = false;

    final parsedTracks =
        <
          ({String name, int program, bool isGuitar, List<RawTimedNote> notes})
        >[];

    for (var t = 0; t < trackCount && pos + 8 <= bytes.length; t++) {
      if (bytes[pos] != 0x4D ||
          bytes[pos + 1] != 0x54 ||
          bytes[pos + 2] != 0x72 ||
          bytes[pos + 3] != 0x6B) {
        break;
      }
      final chunkLen = data.getUint32(pos + 4);
      pos += 8;
      final end = math.min(bytes.length, pos + chunkLen);

      var cursor = pos;
      var tick = 0;
      var runningStatus = 0;
      String? trackName;
      var program = -1;
      final activeStarts =
          <int, int>{}; // key: (channel << 8) | pitch -> startTick
      final notesByChannel = <int, List<RawTimedNote>>{};
      final programByChannel = <int, int>{};

      int readVarLen() {
        var value = 0;
        for (var count = 0; count < 4 && cursor < end; count++) {
          final b = bytes[cursor++];
          value = (value << 7) | (b & 0x7F);
          if ((b & 0x80) == 0) break;
        }
        return value;
      }

      while (cursor < end) {
        tick += readVarLen();
        if (cursor >= end) break;
        var status = bytes[cursor];
        if (status < 0x80) {
          if (runningStatus == 0) {
            cursor++;
            continue;
          }
          status = runningStatus;
        } else {
          cursor++;
          if (status < 0xF0) {
            runningStatus = status;
          } else if (status < 0xF8) {
            runningStatus = 0;
          }
        }

        if (status == 0xFF) {
          if (cursor >= end) break;
          final metaType = bytes[cursor++];
          final len = readVarLen();
          final metaEnd = math.min(end, cursor + len);
          final actualLen = metaEnd - cursor;
          if (metaType == 0x03 && actualLen > 0) {
            final decoded = _decodeMidiText(bytes.sublist(cursor, metaEnd));
            if (decoded.isNotEmpty) trackName ??= decoded;
          } else if (metaType == 0x51 && actualLen == 3 && !tempoFound) {
            final usPerQuarter =
                (bytes[cursor] << 16) |
                (bytes[cursor + 1] << 8) |
                bytes[cursor + 2];
            if (usPerQuarter > 0) {
              bpm = (60000000 / usPerQuarter).round().clamp(20, 300);
              tempoFound = true;
            }
          } else if (metaType == 0x58 && actualLen >= 2 && !meterFound) {
            final num = bytes[cursor];
            final denPow = bytes[cursor + 1];
            if (num > 0 && denPow <= 5) {
              beatsPerBar = num;
              beatUnit = 1 << denPow;
              meterFound = true;
            }
          }
          cursor = metaEnd;
          continue;
        }

        if (status == 0xF0 || status == 0xF7) {
          final len = readVarLen();
          cursor = math.min(end, cursor + len);
          continue;
        }

        if (status >= 0xF1) {
          // System Common (0xF1..0xF6) and System Real-Time (0xF8..0xFE)
          if (status == 0xF1 || status == 0xF3) {
            if (cursor < end) cursor++;
          } else if (status == 0xF2) {
            cursor = math.min(end, cursor + 2);
          }
          continue;
        }

        final high = status & 0xF0;
        final channel = status & 0x0F;
        if (high == 0xC0 || high == 0xD0) {
          if (cursor < end) {
            final val = bytes[cursor++];
            if (high == 0xC0) {
              program = val;
              programByChannel[channel] = val;
            }
          }
          continue;
        }

        if (cursor + 1 >= end) break;
        final d1 = bytes[cursor++];
        final d2 = bytes[cursor++];

        if (channel == 9) continue; // Skip GM Channel 10 percussion

        final key = (channel << 8) | d1;
        if (high == 0x90 && d2 > 0) {
          activeStarts.putIfAbsent(key, () => tick);
        } else if (high == 0x80 || (high == 0x90 && d2 == 0)) {
          final startTick = activeStarts.remove(key);
          if (startTick != null && tick >= startTick) {
            final beat = startTick / ticksPerQuarter;
            final dur = math.max(0.125, (tick - startTick) / ticksPerQuarter);
            notesByChannel
                .putIfAbsent(channel, () => [])
                .add(RawTimedNote(beat: beat, duration: dur, midi: d1));
          }
        }
      }

      // Close any notes left hanging at track end
      for (final entry in activeStarts.entries) {
        final ch = entry.key >> 8;
        final pitch = entry.key & 0xFF;
        final beat = entry.value / ticksPerQuarter;
        notesByChannel
            .putIfAbsent(ch, () => [])
            .add(RawTimedNote(beat: beat, duration: 0.5, midi: pitch));
      }

      if (notesByChannel.length <= 1) {
        final allNotes = notesByChannel.values.expand((e) => e).toList();
        if (allNotes.isNotEmpty) {
          final isGuitar = program >= 24 && program <= 31;
          parsedTracks.add((
            name: (trackName?.trim().isNotEmpty ?? false)
                ? trackName!.trim()
                : _gmProgramLabel(program, parsedTracks.length + 1),
            program: program,
            isGuitar: isGuitar,
            notes: allNotes,
          ));
        }
      } else {
        // Format 0 multi-channel single track: split cleanly by MIDI channel
        for (final ch in notesByChannel.keys.toList()..sort()) {
          final chProg = programByChannel[ch] ?? program;
          final isGuitar = chProg >= 24 && chProg <= 31;
          parsedTracks.add((
            name: _gmProgramLabel(chProg, ch + 1),
            program: chProg,
            isGuitar: isGuitar,
            notes: notesByChannel[ch]!,
          ));
        }
      }

      pos = end;
    }

    if (parsedTracks.isEmpty) {
      throw const FormatException('В MIDI-файле не найдены мелодические ноты.');
    }

    // Prioritize guitar tracks first, keeping original relative order.
    final indexed =
        [
          for (var i = 0; i < parsedTracks.length; i++)
            (idx: i, t: parsedTracks[i]),
        ]..sort((a, b) {
          if (a.t.isGuitar != b.t.isGuitar) return a.t.isGuitar ? -1 : 1;
          return a.idx.compareTo(b.idx);
        });

    final tabTracks = <TabTrack>[];
    final seenNames = <String, int>{};
    for (var i = 0; i < indexed.length; i++) {
      final item = indexed[i].t;
      final mapped = FretboardMapper.mapNotesToTab(
        item.notes,
        beatsPerBar: beatsPerBar,
        beatUnit: beatUnit,
      );
      if (mapped.events.isEmpty) continue;
      final baseName = item.name;
      final count = (seenNames[baseName] ?? 0) + 1;
      seenNames[baseName] = count;
      final uniqueName = count > 1 ? '$baseName ($count)' : baseName;
      tabTracks.add(
        TabTrack(
          id: 'track-${tabTracks.length}',
          name: uniqueName,
          events: mapped.events,
          warnings: [
            'Импортировано из MIDI: табулатура построена автоматически.',
            ...mapped.warnings,
          ],
        ),
      );
    }

    if (tabTracks.isEmpty) {
      throw const FormatException(
        'Не удалось перевести ноты MIDI на гриф гитары.',
      );
    }

    final baseTitle = filename.replaceAll(RegExp(r'\.[^.]+$'), '');
    return TabScore(
      id: 'file-$filename',
      title: baseTitle.isEmpty ? filename : baseTitle,
      artist: 'Перевод из MIDI',
      source: filename,
      bpm: bpm,
      beatsPerBar: beatsPerBar,
      beatUnit: beatUnit,
      events: tabTracks.first.events,
      warnings: tabTracks.first.warnings,
      tracks: tabTracks,
      selectedTrackIndex: 0,
    );
  }

  static String _decodeMidiText(Uint8List raw) {
    final clean = raw.where((b) => b >= 32 || b == 9).toList();
    if (clean.isEmpty) return '';
    try {
      return TabImporter.decodeTextBytes(clean).trim();
    } catch (_) {
      return '';
    }
  }

  static String _gmProgramLabel(int program, int index) {
    if (program == 24) return 'Нейлоновая гитара';
    if (program == 25) return 'Акустическая гитара';
    if (program >= 26 && program <= 31) return 'Электрогитара';
    if (program >= 32 && program <= 39) return 'Бас-партия';
    if (program >= 0 && program <= 7) return 'Клавиши (в табы)';
    if (program >= 40 && program <= 51) return 'Струнные (в табы)';
    return 'Дорожка $index';
  }
}
