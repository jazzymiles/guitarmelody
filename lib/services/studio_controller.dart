import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../l10n/app_strings.dart';
import '../models/library_metadata.dart';
import '../models/tab_score.dart';
import 'audio_input.dart';
import 'library_store.dart';
import 'practice_controller.dart';
import 'tab_importer.dart';

/// Coordinates library state, user preferences, per-score practice settings,
/// and workspace UI state outside of widget trees.
class StudioController extends ChangeNotifier {
  StudioController({
    AudioInput? audio,
    LibraryStore? store,
    TabImporter? importer,
    this.persistState = true,
  }) : audio = audio ?? AudioInput(),
       store = store ?? LibraryStore(),
       importer = importer ?? TabImporter() {
    practice = PracticeController(this.audio, demoScores.last);
    practice.addListener(_onPracticeChanged);
    this.audio.addListener(_onAudioChanged);
  }

  final AudioInput audio;
  late final PracticeController practice;
  final LibraryStore store;
  final TabImporter importer;
  final bool persistState;

  final List<TabScore> library = <TabScore>[...demoScores];
  LibraryMetadata libraryMetadata = LibraryMetadata();
  AppLanguage language = AppLanguage.system;
  ThemeMode theme = ThemeMode.light;
  Color accent = const Color(0xff3479d1);
  bool focus = false;
  bool sidebarVisible = true;
  bool showChordPanel = false;
  bool showChordHighlights = true;
  bool chordCatalogOpen = false;
  bool hints = true;
  bool showFretboard = true;
  bool tuner = false;
  bool importing = false;
  bool dragActive = false;
  bool fretboardView = false;
  bool warningsExpanded = false;
  String? importError;
  String? importWarning;
  String? libraryError;

  Timer? _saveTimer;
  bool _preferredSidebarVisible = true;
  bool _userSelectedScore = false;
  bool _userChangedSound = false;
  int _soundSelection = 0;
  bool _syncingScore = false;
  bool _boundDropChannel = false;
  bool _wasRunning = false;
  bool _disposed = false;
  Object? _lastAudioUiSignature;

  Object _computeAudioUiSignature() => Object.hash(
    audio.isRunning,
    audio.isStarting,
    audio.error,
    audio.deviceError,
    audio.playbackError,
    audio.playbackSound,
    audio.customSoundFontPath,
    audio.customSoundFontName,
    audio.isChangingPlaybackSound,
    audio.selectedDeviceId,
    audio.channel,
    audio.devices.length,
  );

  void _onAudioChanged() {
    if (_disposed) return;
    final nextSig = _computeAudioUiSignature();
    if (nextSig == _lastAudioUiSignature) {
      // High-rate pitch readings are consumed directly by localized AudioInput
      // listeners (PracticeController, TunerView, input meter) without rebuilding
      // the root MaterialApp or ThemeData.
      return;
    }
    _lastAudioUiSignature = nextSig;
    notifyListeners();
  }

  List<TabScore> get visibleLibrary => library
      .where((score) => !libraryMetadata.isHidden(score.id))
      .map(libraryMetadata.displayScore)
      .toList();

