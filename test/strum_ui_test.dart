import 'dart:io';

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show RichText;
import 'package:flutter_test/flutter_test.dart';
import 'package:guitarmelody/l10n/app_strings.dart';
import 'package:guitarmelody/main.dart';
import 'package:guitarmelody/models/tab_score.dart';
import 'package:guitarmelody/services/practice_controller.dart';

import 'app_test.dart' show AppTestAudio;

final _score = TabScore(
  id: 'stroke-cues',
  title: 'Stroke cues',
  artist: '',
  source: '',
  bpm: 90,
  events: [
    for (final (i, stroke) in [
      StrokeKind.down,
      StrokeKind.up,
      StrokeKind.arpeggio,
      StrokeKind.none,
    ].indexed)
      TabEvent(
        beat: i.toDouble(),
        duration: 1,
        measure: 1,
        stroke: stroke,
        suggestedStroke: i == 1,
        chordName: 'Em',
        notes: const [
          TabNote(string: 6, fret: 0, midi: 40),
          TabNote(string: 5, fret: 2, midi: 47),
          TabNote(string: 4, fret: 2, midi: 52),
        ],
      ),
  ],
);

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
    'only written strums show targets and unclear strokes stay neutral',
    (tester) async {
      void expectVisible(Finder finder) {
        expect(finder, findsOne);
        final label = tester.renderObject<RenderParagraph>(
          find.descendant(of: finder, matching: find.byType(RichText)),
        );
        expect(
          label.didExceedMaxLines,
          isFalse,
          reason: label.text.toPlainText(),
        );
      }

      tester.view.physicalSize = const Size(900, 680);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final audio = AppTestAudio();
      await tester.pumpWidget(
        GuitarMelodyApp(audio: audio, restoreLibrary: false),
      );
      final app = tester.state<GuitarMelodyAppState>(
        find.byType(GuitarMelodyApp),
      );
      app.studio
        ..setLanguage(AppLanguage.english)
        ..selectScore(_score);
      await audio.start();
      await tester.pumpAndSettle();
      expectVisible(find.text('↓ Down  ·  Chord Em'));
      expect(find.semantics.byLabel(RegExp(r'Bar 1\. Downstroke\.')), findsOne);
      expect(
        find.semantics.byLabel(RegExp(r'Suggestion\. Upstroke\.')),
        findsOne,
      );
      expect(find.semantics.byLabel(RegExp(r'Bar 1\. Arpeggio\.')), findsOne);
      expect(find.semantics.byLabel(RegExp(r'Bar 1\. String 6')), findsOne);
      final practice = app.practice;
      practice
        ..seek(1)
        ..correct = 1
        ..unclearStrokes = 1
        ..notifyListeners();
      await tester.pumpAndSettle();
      expect(find.textContaining('↑ Up'), findsNothing);
      expect(find.textContaining('Direction —  ·  Unclear 1'), findsOne);
      practice
        ..seek(0)
        ..correctStrokes = 1
        ..wrongStrokes = 1
        ..mistakes = 1
        ..missedStroke = StrokeKind.down
        ..feedback = 'Верно'
        ..notifyListeners();
      await tester.pumpAndSettle();
      expect(find.text('Strum down ↓'), findsOne);
      expect(find.text('Correct'), findsNothing);
      expectVisible(find.textContaining('Direction 1/2  ·  Unclear 1'));
      expect(
        find.semantics.byLabel(RegExp(r'1 correct, 1 wrong, 1 unclear')),
        findsOne,
      );
      app.studio.setLanguage(AppLanguage.russian);
      await tester.pumpAndSettle();
      expect(find.text('Нужно вниз ↓'), findsOne);
      expectVisible(find.textContaining('Направление 1/2  ·  Неясно 1'));
      expect(
        find.semantics.byLabel(RegExp(r'Такт 1\. Подсказка\. Удар вверх\.')),
        findsOne,
      );
      practice
        ..setMode(PracticeMode.rhythm)
        ..missedStroke = StrokeKind.up
        ..notifyListeners();
      await tester.pumpAndSettle();
      expectVisible(find.text('↓ Вниз  ·  Аккорд Em'));
      expectVisible(find.text('Нужно было вверх ↑'));
      practice
        ..correct = 442
        ..mistakes = 10
        ..correctStrokes = 327
        ..wrongStrokes = 10
        ..unclearStrokes = 115
        ..completed = true
        ..notifyListeners();
      await tester.pumpAndSettle();
      expectVisible(find.textContaining('Направление 327/337  ·  Неясно 115'));
      expect(find.text('Нужно было вверх ↑'), findsOne);
      expect(find.textContaining('Отличная работа'), findsNothing);
      expect(find.textContaining('↓ Вниз'), findsNothing);
      expect(tester.takeException(), isNull);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.macOS),
  );
}
