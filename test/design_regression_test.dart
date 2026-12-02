import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guitarmelody/main.dart';
import 'package:guitarmelody/models/tab_score.dart';
import 'package:guitarmelody/services/audio_input.dart';

class _DesignAudio extends AudioInput {
  _DesignAudio() {
    devices = const [
      AudioInputDevice(id: 'usb', name: 'USB Guitar Interface', channels: 2),
      AudioInputDevice(id: 'mic', name: 'Built-in Microphone', channels: 1),
    ];
    selectedDeviceId = 'usb';
  }

  @override
  Future<void> refreshDevices() async => notifyListeners();

  @override
  Future<void> start({String? deviceId, int channel = 0}) async {
    selectedDeviceId = deviceId ?? selectedDeviceId;
    this.channel = channel;
    isRunning = true;
    error = null;
    notifyListeners();
  }

  @override
  Future<void> stop() async {
    isRunning = false;
    reading = null;
    notifyListeners();
  }

  @override
  Future<void> silencePlayback() async {}

  @override
  Future<void> playNotes(List<int> midi, {double duration = .4}) async {}

  @override
  Future<bool> setPlaybackSound(PlaybackSound sound) async {
    playbackSound = sound;
    notifyListeners();
    return true;
  }

  void reportError() {
    error =
        'Не удалось включить аудиовход. Проверьте подключение интерфейса и доступ к микрофону в настройках macOS.';
    notifyListeners();
  }

  void reportNote() {
    reading = const PitchReading(
      midi: 40,
      frequency: 82.4,
      cents: -1,
      rms: .06,
      peak: .2,
      confidence: .98,
    );
    notifyListeners();
  }
}

const _notes = [
  TabNote(string: 6, fret: 0, midi: 40),
  TabNote(string: 5, fret: 2, midi: 47),
  TabNote(string: 4, fret: 2, midi: 52),
  TabNote(string: 3, fret: 0, midi: 55),
  TabNote(string: 2, fret: 0, midi: 59),
  TabNote(string: 1, fret: 0, midi: 64),
];

