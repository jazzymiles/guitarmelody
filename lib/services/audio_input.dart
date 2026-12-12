import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../models/tab_score.dart';

enum PlaybackSound {
  acoustic('Акустическая гитара', 'Акустика'),
  nylon('Классическая гитара (нейлон)', 'Нейлон'),
  electric('Чистая электрогитара', 'Электрогитара'),
  overdrive('Электрогитара (драйв)', 'Драйв'),
  custom('Свой SoundFont (.sf2)', 'SoundFont'),
  reference('Исходный тон', 'Исходный');

  const PlaybackSound(this.label, this.shortLabel);
  final String label;
  final String shortLabel;

  static PlaybackSound fromPreference(Object? value) =>
      values.firstWhere((sound) => sound.name == value, orElse: () => acoustic);
}

final _playbackArticulationKey = Object();

@immutable
class _PlaybackArticulation {
  const _PlaybackArticulation({this.stroke, this.strings, this.frets});

  final String? stroke;
  final List<int>? strings;
  final List<int>? frets;
}

@immutable
class AudioInputDevice {
  const AudioInputDevice({
    required this.id,
    required this.name,
    required this.channels,
  });
  final String id;
  final String name;
  final int channels;

  factory AudioInputDevice.fromMap(Map<dynamic, dynamic> value) =>
      AudioInputDevice(
        id: value['id'] as String,
        name: value['name'] as String,
        channels: (value['channels'] as num).toInt(),
      );
}

@immutable
class PitchCandidate {
  const PitchCandidate({
    required this.midi,
    this.cents = 0,
    required this.confidence,
    this.onset = 0,
  });

  final int midi;
  final double cents;
  final double confidence;
  final double onset;

  factory PitchCandidate.fromMap(Map<dynamic, dynamic> value) => PitchCandidate(
    midi: (value['midi'] as num).toInt(),
    cents: (value['cents'] as num?)?.toDouble() ?? 0,
    confidence: (value['confidence'] as num?)?.toDouble() ?? 0,
    onset: (value['onset'] as num?)?.toDouble() ?? 0,
  );
}

@immutable
class PitchReading {
  const PitchReading({
    this.frequency,
    this.midi,
    this.cents,
    required this.rms,
    required this.peak,
    required this.confidence,
    this.attack = false,
    this.attackStrength = 0,
    this.timestamp = 0,
    this.supportsPolyphony = false,
    this.fundamentals = const [],
    this.spectralOnset,
    this.pitches = const [],
    this.chroma = const [],
  });
  final double? frequency;
  final double? midi;
  final double? cents;
  final double rms;
  final double peak;
  final double confidence;

  /// A new attack, estimated from spectral flux and harmonic energy rise.
  final bool attack;

  /// Normalized onset strength in `0.0 .. 1.0`.
  final double attackStrength;

  /// Monotonic native stream timestamp in seconds.
  final double timestamp;

  /// True even while the native analyzer is waiting for stable pitches.
  final bool supportsPolyphony;

  /// Short-window fundamental magnitudes indexed by MIDI - 35.
  /// Empty on input sources without per-pitch energy measurements.
  final List<double> fundamentals;

  /// Broad-band attack strength, independent of held per-note pulses.
  final double? spectralOnset;

  /// Active polyphonic pitch candidates extracted via harmonic salience.
  final List<PitchCandidate> pitches;

  /// 12-bin normalized harmonic chromagram (`C = 0 .. B = 11`).
  final List<double> chroma;

  String get noteName {
    if (midi == null) return '—';
    return midiNoteName(midi!.round());
  }

