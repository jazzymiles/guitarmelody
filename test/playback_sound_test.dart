import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guitarmelody/services/audio_input.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('guitarmelody/test-playback');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
  });

  test(
    'restored guitar selection reaches playback and original tone stays available',
    () async {
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return null;
      });
      final audio = AudioInput(methodChannel: channel);
      expect(audio.playbackSound, PlaybackSound.acoustic);
      expect(PlaybackSound.fromPreference('unknown'), PlaybackSound.acoustic);
      audio.playbackSound = PlaybackSound.fromPreference('electric');
      await audio.playNotes([40, 47, 52], duration: .8);
      expect(calls.last.method, 'playNotes');
      expect(calls.last.arguments, {
        'notes': [40, 47, 52],
        'duration': .8,
        'sound': 'electric',
      });

      expect(await audio.setPlaybackSound(PlaybackSound.reference), isTrue);
      expect(calls.last.method, 'setPlaybackSound');
      expect(calls.last.arguments, {'sound': 'reference'});
      await audio.playNotes([64]);
      expect((calls.last.arguments as Map)['sound'], 'reference');
      audio.dispose();
    },
  );

  test(
    'guitar event preserves unison string articulation in its payload',
    () async {
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return null;
      });
      final audio = AudioInput(methodChannel: channel)
        ..playbackSound = PlaybackSound.electric;

      await audio.playGuitarEvent(
        [64, 64],
        duration: .75,
        stroke: 'up',
        strings: [2, 1],
        frets: [5, 0],
      );

      expect(calls.single.method, 'playNotes');
      expect(calls.single.arguments, {
        'notes': [64, 64],
        'duration': .75,
        'sound': 'electric',
        'stroke': 'up',
        'strings': [2, 1],
        'frets': [5, 0],
      });
      audio.dispose();
    },
  );

  test(
    'overlapping guitar events keep independent articulation payloads',
    () async {
      final calls = <Map<dynamic, dynamic>>[];
      final pending = <String, Completer<void>>{};
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method != 'playNotes') return null;
        final arguments = Map<dynamic, dynamic>.from(call.arguments as Map);
        calls.add(arguments);
        final stroke = arguments['stroke'] as String;
        final completer = Completer<void>();
        pending[stroke] = completer;
        await completer.future;
        return null;
      });
      final audio = AudioInput(methodChannel: channel);

      final down = audio.playGuitarEvent(
        [40, 47],
        duration: .6,
        stroke: 'down',
        strings: [6, 5],
        frets: [0, 2],
      );
      final up = audio.playGuitarEvent(
        [64, 59],
        duration: .7,
        stroke: 'up',
        strings: [1, 2],
        frets: [0, 3],
      );
      await Future<void>.delayed(Duration.zero);

      expect(calls, [
        {
          'notes': [40, 47],
          'duration': .6,
          'sound': 'acoustic',
          'stroke': 'down',
          'strings': [6, 5],
          'frets': [0, 2],
        },
        {
          'notes': [64, 59],
          'duration': .7,
          'sound': 'acoustic',
          'stroke': 'up',
          'strings': [1, 2],
          'frets': [0, 3],
        },
      ]);

      pending['up']!.complete();
      await up;
      pending['down']!.complete();
      await down;
      audio.dispose();
    },
  );

  test(
    'failed instrument load preserves the working sound and reports its error',
    () async {
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'setPlaybackSound') {
          throw PlatformException(
            code: 'soundbank',
            message: 'Гитарный банк недоступен.',
          );
        }
        return null;
      });
      final audio = AudioInput(methodChannel: channel)
        ..playbackSound = PlaybackSound.reference;
      expect(await audio.setPlaybackSound(PlaybackSound.electric), isFalse);
      expect(audio.playbackSound, PlaybackSound.reference);
      expect(audio.playbackError, 'Гитарный банк недоступен.');
      expect(audio.isChangingPlaybackSound, isFalse);
      audio.dispose();
    },
  );

  test(
    'only the latest instrument request may publish, including after disposal',
    () async {
      final pending = <String, Completer<void>>{};
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'setPlaybackSound') {
          final completer = Completer<void>();
          pending[(call.arguments as Map)['sound'] as String] = completer;
          await completer.future;
        }
        return null;
      });
      final audio = AudioInput(methodChannel: channel);
      final first = audio.setPlaybackSound(PlaybackSound.reference);
      final second = audio.setPlaybackSound(PlaybackSound.electric);
      await Future<void>.delayed(Duration.zero);
      pending['electric']!.complete();
      expect(await second, isTrue);
      pending['reference']!.complete();
      expect(await first, isFalse);
      expect(audio.playbackSound, PlaybackSound.electric);
      expect(audio.isChangingPlaybackSound, isFalse);

      final after = audio.setPlaybackSound(PlaybackSound.acoustic);
      await Future<void>.delayed(Duration.zero);
      audio.dispose();
      pending['acoustic']!.complete();
      expect(await after, isFalse);
      expect(audio.playbackSound, PlaybackSound.electric);
    },
  );
}
