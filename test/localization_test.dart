import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guitarmelody/l10n/app_strings.dart';
import 'package:guitarmelody/main.dart';
import 'package:guitarmelody/models/chord_catalog.dart';

import 'app_test.dart' show AppTestAudio;

final _cyrillic = RegExp('[А-Яа-яЁё]');

void _checkEnglish(WidgetTester tester) {
  final labels = [
    for (final widget in tester.widgetList<RichText>(find.byType(RichText)))
      widget.text.toPlainText(),
    for (final widget in tester.widgetList<Tooltip>(find.byType(Tooltip)))
      if (widget.message != null) widget.message!,
    for (final widget in tester.widgetList<Semantics>(find.byType(Semantics)))
      if (widget.properties.label != null) widget.properties.label!,
  ];
  expect(labels.where(_cyrillic.hasMatch), isEmpty);
  expect(tester.takeException(), isNull);
}

Future<GuitarMelodyAppState> _open(
  WidgetTester tester, {
  Locale locale = const Locale('en', 'US'),
  Size size = const Size(1280, 840),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.localesTestValue = [locale];
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.platformDispatcher.clearLocalesTestValue);
  await tester.pumpWidget(
    GuitarMelodyApp(audio: AppTestAudio(), restoreLibrary: false),
  );
  await tester.pumpAndSettle();
  return tester.state<GuitarMelodyAppState>(find.byType(GuitarMelodyApp));
}

Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.tap(target);
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    final font = File('/System/Library/Fonts/SFNS.ttf');
    if (await font.exists()) {
      await (FontLoader(
        '.AppleSystemUIFont',
      )..addFont(font.readAsBytes().then(ByteData.sublistView))).load();
    }
  });

  testWidgets(
    'the language picker updates the open dialog, workspace and macOS menus',
    (tester) async {
      final state = await _open(tester, locale: const Locale('ru', 'RU'));
      expect(state.studio.language, AppLanguage.system);
      expect(find.text('Вечерний перебор'), findsWidgets);
      await _tap(tester, find.byTooltip('Настройки · ⌘,'));
      await _tap(tester, find.text('Оформление'));
      final selector = find.byKey(const ValueKey('settings-language-selector'));
      await _tap(tester, selector);
      await _tap(tester, find.text('English'));
      expect(state.studio.language, AppLanguage.english);
      expect(find.text('Language'), findsOneWidget);
      expect(find.text('Appearance'), findsOneWidget);
      _checkEnglish(tester);
      await _tap(tester, find.byTooltip('Close').last);
      expect(find.text('Evening arpeggio'), findsWidgets);
      final menus = tester.widget<PlatformMenuBar>(
        find.byType(PlatformMenuBar),
      );
      expect(
        menus.menus.map((menu) => menu.label),
        containsAll(['File', 'Practice', 'View']),
      );
      await _tap(tester, find.byTooltip('Settings · ⌘,'));
      await _tap(tester, find.text('Appearance'));
      await _tap(tester, selector);
      await _tap(tester, find.text('System default'));
      expect(state.studio.language, AppLanguage.system);
      expect(find.text('Язык'), findsOneWidget);
      await _tap(tester, find.byTooltip('Закрыть').last);

      tester.platformDispatcher.localesTestValue = const [Locale('fr', 'FR')];
      await tester.pumpAndSettle();
      expect(find.text('Evening arpeggio'), findsWidgets);
      state.studio.setLanguage(AppLanguage.russian);
      await tester.pumpAndSettle();
      expect(find.text('Вечерний перебор'), findsWidgets);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.macOS),
  );

  for (final size in [const Size(1280, 840), const Size(900, 680)]) {
    testWidgets(
      'English labels, cues and tooltips fit ${size.width.toInt()}×${size.height.toInt()}',
      (tester) async {
        final state = await _open(tester, size: size);
        expect(find.text('Evening arpeggio'), findsWidgets);
        for (final mode in ['Wait', 'Rhythm', 'Listen']) {
          await _tap(tester, find.text(mode));
          _checkEnglish(tester);
        }
        await _tap(tester, find.byKey(const ValueKey('tempo-scrub')));
        expect(find.text('Tempo and time signature'), findsOneWidget);
        _checkEnglish(tester);
        await _tap(tester, find.text('Done'));
        await _tap(tester, find.text('Tuner'));
        expect(find.text('Tune your guitar'), findsOneWidget);
        _checkEnglish(tester);
        await _tap(tester, find.byTooltip('Settings · ⌘,'));
        expect(find.text('Guitar input'), findsOneWidget);
        _checkEnglish(tester);
        await _tap(tester, find.text('Playback'));
        expect(find.text('Acoustic guitar'), findsOneWidget);
        _checkEnglish(tester);
        await _tap(tester, find.byTooltip('Close').last);
        await _tap(tester, find.text('Practice'));
        await _tap(tester, find.byTooltip('Chord catalog'));
        await _tap(tester, find.text('Minor'));
        await _tap(tester, find.text('A'));
        expect(find.text('Am'), findsOneWidget);
        expect(find.byTooltip('Next Am shape'), findsOneWidget);
        _checkEnglish(tester);
        state.studio.setLanguage(AppLanguage.russian);
        await tester.pumpAndSettle();
        expect(find.text('Am'), findsOneWidget);
        expect(find.byTooltip('Следующий вариант Am'), findsOneWidget);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.macOS),
    );
  }

  testWidgets('a custom title survives a locale change, diagnostics switch', (
    tester,
  ) async {
    final state = await _open(tester);
    final id = state.practice.score.id;
    state.studio.renameScore(id, 'Верно');
    state.studio.setImportError('Не удалось прочитать файл.');
    await tester.pumpAndSettle();
    expect(find.text('Верно'), findsWidgets);
    expect(find.text('Could not read the file.'), findsOneWidget);
    state.studio.setLanguage(AppLanguage.russian);
    await tester.pumpAndSettle();
    expect(find.text('Верно'), findsWidgets);
    expect(find.text('Не удалось прочитать файл.'), findsOneWidget);
    expect(state.practice.score.id, id);
  });

  test(
    'every catalog fingering uses the original chord symbol in both languages',
    () {
      for (final entry in ChordCatalog.all) {
        expect(entry.name, '${entry.rootName}${entry.suffix}');
        for (final voicing in entry.variants) {
          expect(voicing.name, entry.name);
          expect(voicing.describeAccessibility(), contains(entry.name));
          final en = voicing.describeAccessibility(english: true);
          expect(en, contains('Chord fingering for ${entry.name},'));
          expect(en, isNot(matches(_cyrillic)));
          expect(voicing.englishVariantLabel, isNotEmpty);
        }
      }
    },
  );
}