  factory PitchReading.fromMap(Map<dynamic, dynamic> value) {
    final rawPitches = value['pitches'];
    final parsedPitches = rawPitches is List
        ? rawPitches
              .whereType<Map<dynamic, dynamic>>()
              .map(PitchCandidate.fromMap)
              .toList(growable: false)
        : const <PitchCandidate>[];
    final rawChroma = value['chroma'];
    final parsedChroma = rawChroma is List && rawChroma.length == 12
        ? rawChroma
              .map((e) => (e as num?)?.toDouble() ?? 0.0)
              .toList(growable: false)
        : const <double>[];
    final isAttack = value['attack'] == true;
    final levels = value['fundamentals'];
    return PitchReading(
      frequency: (value['frequency'] as num?)?.toDouble(),
      midi: (value['midi'] as num?)?.toDouble(),
      cents: (value['cents'] as num?)?.toDouble(),
      rms: (value['rms'] as num?)?.toDouble() ?? 0,
      peak: (value['peak'] as num?)?.toDouble() ?? 0,
      confidence: (value['confidence'] as num?)?.toDouble() ?? 0,
      attack: isAttack,
      attackStrength:
          (value['attackStrength'] as num?)?.toDouble() ??
          (isAttack ? 0.65 : 0.0),
      timestamp: (value['timestamp'] as num?)?.toDouble() ?? 0,
      supportsPolyphony: value['supportsPolyphony'] == true,
      spectralOnset: (value['spectralOnset'] as num?)?.toDouble(),
      fundamentals:
          levels is List &&
              levels.length == 62 &&
              levels.every((v) => v is num && v.isFinite && v >= 0)
          ? levels.cast<num>().map((v) => v.toDouble()).toList(growable: false)
          : const [],
      pitches: parsedPitches,
      chroma: parsedChroma,
    );
  }
}

/// Live audio stays on the computer; only pitch/level readings cross the bridge.
class AudioInput extends ChangeNotifier {
  AudioInput({MethodChannel? methodChannel, EventChannel? eventChannel})
    : _methods = methodChannel ?? const MethodChannel('guitarmelody/audio'),
      _events = eventChannel ?? const EventChannel('guitarmelody/audio/events');

  final MethodChannel _methods;
  final EventChannel _events;
  StreamSubscription<dynamic>? _subscription;
  List<AudioInputDevice> devices = const [];
  String? selectedDeviceId;
  int channel = 0;
  bool isRunning = false;
  bool isStarting = false;
  String? error;
  String? deviceError;
  PlaybackSound playbackSound = PlaybackSound.acoustic;
  String? customSoundFontPath;
  String? customSoundFontName;
  bool isChangingPlaybackSound = false;
  String? playbackError;
  int _playbackRequest = 0;
  Future<bool>? _activeSoundSwitch;
  PitchReading? reading;
  bool _disposed = false;
  int _generation = 0;

  List<PlaybackSound> get availablePlaybackSounds =>
      customSoundFontPath != null && customSoundFontPath!.isNotEmpty
      ? PlaybackSound.values
      : PlaybackSound.values.where((s) => s != PlaybackSound.custom).toList();

  Future<void> refreshDevices() async {
    try {
      final raw = await _methods.invokeListMethod<dynamic>('devices');
      if (_disposed) return;
      devices = (raw ?? const <dynamic>[])
          .map((v) => AudioInputDevice.fromMap(v as Map<dynamic, dynamic>))
          .toList();
      final selected = devices
          .where((d) => d.id == selectedDeviceId)
          .firstOrNull;
      if (selected == null) {
        if (selectedDeviceId == null) {
          selectedDeviceId = devices.firstOrNull?.id;
          channel = 0;
        }
      } else if (channel < 0 || channel >= selected.channels) {
        channel = 0;
      }
      // A successful device scan does not resolve a failed capture session.
      // Keep that actionable error visible until the user retries the input.
      deviceError = null;
    } on PlatformException catch (e) {
      deviceError = e.message ?? 'Не удалось получить аудиовходы.';
    } on MissingPluginException {
      deviceError = 'Аудиовход доступен в приложении для macOS.';
    }
    _notify();
  }

  void _onInputEvent(dynamic event) {
    if (_disposed || event is! Map<dynamic, dynamic>) return;
    if (event['error'] != null || event['stopped'] == true) {
      _inputEnded(event['error']?.toString());
    } else if (isRunning) {
      reading = PitchReading.fromMap(event);
      _notify();
    }
  }

  void _inputEnded(String? message) {
    if (_disposed || (!isRunning && !isStarting)) return;
    error = message;
    // The event channel may close while the method channel is still waiting
    // for microphone access. Invalidate the start on both sides of the bridge.
    unawaited(stop());
  }

