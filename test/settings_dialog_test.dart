import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guitarmelody/services/audio_input.dart';
import 'package:guitarmelody/ui/palette.dart';
import 'package:guitarmelody/ui/settings_dialog.dart';

class SettingsTestAudio extends AudioInput {
  SettingsTestAudio() {
    devices = const [
      AudioInputDevice(id: 'usb', name: 'USB Guitar Interface', channels: 2),
    ];
    selectedDeviceId = 'usb';
  }

  int refreshCount = 0;
  int starts = 0;
  List<int>? preview;
  Completer<void>? pendingStart;

  @override
  Future<void> refreshDevices() async {
    refreshCount++;
    notifyListeners();
  }

  @override
  Future<void> start({String? deviceId, int channel = 0}) async {
    starts++;
    isStarting = true;
    notifyListeners();
    await pendingStart?.future;
    isStarting = false;
    isRunning = true;
    error = null;
    notifyListeners();
  }

  @override
  Future<void> stop() async {
    isRunning = false;
  }

  @override
  Future<void> playNotes(List<int> midi, {double duration = .4}) async {
    preview = midi;
  }

  @override
  Future<bool> setPlaybackSound(PlaybackSound sound) async {
    playbackSound = sound;
    notifyListeners();
    return true;
  }

  @override
  Future<void> silencePlayback() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    final sfFont = File('/System/Library/Fonts/SFNS.ttf');
    if (await sfFont.exists()) {
      await (FontLoader(
        '.AppleSystemUIFont',
      )..addFont(sfFont.readAsBytes().then(ByteData.sublistView))).load();
    }
  });

  testWidgets(
    'input error and retry stay visible in a compact window',
    (tester) async {
      tester.view.physicalSize = const Size(900, 680);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final audio = SettingsTestAudio()
        ..error = 'Разрешите доступ к микрофону в настройках macOS.'
        ..pendingStart = Completer<void>();
      ThemeMode? selectedTheme;
      Color? selectedAccent;
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('ru'),
          supportedLocales: const [Locale('ru')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          theme: studioTheme(Brightness.light),
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => showStudioSettings(
                  context,
                  audio: audio,
                  theme: ThemeMode.light,
                  accent: const Color(0xffd68128),
                  noiseGate: .005,
                  onThemeChanged: (value) => selectedTheme = value,
                  onAccentChanged: (value) => selectedAccent = value,
                  onNoiseGateChanged: (_) {},
                  onChanged: () {},
                  onPlaybackSoundChanged: (sound) async {
                    await audio.setPlaybackSound(sound);
                  },
                ),
                child: const Text('Open settings'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open settings'));
      await tester.pumpAndSettle();
      expect(audio.refreshCount, 1);
      expect(
        find
            .text('Разрешите доступ к микрофону в настройках macOS.')
            .hitTestable(),
        findsOneWidget,
      );
      expect(find.text('Повторить подключение').hitTestable(), findsOneWidget);
      expect(find.text('USB Guitar Interface'), findsOneWidget);
      expect(find.text('Тембр'), findsNothing);
      expect(tester.takeException(), isNull);

      await tester.tap(find.text('Повторить подключение'));
      await tester.pump();
      expect(find.text('Подключение…').hitTestable(), findsOneWidget);
      expect(
        tester.widget<FilledButton>(find.bySubtype<FilledButton>()).onPressed,
        isNull,
      );
      audio.pendingStart!.complete();
      await tester.pumpAndSettle();
      expect(audio.starts, 1);
      expect(find.text('Выключить вход'), findsOneWidget);

      await tester.tap(find.text('Воспроизведение'));
      await tester.pumpAndSettle();
      expect(find.text('Тембр'), findsOneWidget);
      await tester.tap(find.text('Акустическая гитара'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Исходный тон').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Послушать звук'));
      await tester.pumpAndSettle();
      expect(audio.playbackSound, PlaybackSound.reference);
      expect(audio.preview, [40, 47, 52, 55, 59, 64]);

      await tester.tap(find.text('Оформление'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Тёмная'));
      await tester.pumpAndSettle();
      expect(selectedTheme, ThemeMode.dark);
      await tester.tap(find.text('Студийный синий'));
      await tester.pumpAndSettle();
      expect(selectedAccent, const Color(0xff3479d1));
      expect(tester.takeException(), isNull);
      await tester.tap(find.byTooltip('Закрыть'));
      await tester.pumpAndSettle();
      audio.dispose();
    },
    variant: TargetPlatformVariant.only(TargetPlatform.macOS),
  );

  testWidgets(
    'playback shortcut opens its requested section directly',
    (tester) async {
      tester.view.physicalSize = const Size(900, 680);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final audio = SettingsTestAudio();
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('ru'),
          supportedLocales: const [Locale('ru')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => showStudioSettings(
                context,
                audio: audio,
                theme: ThemeMode.light,
                accent: const Color(0xffd68128),
                noiseGate: .005,
                onThemeChanged: (_) {},
                onAccentChanged: (_) {},
                onNoiseGateChanged: (_) {},
                onChanged: () {},
                onPlaybackSoundChanged: (_) async {},
                initialSection: SettingsSection.playback,
              ),
              child: const Text('Open playback'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open playback'));
      await tester.pumpAndSettle();
      expect(find.text('Тембр'), findsOneWidget);
      expect(find.text('Аудиовход'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byTooltip('Закрыть'));
      await tester.pumpAndSettle();
      audio.dispose();
    },
    variant: TargetPlatformVariant.only(TargetPlatform.macOS),
  );
}