  void _onPracticeChanged() {
    if (_disposed) return;
    if (practice.running && !_wasRunning) {
      sidebarVisible = false;
    }
    _wasRunning = practice.running;
    if (!_syncingScore) {
      final score = practice.score;
      final rawBase =
          library.where((s) => s.id == score.id).firstOrNull ?? score;
      final rawTrack = rawBase.hasMultipleTracks
          ? rawBase.withTrack(score.selectedTrackIndex)
          : rawBase;
      final defaultTempo = rawTrack.bpm.toDouble();
      final customTempo = (practice.tempo - defaultTempo).abs() >= 0.05
          ? practice.tempo
          : null;
      final customBeatsPerBar = score.beatsPerBar != rawTrack.beatsPerBar
          ? score.beatsPerBar
          : null;
      final customBeatUnit = score.beatUnit != rawTrack.beatUnit
          ? score.beatUnit
          : null;
      final defaultTarget = rawTrack.bpm.toDouble().clamp(30.0, 240.0);
      final defaultStart = (defaultTarget * 0.7).roundToDouble().clamp(
        30.0,
        defaultTarget,
      );
      final customStart =
          practice.speedTrainer ||
              (practice.speedTrainerStartTempo - defaultStart).abs() >= 0.05
          ? practice.speedTrainerStartTempo
          : null;
      final customTarget =
          practice.speedTrainer ||
              (practice.speedTrainerTargetTempo - defaultTarget).abs() >= 0.05
          ? practice.speedTrainerTargetTempo
          : null;
      final nextSettings = ScorePracticeSettings(
        tempo: customTempo,
        beatsPerBar: customBeatsPerBar,
        beatUnit: customBeatUnit,
        loop: practice.loop,
        loopStart: practice.loopStart,
        loopEnd: practice.loopEnd,
        trackIndex: score.selectedTrackIndex,
        speedTrainer: practice.speedTrainer,
        speedTrainerStartTempo: customStart,
        speedTrainerTargetTempo: customTarget,
        speedTrainerStep: practice.speedTrainerStep,
      );
      final settingsChanged =
          libraryMetadata.settingsFor(score.id) != nextSettings;
      if (settingsChanged) {
        libraryMetadata.saveScoreSettings(score.id, nextSettings);
      }
      if (settingsChanged || !practice.running) {
        scheduleSave();
      }
    }
    notifyListeners();
  }

  static bool _boolPref(Object? value, bool fallback) =>
      value is bool ? value : fallback;
  static num? _numPref(Object? value) =>
      value is num && value.toDouble().isFinite ? value : null;
  static String? _stringPref(Object? value) => value is String ? value : null;

  Future<void> restore() async {
    if (!persistState) return;
    final settings = await store.preferences();
    if (_disposed) return;
    _syncingScore = true;
    try {
      try {
        libraryMetadata = LibraryMetadata.fromPreferences(settings);
      } catch (_) {
        libraryMetadata = LibraryMetadata();
      }
      language = AppLanguage.values.firstWhere(
        (value) => value.name == settings['language'],
        orElse: () => AppLanguage.system,
      );
      theme = ThemeMode.values.firstWhere(
        (v) => v.name == _stringPref(settings['theme']),
        orElse: () => ThemeMode.light,
      );
      accent = Color(_numPref(settings['accent'])?.toInt() ?? 0xff3479d1);
      hints = _boolPref(settings['hints'], true);
      showFretboard = _boolPref(settings['showFretboard'], true);
      fretboardView = _boolPref(settings['fretboardView'], false);
      _preferredSidebarVisible = _boolPref(settings['sidebarVisible'], true);
      sidebarVisible = _preferredSidebarVisible;
      showChordPanel = _boolPref(settings['showChordPanel'], false);
      showChordHighlights = _boolPref(settings['showChordHighlights'], true);
      final restoredMode = PracticeMode.values.firstWhere(
        (m) => m.name == _stringPref(settings['practiceMode']),
        orElse: () => PracticeMode.wait,
      );
      practice.mode = restoredMode;
      practice.noiseGate = (_numPref(settings['noiseGate'])?.toDouble() ?? .006)
          .clamp(0.001, 0.05);
      practice.setMetronome(settings['metronome'] == true);
      practice.setCountIn(settings['countIn'] == true);
      practice.setArpeggiateChords(settings['arpeggiateChords'] == true);
      audio.selectedDeviceId = _stringPref(settings['device']);
      audio.channel = (_numPref(settings['channel'])?.toInt() ?? 0).clamp(
        0,
        64,
      );
      if (!_userChangedSound) {
        audio.customSoundFontPath = _stringPref(
          settings['customSoundFontPath'],
        );
        audio.customSoundFontName = _stringPref(
          settings['customSoundFontName'],
        );
        audio.playbackSound = PlaybackSound.fromPreference(
          settings['playbackSound'],
        );
      }
    } catch (_) {
      libraryError =
          'Часть сохранённых настроек повреждена — применены значения по умолчанию.';
    } finally {
      _syncingScore = false;
      _lastAudioUiSignature = _computeAudioUiSignature();
    }
    notifyListeners();
    await audio.warmUpPlaybackSound();
    if (_disposed) return;

    try {
      for (final file in await store.files()) {
        try {
          final name = file.uri.pathSegments.last;
          final score = await importer.parse(
            await file.readAsBytes(),
            filename: name,
          );
          if (_disposed) return;
          if (!library.any((s) => s.id == score.id)) library.add(score);
        } catch (_) {
          libraryError =
              'Не удалось восстановить один из файлов. Его можно открыть заново.';
        }
      }
    } catch (_) {
      libraryError = 'Библиотека недоступна. Новые табы можно открыть вручную.';
    }
    if (_disposed) return;
    if (!_userSelectedScore) {
      final savedScoreId = _stringPref(settings['score']);
      final rawMatch =
          library
              .where(
                (s) => !libraryMetadata.isHidden(s.id) && s.id == savedScoreId,
              )
              .firstOrNull ??
          library.where((s) => !libraryMetadata.isHidden(s.id)).lastOrNull;
      if (rawMatch != null) {
        loadScore(rawMatch, seekIndex: _numPref(settings['index'])?.toInt());
      }
    }
    notifyListeners();
    await audio.refreshDevices();
  }