  Future<void> start({String? deviceId, int channel = 0}) async {
    if (_disposed) return;
    final generation = ++_generation;
    isStarting = true;
    isRunning = false;
    error = null;
    reading = null;
    _notify();
    if (generation != _generation) return;
    _subscription ??= _events.receiveBroadcastStream().listen(
      _onInputEvent,
      onError: (Object value) => _inputEnded(
        value is PlatformException
            ? value.message ?? value.code
            : value.toString(),
      ),
      onDone: () {
        _subscription = null;
        _inputEnded('Поток аудиовхода завершён. Подключите гитару заново.');
      },
    );
    try {
      final response = await _methods.invokeMapMethod<String, dynamic>(
        'start',
        {'deviceId': deviceId ?? selectedDeviceId, 'channel': channel},
      );
      if (_disposed || generation != _generation) return;
      selectedDeviceId =
          response?['deviceId'] as String? ?? deviceId ?? selectedDeviceId;
      this.channel = channel;
      isRunning = true;
    } on PlatformException catch (e) {
      if (generation != _generation) return;
      error = e.message ?? 'Не удалось включить аудиовход.';
      isRunning = false;
    } on MissingPluginException {
      if (generation != _generation) return;
      error = 'Аудиовход доступен в приложении для macOS.';
      isRunning = false;
    } finally {
      if (generation == _generation) {
        isStarting = false;
        _notify();
      }
    }
  }

  Future<void> stop() async {
    final generation = ++_generation;
    isRunning = false;
    isStarting = false;
    reading = null;
    _notify();
    if (generation != _generation) return;
    try {
      await _methods.invokeMethod<void>('stop');
    } on PlatformException catch (e) {
      if (_disposed || generation != _generation) return;
      error ??= e.message;
      _notify();
    } on MissingPluginException {
      // Allows the screen and its controls to run without the macOS host.
    }
  }

  Future<bool> get pendingSoundSwitch =>
      _activeSoundSwitch ?? Future<bool>.value(true);

  Future<bool> setPlaybackSound(PlaybackSound sound) {
    final future = _setPlaybackSoundImpl(sound);
    _activeSoundSwitch = future;
    return future;
  }

  Future<bool> _setPlaybackSoundImpl(PlaybackSound sound) async {
    if (_disposed) return false;
    final request = ++_playbackRequest;
    isChangingPlaybackSound = true;
    playbackError = null;
    _notify();
    try {
      await _methods.invokeMethod<void>('setPlaybackSound', {
        'sound': sound.name,
        if (customSoundFontPath != null)
          'customSoundFontPath': customSoundFontPath,
      });
      if (_disposed || request != _playbackRequest) return false;
      playbackSound = sound;
      return true;
    } on PlatformException catch (e) {
      if (request == _playbackRequest) {
        playbackError = e.message ?? 'Не удалось загрузить выбранный звук.';
      }
      return false;
    } on MissingPluginException {
      if (request == _playbackRequest) {
        playbackError = 'Выбор звука доступен в приложении для macOS.';
      }
      return false;
    } finally {
      if (request == _playbackRequest) {
        isChangingPlaybackSound = false;
        _activeSoundSwitch = null;
      }
      _notify();
    }
  }

  Future<bool> setCustomSoundFont({
    required String? path,
    required String? name,
    bool selectIt = true,
  }) {
    final future = _setCustomSoundFontImpl(
      path: path,
      name: name,
      selectIt: selectIt,
    );
    _activeSoundSwitch = future;
    return future;
  }

