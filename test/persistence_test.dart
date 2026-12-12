import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guitarmelody/l10n/app_strings.dart';
import 'package:guitarmelody/services/audio_input.dart';
import 'package:guitarmelody/services/library_store.dart';
import 'package:guitarmelody/services/practice_controller.dart';
import 'package:guitarmelody/services/studio_controller.dart';

class _UnreadableTab extends Fake implements File {
  _UnreadableTab(this.path);

  @override
  final String path;
  @override
  Future<bool> exists() async => true;
  @override
  Future<int> length() async => 3;
  @override
  Future<Uint8List> readAsBytes() async =>
      throw FileSystemException('Read failed', path);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'every app preference, custom SoundFont, unplugged audio device, and per-score setting persists across restarts',
    () async {
      final dir = await Directory.systemTemp.createTemp('guitarmelody-prefs-');
      addTearDown(() => dir.delete(recursive: true));

      const channelName = 'guitarmelody/test-prefs-audio';
      const methods = MethodChannel(channelName);
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      addTearDown(() => messenger.setMockMethodCallHandler(methods, null));

      // Simulate only Built-in Mic currently plugged in at restart, while user saved external Focusrite USB ch 1.
      messenger.setMockMethodCallHandler(methods, (call) async {
        switch (call.method) {
          case 'devices':
            return [
              {
                'id': 'builtin-mic',
                'name': 'MacBook Microphone',
                'channels': 1,
              },
            ];
          case 'setPlaybackSound':
          case 'setCustomSoundFont':
          case 'silencePlayback':
          case 'stop':
            return null;
          default:
            return null;
        }
      });

      final store1 = LibraryStore(directory: dir);
      final audio1 = AudioInput(methodChannel: methods);
      final studio1 = StudioController(audio: audio1, store: store1);
      await studio1.restore();

      // Import a score and customize every global & per-score setting.
      const tab = '''Title: Persistence Song
BPM: 90
e|-0-2-3-5-7-8-|
B|-------------|
G|-------------|
D|-------------|
A|-------------|
E|-------------|
''';
      await studio1.importBytes(
        Uint8List.fromList(utf8.encode(tab)),
        rawFilename: 'persist.tab',
      );
      studio1.renameScore(studio1.practice.score.id, 'Мой этюд');
      expect(studio1.language, AppLanguage.system);
      studio1.setLanguage(AppLanguage.english);
      studio1.setTheme(ThemeMode.dark);
      studio1.setAccent(const Color(0xff3479d1));
      studio1.toggleHints(); // -> false
      studio1.toggleFretboard(); // -> false
      studio1.setFretboardView(true);
      studio1.toggleSidebar(); // -> false
      studio1.toggleChordPanel(); // -> true
      studio1.toggleChordHighlights(); // -> false

      audio1.selectedDeviceId = 'focusrite-usb-uid';
      audio1.channel = 1;
      await studio1.importCustomSoundFont(
        Uint8List.fromList([0x52, 0x49, 0x46, 0x46]),
        rawFilename: 'StudioAcoustic.sf2',
      );

      studio1.practice.setMode(PracticeMode.rhythm);
      studio1.practice.setNoiseGate(0.018);
      studio1.practice.setMetronome(true);
      studio1.practice.setCountIn(true);
      studio1.practice.setTempo(116);
      studio1.practice.setTimeSignature(6, 8);
      studio1.practice.setLoop(true, start: 1, end: 4);
      studio1.practice.configureSpeedTrainer(
        enabled: true,
        startTempo: 80,
        targetTempo: 120,
        step: 10,
        applyStartTempo: false,
      );
      studio1.practice.seek(3);

      // Dispose immediately BEFORE the 200ms debounce timer fires to verify synchronous shutdown flush!
      studio1.dispose();

      // Launch fresh StudioController pointing to the same directory.
      final store2 = LibraryStore(directory: dir);
      final audio2 = AudioInput(methodChannel: methods);
      final studio2 = StudioController(audio: audio2, store: store2);
      addTearDown(studio2.dispose);
      await studio2.restore();

      expect(studio2.language, AppLanguage.english);
      expect(studio2.theme, ThemeMode.dark);
      expect(studio2.accent, const Color(0xff3479d1));
      expect(studio2.hints, isFalse);
      expect(studio2.showFretboard, isFalse);
      expect(studio2.fretboardView, isTrue);
      expect(studio2.sidebarVisible, isFalse);
      expect(studio2.showChordPanel, isTrue);
      expect(studio2.showChordHighlights, isFalse);

      // Saved external USB interface & channel must NOT be clobbered by refreshDevices() when unplugged!
      expect(audio2.selectedDeviceId, 'focusrite-usb-uid');
      expect(audio2.channel, 1);

      expect(audio2.playbackSound, PlaybackSound.custom);
      expect(audio2.customSoundFontName, 'StudioAcoustic.sf2');
      expect(File(audio2.customSoundFontPath!).existsSync(), isTrue);

      expect(studio2.practice.mode, PracticeMode.rhythm);
      expect(studio2.practice.noiseGate, closeTo(0.018, 0.0001));
      expect(studio2.practice.metronome, isTrue);
      expect(studio2.practice.countIn, isTrue);
      expect(studio2.practice.score.title, 'Мой этюд');
      expect(studio2.practice.tempo, 116);
      expect(studio2.practice.score.beatsPerBar, 6);
      expect(studio2.practice.score.beatUnit, 8);
      expect(studio2.practice.loop, isTrue);
      expect(studio2.practice.loopStart, 1);
      expect(studio2.practice.loopEnd, 4);
      expect(studio2.practice.speedTrainer, isTrue);
      expect(studio2.practice.speedTrainerStartTempo, 80);
      expect(studio2.practice.speedTrainerTargetTempo, 120);
      expect(studio2.practice.speedTrainerStep, 10);
      expect(studio2.practice.index, 3);
    },
  );

  test(
    'failed SoundFont overwrite rolls back without clobbering active SoundFont on disk (C04)',
    () async {
      final dir = await Directory.systemTemp.createTemp('guitarmelody-sf2-');
      addTearDown(() => dir.delete(recursive: true));

      const channelName = 'guitarmelody/test-sf2-rollback';
      const methods = MethodChannel(channelName);
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      addTearDown(() => messenger.setMockMethodCallHandler(methods, null));

      var failNextCustomSf2 = false;
      messenger.setMockMethodCallHandler(methods, (call) async {
        if (call.method == 'devices') return const <Map<String, Object?>>[];
        if (call.method == 'setCustomSoundFont' && failNextCustomSf2) {
          throw PlatformException(
            code: 'INVALID_SOUNDFONT',
            message: 'Повреждённый SoundFont',
          );
        }
        return null;
      });

      final store = LibraryStore(directory: dir);
      final audio = AudioInput(methodChannel: methods);
      final studio = StudioController(audio: audio, store: store);
      addTearDown(studio.dispose);
      await studio.restore();

      final validBytes = Uint8List.fromList([0x52, 0x49, 0x46, 0x46, 1, 2, 3]);
      await studio.importCustomSoundFont(
        validBytes,
        rawFilename: 'StudioAcoustic.sf2',
      );
      expect(audio.playbackSound, PlaybackSound.custom);
      final savedPath = audio.customSoundFontPath!;
      expect(await File(savedPath).readAsBytes(), validBytes);

      // Now try to import a broken file with the EXACT SAME filename.
      failNextCustomSf2 = true;
      final brokenBytes = Uint8List.fromList([0xDE, 0xAD, 0xBE, 0xEF]);
      await studio.importCustomSoundFont(
        brokenBytes,
        rawFilename: 'StudioAcoustic.sf2',
      );

      // Active SoundFont and its bytes on disk must remain untouched!
      expect(audio.playbackSound, PlaybackSound.custom);
      expect(audio.customSoundFontPath, savedPath);
      expect(await File(savedPath).readAsBytes(), validBytes);
      expect(audio.playbackError, isNotNull);
      expect((await store.preferences())['customSoundFontPath'], savedPath);
      expect(await File(savedPath).parent.list().length, 1);
    },
  );

  test(
    'SoundFont activation uses one stable path even if preferences are saved during the switch',
    () async {
      final dir = await Directory.systemTemp.createTemp('guitarmelody-bank-');
      addTearDown(() => dir.delete(recursive: true));
      const methods = MethodChannel('guitarmelody/test-sf2-switch');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      addTearDown(() => messenger.setMockMethodCallHandler(methods, null));
      final store = LibraryStore(directory: dir);
      final audio = AudioInput(methodChannel: methods);
      final studio = StudioController(audio: audio, store: store);
      addTearDown(studio.dispose);

      final loadedPaths = <String>[];
      messenger.setMockMethodCallHandler(methods, (call) async {
        if (call.method != 'setCustomSoundFont') return null;
        final args = call.arguments as Map<dynamic, dynamic>;
        final path = args['path'] as String?;
        if (path == null) return null;
        loadedPaths.add(path);
        // A second reload after a successful activation could fail, leaving
        // preferences pointing at a staging file that no longer exists.
        if (loadedPaths.length > 1) {
          throw PlatformException(code: 'RELOAD_FAILED');
        }
        return null;
      });

      const name = 'Studio.dls';
      final original = Uint8List.fromList([1, 2, 3]);
      final replacement = Uint8List.fromList([4, 5, 6]);
      expect(
        await studio.importCustomSoundFont(original, rawFilename: name),
        isTrue,
      );
      final firstPath = audio.customSoundFontPath!;
      expect(loadedPaths.single, firstPath);
      loadedPaths.clear();

      final observedPaths = <String>{};
      audio.addListener(() {
        final path = audio.customSoundFontPath;
        if (path != null && path != firstPath) {
          observedPaths.add(path);
          store.savePreferencesSync({'customSoundFontPath': path});
        }
      });
      expect(
        await studio.importCustomSoundFont(replacement, rawFilename: name),
        isTrue,
      );
      final activePath = audio.customSoundFontPath!;
      expect(activePath, isNot(firstPath));
      expect(activePath, endsWith('.dls'));
      expect(loadedPaths.single, activePath);
      expect(observedPaths, {activePath});
      expect((await store.preferences())['customSoundFontPath'], activePath);
      expect(await File(activePath).readAsBytes(), replacement);
      expect(await File(firstPath).exists(), isFalse);
      await studio.clearCustomSoundFont();
      expect(await File(activePath).exists(), isFalse);
      expect(
        (await store.preferences()).containsKey('customSoundFontPath'),
        isFalse,
      );
    },
  );

  test(
    'a newer instrument selection cancels a pending SoundFont copy',
    () async {
      final dir = await Directory.systemTemp.createTemp(
        'guitarmelody-cancel-bank-',
      );
      addTearDown(() => dir.delete(recursive: true));
      const methods = MethodChannel('guitarmelody/test-cancel-bank');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      addTearDown(() => messenger.setMockMethodCallHandler(methods, null));
      messenger.setMockMethodCallHandler(methods, (call) async => null);
      final studio = StudioController(
        store: LibraryStore(directory: dir),
        audio: AudioInput(methodChannel: methods),
      );
      addTearDown(studio.dispose);

      final pending = studio.importCustomSoundFont(
        Uint8List(4),
        rawFilename: 'waiting.sf2',
      );
      await studio.changePlaybackSound(PlaybackSound.nylon);
      expect(await pending, isFalse);
      expect(studio.audio.playbackSound, PlaybackSound.nylon);
      expect(studio.audio.customSoundFontPath, isNull);
      expect(await Directory('${dir.path}/soundfonts').list().isEmpty, isTrue);
    },
  );

  test('a failed preferences write preserves the last saved bank', () async {
    final dir = await Directory.systemTemp.createTemp('guitarmelody-old-bank-');
    addTearDown(() => dir.delete(recursive: true));
    final store = LibraryStore(directory: dir);
    final studio = StudioController(store: store);
    addTearDown(studio.dispose);
    final original = Uint8List.fromList([1, 2, 3]);
    expect(
      await studio.importCustomSoundFont(original, rawFilename: 'bank.sf2'),
      isTrue,
    );
    final originalPath = studio.audio.customSoundFontPath!;
    // Simulate a filesystem write error while keeping existing prefs readable.
    await Directory('${dir.path}/.preferences.json.tmp').create();
    expect(
      await studio.importCustomSoundFont(Uint8List(4), rawFilename: 'bank.sf2'),
      isTrue,
    );
    expect(studio.audio.customSoundFontPath, isNot(originalPath));
    expect((await store.preferences())['customSoundFontPath'], originalPath);
    expect(await File(originalPath).readAsBytes(), original);
  });

  test('unreadable tabs and occupied copy names are never reused', () async {
    final dir = await Directory.systemTemp.createTemp('guitarmelody-tab-copy-');
    addTearDown(() => dir.delete(recursive: true));
    final store = LibraryStore(directory: dir);
    final original = File('${dir.path}/riff.tab');
    await original.writeAsBytes([1, 2, 3]);
    final occupied = File('${dir.path}/riff (2).tab');
    await Directory(occupied.path).create();
    final free = File('${dir.path}/riff (3).tab');
    final files = {
      original.path: _UnreadableTab(original.path),
      occupied.path: occupied,
      free.path: free,
    };
    final types = {
      for (final path in files.keys)
        path: await FileSystemEntity.type(path, followLinks: false),
    };
    final bytes = Uint8List.fromList([4, 5, 6]);
    final name = await IOOverrides.runZoned(
      () => store.resolveImportName('riff.tab', bytes),
      createFile: (path) => files[path]!,
      fseGetType: (path, _) async => types[path]!,
    );
    expect(name, 'riff (3).tab');
    await store.save(name, bytes);
    expect(await original.readAsBytes(), [1, 2, 3]);
    expect(await free.readAsBytes(), bytes);
  });

  test(
    'shutdown synchronous preferences flush is never overwritten by an older async save, corrupt JSON types survive, and colliding filenames are preserved (C05, C10, C11)',
    () async {
      final dir = await Directory.systemTemp.createTemp('guitarmelody-c05-');
      addTearDown(() => dir.delete(recursive: true));

      const channelName = 'guitarmelody/test-c05-audio';
      const methods = MethodChannel(channelName);
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      addTearDown(() => messenger.setMockMethodCallHandler(methods, null));
      messenger.setMockMethodCallHandler(methods, (call) async {
        if (call.method == 'devices') return const <Map<String, Object?>>[];
        return null;
      });

      // Seed corrupt preference types on disk to verify C10 resilience.
      await File('${dir.path}/preferences.json').writeAsString(
        jsonEncode({
          'theme': 42,
          'accent': 'not-an-int',
          'hints': 'not-a-bool',
          'noiseGate': 'nan',
          'channel': 'bad',
          'playbackSound': ['invalid'],
          'scoreSettings': {'demo': 'not-a-map'},
        }),
      );

      final store1 = LibraryStore(directory: dir);
      final audio1 = AudioInput(methodChannel: methods);
      final studio1 = StudioController(audio: audio1, store: store1);
      await studio1.restore();

      // C11: Import two distinct scores sharing the exact same filename 'riff.tab'.
      const riff1 = 'e|-0-|\nB|---|\nG|---|\nD|---|\nA|---|\nE|---|\n';
      const riff2 = 'e|-5-|\nB|---|\nG|---|\nD|---|\nA|---|\nE|---|\n';
      await studio1.importBytes(
        Uint8List.fromList(utf8.encode(riff1)),
        rawFilename: 'riff.tab',
      );
      final firstId = studio1.practice.score.id;
      await studio1.importBytes(
        Uint8List.fromList(utf8.encode(riff2)),
        rawFilename: 'riff.tab',
      );
      final secondId = studio1.practice.score.id;
      expect(secondId, isNot(firstId));
      expect(
        studio1.library.where((s) => s.id == firstId || s.id == secondId),
        hasLength(2),
      );

      // Re-importing identical bytes of riff1 reuses firstId instead of creating riff (3).tab.
      await studio1.importBytes(
        Uint8List.fromList(utf8.encode(riff1)),
        rawFilename: 'riff.tab',
      );
      expect(studio1.practice.score.id, firstId);

      // C05: Trigger an immediate async save, then update tempo and dispose synchronously
      // while the async write is still in flight.
      expect(studio1.language, AppLanguage.system);
      studio1.setLanguage(AppLanguage.english);
      studio1.setTheme(ThemeMode.dark);
      await Future<void>.delayed(const Duration(milliseconds: 220));
      studio1.setTheme(ThemeMode.light); // schedules debounced save
      studio1.practice.setTempo(137);
      studio1.dispose();
      await Future<void>.delayed(const Duration(milliseconds: 80));

      final store2 = LibraryStore(directory: dir);
      final audio2 = AudioInput(methodChannel: methods);
      final studio2 = StudioController(audio: audio2, store: store2);
      addTearDown(studio2.dispose);
      await studio2.restore();

      expect(studio2.theme, ThemeMode.light);
      expect(studio2.practice.tempo, 137);
      expect(
        studio2.library.where((s) => s.id == firstId || s.id == secondId),
        hasLength(2),
      );
    },
  );
}
