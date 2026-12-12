import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guitarmelody/services/audio_input.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const methods = MethodChannel('guitarmelody/test-input');
  const eventMethods = MethodChannel('guitarmelody/test-input-events');
  const events = EventChannel('guitarmelody/test-input-events');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() {
    messenger.setMockMethodCallHandler(methods, null);
    messenger.setMockMethodCallHandler(eventMethods, null);
  });

  Future<void> emit(Map<String, Object> event) async {
    await messenger.handlePlatformMessage(
      events.name,
      events.codec.encodeSuccessEnvelope(event),
      null,
    );
  }

  test('lost input invalidates an in-flight start and allows retry', () async {
    final pending = Completer<Map<String, Object>>();
    var starts = 0;
    messenger.setMockMethodCallHandler(eventMethods, (call) async => null);
    messenger.setMockMethodCallHandler(methods, (call) async {
      if (call.method != 'start') return null;
      if (++starts == 1) return pending.future;
      return {'deviceId': 'other'};
    });
    final audio = AudioInput(methodChannel: methods, eventChannel: events);
    addTearDown(audio.dispose);

    final connecting = audio.start(deviceId: 'usb');
    await emit({'error': 'Вход отключён.'});
    pending.complete({'deviceId': 'usb'});
    await connecting;
    expect(audio.isRunning, isFalse);
    expect(audio.isStarting, isFalse);
    expect(audio.error, 'Вход отключён.');

    await audio.start(deviceId: 'other');
    expect(audio.isRunning, isTrue);
    expect(audio.error, isNull);
    expect(audio.selectedDeviceId, 'other');
  });

  test(
    'late stop failure and inactive events cannot corrupt a retry',
    () async {
      final pending = Completer<void>();
      var stops = 0;
      messenger.setMockMethodCallHandler(eventMethods, (call) async => null);
      messenger.setMockMethodCallHandler(methods, (call) async {
        if (call.method == 'stop' && ++stops == 1) {
          await pending.future;
          throw PlatformException(code: 'stop', message: 'Устаревшая ошибка');
        }
        return null;
      });
      final audio = AudioInput(methodChannel: methods, eventChannel: events);
      addTearDown(audio.dispose);

      await audio.start();
      final stopping = audio.stop();
      await emit({'error': 'Вход отключён.'});
      expect(audio.error, isNull);
      await audio.start();
      pending.complete();
      await stopping;
      expect(audio.isRunning, isTrue);
      expect(audio.error, isNull);
    },
  );

  test(
    'a burst preserves intermediate attacks and per-note evidence',
    () async {
      messenger.setMockMethodCallHandler(eventMethods, (call) async => null);
      messenger.setMockMethodCallHandler(methods, (call) async => null);
      final audio = AudioInput(methodChannel: methods, eventChannel: events);
      addTearDown(audio.dispose);
      await audio.start();
      final readings = <PitchReading>[];
      audio.addListener(() {
        if (audio.reading case final reading?) readings.add(reading);
      });
      await Future.wait([
        emit({'timestamp': 1.0, 'rms': 0.001, 'supportsPolyphony': true}),
        emit({
          'timestamp': 1.016,
          'attack': true,
          'attackStrength': 0.93,
          'pitches': [
            {'midi': 40, 'confidence': 0.95, 'onset': 0.89, 'cents': -2},
            {'midi': 47, 'confidence': 0.79, 'onset': 0.63},
          ],
          'chroma': [0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0.8],
        }),
        emit({'timestamp': 1.032, 'midi': 40.0, 'confidence': 0.91}),
      ]);
      await pumpEventQueue();
      expect(readings.map((r) => r.timestamp), [1.0, 1.016, 1.032]);
      expect(readings.map((r) => r.attack), [false, true, false]);
      expect(readings.first.supportsPolyphony, isTrue);
      expect(readings.last.supportsPolyphony, isFalse);
      expect(readings[1].attackStrength, 0.93);
      expect(readings[1].pitches.map((p) => p.midi), [40, 47]);
      expect(readings[1].pitches.first.cents, -2.0);
      expect(readings[1].pitches.last.onset, 0.63);
      expect(readings[1].chroma[11], 0.8);
      expect(readings.last.pitches, isEmpty);
      expect(readings.last.chroma, isEmpty);
    },
  );

  test(
    'device refresh preserves capture failure until a successful retry',
    () async {
      var failStart = true;
      var failScan = false;
      messenger.setMockMethodCallHandler(eventMethods, (call) async => null);
      messenger.setMockMethodCallHandler(methods, (call) async {
        switch (call.method) {
          case 'devices':
            if (failScan) {
              throw PlatformException(
                code: 'devices',
                message: 'Устройство отключено.',
              );
            }
            return [
              {'id': 'usb', 'name': 'USB Guitar', 'channels': 2},
            ];
          case 'start':
            if (failStart) {
              throw PlatformException(
                code: 'microphone_permission',
                message: 'Разрешите доступ к микрофону в настройках macOS.',
              );
            }
            return {'deviceId': 'usb'};
          default:
            return null;
        }
      });
      final audio = AudioInput(
        methodChannel: methods,
        eventChannel: const EventChannel('guitarmelody/test-input-events'),
      );
      await audio.refreshDevices();
      await audio.start(deviceId: 'usb');
      const captureError = 'Разрешите доступ к микрофону в настройках macOS.';
      expect(audio.error, captureError);
      expect(audio.isRunning, isFalse);

      // Opening settings scans devices; the useful cause must stay visible.
      await audio.refreshDevices();
      expect(audio.error, captureError);
      expect(audio.deviceError, isNull);
      failScan = true;
      await audio.refreshDevices();
      expect(audio.error, captureError);
      expect(audio.deviceError, 'Устройство отключено.');
      failScan = false;
      await audio.refreshDevices();
      expect(audio.error, captureError);
      expect(audio.deviceError, isNull);

      failStart = false;
      await audio.start(deviceId: 'usb');
      expect(audio.error, isNull);
      expect(audio.isRunning, isTrue);
      audio.dispose();
    },
  );

  test('refreshDevices clamps out-of-range channel to valid input', () async {
    messenger.setMockMethodCallHandler(methods, (call) async {
      if (call.method == 'devices') {
        return [
          {'id': 'mono-mic', 'name': 'Built-in Mic', 'channels': 1},
        ];
      }
      return null;
    });
    final audio = AudioInput(methodChannel: methods)
      ..selectedDeviceId = 'mono-mic'
      ..channel = 1;
    await audio.refreshDevices();
    expect(audio.selectedDeviceId, 'mono-mic');
    expect(audio.channel, 0);
    audio.dispose();
  });

  test(
    'start upgrades legacy deviceId to persistent CoreAudio UID and playClick sends accent',
    () async {
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(eventMethods, (call) async => null);
      messenger.setMockMethodCallHandler(methods, (call) async {
        calls.add(call);
        if (call.method == 'start') {
          return {
            'deviceId': 'AppleUSBAudioEngine:Focusrite:Scarlett2i2:0001',
            'sampleRate': 48000.0,
            'channels': 2,
          };
        }
        return null;
      });
      final audio = AudioInput(
        methodChannel: methods,
        eventChannel: const EventChannel('guitarmelody/test-input-events'),
      );
      await audio.start(deviceId: '42', channel: 1);
      expect(
        audio.selectedDeviceId,
        'AppleUSBAudioEngine:Focusrite:Scarlett2i2:0001',
      );
      expect(audio.channel, 1);

      await audio.playClick(accent: true);
      expect(calls.last.method, 'playClick');
      expect(calls.last.arguments, {'accent': true});
      audio.dispose();
    },
  );
}
