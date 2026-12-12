// End-to-end macOS check. Actual detector packets are decoded and scored by
// PracticeController without an audio device, wall-clock delays or recorded data.
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:guitarmelody/models/tab_score.dart';
import 'package:guitarmelody/services/audio_input.dart';
import 'package:guitarmelody/services/practice_controller.dart';

import 'support/practice_harness.dart';

Int16List _plucks(
  int rate,
  List<int> notes, {
  required bool letRing,
  double spacing = .15,
}) {
  final pcm = Int16List(((notes.length * .15 + .30) * rate).round());
  for (var j = 0; j < notes.length; j++) {
    final hz = 440 * math.pow(2, (notes[j] - 69) / 12);
    final start = .15 + j * spacing;
    final muted = !letRing && j + 1 < notes.length;
    for (var i = (start * rate).ceil(); i < pcm.length; i++) {
      final time = i / rate - start;
      if (muted && time >= .135) break;
      final phase = time * 2 * math.pi * hz;
      final value =
          .55 * math.sin(phase) +
          .35 * math.sin(2 * phase) +
          .18 * math.sin(3 * phase);
      final amplitude = 5000 * math.min(1, time / .003) * math.exp(-3 * time);
      pcm[i] += (value * amplitude).truncate();
    }
  }
  return pcm;
}

Future<List<PitchReading>> _replay(
  String executable,
  int rate,
  Int16List pcm,
) async {
  final process = await Process.start(executable, ['$rate', '--json']);
  final errors = process.stderr.transform(utf8.decoder).join();
  final frames = process.stdout
      .transform(utf8.decoder)
      .transform(const LineSplitter())
      .map((line) => PitchReading.fromMap(jsonDecode(line) as Map))
      .toList();
  process.stdin.add(pcm.buffer.asUint8List());
  await process.stdin.close();
  expect(await process.exitCode, 0, reason: await errors);
  return frames;
}

void main() {
  if (!Platform.isMacOS) return;

  late Directory temp;
  late String executable;
  setUpAll(() async {
    temp = await Directory.systemTemp.createTemp('guitarmelody-live-');
    executable = '${temp.path}/pitch-replay';
    final build = await Process.run('xcrun', [
      'swiftc',
      '-O',
      'macos/Runner/GuitarPitchDetector.swift',
      'tool/qa/pitch_replay.swift',
      '-o',
      executable,
    ]);
    expect(build.exitCode, 0, reason: build.stderr.toString());
  });
  tearDownAll(() => temp.delete(recursive: true));

  Future<int> play(
    List<PitchReading> packets,
    List<List<int>> targets, {
    int? checkTimingAtRate,
  }) async {
    final audio = FakeAudioInput();
    final practice = PracticeController(audio, score(targets));
    try {
      await practice.toggle();
      for (final packet in packets) {
        final before = practice.correct;
        audio.emitReading(packet);
        if (checkTimingAtRate != null && practice.correct > before) {
          // The first packet is timestamped at the end of one short window.
          var window = 1024;
          while (window < checkTimingAtRate * .040) {
            window *= 2;
          }
          final time =
              packet.timestamp -
              packets.first.timestamp +
              window / checkTimingAtRate;
          final expected = .15 * practice.correct;
          expect(
            time,
            inInclusiveRange(expected, expected + .15),
            reason: 'Wrong credit time for $targets at $checkTimingAtRate',
          );
        }
      }
      if (checkTimingAtRate != null) {
        expect(
          practice.mistakes,
          0,
          reason: 'False penalty for $targets at $checkTimingAtRate',
        );
      }
      return practice.correct;
    } finally {
      practice.dispose();
      audio.dispose();
    }
  }

  test('live chord needs more than a single ringing string', () async {
    const chord = [40, 47, 52, 55, 59, 64];
    for (final rate in [44100, 48000, 96000]) {
      final single = await _replay(
        executable,
        rate,
        _plucks(rate, [40], letRing: true),
      );
      expect(
        await play(single, [chord]),
        0,
        reason: 'E alone counted as Em at $rate',
      );
      final strum = await _replay(
        executable,
        rate,
        _plucks(rate, chord, letRing: true, spacing: .008),
      );
      expect(await play(strum, [chord]), 1, reason: 'Missing Em at $rate');
    }
  });

  test(
    'live sweep direction follows the audio with identical tab pitches',
    () async {
      const chord = [40, 47, 52, 55, 59, 64];
      final tab = score([chord]);
      final notes = [
        for (final (i, midi) in chord.indexed)
          TabNote(
            string: 6 - i,
            fret: midi - standardGuitarTuning[5 - i],
            midi: midi,
          ),
      ];
      const arrows = [StrokeKind.down, StrokeKind.up];
      for (final rate in [44100, 48000, 96000]) {
        for (final played in arrows) {
          final order = played == StrokeKind.down
              ? chord
              : chord.reversed.toList();
          final packets = await _replay(
            executable,
            rate,
            _plucks(rate, order, letRing: true, spacing: .010),
          );
          for (final target in arrows) {
            final audio = FakeAudioInput();
            final p = PracticeController(
              audio,
              tab.copyWith(
                events: [
                  tab.events.single.copyWith(notes: notes, stroke: target),
                ],
              ),
            );
            try {
              await p.toggle();
              packets.forEach(audio.emitReading);
              expect(
                (p.correct, p.correctStrokes, p.wrongStrokes, p.unclearStrokes),
                target == played ? (1, 1, 0, 0) : (0, 0, 1, 0),
                reason: 'Played $played for $target at $rate Hz',
              );
            } finally {
              p.dispose();
              audio.dispose();
            }
          }
        }
      }
    },
  );

  for (final rate in [16000, 22050, 44100, 48000, 96000]) {
    test('live pitch to wait-mode cursor at $rate Hz', () async {
      const patterns = [
        [40, 40, 40, 40],
        [59, 59, 59, 59],
        [40, 47, 55, 59, 64],
        [64, 59, 55, 47, 40],
        [45, 52],
        [42, 43, 44, 45],
      ];
      final sustained = <int>{};
      for (final notes in patterns) {
        final letRing = (notes[1] - notes[0]).abs() > 1;
        final packets = await _replay(
          executable,
          rate,
          _plucks(rate, notes, letRing: letRing),
        );
        expect(
          await play(packets, [
            for (final m in notes) [m],
          ], checkTimingAtRate: rate),
          notes.length,
          reason: 'Failed to play $notes',
        );
        for (var j = 1; j < notes.length; j++) {
          final first = notes[j - 1], second = notes[j];
          if (first == second) continue;
          final target = [
            [first],
            [first],
          ];
          final change = await _replay(
            executable,
            rate,
            _plucks(rate, [first, second], letRing: letRing),
          );
          expect(
            await play(change, target),
            1,
            reason: '$first to $second triggered a repeat',
          );
          if (sustained.add(first)) {
            final held = await _replay(
              executable,
              rate,
              _plucks(rate, [first], letRing: true),
            );
            expect(
              await play(held, target),
              1,
              reason: 'Sustained $first triggered a repeat',
            );
          }
        }
      }
    });
  }
}
