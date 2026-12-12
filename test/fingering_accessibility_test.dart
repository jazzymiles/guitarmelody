import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guitarmelody/models/tab_score.dart';
import 'package:guitarmelody/ui/current_fingering.dart';
import 'package:guitarmelody/ui/palette.dart';
import 'package:guitarmelody/ui/tab_staff.dart';

const accentChoices = [
  Color(0xffd68128),
  Color(0xff3479d1),
  Color(0xffd13c85),
  Color(0xff5b6b82),
  Color(0xff27824c),
];
const chordNotes = [
  TabNote(string: 6, fret: 0, midi: 40),
  TabNote(string: 5, fret: 2, midi: 47),
  TabNote(string: 4, fret: 2, midi: 52),
  TabNote(string: 3, fret: 0, midi: 55),
  TabNote(string: 2, fret: 0, midi: 59),
  TabNote(string: 1, fret: 0, midi: 64),
];

void main() {
  test('text on every selectable accent remains readable', () {
    for (final accent in accentChoices) {
      expect(
        contrastRatio(readableForeground(accent), accent),
        greaterThanOrEqualTo(4.5),
      );
      for (final surface in [
        const Color(0xfffcfbf9),
        const Color(0xff1a1d23),
      ]) {
        expect(
          contrastRatio(readableTextColor(accent, surface), surface),
          greaterThanOrEqualTo(4.5),
        );
      }
    }
  });

  testWidgets('secondary text has enough contrast in both themes', (
    tester,
  ) async {
    for (final brightness in Brightness.values) {
      late StudioColors colors;
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('ru'),
          supportedLocales: const [Locale('ru')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          theme: studioTheme(brightness),
          home: Builder(
            builder: (context) {
              colors = StudioColors(context);
              return const SizedBox();
            },
          ),
        ),
      );
      expect(
        contrastRatio(colors.muted, colors.paper),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        contrastRatio(colors.muted, colors.background),
        greaterThanOrEqualTo(4.5),
      );
    }
  });

  testWidgets('six-string chords keep cue height and show matched strings', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 680);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    Future<void> show(
      List<TabNote> notes, {
      Set<int> matched = const {},
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('ru'),
          supportedLocales: const [Locale('ru')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          theme: studioTheme(Brightness.light),
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 720,
                child: CurrentFingering(
                  event: TabEvent(
                    beat: 0,
                    duration: 1,
                    measure: 1,
                    notes: notes,
                  ),
                  matched: matched,
                  accent: accentChoices.first,
                ),
              ),
            ),
          ),
        ),
      );
    }

    await show(chordNotes.take(1).toList());
    final singleHeight = tester.getSize(find.byType(CurrentFingering)).height;
    await show(chordNotes, matched: {40, 47, 52});
    expect(tester.getSize(find.byType(CurrentFingering)).height, singleHeight);
    expect(find.text('Аккорд · 3 из 6 струн'), findsOneWidget);
    expect(find.byIcon(Icons.check_circle), findsNWidgets(3));
    expect(find.text('6-я струна'), findsOneWidget);
    expect(find.text('1-я струна'), findsOneWidget);
    expect(find.text('Лад 0'), findsNWidgets(4));
    expect(
      tester.getRect(find.text('1-я струна')).right,
      lessThanOrEqualTo(tester.getRect(find.byType(CurrentFingering)).right),
    );
    expect(tester.takeException(), isNull);
    await show([]);
    expect(tester.getSize(find.byType(CurrentFingering)).height, singleHeight);
    expect(find.text('Пауза'), findsOneWidget);
  });

  testWidgets(
    'painted tablature exposes fret data and accessible seek actions',
    (tester) async {
      final semantics = tester.ensureSemantics();
      var selected = -1;
      const score = TabScore(
        id: 'semantics',
        title: 'Test',
        artist: '',
        source: '',
        bpm: 80,
        events: [
          TabEvent(
            beat: 0,
            duration: 1,
            measure: 1,
            notes: [TabNote(string: 6, fret: 0, midi: 40)],
          ),
          TabEvent(
            beat: 1,
            duration: 1,
            measure: 1,
            notes: [TabNote(string: 5, fret: 3, midi: 48)],
          ),
        ],
      );
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('ru'),
          supportedLocales: const [Locale('ru')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: Scaffold(
            body: TabStaff(
              score: score,
              index: 0,
              accent: accentChoices.first,
              onSeek: (index) => selected = index,
            ),
          ),
        ),
      );
      final owner = tester.binding.renderViews.single.owner!.semanticsOwner!;
      final root = owner.rootSemanticsNode!;
      final nodes = <SemanticsNode>[];
      void collect(SemanticsNode node) {
        nodes.add(node);
        node.visitChildren((child) {
          collect(child);
          return true;
        });
      }

      collect(root);
      final target = nodes.singleWhere(
        (node) => node.label.contains('5-я струна, лад 3, C3'),
      );
      expect(target.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
      owner.performAction(target.id, SemanticsAction.tap);
      expect(selected, 1);
      semantics.dispose();
    },
  );
}