  void loadScore(TabScore rawScore, {int? seekIndex}) {
    _syncingScore = true;
    try {
      final resolved = libraryMetadata.displayScore(rawScore);
      practice.pause(notify: false);
      practice.load(resolved, notify: false);
      final saved = libraryMetadata.settingsFor(resolved.id);
      if (saved.tempo != null) {
        practice.setTempo(saved.tempo!, notify: false);
      }
      if (saved.loop || saved.loopStart != 0 || saved.loopEnd != null) {
        practice.setLoop(
          saved.loop,
          start: saved.loopStart,
          end: saved.loopEnd,
          notify: false,
        );
      }
      if (saved.speedTrainer ||
          saved.speedTrainerStartTempo != null ||
          saved.speedTrainerTargetTempo != null ||
          saved.speedTrainerStep != 5) {
        practice.configureSpeedTrainer(
          enabled: saved.speedTrainer,
          startTempo: saved.speedTrainerStartTempo,
          targetTempo: saved.speedTrainerTargetTempo,
          step: saved.speedTrainerStep,
          applyStartTempo: saved.tempo == null,
          notify: false,
        );
      }
      if (seekIndex != null) {
        practice.seek(seekIndex, notify: false);
      }
    } finally {
      _syncingScore = false;
    }
    practice.notifyListeners();
  }

  void selectScore(TabScore score) {
    _userSelectedScore = true;
    final raw = library.where((s) => s.id == score.id).firstOrNull ?? score;
    tuner = false;
    chordCatalogOpen = false;
    importError = null;
    importWarning = null;
    warningsExpanded = false;
    loadScore(raw);
    notifyListeners();
    scheduleSave();
  }

  void selectTrack(int trackIndex) {
    final currentId = practice.score.id;
    final raw =
        library.where((s) => s.id == currentId).firstOrNull ?? practice.score;
    if (!raw.hasMultipleTracks) return;
    libraryMetadata.selectTrack(currentId, trackIndex);
    warningsExpanded = false;
    loadScore(raw);
    notifyListeners();
    scheduleSave();
  }

  void renameScore(String id, String name) {
    libraryMetadata.rename(id, name);
    if (practice.score.id == id) {
      _syncingScore = true;
      try {
        practice.updateScoreMetadata(
          libraryMetadata.displayScore(practice.score),
        );
      } finally {
        _syncingScore = false;
      }
    }
    notifyListeners();
    scheduleSave();
  }

