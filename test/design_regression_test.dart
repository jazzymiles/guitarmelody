import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guitarmelody/main.dart';
import 'package:guitarmelody/models/chord_diagram.dart';
import 'package:guitarmelody/models/tab_score.dart';
import 'package:guitarmelody/services/audio_input.dart';
import 'package:guitarmelody/ui/chord_panel.dart';
import 'package:guitarmelody/ui/palette.dart';
import 'package:guitarmelody/ui/tab_staff.dart';

import 'app_test.dart';

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    binding.platformDispatcher.localesTestValue = const [Locale('ru')];
    addTearDown(binding.platformDispatcher.clearLocalesTestValue);
  });

  setUpAll(() async {
    final sfFont = File('/System/Library/Fonts/SFNS.ttf');
    if (await sfFont.exists()) {
      await (FontLoader(
        '.AppleSystemUIFont',
      )..addFont(sfFont.readAsBytes().then(ByteData.sublistView))).load();
    }
  });

  testWidgets(
    '62.5 Hz pitch stream notifications do not trigger StudioController notifications (C14)',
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
      await audio.start();
      await tester.pump();

      var studioNotifications = 0;
      void countStudio() => studioNotifications++;
      state.studio.addListener(countStudio);
      addTearDown(() => state.studio.removeListener(countStudio));

      for (var i = 0; i < 30; i++) {
        audio.reading = PitchReading(
          frequency: 110.0 + i * 0.1,
          midi: 45.0,
          cents: 0,
          rms: 0.08,
          peak: 0.2,
          confidence: 0.96,
          timestamp: 10.0 + i * 0.016,
        );
        audio.notifyListeners();
        await tester.pump();
      }

      expect(studioNotifications, 0);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    },
    variant: TargetPlatformVariant.only(TargetPlatform.macOS),
  );

  testWidgets(
    'WCAG contrast ratios hold for staff lines (>= 3:1) and accent text (>= 4.5:1) across all presets and themes (D02, D03)',
    (tester) async {
      for (final brightness in Brightness.values) {
        for (final preset in studioSchemePresets) {
          late StudioColors colors;
          await tester.pumpWidget(
            MaterialApp(
              locale: const Locale('ru'),
              supportedLocales: const [Locale('ru')],
              localizationsDelegates: GlobalMaterialLocalizations.delegates,
              theme: studioTheme(brightness, preset.accent),
              home: Builder(
                builder: (context) {
                  colors = StudioColors(context);
                  return const SizedBox();
                },
              ),
            ),
          );
          expect(
            contrastRatio(colors.staffLine, colors.paper),
            greaterThanOrEqualTo(3.0),
            reason: '${preset.title} $brightness staffLine vs paper',
          );
          final resolvedAccent = colors.accentText(preset.accent);
          for (final surface in [
            colors.paper,
            colors.tint,
            colors.surfaceSubtle,
            colors.fretboardSurface,
          ]) {
            expect(
              contrastRatio(resolvedAccent, surface),
              greaterThanOrEqualTo(4.5),
              reason: '${preset.title} $brightness accentText on $surface',
            );
            expect(
              contrastRatio(
                colors.accentTextOn(preset.accent, surface),
                surface,
              ),
              greaterThanOrEqualTo(4.5),
              reason: '${preset.title} $brightness accentTextOn $surface',
            );
          }
          expect(
            contrastRatio(colors.muted, colors.paper),
            greaterThanOrEqualTo(4.5),
          );
          expect(
            contrastRatio(colors.muted, colors.background),
            greaterThanOrEqualTo(4.5),
          );
        }
      }
    },
  );

  testWidgets(
    '1.5x and 2.0x text scaling fit 900x680 without RenderFlex overflow across Practice, Focus, Tuner, and Catalog (D01, D09)',
    (tester) async {
      tester.view.physicalSize = const Size(900, 680);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      for (final scale in [1.5, 2.0]) {
        final audio = AppTestAudio();
        await tester.pumpWidget(
          MediaQuery(
            data: MediaQueryData(
              size: const Size(900, 680),
              textScaler: TextScaler.linear(scale),
            ),
            child: GuitarMelodyApp(audio: audio, restoreLibrary: false),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: 'Practice at ${scale}x');

        final state = tester.state<GuitarMelodyAppState>(
          find.byType(GuitarMelodyApp),
        );

        state.studio.toggleFocus();
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: 'Focus at ${scale}x');
        state.studio.toggleFocus();
        await tester.pumpAndSettle();

        state.studio.setTuner(true);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: 'Tuner at ${scale}x');
        state.studio.setTuner(false);
        await tester.pumpAndSettle();

        state.studio.setChordCatalog(true);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: 'Catalog at ${scale}x');

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      }
    },
    variant: TargetPlatformVariant.only(TargetPlatform.macOS),
  );

  testWidgets(
    'ChordDiagramCanvas exposes string-by-string fret semantics (D04)',
    (tester) async {
      final semantics = tester.ensureSemantics();

      const voicing = ChordVoicing(
        name: 'Am',
        frets: [-1, 0, 2, 2, 1, 0],
        midiNotes: [45, 52, 57, 60, 64],
        variantLabel: 'Открытая позиция',
      );

      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('ru'),
          supportedLocales: const [Locale('ru')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          theme: studioTheme(Brightness.light),
          home: const Scaffold(
            body: Center(
              child: SizedBox(
                width: 120,
                height: 150,
                child: ChordDiagramCanvas(
                  chord: voicing,
                  accent: Color(0xffb8651b),
                ),
              ),
            ),
          ),
        ),
      );

      final desc = voicing.describeAccessibility();
      expect(desc, contains('6-я струна заглушена'));
      expect(desc, contains('5-я открытая'));
      expect(desc, contains('4-я лад 2'));
      expect(desc, contains('2-я лад 1'));
      expect(
        find.bySemanticsLabel(
          RegExp('Аппликатура аккорда Am.*6-я струна заглушена.*5-я открытая'),
        ),
        findsOneWidget,
      );
      semantics.dispose();
    },
  );

  testWidgets(
    'importError and audio errors surface in Tuner, Chord Catalog, and Empty Library; playbackError uses distinct label (D05, D11)',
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

      // D11: Playback error shows 'Ошибка звука', not 'Ошибка входа'.
      audio.playbackError = 'Сбой синтезатора';
      audio.notifyListeners();
      await tester.pumpAndSettle();
      expect(find.text('Ошибка звука'), findsOneWidget);
      expect(find.text('Ошибка входа'), findsNothing);
      audio.playbackError = null;

      // D05: Trigger an import error and verify it remains visible in Tuner, Catalog, and Empty Library.
      state.studio.setImportError('Неподдерживаемый формат файла.');
      await tester.pumpAndSettle();

      state.studio.setTuner(true);
      await tester.pumpAndSettle();
      expect(find.text('Неподдерживаемый формат файла.'), findsOneWidget);

      audio.playbackError = 'Сбой синтезатора аккордов';
      audio.notifyListeners();
      state.studio.setChordCatalog(true);
      await tester.pumpAndSettle();
      expect(find.text('Неподдерживаемый формат файла.'), findsOneWidget);
      expect(find.textContaining('Сбой синтезатора аккордов'), findsOneWidget);

      state.studio.setChordCatalog(false);
      state.studio.setTuner(false);
      for (final s in List.of(state.studio.visibleLibrary)) {
        state.studio.hideScore(s);
      }
      await tester.pumpAndSettle();
      expect(find.text('Библиотека пуста'), findsOneWidget);
      expect(find.text('Неподдерживаемый формат файла.'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    },
    variant: TargetPlatformVariant.only(TargetPlatform.macOS),
  );

  testWidgets(
    'disabling hints preserves string/fret target cue; keyboard arrows adjust measure & BPM; Escape commits typed BPM; tuner pluralizes cents (D06, D07, D10, D12, D13)',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 840);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final semantics = tester.ensureSemantics();

      final audio = AppTestAudio();
      await tester.pumpWidget(
        GuitarMelodyApp(audio: audio, restoreLibrary: false),
      );
      await tester.pumpAndSettle();
      final state = tester.state<GuitarMelodyAppState>(
        find.byType(GuitarMelodyApp),
      );

      // D06: Disabling note-name hints keeps string & fret cue visible.
      expect(state.studio.hints, isTrue);
      state.studio.toggleHints();
      await tester.pumpAndSettle();
      expect(state.studio.hints, isFalse);
      expect(find.textContaining('струна, лад'), findsWidgets);

      // D10: Heuristic suggestedStroke exposes honest recommendation label.
      const suggestedScore = TabScore(
        id: 'suggested-stroke',
        title: 'Suggested Strum',
        artist: '',
        source: 'strum.mid',
        bpm: 100,
        events: [
          TabEvent(
            beat: 0,
            duration: 1,
            measure: 1,
            chordName: 'Em',
            stroke: StrokeKind.down,
            suggestedStroke: true,
            notes: [
              TabNote(string: 6, fret: 0, midi: 40),
              TabNote(string: 5, fret: 2, midi: 47),
              TabNote(string: 4, fret: 2, midi: 52),
            ],
          ),
          TabEvent(
            beat: 4,
            duration: 1,
            measure: 2,
            notes: [TabNote(string: 1, fret: 0, midi: 64)],
          ),
        ],
      );
      state.studio.library.add(suggestedScore);
      state.studio.selectScore(suggestedScore);
      await tester.pumpAndSettle();
      expect(find.textContaining('рекомендуемый бой и штрих'), findsOneWidget);

      // D07: Keyboard arrow navigation on Measure and BPM scrub pills.
      final owner = tester.binding.renderViews.single.owner!.semanticsOwner!;
      final nodes = <SemanticsNode>[];
      void collect(SemanticsNode n) {
        nodes.add(n);
        n.visitChildren((c) {
          collect(c);
          return true;
        });
      }

      collect(owner.rootSemanticsNode!);
      final tempoNode = nodes.firstWhere(
        (n) => n.label.contains('Темп и размер такта'),
      );
      expect(
        tempoNode.getSemanticsData().hasAction(SemanticsAction.increase),
        isTrue,
      );
      owner.performAction(tempoNode.id, SemanticsAction.increase);
      await tester.pumpAndSettle();
      expect(state.practice.tempo, 101);

      // D12: Typing BPM inside TempoDialog and dismissing via Escape commits both BPM and meter.
      await tester.tap(find.byKey(const ValueKey('tempo-scrub')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.descendant(
          of: find.byType(Dialog),
          matching: find.byType(TextField),
        ),
        '128',
      );
      await tester.pump();
      await tester.tap(find.text('3/4'));
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(state.practice.tempo, 128);
      expect(state.practice.score.beatsPerBar, 3);

      // D13: Russian pluralization of cents in Tuner.
      state.studio.setTuner(true);
      await tester.pumpAndSettle();
      await audio.start();
      audio.reading = const PitchReading(
        frequency: 82.45,
        midi: 40.01,
        cents: 1.0,
        rms: 0.08,
        peak: 0.2,
        confidence: 0.98,
        timestamp: 20,
      );
      audio.notifyListeners();
      await tester.pumpAndSettle();
      expect(find.text('+1 цент'), findsOneWidget);

      audio.reading = const PitchReading(
        frequency: 82.31,
        midi: 39.98,
        cents: -2.0,
        rms: 0.08,
        peak: 0.2,
        confidence: 0.98,
        timestamp: 21,
      );
      audio.notifyListeners();
      await tester.pumpAndSettle();
      expect(find.text('−2 цента'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      semantics.dispose();
    },
    variant: TargetPlatformVariant.only(TargetPlatform.macOS),
  );

  testWidgets(
    'TabStaff horizontal scrollbar is visible immediately, jumps on track click, and drags 1:1 without creating A-B loops',
    (tester) async {
      final semantics = tester.ensureSemantics();
      var seekCount = 0;
      var loopCount = 0;

      final longScore = TabScore(
        id: 'long-scroll-score',
        title: 'Long Scroll Test',
        artist: '',
        source: 'scroll.gp5',
        bpm: 100,
        events: [
          for (var m = 1; m <= 16; m++)
            TabEvent(
              beat: (m - 1) * 4.0,
              duration: 4.0,
              measure: m,
              notes: const [TabNote(string: 1, fret: 0, midi: 64)],
            ),
        ],
      );

      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('ru'),
          supportedLocales: const [Locale('ru')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          theme: studioTheme(Brightness.light),
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 760,
                child: TabStaff(
                  score: longScore,
                  index: 0,
                  accent: const Color(0xff3479d1),
                  onSeek: (_) => seekCount++,
                  onLoopChanged: (_, {start, end}) => loopCount++,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      Set<String> visibleSemanticsLabels() {
        final owner = tester.binding.renderViews.single.owner!.semanticsOwner!;
        final labels = <String>{};
        void collect(SemanticsNode node) {
          if (node.label.isNotEmpty) labels.add(node.label);
          node.visitChildren((child) {
            collect(child);
            return true;
          });
        }

        collect(owner.rootSemanticsNode!);
        return labels;
      }

      // Initially measure 1 is in view, measure 16 is off-screen to the right.
      expect(
        visibleSemanticsLabels().any((l) => l.startsWith('Такт 1.')),
        isTrue,
      );
      expect(
        visibleSemanticsLabels().any((l) => l.startsWith('Такт 16.')),
        isFalse,
      );

      final rect = tester.getRect(find.byType(TabStaff));
      final scrollbarY = rect.bottom - 11.0;

      // 1. Clicking near the right end of the scrollbar track immediately jumps to measure 16
      //    without triggering note seek or A-B loop creation.
      await tester.tapAt(Offset(rect.right - 24, scrollbarY));
      await tester.pumpAndSettle();
      expect(
        visibleSemanticsLabels().any((l) => l.startsWith('Такт 16.')),
        isTrue,
      );
      expect(seekCount, 0);
      expect(loopCount, 0);

      // 2. Dragging the scrollbar thumb back to the left edge smoothly returns to measure 1
      //    with zero drag-slop delay and without creating an A-B loop.
      await tester.dragFrom(
        Offset(rect.right - 36, scrollbarY),
        Offset(-(rect.width - 100), 0),
      );
      await tester.pumpAndSettle();
      expect(
        visibleSemanticsLabels().any((l) => l.startsWith('Такт 1.')),
        isTrue,
      );
      expect(seekCount, 0);
      expect(loopCount, 0);

      semantics.dispose();
    },
  );

  testWidgets(
    'Fretboard Y-position never shifts when stepping across single notes, chords, rests, feedback, or A-B loops',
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

      const mixedScore = TabScore(
        id: 'layout-stability-score',
        title: 'Layout Stability',
        artist: '',
        source: 'stability.gp5',
        bpm: 100,
        events: [
          // 0: Single note (no chordBadge)
          TabEvent(
            beat: 0,
            duration: 1,
            measure: 1,
            notes: [TabNote(string: 1, fret: 0, midi: 64)],
          ),
          // 1: Named chord (shows chordBadge pill 'Аккорд F/C')
          TabEvent(
            beat: 1,
            duration: 1,
            measure: 1,
            chordName: 'F/C',
            notes: [
              TabNote(string: 5, fret: 3, midi: 48),
              TabNote(string: 4, fret: 3, midi: 53),
              TabNote(string: 3, fret: 2, midi: 57),
              TabNote(string: 2, fret: 1, midi: 60),
            ],
          ),
          // 2: Rest (empty notes)
          TabEvent(beat: 2, duration: 1, measure: 1, notes: []),
        ],
      );

      state.studio.library.add(mixedScore);
      state.studio.selectScore(mixedScore);
      await tester.pumpAndSettle();

      final baselineFretboardTop = tester.getRect(find.byType(Fretboard)).top;
      final baselineGriefTop = tester.getRect(find.text('ГРИФ')).top;

      // Step to chord event ('Аккорд F/C' badge visible): 0.0 px shift!
      state.practice.seek(1);
      await tester.pumpAndSettle();
      expect(find.text('Аккорд F/C'), findsWidgets);
      expect(tester.getRect(find.byType(Fretboard)).top, baselineFretboardTop);
      expect(tester.getRect(find.text('ГРИФ')).top, baselineGriefTop);

      // Step to rest event: 0.0 px shift!
      state.practice.seek(2);
      await tester.pumpAndSettle();
      expect(tester.getRect(find.byType(Fretboard)).top, baselineFretboardTop);
      expect(tester.getRect(find.text('ГРИФ')).top, baselineGriefTop);

      // Enable A-B loop pill in top tablature bar + active feedback text: 0.0 px shift!
      state.practice.setLoop(true, start: 0, end: 2);
      state.practice.feedback = 'Верно';
      state.practice.notifyListeners();
      await tester.pumpAndSettle();
      expect(tester.getRect(find.byType(Fretboard)).top, baselineFretboardTop);
      expect(tester.getRect(find.text('ГРИФ')).top, baselineGriefTop);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    },
    variant: TargetPlatformVariant.only(TargetPlatform.macOS),
  );
}
