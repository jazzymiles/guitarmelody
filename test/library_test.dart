import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guitarmelody/models/library_metadata.dart';
import 'package:guitarmelody/models/tab_score.dart';
import 'package:guitarmelody/services/library_store.dart';
import 'package:guitarmelody/ui/library_panel.dart';
import 'package:guitarmelody/ui/palette.dart';

TabScore _score(String filename) => TabScore(
  id: 'file-$filename',
  title: 'Спокойная ночь',
  artist: 'Кино',
  source: filename,
  bpm: 80,
  events: const [TabEvent(beat: 0, duration: 1, measure: 1, notes: [])],
);

void main() {
  test(
    'display names and hidden entries persist without changing tab files',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'guitarmelody-library-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final store = LibraryStore(directory: directory);
      final score = _score('Спокойная ночь (акустика).gp5');
      final bytes = Uint8List.fromList([1, 4, 8, 16]);
      await store.save(score.source, bytes);

      final metadata = LibraryMetadata();
      metadata.rename(score.id, '  Ночь — акустика  ');
      metadata.hide(score.id);
      await store.savePreferences({
        'theme': 'dark',
        ...metadata.toPreferences(),
      });

      final preferences = await store.preferences();
      final restored = LibraryMetadata.fromPreferences(preferences);
      expect(preferences['theme'], 'dark');
      expect(restored.titleFor(score), 'Ночь — акустика');
      expect(restored.isHidden(score.id), isTrue);
      final renamed = restored.displayScore(score);
      expect(renamed.source, score.source);
      expect(renamed.id, score.id);
      expect(renamed.events, same(score.events));
      expect(score.title, 'Спокойная ночь');
      final savedFiles = await store.files();
      expect(savedFiles, hasLength(1));
      expect(await savedFiles.single.readAsBytes(), bytes);

      restored.restore(score.id);
      await store.savePreferences(restored.toPreferences());
      expect(
        LibraryMetadata.fromPreferences(
          await store.preferences(),
        ).isHidden(score.id),
        isFalse,
      );
      expect(await savedFiles.single.readAsBytes(), bytes);
    },
  );

  test(
    'NFD Cyrillic filenames and concurrent preference saves stay consistent',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'guitarmelody-nfd-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final store = LibraryStore(directory: directory);
      // macOS APFS decomposed 'й' (и + U+0306) and bracketed version suffix
      const nfdName = 'Спокои\u0306ная ночь [fingerstyle].gp5';
      final savedName = await store.save(
        nfdName,
        Uint8List.fromList([7, 8, 9]),
      );
      expect(savedName, LibraryStore.sanitizeName(nfdName));
      expect(savedName, contains('Спокои\u0306ная'));
      final files = await store.files();
      expect(files.single.uri.pathSegments.last, savedName);

      await Future.wait([
        for (var i = 0; i < 10; i++)
          store.savePreferences({'index': i, 'score': 'file-$savedName'}),
      ]);
      final prefs = await store.preferences();
      expect(prefs['score'], 'file-$savedName');
      expect(prefs['index'], 9);
    },
  );

  test('old or partially invalid preferences keep library available', () {
    final score = _score('original.tab');
    final legacy = LibraryMetadata.fromPreferences({'theme': 'light'});
    expect(legacy.displayScore(score), same(score));
    expect(legacy.hiddenIds, isEmpty);
    final recovered = LibraryMetadata.fromPreferences({
      'libraryTitles': {score.id: '   ', 'valid': 'Keep me', 'broken': 123},
      'hiddenScores': ['hidden', 123, null],
    });
    expect(recovered.titleFor(score), score.title);
    expect(recovered.titles, {'valid': 'Keep me'});
    expect(recovered.hiddenIds, {'hidden'});
  });

  testWidgets(
    'library distinguishes versions and searches source filename',
    (tester) async {
      final acoustic = _score('quiet-acoustic.gp5');
      final electric = _score('quiet-electric.gpx');
      TabScore? selected;
      TabScore? renamed;
      TabScore? removed;
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('ru'),
          supportedLocales: const [Locale('ru')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          theme: studioTheme(Brightness.light),
          home: Scaffold(
            body: SizedBox(
              width: 250,
              child: LibraryPanel(
                scores: [acoustic, electric],
                selectedId: acoustic.id,
                onSelected: (score) => selected = score,
                onRename: (score) => renamed = score,
                onRemove: (score) => removed = score,
                onImport: () {},
              ),
            ),
          ),
        ),
      );
      expect(find.text('quiet-acoustic.gp5'), findsOneWidget);
      expect(find.text('quiet-electric.gpx'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'ELECTRIC');
      await tester.pump();
      expect(find.text('quiet-acoustic.gp5'), findsNothing);
      expect(find.text('quiet-electric.gpx'), findsOneWidget);
      await tester.tap(find.text('quiet-electric.gpx'));
      expect(selected, same(electric));

      await tester.tap(find.byType(PopupMenuButton<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Переименовать'));
      await tester.pumpAndSettle();
      expect(renamed, same(electric));
      await tester.tap(find.byType(PopupMenuButton<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Убрать из библиотеки'));
      await tester.pumpAndSettle();
      expect(removed, same(electric));
      expect(tester.takeException(), isNull);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.macOS),
  );

  test(
    'per-score tempo, loop, and track selection persist and resolve via displayScore',
    () {
      const track0Event = TabEvent(
        beat: 0,
        duration: 1,
        measure: 1,
        notes: [TabNote(string: 6, fret: 0, midi: 40)],
      );
      const track1Event = TabEvent(
        beat: 0,
        duration: 1,
        measure: 1,
        notes: [TabNote(string: 1, fret: 7, midi: 71)],
      );
      const multi = TabScore(
        id: 'file-song.gp5',
        title: 'Песня',
        artist: 'Кино',
        source: 'song.gp5',
        bpm: 100,
        events: [track0Event],
        tracks: [
          TabTrack(id: 't0', name: 'Акустика', events: [track0Event]),
          TabTrack(id: 't1', name: 'Соло', events: [track1Event, track1Event]),
        ],
      );

      final meta = LibraryMetadata();
      meta.saveScoreSettings(
        multi.id,
        const ScorePracticeSettings(
          tempo: 75,
          loop: true,
          loopStart: 0,
          loopEnd: 0,
          trackIndex: 0,
        ),
      );
      // Switching tracks resets track-dependent loop indices while keeping custom tempo.
      meta.selectTrack(multi.id, 1);
      meta.rename(multi.id, 'Песня (соло)');

      final restored = LibraryMetadata.fromPreferences(meta.toPreferences());
      final settings = restored.settingsFor(multi.id);
      expect(settings.tempo, 75);
      expect(settings.trackIndex, 1);
      expect(settings.loop, isFalse);

      final resolved = restored.displayScore(multi);
      expect(resolved.title, 'Песня (соло)');
      expect(resolved.selectedTrackIndex, 1);
      expect(resolved.events, hasLength(2));
      expect(resolved.events.first.notes.single.midi, 71);

      // Speed Trainer settings also round-trip per score in LibraryMetadata.
      meta.saveScoreSettings(
        multi.id,
        const ScorePracticeSettings(
          tempo: 80,
          loop: true,
          loopStart: 0,
          loopEnd: 1,
          trackIndex: 1,
          speedTrainer: true,
          speedTrainerStartTempo: 65,
          speedTrainerTargetTempo: 100,
          speedTrainerStep: 10,
        ),
      );
      final restoredTrainer = LibraryMetadata.fromPreferences(
        meta.toPreferences(),
      ).settingsFor(multi.id);
      expect(restoredTrainer.speedTrainer, isTrue);
      expect(restoredTrainer.speedTrainerStartTempo, 65);
      expect(restoredTrainer.speedTrainerTargetTempo, 100);
      expect(restoredTrainer.speedTrainerStep, 10);
    },
  );
}