  ({bool wasCurrent, int previousIndex}) hideScore(TabScore score) {
    final wasCurrent = practice.score.id == score.id;
    final previousIndex = practice.index;
    libraryMetadata.hide(score.id);
    if (wasCurrent) {
      practice.pause();
      final nextRaw = library
          .where((s) => !libraryMetadata.isHidden(s.id))
          .firstOrNull;
      if (nextRaw != null) {
        loadScore(nextRaw);
      } else {
        practice.restart();
      }
    }
    if (visibleLibrary.isEmpty) {
      focus = false;
    }
    notifyListeners();
    scheduleSave();
    return (wasCurrent: wasCurrent, previousIndex: previousIndex);
  }

  void restoreHiddenScore(
    TabScore score, {
    required bool wasCurrent,
    required int previousIndex,
  }) {
    libraryMetadata.restore(score.id);
    if (wasCurrent) {
      final raw = library.where((s) => s.id == score.id).firstOrNull ?? score;
      loadScore(raw, seekIndex: previousIndex);
    }
    notifyListeners();
    scheduleSave();
  }

  Future<void> importBytes(
    Uint8List bytes, {
    required String rawFilename,
  }) async {
    importing = true;
    importError = null;
    importWarning = null;
    notifyListeners();
    try {
      final storedName = persistState
          ? await store.resolveImportName(rawFilename, bytes)
          : LibraryStore.sanitizeName(rawFilename);
      final score = await importer.parse(bytes, filename: storedName);
      if (_disposed) return;
      _userSelectedScore = true;
      libraryMetadata.restore(score.id);
      library.removeWhere((s) => s.id == score.id);
      library.add(score);
      tuner = false;
      chordCatalogOpen = false;
      warningsExpanded = false;
      importWarning = score.warnings
          .where(
            (w) =>
                w.contains('вне диапазона') ||
                w.contains('адаптирована под шестиструнную'),
          )
          .firstOrNull;
      loadScore(score);
      if (persistState) {
        try {
          await store.save(storedName, bytes);
        } catch (_) {
          if (!_disposed) {
            libraryError =
                'Табы открыты, но сохранить их в библиотеке не удалось.';
          }
        }
        await save();
      }
    } catch (e) {
      if (!_disposed) {
        importError = switch (e) {
          TabImportException(:final message) => message,
          FormatException(:final message) => message,
          _ => 'Не удалось открыть табулатуру: $e',
        };
      }
    } finally {
      if (!_disposed) {
        importing = false;
        notifyListeners();
      }
    }
  }

  void clearImportWarning() {
    importWarning = null;
    notifyListeners();
  }

  void setImportError(String? message) {
    importError = message;
    notifyListeners();
  }

  void setDragActive(bool value) {
    if (dragActive == value || _disposed) return;
    dragActive = value;
    notifyListeners();
  }

  Future<void> handleDroppedFile(
    Uint8List bytes, {
    required String rawFilename,
  }) async {
    dragActive = false;
    if (_disposed || importing) {
      notifyListeners();
      return;
    }
    practice.pause();
    tuner = false;
    await importBytes(bytes, rawFilename: rawFilename);
  }

  void bindNativeDropChannel() {
    if (_boundDropChannel) return;
    _boundDropChannel = true;
    TabImporter.channel.setMethodCallHandler(_onNativeImportCall);
    unawaited(_notifyNativeDropReady());
  }

  Future<void> _notifyNativeDropReady() async {
    try {
      await TabImporter.channel.invokeMethod<void>('readyForFiles');
    } on MissingPluginException {
      // Headless tests run without the macOS window host.
    }
  }