  Future<bool> _setCustomSoundFontImpl({
    required String? path,
    required String? name,
    required bool selectIt,
  }) async {
    if (_disposed) return false;
    final request = ++_playbackRequest;
    isChangingPlaybackSound = true;
    playbackError = null;
    _notify();
    try {
      final nextSound = path != null && path.isNotEmpty
          ? (selectIt ? PlaybackSound.custom : playbackSound)
          : (playbackSound == PlaybackSound.custom
                ? PlaybackSound.acoustic
                : playbackSound);
      await _methods.invokeMethod<void>('setCustomSoundFont', {
        'path': path,
        'sound': nextSound.name,
      });
      if (_disposed || request != _playbackRequest) return false;
      customSoundFontPath = path;
      customSoundFontName = name;
      playbackSound = nextSound;
      return true;
    } on PlatformException catch (e) {
      if (request == _playbackRequest) {
        playbackError = e.message ?? 'Не удалось подключить SoundFont (.sf2).';
      }
      return false;
    } on MissingPluginException {
      // Allow testing preference persistence in headless environments.
      if (request == _playbackRequest) {
        customSoundFontPath = path;
        customSoundFontName = name;
        if (path != null && path.isNotEmpty && selectIt) {
          playbackSound = PlaybackSound.custom;
        } else if ((path == null || path.isEmpty) &&
            playbackSound == PlaybackSound.custom) {
          playbackSound = PlaybackSound.acoustic;
        }
      }
      return true;
    } finally {
      if (request == _playbackRequest) {
        isChangingPlaybackSound = false;
        _activeSoundSwitch = null;
      }
      _notify();
    }
  }

  Future<void> warmUpPlaybackSound() async {
    if (_disposed) return;
    if (playbackSound == PlaybackSound.custom &&
        (customSoundFontPath == null || customSoundFontPath!.isEmpty)) {
      playbackSound = PlaybackSound.acoustic;
    }
    try {
      await _methods.invokeMethod<void>('setPlaybackSound', {
        'sound': playbackSound.name,
        if (customSoundFontPath != null)
          'customSoundFontPath': customSoundFontPath,
      });
    } on PlatformException catch (e) {
      playbackError = e.message ?? 'Не удалось загрузить выбранный звук.';
      _notify();
    } on MissingPluginException {
      // Headless tests run without the native macOS playback plugin.
    }
  }

  Future<void> playGuitarEvent(
    List<int> midi, {
    double duration = 0.4,
    String? stroke,
    List<int>? strings,
    List<int>? frets,
  }) => runZoned<Future<void>>(
    () => playNotes(midi, duration: duration),
    zoneValues: {
      _playbackArticulationKey: _PlaybackArticulation(
        stroke: stroke,
        strings: strings,
        frets: frets,
      ),
    },
  );

  Future<void> playNotes(List<int> midi, {double duration = 0.4}) {
    final articulation =
        Zone.current[_playbackArticulationKey] as _PlaybackArticulation?;
    return _playNotes(
      midi,
      duration: duration,
      stroke: articulation?.stroke,
      strings: articulation?.strings,
      frets: articulation?.frets,
    );
  }

  Future<void> _playNotes(
    List<int> midi, {
    required double duration,
    String? stroke,
    List<int>? strings,
    List<int>? frets,
  }) async {
    if (_disposed) return;
    if (_activeSoundSwitch != null) {
      await _activeSoundSwitch;
      if (_disposed) return;
    }
    try {
      await _methods.invokeMethod<void>('playNotes', {
        'notes': midi,
        'duration': duration,
        'sound': playbackSound.name,
        'stroke': ?stroke,
        'strings': ?strings,
        'frets': ?frets,
      });
      if (playbackError != null) {
        playbackError = null;
        _notify();
      }
    } on PlatformException catch (e) {
      playbackError = e.message ?? 'Не удалось воспроизвести ноту.';
      _notify();
    } on MissingPluginException {
      // No native synthesis in widget tests.
    }
  }

  Future<void> playClick({bool accent = false}) async {
    if (_disposed) return;
    try {
      await _methods.invokeMethod<void>('playClick', {'accent': accent});
    } on PlatformException {
      // Metronome click errors must not interrupt a live practice session.
    } on MissingPluginException {
      // No native synthesis in widget tests.
    }
  }

  Future<void> silencePlayback() async {
    try {
      await _methods.invokeMethod<void>('silencePlayback');
    } on PlatformException {
      // Stopping is best effort if an output device was just disconnected.
    } on MissingPluginException {
      // No native synthesis in widget tests.
    }
  }

  void reportPlaybackError(String? message) {
    if (playbackError == message) return;
    playbackError = message;
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    ++_playbackRequest;
    ++_generation;
    unawaited(_subscription?.cancel());
    unawaited(stop());
    unawaited(silencePlayback());
    super.dispose();
  }
}
