import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guitarmelody/services/audio_input.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const methods = MethodChannel('guitarmelody/test-input');
  const eventMethods = MethodChannel('guitarmelody/test-input-events');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() {
    messenger.setMockMethodCallHandler(methods, null);
    messenger.setMockMethodCallHandler(eventMethods, null);
  });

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