  Future<dynamic> _onNativeImportCall(MethodCall call) async {
    if (_disposed) return null;
    switch (call.method) {
      case 'dragHover':
        setDragActive(call.arguments == true);
      case 'openDroppedFile':
        final args = call.arguments;
        if (args is Map<dynamic, dynamic>) {
          final filename = args['filename'] as String?;
          final bytes = args['bytes'] as Uint8List?;
          if (filename != null && bytes != null) {
            await handleDroppedFile(bytes, rawFilename: filename);
          }
        }
      case 'dropError':
        dragActive = false;
        practice.pause();
        tuner = false;
        setImportError(
          call.arguments as String? ??
              'Не удалось прочитать перетащенный файл.',
        );
      case 'appWillTerminate':
        if (persistState) {
          _saveTimer?.cancel();
          store.savePreferencesSync(_preferencesPayload());
        }
    }
    return null;
  }

  void clearLibraryError() {
    libraryError = null;
    notifyListeners();
  }

  void setTuner(bool value) {
    if (value) practice.pause();
    tuner = value;
    chordCatalogOpen = false;
    notifyListeners();
  }

  void setChordCatalog(bool value) {
    if (chordCatalogOpen == value) return;
    if (value) practice.pause();
    chordCatalogOpen = value;
    notifyListeners();
  }

  void toggleChordCatalog() => setChordCatalog(!chordCatalogOpen);

  void toggleFocus({bool fromShortcut = false}) {
    if (focus) {
      focus = false;
    } else {
      if (fromShortcut) {
        tuner = false;
        chordCatalogOpen = false;
      }
      focus = true;
    }
    notifyListeners();
  }

  void toggleSidebar() {
    sidebarVisible = !sidebarVisible;
    _preferredSidebarVisible = sidebarVisible;
    notifyListeners();
    unawaited(save());
  }

  void toggleChordPanel() {
    showChordPanel = !showChordPanel;
    notifyListeners();
    unawaited(save());
  }

  void toggleChordHighlights() {
    showChordHighlights = !showChordHighlights;
    notifyListeners();
    unawaited(save());
  }

  void toggleHints() {
    hints = !hints;
    notifyListeners();
    unawaited(save());
  }

  void toggleFretboard() {
    showFretboard = !showFretboard;
    notifyListeners();
    unawaited(save());
  }

  void setFretboardView(bool value) {
    fretboardView = value;
    notifyListeners();
    unawaited(save());
  }

  void toggleWarningsExpanded() {
    warningsExpanded = !warningsExpanded;
    notifyListeners();
  }

  void setLanguage(AppLanguage value) {
    if (language == value) return;
    language = value;
    notifyListeners();
    unawaited(save());
  }

  void setTheme(ThemeMode value) {
    theme = value;
    notifyListeners();
    unawaited(save());
  }

  void setAccent(Color value) {
    accent = value;
    notifyListeners();
    unawaited(save());
  }

  Future<void> changePlaybackSound(PlaybackSound sound) async {
    _userChangedSound = true;
    final request = ++_soundSelection;
    final wasListening =
        practice.running &&
        !practice.isCountingIn &&
        practice.mode == PracticeMode.listen;
    if (practice.running || practice.isStarting) {
      practice.pause(notify: false);
      await audio.silencePlayback();
      if (_disposed || request != _soundSelection) return;
      practice.notifyListeners();
    }
    final switched = await audio.setPlaybackSound(sound);
    if (_disposed) return;
    if (switched) {
      if (wasListening) {
        await practice.toggle();
      }
      await save();
    }
    notifyListeners();
  }

  Future<bool> importCustomSoundFont(
    Uint8List bytes, {
    required String rawFilename,
  }) async {
    _userChangedSound = true;
    final request = ++_soundSelection;
    if (practice.running || practice.isStarting) {
      practice.pause(notify: false);
      await audio.silencePlayback();
      if (_disposed || request != _soundSelection) return false;
    }
    String? candidate;
    var selected = false;
    try {
      candidate = await store.saveSoundFont(rawFilename, bytes);
      if (_disposed || request != _soundSelection) return false;
      final previous = audio.customSoundFontPath;
      selected = await audio.setCustomSoundFont(
        path: candidate,
        name: LibraryStore.sanitizeName(rawFilename),
      );
      if (_disposed) return false;
      if (selected) {
        await _saveSoundFontSelection(previous);
      } else if (previous != null && request == _soundSelection) {
        // The native sampler may have accepted the path before failing to load.
        await audio.warmUpPlaybackSound();
      }
      return selected;
    } catch (e) {
      if (!_disposed && request == _soundSelection) {
        audio.reportPlaybackError('Не удалось сохранить SoundFont: $e');
      }
      return false;
    } finally {
      if (candidate != null && !selected) {
        await store.discardManagedSoundFont(candidate);
      }
    }
  }