TabScore _chordScore({bool warnings = false}) => TabScore(
  id: 'qa-six-string-chord',
  title: 'Спокойная ночь — акустическая партия',
  artist: 'Кино · учебная проверка интерфейса',
  source: 'Спокойная ночь (акустика).gp5',
  bpm: 80,
  events: List.generate(
    24,
    (i) => TabEvent(
      beat: i.toDouble(),
      duration: 1,
      measure: i ~/ 4 + 1,
      notes: _notes,
    ),
  ),
  warnings: warnings
      ? [
          'В партии есть несколько голосов. Для практики ноты объединены по времени начала; некоторые длительности могут отличаться от оригинала.',
          'Украшения, слайды и подтяжки показаны основной нотой. Для точного исполнения сверяйтесь с исходной табулатурой.',
          'Темп меняется в исходном файле. В упражнении используется начальный темп, который можно изменить в панели управления.',
        ]
      : const [],
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const capture = bool.fromEnvironment('CAPTURE_DESIGN');
  setUpAll(() async {
    // Match the native macOS San Francisco typography and Material icons.
    final sfFont = File('/System/Library/Fonts/SFNS.ttf');
    if (await sfFont.exists()) {
      await (FontLoader(
        '.AppleSystemUIFont',
      )..addFont(sfFont.readAsBytes().then(ByteData.sublistView))).load();
    }
    File? iconFile;
    var cursor = Directory(Platform.resolvedExecutable).parent;
    for (var depth = 0; depth < 6; depth++) {
      final candidate = File(
        '${cursor.path}/artifacts/material_fonts/MaterialIcons-Regular.otf',
      );
      if (await candidate.exists()) {
        iconFile = candidate;
        break;
      }
      final cacheCandidate = File(
        '${cursor.path}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
      );
      if (await cacheCandidate.exists()) {
        iconFile = cacheCandidate;
        break;
      }
      cursor = cursor.parent;
    }
    if (iconFile != null) {
      await (FontLoader(
        'MaterialIcons',
      )..addFont(iconFile.readAsBytes().then(ByteData.sublistView))).load();
    }
  });

  for (final size in [const Size(900, 680), const Size(1280, 840)]) {
    testWidgets(
      'design regressions at ${size.width.toInt()}×${size.height.toInt()}',
      (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final boundaryKey = GlobalKey();
        final audio = _DesignAudio();
        await tester.pumpWidget(
          RepaintBoundary(
            key: boundaryKey,
            child: GuitarMelodyApp(audio: audio, restoreLibrary: false),
          ),
        );
        await tester.pumpAndSettle();
        final state = tester.state<GuitarMelodyAppState>(
          find.byType(GuitarMelodyApp),
        );
        final practice = state.practice;
        final play = find.byKey(const ValueKey('play-button'));

        Future<void> snapshot(String name) async {
          expect(tester.takeException(), isNull, reason: name);
          if (!capture) return;
          await tester.runAsync(() async {
            final boundary =
                boundaryKey.currentContext!.findRenderObject()!
                    as RenderRepaintBoundary;
            final image = await boundary.toImage(pixelRatio: 1);
            final bytes = await image.toByteData(
              format: ui.ImageByteFormat.png,
            );
            final output = Directory('artifacts/design-fixes-2026-10-18');
            await output.create(recursive: true);
            await File(
              '${output.path}/${size.width.toInt()}-$name.png',
            ).writeAsBytes(bytes!.buffer.asUint8List());
            image.dispose();
          });
        }

        practice.load(_chordScore());
        await tester.pumpAndSettle();
        expect(play.hitTestable(), findsOneWidget);
        final before = tester.getRect(play);
        await snapshot('six-string-chord');
        practice.matched.addAll([40, 47, 52]);
        practice.setTempo(80);
        await tester.pumpAndSettle();
        expect(find.text('Аккорд · 3 из 6 струн'), findsOneWidget);
        expect(tester.getRect(play), before);
        await snapshot('chord-progress');
        if (size.height < 780) {
          await tester.tap(find.text('Гриф'));
          await tester.pumpAndSettle();
          expect(play.hitTestable(), findsOneWidget);
          expect(tester.getRect(play), before);
          await snapshot('compact-fretboard');
          await tester.tap(find.text('Табулатура'));
          await tester.pumpAndSettle();
        }
        await tester.tap(find.text('Слушать партию'));
        await tester.pumpAndSettle();
        expect(find.text('Воспроизвести').hitTestable(), findsOneWidget);
        await snapshot('listen-mode');
        await tester.tap(find.text('Играть самому'));
        await tester.pumpAndSettle();

        practice.load(_chordScore(warnings: true));
        await tester.pumpAndSettle();
        expect(play.hitTestable(), findsOneWidget);
        await snapshot('warnings-collapsed');
        await tester.tap(find.text('Особенности импорта · 3'));
        await tester.pumpAndSettle();
        expect(play.hitTestable(), findsOneWidget);
        expect(tester.getRect(play), before);
        await snapshot('warnings-expanded');
        await tester.drag(
          find.byKey(const ValueKey('practice-scroll')),
          const Offset(0, -500),
        );
        await tester.pumpAndSettle();
        expect(play.hitTestable(), findsOneWidget);
        expect(tester.getRect(play), before);

        audio.reportError();
        await tester.pumpAndSettle();
        expect(play.hitTestable(), findsOneWidget);
        expect(find.text('Настроить вход').hitTestable(), findsOneWidget);
        await snapshot('input-error');
        await tester.tap(find.text('Настроить вход'));
        await tester.pumpAndSettle();
        expect(find.text('Гитара и вход').hitTestable(), findsOneWidget);
        expect(audio.error, isNotNull);
        await snapshot('settings-input-error');
        await tester.tap(find.text('Воспроизведение'));
        await tester.pumpAndSettle();
        await snapshot('settings-playback');
        await tester.tap(find.text('Оформление'));
        await tester.pumpAndSettle();
        expect(find.text('Тёмная').hitTestable(), findsOneWidget);
        await snapshot('settings-appearance');
        await tester.tap(find.byTooltip('Закрыть'));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Тюнер'));
        await tester.pumpAndSettle();
        // Clear the injected failure through the same successful start path as UI.
        await tester.tap(find.text('Включить вход'));
        await tester.pumpAndSettle();
        audio.reportNote();
        await tester.pumpAndSettle();
        expect(
          find.widgetWithText(OutlinedButton, 'E4').hitTestable(),
          findsOneWidget,
        );
        await snapshot('tuner-active');

        await tester.tap(find.byTooltip('Настройки · ⌘,'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Оформление'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Тёмная'));
        await tester.pumpAndSettle();
        await snapshot('settings-dark');
        await tester.tap(find.byTooltip('Закрыть'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Практика'));
        await tester.pumpAndSettle();
        practice.load(_chordScore());
        await tester.pumpAndSettle();
        expect(play.hitTestable(), findsOneWidget);
        await snapshot('chord-dark');
        if (size.width >= 1080) {
          state.studio.toggleSidebar();
          state.studio.toggleChordPanel();
          practice.setLoop(true, start: 0, end: 2);
          await tester.pumpAndSettle();
          await snapshot('studio-console-chords');
        }
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      },
      variant: TargetPlatformVariant.only(TargetPlatform.macOS),
    );
  }
}
