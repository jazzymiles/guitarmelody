import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guitarmelody/services/audio_input.dart';
import 'package:guitarmelody/services/library_store.dart';
import 'package:guitarmelody/services/practice_controller.dart';
import 'package:guitarmelody/services/studio_controller.dart';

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
}