  Future<void> clearCustomSoundFont() async {
    _userChangedSound = true;
    final request = ++_soundSelection;
    if (practice.running || practice.isStarting) {
      practice.pause(notify: false);
      await audio.silencePlayback();
      if (_disposed || request != _soundSelection) return;
    }
    final previous = audio.customSoundFontPath;
    final cleared = await audio.setCustomSoundFont(
      path: null,
      name: null,
      selectIt: false,
    );
    if (cleared && !_disposed) await _saveSoundFontSelection(previous);
  }

  Future<void> _saveSoundFontSelection(String? previous) async {
    await save();
    if (!persistState || previous == null) return;
    // Saves are best-effort and may be superseded. Only retire the previous
    // copy once a restart will also use the new selection.
    final persisted = await store.preferences();
    if (persisted.containsKey('playbackSound') &&
        persisted['customSoundFontPath'] == audio.customSoundFontPath &&
        previous != audio.customSoundFontPath) {
      await store.discardManagedSoundFont(previous);
    }
  }

  Map<String, dynamic> _preferencesPayload() => {
    'language': language.name,
    'theme': theme.name,
    'accent': accent.toARGB32(),
    'hints': hints,
    'showFretboard': showFretboard,
    'fretboardView': fretboardView,
    'sidebarVisible': _preferredSidebarVisible,
    'showChordPanel': showChordPanel,
    'showChordHighlights': showChordHighlights,
    'practiceMode': practice.mode.name,
    'device': audio.selectedDeviceId,
    'channel': audio.channel,
    'playbackSound': audio.playbackSound.name,
    if (audio.customSoundFontPath != null)
      'customSoundFontPath': audio.customSoundFontPath,
    if (audio.customSoundFontName != null)
      'customSoundFontName': audio.customSoundFontName,
    'noiseGate': practice.noiseGate,
    'metronome': practice.metronome,
    'countIn': practice.countIn,
    'arpeggiateChords': practice.arpeggiateChords,
    'score': practice.score.id,
    'index': practice.index,
    ...libraryMetadata.toPreferences(),
  };

  void scheduleSave() {
    if (!persistState || _disposed) return;
    _saveTimer?.cancel();
    _saveTimer = Timer(
      const Duration(milliseconds: 200),
      () => unawaited(save()),
    );
  }

  Future<void> save() async {
    if (!persistState || _disposed) return;
    _saveTimer?.cancel();
    try {
      await store.savePreferences(_preferencesPayload());
    } catch (_) {
      /* Persistence must not interrupt a live practice session. */
    }
  }

  Future<void> flushAndPause() async {
    practice.pause();
    unawaited(audio.stop());
    _saveTimer?.cancel();
    if (persistState && !_disposed) {
      store.savePreferencesSync(_preferencesPayload());
      await save();
    }
  }

  @override
  void dispose() {
    final hadPendingSave = _saveTimer?.isActive ?? false;
    _saveTimer?.cancel();
    if (persistState && hadPendingSave) {
      store.savePreferencesSync(_preferencesPayload());
    }
    _disposed = true;
    if (_boundDropChannel) {
      TabImporter.channel.setMethodCallHandler(null);
      _boundDropChannel = false;
    }
    practice.removeListener(_onPracticeChanged);
    audio.removeListener(_onAudioChanged);
    practice.dispose();
    audio.dispose();
    super.dispose();
  }
}
