import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guitarmelody/main.dart';
import 'package:guitarmelody/models/tab_score.dart';
import 'package:guitarmelody/services/audio_input.dart';
import 'package:guitarmelody/services/practice_controller.dart';

class AppTestAudio extends AudioInput {
  final played = <int>[];
  final playedSounds = <PlaybackSound>[];
  bool _alive = true;

  AppTestAudio() {
    devices = const [
      AudioInputDevice(id: 'usb', name: 'USB Guitar Interface', channels: 2),
      AudioInputDevice(id: 'mic', name: 'Built-in Microphone', channels: 1),
    ];
    selectedDeviceId = 'usb';
  }

  @override
  Future<void> refreshDevices() async {
    notifyListeners();
  }

  @override
  Future<void> start({String? deviceId, int channel = 0}) async {
    selectedDeviceId = deviceId ?? selectedDeviceId;
    this.channel = channel;
    isRunning = true;
    notifyListeners();
  }

  @override
  Future<void> stop() async {
    isRunning = false;
    reading = null;
    if (_alive) notifyListeners();
  }

  @override
  Future<void> playNotes(List<int> midi, {double duration = .4}) async {
    played.addAll(midi);
    playedSounds.add(playbackSound);
  }

  @override
  Future<bool> setPlaybackSound(PlaybackSound sound) async {
    playbackSound = sound;
    notifyListeners();
    return true;
  }

  @override
  Future<void> silencePlayback() async {}

  @override
  void dispose() {
    _alive = false;
    super.dispose();
  }

