import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:guitarmelody/services/audio_input.dart';
import 'package:guitarmelody/services/practice_controller.dart';
import 'package:guitarmelody/services/tab_importer.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const SizedBox.shrink());
  await Future<void>.delayed(const Duration(milliseconds: 500));
  try {
    final importer = TabImporter();
    final gp = await rootBundle.load('assets/demo_tabs/example.gp');
    final score = await importer.parse(
      gp.buffer.asUint8List(gp.offsetInBytes, gp.lengthInBytes),
      filename: 'example.gp',
    );
    if (score.events.length != 5) {
      throw StateError('Expected five GP events, got ${score.events.length}');
    }
    final txt = await rootBundle.load('assets/demo_tabs/open_strings.txt');
    final textScore = await importer.parse(
      txt.buffer.asUint8List(txt.offsetInBytes, txt.lengthInBytes),
      filename: 'open_strings.txt',
    );
    if (textScore.events.isEmpty) throw StateError('Empty ASCII exercise');
    final audio = AudioInput();
    await audio.refreshDevices();
    if (audio.error != null) throw StateError(audio.error!);
    final bundledSounds = audio.availablePlaybackSounds;
    // Load each guitar instrument through the real sandboxed app bridge.
    // This checks bundled-bank access without playing through the speakers.
    for (final sound in bundledSounds) {
      if (!await audio.setPlaybackSound(sound)) {
        throw StateError(audio.playbackError ?? 'Could not load ${sound.name}');
      }
    }
    await audio.silencePlayback();
    if (const bool.fromEnvironment('CHECK_LIVE_AUDIO')) {
      final practice = PracticeController(audio, score);
      try {
        for (var attempt = 0; attempt < 3; attempt++) {
          stdout.writeln('LIVE_AUDIO: starting input ${attempt + 1}');
          await practice.toggle();
          await Future<void>.delayed(const Duration(seconds: 1));
          if (!audio.isRunning || !practice.running || audio.reading == null) {
            throw StateError(
              'Input ${attempt + 1}: running=${audio.isRunning}, '
              'practice=${practice.running}, reading=${audio.reading != null}, '
              'error=${audio.error}',
            );
          }
          practice.pause();
          // Keep the last input session alive while switching to listening,
          // just as the app does when the user changes practice mode.
          if (attempt < 2) await audio.stop();
          stdout.writeln('LIVE_AUDIO: input ${attempt + 1} passed');
        }
        practice.setMode(PracticeMode.listen);
        for (var cycle = 0; cycle < 3; cycle++) {
          for (final sound in bundledSounds) {
            if (!await audio.setPlaybackSound(sound)) {
              throw StateError(
                audio.playbackError ?? 'Could not load ${sound.name}',
              );
            }
            practice.restart();
            stdout.writeln(
              'LIVE_AUDIO: playing ${sound.name}, cycle ${cycle + 1}',
            );
            await practice.toggle();
            await Future<void>.delayed(const Duration(milliseconds: 900));
            if (audio.playbackError != null ||
                !practice.running ||
                !audio.isRunning) {
              throw StateError(
                'Playback ${sound.name}: ${audio.playbackError}',
              );
            }
            practice.pause();
            await audio.silencePlayback();
            stdout.writeln('LIVE_AUDIO: ${sound.name} passed');
          }
        }
      } finally {
        practice.dispose();
        await audio.stop();
        await audio.silencePlayback();
      }
    }
    stdout.writeln(
      'NATIVE_SMOKE_OK: GP ${score.events.length} events; TXT ${textScore.events.length} events; ${audio.devices.length} audio inputs; all ${bundledSounds.length} bundled playback sounds loaded.',
    );
    await stdout.flush();
    audio.dispose();
    exit(0);
  } catch (e, stack) {
    stderr.writeln('NATIVE_SMOKE_FAILED: $e\n$stack');
    exit(1);
  }
}