  void note() {
    reading = const PitchReading(
      frequency: 82.4,
      midi: 40,
      cents: -1,
      rms: .08,
      peak: .2,
      confidence: .98,
      timestamp: 1,
    );
    notifyListeners();
  }
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    binding.platformDispatcher.localesTestValue = const [Locale('ru')];
    addTearDown(binding.platformDispatcher.clearLocalesTestValue);
  });
  setUpAll(() async {
    // Load macOS San Francisco so layout metrics match the native app.
    final sfFont = File('/System/Library/Fonts/SFNS.ttf');
    if (await sfFont.exists()) {
      await (FontLoader(
        '.AppleSystemUIFont',
      )..addFont(sfFont.readAsBytes().then(ByteData.sublistView))).load();
    }
  });
  for (final size in [const Size(1280, 840), const Size(900, 680)]) {
    testWidgets(
      'practice, library, tuner and settings fit ${size.width.toInt()}×${size.height.toInt()}',
      (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final audio = AppTestAudio();
        await tester.pumpWidget(
          GuitarMelodyApp(audio: audio, restoreLibrary: false),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('Вечерний перебор'), findsWidgets);

        if (size.width >= 1080) {
          await tester.tap(find.text('Знакомство со струнами'));
        } else {
          await tester.tap(find.byTooltip('Библиотека'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Знакомство со струнами').last);
        }
        await tester.pumpAndSettle();
        expect(find.text('Открытые струны · первые шаги'), findsWidgets);
        expect(tester.takeException(), isNull);

        await tester.ensureVisible(find.text('Начать игру'));
        await tester.tap(find.text('Начать игру'));
        await tester.pumpAndSettle();
        expect(audio.isRunning, isTrue);
        expect(find.text('Пауза'), findsOneWidget);
        await tester.tap(find.text('Пауза'));
        await tester.pumpAndSettle();
        expect(find.text('Начать игру'), findsOneWidget);
        await audio.stop();
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.byTooltip('Режим фокуса · ⌘⇧F'));
        await tester.tap(find.byTooltip('Режим фокуса · ⌘⇧F'));
        await tester.pumpAndSettle();
        expect(find.text('GuitarMelody'), findsNothing);
        expect(find.byTooltip('Выйти из фокуса'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.tap(find.byTooltip('Выйти из фокуса'));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Тюнер'));
        await tester.pumpAndSettle();
        expect(find.text('Настройте гитару'), findsOneWidget);
        await tester.ensureVisible(find.text('Включить вход'));
        await tester.tap(find.text('Включить вход'));
        await tester.pumpAndSettle();
        expect(audio.isRunning, isTrue);
        audio.note();
        await tester.pumpAndSettle();
        expect(find.text('Струна настроена'), findsOneWidget);
        await tester.ensureVisible(find.widgetWithText(OutlinedButton, 'E2'));
        await tester.tap(find.widgetWithText(OutlinedButton, 'E2'));
        await tester.pumpAndSettle();
        expect(audio.played.last, 40);
        expect(tester.takeException(), isNull);

        await tester.tap(find.byTooltip('Настройки · ⌘,'));
        await tester.pumpAndSettle();
        expect(find.text('Настройки'), findsOneWidget);
        expect(find.text('USB Guitar Interface'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.tap(find.text('Воспроизведение'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Акустическая гитара').last);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Исходный тон').last);
        await tester.pumpAndSettle();
        expect(audio.playbackSound, PlaybackSound.reference);
        await tester.tap(find.text('Послушать звук'));
        await tester.pumpAndSettle();
        expect(audio.playedSounds.last, PlaybackSound.reference);
        expect(audio.played.sublist(audio.played.length - 6), [
          40,
          47,
          52,
          55,
          59,
          64,
        ]);
        await tester.tap(find.text('Гитара и вход'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Вход 1'));
        await tester.tap(find.text('Вход 1'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Вход 2').last);
        await tester.pumpAndSettle();
        expect(audio.channel, 1);
        await tester.tap(find.text('Оформление'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Тёмная'));
        await tester.tap(find.text('Тёмная'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await tester.tap(find.byTooltip('Закрыть').last);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Практика'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await tester.ensureVisible(find.byTooltip('Звук воспроизведения'));
        await tester.tap(find.byTooltip('Звук воспроизведения'));
        await tester.pumpAndSettle();
        await tester.tap(
          find.widgetWithText(
            CheckedPopupMenuItem<PlaybackSound>,
            'Чистая электрогитара',
          ),
        );
        await tester.pumpAndSettle();
        expect(audio.playbackSound, PlaybackSound.electric);
        expect(find.text('Электрогитара'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      },
      variant: TargetPlatformVariant.only(TargetPlatform.macOS),
    );
  }
  testWidgets(
    'rename keeps position; remove and undo restore the current score',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 840);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        GuitarMelodyApp(audio: AppTestAudio(), restoreLibrary: false),
      );
      await tester.pumpAndSettle();
      final state = tester.state<GuitarMelodyAppState>(
        find.byType(GuitarMelodyApp),
      );
      state.practice.seek(3);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Действия: Вечерний перебор'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Переименовать'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Вечерний перебор'),
        'Мой перебор',
      );
      await tester.tap(find.text('Сохранить'));
      await tester.pumpAndSettle();
      expect(state.practice.index, 3);
      expect(state.practice.score.title, 'Мой перебор');
      await tester.tap(find.byTooltip('Действия: Мой перебор'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Убрать из библиотеки'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Действия: Мой перебор'), findsNothing);
      expect(state.practice.score.id, isNot('evening-arpeggio'));
      await tester.tap(find.text('Отменить'));
      await tester.pumpAndSettle();
      expect(state.practice.score.title, 'Мой перебор');
      expect(state.practice.index, 3);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    },
    variant: TargetPlatformVariant.only(TargetPlatform.macOS),
  );

  testWidgets(
    'keyboard shortcuts ignore search field and tuner; focus from tuner exits tuner safely',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 840);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final audio = AppTestAudio();
      await tester.pumpWidget(
        GuitarMelodyApp(audio: audio, restoreLibrary: false),
      );
      await tester.pumpAndSettle();
      final state = tester.state<GuitarMelodyAppState>(
        find.byType(GuitarMelodyApp),
      );

      // Typing space inside the library search field must not start practice.
      await tester.tap(find.byType(TextField));
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pumpAndSettle();
      expect(state.practice.running, isFalse);

      // On the tuner screen, Space must not start practice in the background,
      // and null frequency on a PitchReading must not crash.
      await tester.tap(find.text('Тюнер'));
      await tester.pumpAndSettle();
      audio.isRunning = true;
      audio.reading = const PitchReading(
        midi: 40,
        rms: .08,
        peak: .2,
        confidence: .98,
        timestamp: 2,
      );
      audio.notifyListeners();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pumpAndSettle();
      expect(state.practice.running, isFalse);

      // Cmd+Shift+F from Tuner must switch to Practice focus mode so exit is reachable.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
      await tester.pumpAndSettle();
      expect(find.byTooltip('Выйти из фокуса'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    },
    variant: TargetPlatformVariant.only(TargetPlatform.macOS),
  );

  testWidgets(
    'multi-track selector switches guitar parts and metronome/count-in toggle from UI',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 840);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final audio = AppTestAudio();
      await tester.pumpWidget(
        GuitarMelodyApp(audio: audio, restoreLibrary: false),
      );
      await tester.pumpAndSettle();
      final state = tester.state<GuitarMelodyAppState>(
        find.byType(GuitarMelodyApp),
      );

      const rhythmEvent = TabEvent(
        beat: 0,
        duration: 1,
        measure: 1,
        notes: [TabNote(string: 6, fret: 0, midi: 40)],
      );
      const leadEvent = TabEvent(
        beat: 0,
        duration: 1,
        measure: 1,
        notes: [TabNote(string: 1, fret: 12, midi: 76)],
      );
      const multiScore = TabScore(
        id: 'file-duet.gp5',
        title: 'Дуэт гитар',
        artist: 'Кино',
        source: 'duet.gp5',
        bpm: 96,
        events: [rhythmEvent],
        tracks: [
          TabTrack(id: 'track-0', name: 'Ритм-гитара', events: [rhythmEvent]),
          TabTrack(
            id: 'track-1',
            name: 'Соло-гитара',
            events: [leadEvent, leadEvent],
          ),
        ],
      );
      state.studio.library.add(multiScore);
      state.studio.selectScore(multiScore);
      await tester.pumpAndSettle();

      expect(find.text('Ритм-гитара'), findsOneWidget);
      expect(find.text('1/2'), findsOneWidget);
      expect(state.practice.current.notes.single.midi, 40);

      await tester.tap(find.byTooltip('Выбрать дорожку'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(
          CheckedPopupMenuItem<int>,
          '2. Соло-гитара · 2 ноты',
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Соло-гитара'), findsOneWidget);
      expect(find.text('2/2'), findsOneWidget);
      expect(state.practice.current.notes.single.midi, 76);

      // Toggle metronome directly on transport bar and count-in inside tempo dialog.
      expect(state.practice.metronome, isFalse);
      await tester.tap(find.byTooltip('Метроном'));
      await tester.pumpAndSettle();
      expect(state.practice.metronome, isTrue);

      await tester.tap(find.text('96'));
      await tester.pumpAndSettle();
      expect(find.text('В вашем темпе'), findsOneWidget);
      await tester.tap(find.text('Отсчёт перед стартом'));
      await tester.pumpAndSettle();
      expect(state.practice.countIn, isTrue);
      await tester.tap(find.text('Готово'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    },
    variant: TargetPlatformVariant.only(TargetPlatform.macOS),
  );

  testWidgets(
    'removing all scores while in focus mode exits focus mode and exposes exit fallback',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 840);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final audio = AppTestAudio();
      await tester.pumpWidget(
        GuitarMelodyApp(audio: audio, restoreLibrary: false),
      );
      await tester.pumpAndSettle();
      final state = tester.state<GuitarMelodyAppState>(
        find.byType(GuitarMelodyApp),
      );

      state.studio.toggleFocus();
      await tester.pumpAndSettle();
      expect(state.studio.focus, isTrue);

      for (final item in List.of(state.studio.visibleLibrary)) {
        state.studio.hideScore(item);
      }
      await tester.pumpAndSettle();
      expect(state.studio.visibleLibrary, isEmpty);
      expect(state.studio.focus, isFalse);
      expect(find.text('Библиотека пуста'), findsOneWidget);

      // Even if focus mode is re-entered via shortcut on an empty library,
      // an explicit exit button remains visible.
      state.studio.toggleFocus(fromShortcut: true);
      await tester.pumpAndSettle();
      expect(find.text('Выйти из фокуса'), findsOneWidget);
      await tester.tap(find.text('Выйти из фокуса'));
      await tester.pumpAndSettle();
      expect(state.studio.focus, isFalse);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    },
    variant: TargetPlatformVariant.only(TargetPlatform.macOS),
  );

  testWidgets(
    'speed trainer UI, macOS PlatformMenuBar, and native drag-and-drop work end to end',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 840);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final audio = AppTestAudio();
      await tester.pumpWidget(
        GuitarMelodyApp(audio: audio, restoreLibrary: false),
      );
      await tester.pumpAndSettle();
      final state = tester.state<GuitarMelodyAppState>(
        find.byType(GuitarMelodyApp),
      );

      // 1. Verify macOS PlatformMenuBar structure and callbacks.
      final menuBar = tester.widget<PlatformMenuBar>(
        find.byType(PlatformMenuBar),
      );
      final topLabels = menuBar.menus.map((m) => m.label).toList();
      expect(
        topLabels,
        containsAll(['GuitarMelody', 'Файл', 'Практика', 'Вид']),
      );
      final viewMenu =
          menuBar.menus.firstWhere((m) => m.label == 'Вид') as PlatformMenu;
      final tunerItem = viewMenu.menus
          .whereType<PlatformMenuItemGroup>()
          .expand((g) => g.members)
          .whereType<PlatformMenuItem>()
          .firstWhere((item) => item.label.endsWith('Тюнер'));
      tunerItem.onSelected!();
      await tester.pumpAndSettle();
      expect(state.studio.tuner, isTrue);
      tunerItem.onSelected!();
      await tester.pumpAndSettle();
      expect(state.studio.tuner, isFalse);

      // 2. Enable Speed Trainer inside the Loop A–B dialog.
      await tester.tap(find.byTooltip('Повтор фрагмента A–B'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Повтор A–B'));
      await tester.pumpAndSettle();
      expect(find.text('Автоускорение темпа'), findsOneWidget);
      await tester.tap(find.text('Автоускорение темпа'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('+10 BPM'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Готово'));
      await tester.pumpAndSettle();

      expect(state.practice.isSpeedTrainerActive, isTrue);
      expect(state.practice.speedTrainerStep, 10);
      expect(
        find.text('→${state.practice.speedTrainerTargetTempo.round()}'),
        findsOneWidget,
      );

      // 3. Exercise native Drag-and-Drop hover overlay, dropped file import, and error banner.
      const codec = StandardMethodCodec();
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

      await messenger.handlePlatformMessage(
        'guitarmelody/import',
        codec.encodeMethodCall(const MethodCall('dragHover', true)),
        (_) {},
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('file-drop-overlay')), findsOneWidget);
      expect(
        find.text('Отпустите файл, чтобы открыть табулатуру'),
        findsOneWidget,
      );

      const droppedAscii = '''
e|-0-3-|
B|-----|
G|-----|
D|-----|
A|-----|
E|-----|
''';
      await messenger.handlePlatformMessage(
        'guitarmelody/import',
        codec.encodeMethodCall(
          MethodCall('openDroppedFile', {
            'filename': 'dropped-riff.tab',
            'bytes': Uint8List.fromList(utf8.encode(droppedAscii)),
          }),
        ),
        (_) {},
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('file-drop-overlay')), findsNothing);
      expect(state.practice.score.source, 'dropped-riff.tab');
      expect(state.practice.score.events, hasLength(2));

      await messenger.handlePlatformMessage(
        'guitarmelody/import',
        codec.encodeMethodCall(
          const MethodCall(
            'dropError',
            'Папки не поддерживаются. Перетащите файл табулатуры.',
          ),
        ),
        (_) {},
      );
      await tester.pumpAndSettle();
      expect(
        find.text('Папки не поддерживаются. Перетащите файл табулатуры.'),
        findsOneWidget,
      );

      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    },
    variant: TargetPlatformVariant.only(TargetPlatform.macOS),
  );

  testWidgets(
    'studio LCD console, collapsible library, chord drawer, BPM mode, TAP tempo, and tab drag/A-B handles work end to end',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 840);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final audio = AppTestAudio();
      await tester.pumpWidget(
        GuitarMelodyApp(audio: audio, restoreLibrary: false),
      );
      await tester.pumpAndSettle();

      final state = tester.state<GuitarMelodyAppState>(
        find.byType(GuitarMelodyApp),
      );

      // 1. Load a multi-measure chord progression score so chords exist.
      const chordProgressionTab = '''Title: Chord Song
BPM: 96
e|-0---0---3---2---|
B|-0---1---0---3---|
G|-0---0---0---2---|
D|-2---2---0---0---|
A|-2---3---2-------|
E|-0-------3-------|

e|-0---0---3---0---|
B|-1---1---0---0---|
G|-2---0---0---0---|
D|-2---2---0---2---|
A|-0---3---2---2---|
E|---------3---0---|
''';
      await state.studio.importBytes(
        Uint8List.fromList(utf8.encode(chordProgressionTab)),
        rawFilename: 'chords.tab',
      );
      await tester.pumpAndSettle();

      // 2. Left Library sidebar can be manually hidden & restored, and Open Tabs is first icon on the left!
      final openRect = tester.getRect(find.byTooltip('Открыть табы · ⌘O'));
      final libRect = tester.getRect(find.byTooltip('Скрыть библиотеку'));
      expect(openRect.left, lessThan(libRect.left));
      expect(find.text('GuitarMelody'), findsNothing);

      expect(state.studio.sidebarVisible, isTrue);
      await tester.tap(find.byTooltip('Скрыть библиотеку'));
      await tester.pumpAndSettle();
      expect(state.studio.sidebarVisible, isFalse);
      await tester.tap(find.byTooltip('Библиотека'));
      await tester.pumpAndSettle();
      expect(state.studio.sidebarVisible, isTrue);

      // Starting practice automatically collapses the left library sidebar.
      await tester.tap(find.byKey(const ValueKey('play-button')));
      await tester.pumpAndSettle();
      expect(state.practice.running, isTrue);
      expect(state.studio.sidebarVisible, isFalse);
      await tester.tap(find.byKey(const ValueKey('play-button')));
      await tester.pumpAndSettle();
      expect(state.practice.running, isFalse);

      // 3. Toggle unobtrusive chord names in tab and open bottom ScoreChordDeck with occurrence stepper.
      expect(state.studio.showChordHighlights, isTrue);
      await tester.tap(find.text('Аккорды в табе'));
      await tester.pumpAndSettle();
      expect(state.studio.showChordHighlights, isFalse);
      await tester.tap(find.text('Аккорды в табе'));
      await tester.pumpAndSettle();
      expect(state.studio.showChordHighlights, isTrue);

      await tester.tap(find.textContaining('Аккорды партии · '));
      await tester.pumpAndSettle();
      expect(state.studio.showChordPanel, isTrue);
      expect(find.byKey(const ValueKey('score-chord-deck')), findsOneWidget);
      expect(find.text('×2'), findsWidgets);

      // Step forward & backward across occurrences of Em in the score!
      final nextEm = find.byTooltip('Следующее вхождение Em');
      await tester.ensureVisible(nextEm);
      await tester.tap(nextEm);
      await tester.pumpAndSettle();
      expect(state.practice.index, greaterThan(0));
      final prevEm = find.byTooltip('Предыдущее вхождение Em');
      await tester.tap(prevEm);
      await tester.pumpAndSettle();
      expect(state.practice.index, 0);

      // 4. Open Fullscreen Chord Catalog right next to Metronome, filter, flip variants, audition, and close.
      final metroRect = tester.getRect(find.byTooltip('Метроном'));
      final catalogBtn = find.byTooltip('Каталог аккордов');
      expect(tester.getRect(catalogBtn).left, greaterThan(metroRect.left));
      await tester.tap(catalogBtn);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('chord-catalog-fullscreen')),
        findsOneWidget,
      );
      await tester.tap(find.text('Минор'));
      await tester.pumpAndSettle();
      final nextAmVariant = find.byTooltip('Следующий вариант Am');
      expect(nextAmVariant, findsOneWidget);
      await tester.tap(nextAmVariant);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Am'));
      await tester.pumpAndSettle();
      expect(audio.played, isNotEmpty);
      await tester.tap(find.text('Закрыть'));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('chord-catalog-fullscreen')),
        findsNothing,
      );

      // 5. Scrub Measure and Tempo by dragging left/right in the header console, plus Tempo dialog!
      await tester.tap(find.text('В темпе'));
      await tester.pumpAndSettle();
      expect(state.practice.mode, PracticeMode.rhythm);
      expect(find.text('Играть в BPM'), findsOneWidget);

      final initialTempo = state.practice.tempo;
      await tester.drag(
        find.byKey(const ValueKey('tempo-scrub')),
        const Offset(70, 0),
      );
      await tester.pumpAndSettle();
      expect(state.practice.tempo, greaterThan(initialTempo));

      await tester.drag(
        find.byKey(const ValueKey('measure-scrub')),
        const Offset(40, 0),
      );
      await tester.pumpAndSettle();
      expect(state.practice.current.measure, 2);

      await tester.tap(find.byKey(const ValueKey('tempo-scrub')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, '114');
      await tester.tap(find.text('6/8'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Готово'));
      await tester.pumpAndSettle();
      expect(state.practice.tempo, 114);
      expect(state.practice.score.beatsPerBar, 6);
      expect(state.practice.score.beatUnit, 8);

      // 6. Draw A–B loop directly across the tablature body!
      final staffFinder = find.bySemanticsLabel(
        RegExp('Табулатура\\. Перетаскивайте мышкой'),
      );
      await tester.ensureVisible(staffFinder);
      expect(staffFinder, findsOneWidget);
      final staffRect = tester.getRect(staffFinder);
      await tester.timedDragFrom(
        Offset(staffRect.left + 160, staffRect.top + 110),
        const Offset(260, 0),
        const Duration(milliseconds: 180),
      );
      await tester.pumpAndSettle();
      expect(state.practice.loop, isTrue);
      expect(state.practice.loopEnd, greaterThan(state.practice.loopStart));

      // 7. Dropping a MusicXML file with out-of-range B1 opens the file AND displays the warning notice.
      const lowB1Xml = '''<?xml version="1.0" encoding="UTF-8"?>
<score-partwise version="4.0">
  <part-list><score-part id="P1"><part-name>Guitar</part-name></score-part></part-list>
  <part id="P1">
    <measure number="1">
      <attributes><divisions>1</divisions></attributes>
      <note><pitch><step>B</step><octave>1</octave></pitch><duration>2</duration></note>
      <note><pitch><step>E</step><octave>4</octave></pitch><duration>2</duration></note>
    </measure>
  </part>
</score-partwise>''';
      await state.studio.handleDroppedFile(
        Uint8List.fromList(utf8.encode(lowB1Xml)),
        rawFilename: 'low_b1.musicxml',
      );
      await tester.pumpAndSettle();
      expect(state.practice.score.source, 'low_b1.musicxml');
      expect(state.practice.score.events, hasLength(2));
      expect(
        find.textContaining('Нота B1 вне диапазона шестиструнной гитары'),
        findsOneWidget,
      );

      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    },
    variant: TargetPlatformVariant.only(TargetPlatform.macOS),
  );
}
