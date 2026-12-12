import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'l10n/app_strings.dart';
import 'models/chord_diagram.dart';
import 'models/tab_score.dart';
import 'services/audio_input.dart';
import 'services/practice_controller.dart';
import 'services/studio_controller.dart';
import 'services/tab_importer.dart';
import 'ui/chord_panel.dart';
import 'ui/library_panel.dart';
import 'ui/palette.dart';
import 'ui/practice_workspace.dart';
import 'ui/settings_dialog.dart';
import 'ui/studio_header.dart';
import 'ui/transport_bar.dart';
import 'ui/tuner_view.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const GuitarMelodyApp());
}

class GuitarMelodyApp extends StatefulWidget {
  const GuitarMelodyApp({super.key, this.audio, this.restoreLibrary = true});
  final AudioInput? audio;
  final bool restoreLibrary;

  @override
  State<GuitarMelodyApp> createState() => GuitarMelodyAppState();
}

class GuitarMelodyAppState extends State<GuitarMelodyApp>
    with WidgetsBindingObserver {
  late final StudioController studio;
  final appKey = GlobalKey<NavigatorState>();
  final _workspaceFocus = FocusNode(debugLabel: 'workspace');
  int _activeDialogs = 0;
  Color? _cachedThemeAccent;
  ThemeData? _cachedLightTheme;
  ThemeData? _cachedDarkTheme;

  PracticeController get practice => studio.practice;
  AudioInput get audio => studio.audio;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    studio = StudioController(
      audio: widget.audio,
      persistState: widget.restoreLibrary,
    );
    studio.bindNativeDropChannel();
    if (widget.restoreLibrary) unawaited(studio.restore());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      unawaited(studio.flushAndPause());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    studio.dispose();
    _workspaceFocus.dispose();
    super.dispose();
  }

  bool _isEditingText() {
    final context = FocusManager.instance.primaryFocus?.context;
    if (context == null) return false;
    if (context.widget is EditableText) return true;
    return context.findAncestorWidgetOfExactType<EditableText>() != null;
  }

  bool get _canControlPractice =>
      _activeDialogs == 0 &&
      !_isEditingText() &&
      !studio.tuner &&
      !studio.chordCatalogOpen &&
      studio.visibleLibrary.isNotEmpty;

  void _auditionVoicing(ChordVoicing chord) {
    final voices = chord.voicedNotes;
    if (voices.isEmpty) {
      unawaited(audio.playNotes(chord.midiNotes, duration: 1.1));
      return;
    }
    unawaited(
      audio.playGuitarEvent(
        voices.map((n) => n.midi).toList(),
        duration: 1.1,
        stroke: 'down',
        strings: voices.map((n) => n.string).toList(),
        frets: voices.map((n) => n.fret).toList(),
      ),
    );
  }

  Future<void> _open() async {
    if (studio.importing) return;
    practice.pause();
    studio.setImportError(null);
    try {
      final files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: TabImporter.supportedExtensions,
        withData: false,
      );
      if (files == null || !mounted) return;
      final file = files.files.single;
      if (file.size > TabImporter.maxFileBytes) {
        throw const FormatException(
          'Файл больше 8 МБ. Выберите табулатуру меньшего размера.',
        );
      }
      var bytes = file.bytes;
      if (bytes == null && file.path != null) {
        final diskFile = File(file.path!);
        if (await diskFile.length() > TabImporter.maxFileBytes) {
          throw const FormatException(
            'Файл больше 8 МБ. Выберите табулатуру меньшего размера.',
          );
        }
        bytes = await diskFile.readAsBytes();
      }
      if (bytes == null) {
        throw const FormatException('Не удалось прочитать файл.');
      }
      await studio.importBytes(bytes, rawFilename: file.name);
    } on FormatException catch (e) {
      if (mounted) studio.setImportError(e.message);
    } catch (e) {
      if (mounted) studio.setImportError('Не удалось открыть табулатуру: $e');
    }
  }

  void _selectScore(TabScore score) {
    _workspaceFocus.requestFocus();
    studio.selectScore(score);
  }

  Future<T?> _runDialog<T>(Future<T?> Function() action) async {
    setState(() => _activeDialogs++);
    try {
      return await action();
    } finally {
      if (mounted) {
        setState(() => _activeDialogs--);
      } else {
        _activeDialogs--;
      }
    }
  }

  Future<void> _renameScore(TabScore score) async {
    final navContext = appKey.currentContext;
    if (navContext == null) return;
    final initialTitle = navContext.scoreTitle(score);
    final name = await _runDialog<String>(
      () => showRenameScoreDialog(navContext, initialTitle: initialTitle),
    );
    if (name == null || name == initialTitle || !mounted) return;
    studio.renameScore(score.id, name);
  }

  void _removeScore(TabScore score) {
    final (:wasCurrent, :previousIndex) = studio.hideScore(score);
    final context = appKey.currentState!.context;
    final title = context.scoreTitle(score);
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          context.tr(
            '«$title» убрана из библиотеки',
            'Removed “$title” from the library',
          ),
        ),
        duration: const Duration(seconds: 8),
        action: SnackBarAction(
          label: context.tr('Отменить', 'Undo'),
          onPressed: () {
            if (!mounted) return;
            studio.restoreHiddenScore(
              score,
              wasCurrent: wasCurrent,
              previousIndex: previousIndex,
            );
          },
        ),
      ),
    );
  }

  Future<void> _pickScore(BuildContext context) async {
    if (_activeDialogs > 0) return;
    await _runDialog<void>(
      () => showLibraryPicker(
        context,
        scores: studio.visibleLibrary,
        selectedId: practice.score.id,
        onSelected: _selectScore,
        onRename: _renameScore,
        onRemove: _removeScore,
        onImport: _open,
      ),
    );
  }

  Future<void> _openTempoDialog(BuildContext context) async {
    if (_activeDialogs > 0) return;
    await _runDialog<void>(
      () => showTempoDialog(context, practice, onChanged: studio.scheduleSave),
    );
  }

  Future<void> _openLoopDialog(BuildContext context) async {
    if (_activeDialogs > 0 || practice.score.events.isEmpty) return;
    await _runDialog<void>(
      () => showLoopDialog(context, practice, onChanged: studio.scheduleSave),
    );
  }

  Future<void> _pickSoundFont() async {
    try {
      final picked = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['sf2', 'dls'],
        withData: false,
      );
      if (picked == null || !mounted) return;
      final file = picked.files.single;
      const maxSf2Bytes = 250 * 1024 * 1024;
      if (file.size > maxSf2Bytes) {
        audio.reportPlaybackError(
          'SoundFont больше 250 МБ. Выберите банк меньшего размера.',
        );
        return;
      }
      var bytes = file.bytes;
      if (bytes == null && file.path != null) {
        final disk = File(file.path!);
        if (await disk.length() > maxSf2Bytes) {
          audio.reportPlaybackError(
            'SoundFont больше 250 МБ. Выберите банк меньшего размера.',
          );
          return;
        }
        bytes = await disk.readAsBytes();
      }
      if (bytes == null) return;
      await studio.importCustomSoundFont(bytes, rawFilename: file.name);
    } catch (e) {
      if (mounted) {
        audio.reportPlaybackError('Не удалось открыть файл SoundFont: $e');
      }
    }
  }

  Future<void> _settings(
    BuildContext context, {
    SettingsSection section = SettingsSection.input,
  }) async {
    if (_activeDialogs > 0) return;
    practice.pause();
    await _runDialog<void>(
      () => showStudioSettings(
        context,
        audio: audio,
        language: studio.language,
        onLanguageChanged: studio.setLanguage,
        theme: studio.theme,
        accent: studio.accent,
        initialSection: section,
        noiseGate: practice.noiseGate,
        metronome: practice.metronome,
        countIn: practice.countIn,
        arpeggiateChords: practice.arpeggiateChords,
        onNoiseGateChanged: practice.setNoiseGate,
        onMetronomeChanged: practice.setMetronome,
        onCountInChanged: practice.setCountIn,
        onArpeggiateChordsChanged: practice.setArpeggiateChords,
        onThemeChanged: studio.setTheme,
        onAccentChanged: studio.setAccent,
        onChanged: studio.scheduleSave,
        onPlaybackSoundChanged: studio.changePlaybackSound,
        onPickSoundFont: _pickSoundFont,
        onClearSoundFont: studio.clearCustomSoundFont,
      ),
    );
    await audio.silencePlayback();
    await studio.save();
  }

  List<PlatformMenu> _buildMacMenus(BuildContext context) {
    final canOpenModal = _activeDialogs == 0;
    final hasScores = studio.visibleLibrary.isNotEmpty;
    final navContext = appKey.currentContext ?? context;
    String checked(bool active, String ru, String en) =>
        "${active ? '✓ ' : ''}${context.tr(ru, en)}";
    return [
      PlatformMenu(
        label: 'GuitarMelody',
        menus: [
          if (PlatformProvidedMenuItem.hasMenu(
            PlatformProvidedMenuItemType.about,
          ))
            const PlatformProvidedMenuItem(
              type: PlatformProvidedMenuItemType.about,
            ),
          PlatformMenuItemGroup(
            members: [
              PlatformMenuItem(
                label: context.tr('Настройки…', 'Settings…'),
                shortcut: const SingleActivator(
                  LogicalKeyboardKey.comma,
                  meta: true,
                ),
                onSelected: canOpenModal ? () => _settings(navContext) : null,
              ),
            ],
          ),
          if (PlatformProvidedMenuItem.hasMenu(
            PlatformProvidedMenuItemType.servicesSubmenu,
          ))
            const PlatformProvidedMenuItem(
              type: PlatformProvidedMenuItemType.servicesSubmenu,
            ),
          if (PlatformProvidedMenuItem.hasMenu(
            PlatformProvidedMenuItemType.hide,
          ))
            const PlatformMenuItemGroup(
              members: [
                PlatformProvidedMenuItem(
                  type: PlatformProvidedMenuItemType.hide,
                ),
                PlatformProvidedMenuItem(
                  type: PlatformProvidedMenuItemType.hideOtherApplications,
                ),
                PlatformProvidedMenuItem(
                  type: PlatformProvidedMenuItemType.showAllApplications,
                ),
              ],
            ),
          if (PlatformProvidedMenuItem.hasMenu(
            PlatformProvidedMenuItemType.quit,
          ))
            const PlatformMenuItemGroup(
              members: [
                PlatformProvidedMenuItem(
                  type: PlatformProvidedMenuItemType.quit,
                ),
              ],
            ),
        ],
      ),
      PlatformMenu(
        label: context.tr('Файл', 'File'),
        menus: [
          PlatformMenuItemGroup(
            members: [
              PlatformMenuItem(
                label: context.tr('Открыть табы…', 'Open tab…'),
                shortcut: const SingleActivator(
                  LogicalKeyboardKey.keyO,
                  meta: true,
                ),
                onSelected: canOpenModal && !studio.importing ? _open : null,
              ),
              PlatformMenuItem(
                label: context.tr('Библиотека…', 'Library…'),
                shortcut: const SingleActivator(
                  LogicalKeyboardKey.keyO,
                  meta: true,
                  shift: true,
                ),
                onSelected: canOpenModal && hasScores
                    ? () => _pickScore(navContext)
                    : null,
              ),
            ],
          ),
        ],
      ),
      PlatformMenu(
        label: context.tr('Практика', 'Practice'),
        menus: [
          PlatformMenuItemGroup(
            members: [
              PlatformMenuItem(
                label: practice.running
                    ? context.tr('Пауза', 'Pause')
                    : practice.mode == PracticeMode.wait
                    ? context.tr('Начать игру', 'Start')
                    : practice.mode == PracticeMode.rhythm
                    ? context.tr('Играть в темпе', 'Play in time')
                    : context.tr('Воспроизвести', 'Play'),
                shortcut: const SingleActivator(
                  LogicalKeyboardKey.enter,
                  meta: true,
                ),
                onSelected: canOpenModal && _canControlPractice
                    ? () => unawaited(practice.toggle())
                    : null,
              ),
              PlatformMenuItem(
                label: context.tr('В начало', 'Restart'),
                shortcut: const SingleActivator(
                  LogicalKeyboardKey.keyR,
                  meta: true,
                ),
                onSelected: canOpenModal && hasScores && !studio.tuner
                    ? practice.restart
                    : null,
              ),
            ],
          ),
          PlatformMenuItemGroup(
            members: [
              PlatformMenuItem(
                label: checked(
                  practice.mode == PracticeMode.wait,
                  'Играть самому',
                  'Wait',
                ),
                shortcut: const SingleActivator(
                  LogicalKeyboardKey.digit1,
                  meta: true,
                ),
                onSelected: canOpenModal && hasScores
                    ? () => practice.setMode(PracticeMode.wait)
                    : null,
              ),
              PlatformMenuItem(
                label: checked(
                  practice.mode == PracticeMode.rhythm,
                  'В темпе BPM',
                  'Rhythm',
                ),
                shortcut: const SingleActivator(
                  LogicalKeyboardKey.digit2,
                  meta: true,
                ),
                onSelected: canOpenModal && hasScores
                    ? () => practice.setMode(PracticeMode.rhythm)
                    : null,
              ),
              PlatformMenuItem(
                label: checked(
                  practice.mode == PracticeMode.listen,
                  'Слушать партию',
                  'Listen',
                ),
                shortcut: const SingleActivator(
                  LogicalKeyboardKey.digit3,
                  meta: true,
                ),
                onSelected: canOpenModal && hasScores
                    ? () => practice.setMode(PracticeMode.listen)
                    : null,
              ),
            ],
          ),
          PlatformMenuItemGroup(
            members: [
              PlatformMenuItem(
                label: checked(practice.metronome, 'Метроном', 'Metronome'),
                shortcut: const SingleActivator(
                  LogicalKeyboardKey.keyM,
                  meta: true,
                  shift: true,
                ),
                onSelected: canOpenModal
                    ? () {
                        practice.setMetronome(!practice.metronome);
                        studio.scheduleSave();
                      }
                    : null,
              ),
              PlatformMenuItem(
                label: checked(
                  practice.countIn,
                  'Отсчёт перед стартом',
                  'Count-in',
                ),
                onSelected: canOpenModal
                    ? () {
                        practice.setCountIn(!practice.countIn);
                        studio.scheduleSave();
                      }
                    : null,
              ),
              PlatformMenuItem(
                label: context.tr('Темп и метроном…', 'Tempo and metronome…'),
                shortcut: const SingleActivator(
                  LogicalKeyboardKey.keyT,
                  meta: true,
                  shift: true,
                ),
                onSelected: canOpenModal && hasScores && !studio.tuner
                    ? () => unawaited(_openTempoDialog(navContext))
                    : null,
              ),
              PlatformMenuItem(
                label: checked(
                  practice.loop,
                  'Повтор фрагмента A–B…',
                  'A–B loop…',
                ),
                shortcut: const SingleActivator(
                  LogicalKeyboardKey.keyL,
                  meta: true,
                ),
                onSelected: canOpenModal && hasScores && !studio.tuner
                    ? () => unawaited(_openLoopDialog(navContext))
                    : null,
              ),
            ],
          ),
        ],
      ),
      PlatformMenu(
        label: context.tr('Вид', 'View'),
        menus: [
          PlatformMenuItemGroup(
            members: [
              PlatformMenuItem(
                label: checked(
                  !studio.tuner && !studio.chordCatalogOpen,
                  'Рабочая область',
                  'Workspace',
                ),
                onSelected: canOpenModal
                    ? () {
                        studio.setChordCatalog(false);
                        studio.setTuner(false);
                      }
                    : null,
              ),
              PlatformMenuItem(
                label: checked(studio.tuner, 'Тюнер', 'Tuner'),
                shortcut: const SingleActivator(
                  LogicalKeyboardKey.keyT,
                  meta: true,
                ),
                onSelected: canOpenModal
                    ? () => studio.setTuner(!studio.tuner)
                    : null,
              ),
              PlatformMenuItem(
                label: checked(
                  studio.chordCatalogOpen,
                  'Каталог аккордов',
                  'Chord catalog',
                ),
                shortcut: const SingleActivator(
                  LogicalKeyboardKey.keyK,
                  meta: true,
                ),
                onSelected: canOpenModal ? studio.toggleChordCatalog : null,
              ),
            ],
          ),
          PlatformMenuItemGroup(
            members: [
              PlatformMenuItem(
                label: checked(
                  studio.sidebarVisible,
                  'Боковая библиотека',
                  'Library sidebar',
                ),
                shortcut: const SingleActivator(
                  LogicalKeyboardKey.backslash,
                  meta: true,
                ),
                onSelected: canOpenModal && !studio.focus
                    ? studio.toggleSidebar
                    : null,
              ),
              PlatformMenuItem(
                label: checked(
                  studio.showChordPanel,
                  'Таблица аккордов',
                  'Track chords',
                ),
                onSelected: canOpenModal ? studio.toggleChordPanel : null,
              ),
              PlatformMenuItem(
                label: checked(
                  studio.showChordHighlights,
                  'Аккорды в табе',
                  'Chords on tab',
                ),
                onSelected: canOpenModal ? studio.toggleChordHighlights : null,
              ),
              PlatformMenuItem(
                label: checked(studio.focus, 'Режим фокуса', 'Focus mode'),
                shortcut: const SingleActivator(
                  LogicalKeyboardKey.keyF,
                  meta: true,
                  shift: true,
                ),
                onSelected: canOpenModal
                    ? () => studio.toggleFocus(fromShortcut: true)
                    : null,
              ),
              PlatformMenuItem(
                label: checked(
                  studio.hints,
                  'Подсказки на грифе',
                  'Fretboard hints',
                ),
                onSelected: canOpenModal ? studio.toggleHints : null,
              ),
              PlatformMenuItem(
                label: checked(
                  studio.showFretboard,
                  'Показать гриф',
                  'Show fretboard',
                ),
                onSelected: canOpenModal ? studio.toggleFretboard : null,
              ),
            ],
          ),
          if (PlatformProvidedMenuItem.hasMenu(
            PlatformProvidedMenuItemType.toggleFullScreen,
          ))
            const PlatformMenuItemGroup(
              members: [
                PlatformProvidedMenuItem(
                  type: PlatformProvidedMenuItemType.toggleFullScreen,
                ),
              ],
            ),
        ],
      ),
      if (PlatformProvidedMenuItem.hasMenu(
        PlatformProvidedMenuItemType.minimizeWindow,
      ))
        PlatformMenu(
          label: context.tr('Окно', 'Window'),
          menus: const [
            PlatformProvidedMenuItem(
              type: PlatformProvidedMenuItemType.minimizeWindow,
            ),
            PlatformProvidedMenuItem(
              type: PlatformProvidedMenuItemType.zoomWindow,
            ),
            PlatformMenuItemGroup(
              members: [
                PlatformProvidedMenuItem(
                  type: PlatformProvidedMenuItemType.arrangeWindowsInFront,
                ),
              ],
            ),
          ],
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: studio,
      builder: (context, _) {
        if (_cachedThemeAccent != studio.accent ||
            _cachedLightTheme == null ||
            _cachedDarkTheme == null) {
          _cachedThemeAccent = studio.accent;
          _cachedLightTheme = studioTheme(Brightness.light, studio.accent);
          _cachedDarkTheme = studioTheme(Brightness.dark, studio.accent);
        }
        return MaterialApp(
          navigatorKey: appKey,
          title: 'GuitarMelody',
          debugShowCheckedModeBanner: false,
          theme: _cachedLightTheme,
          darkTheme: _cachedDarkTheme,
          themeMode: studio.theme,
          locale: studio.language.locale,
          supportedLocales: AppLanguage.supportedLocales,
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: ListenableBuilder(
            listenable: practice,
            builder: (context, _) {
              final compact = MediaQuery.sizeOf(context).width < 1080;
              final canOpenModal = _activeDialogs == 0;
              final showGlobalImportBanner =
                  (studio.importError != null || studio.importing) &&
                  (studio.chordCatalogOpen ||
                      studio.tuner ||
                      studio.visibleLibrary.isEmpty);
              final content = Shortcuts(
                shortcuts: const {
                  SingleActivator(LogicalKeyboardKey.keyO, meta: true):
                      _OpenIntent(),
                  SingleActivator(LogicalKeyboardKey.comma, meta: true):
                      _SettingsIntent(),
                  SingleActivator(LogicalKeyboardKey.backslash, meta: true):
                      _ToggleSidebarIntent(),
                  SingleActivator(LogicalKeyboardKey.space):
                      _TogglePracticeIntent(),
                  SingleActivator(
                    LogicalKeyboardKey.keyF,
                    meta: true,
                    shift: true,
                  ): _FocusModeIntent(),
                  SingleActivator(LogicalKeyboardKey.arrowRight):
                      _SeekNextIntent(),
                  SingleActivator(LogicalKeyboardKey.arrowLeft):
                      _SeekPreviousIntent(),
                },
                child: Actions(
                  actions: {
                    _OpenIntent: _GuardedAction<_OpenIntent>(
                      enabled: () => canOpenModal && !studio.importing,
                      onInvoke: _open,
                    ),
                    _SettingsIntent: _GuardedAction<_SettingsIntent>(
                      enabled: () => canOpenModal,
                      onInvoke: () => _settings(context),
                    ),
                    _ToggleSidebarIntent: _GuardedAction<_ToggleSidebarIntent>(
                      enabled: () =>
                          canOpenModal &&
                          !studio.focus &&
                          !studio.tuner &&
                          !compact,
                      onInvoke: studio.toggleSidebar,
                    ),
                    _TogglePracticeIntent:
                        _GuardedAction<_TogglePracticeIntent>(
                          enabled: () => _canControlPractice,
                          onInvoke: () => unawaited(practice.toggle()),
                        ),
                    _FocusModeIntent: _GuardedAction<_FocusModeIntent>(
                      enabled: () => canOpenModal,
                      onInvoke: () => studio.toggleFocus(fromShortcut: true),
                    ),
                    _SeekNextIntent: _GuardedAction<_SeekNextIntent>(
                      enabled: () => _canControlPractice,
                      onInvoke: () => practice.seek(practice.index + 1),
                    ),
                    _SeekPreviousIntent: _GuardedAction<_SeekPreviousIntent>(
                      enabled: () => _canControlPractice,
                      onInvoke: () => practice.seek(practice.index - 1),
                    ),
                  },
                  child: Focus(
                    focusNode: _workspaceFocus,
                    autofocus: true,
                    child: Scaffold(
                      body: Stack(
                        children: [
                          if (studio.chordCatalogOpen)
                            Positioned.fill(
                              child: Column(
                                children: [
                                  if (showGlobalImportBanner)
                                    _GlobalImportStatusBanner(studio: studio),
                                  Expanded(
                                    child: ChordCatalogView(
                                      accent: studio.accent,
                                      audio: audio,
                                      onOpenSettings: (section) =>
                                          _settings(context, section: section),
                                      onPlayChord: _auditionVoicing,
                                      onClose: () {
                                        studio.setChordCatalog(false);
                                        _workspaceFocus.requestFocus();
                                      },
                                    ),
                                  ),
                                ],
                              ),
                            )
                          else
                            Column(
                              children: [
                                if (!studio.focus)
                                  StudioHeader(
                                    tunerActive: studio.tuner,
                                    chordCatalogActive: studio.chordCatalogOpen,
                                    importing: studio.importing,
                                    sidebarVisible: studio.sidebarVisible,
                                    compactLayout: compact,
                                    accent: studio.accent,
                                    audio: audio,
                                    practice: practice,
                                    onToggleSidebar: () {
                                      _workspaceFocus.requestFocus();
                                      if (compact) {
                                        unawaited(_pickScore(context));
                                      } else {
                                        studio.toggleSidebar();
                                      }
                                    },
                                    onSelectPractice: () {
                                      _workspaceFocus.requestFocus();
                                      studio.setTuner(false);
                                    },
                                    onSelectTuner: () {
                                      _workspaceFocus.requestFocus();
                                      studio.setTuner(true);
                                    },
                                    onToggleChordCatalog: () {
                                      _workspaceFocus.requestFocus();
                                      studio.toggleChordCatalog();
                                    },
                                    onOpenFile: _open,
                                    onOpenSettings: (section) =>
                                        _settings(context, section: section),
                                    onPreferenceChanged: studio.scheduleSave,
                                    onOpenTempoDialog: () =>
                                        unawaited(_openTempoDialog(context)),
                                  ),
                                if (showGlobalImportBanner)
                                  _GlobalImportStatusBanner(studio: studio),
                                Expanded(
                                  child: Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      if (!studio.focus &&
                                          !studio.tuner &&
                                          studio.sidebarVisible &&
                                          !compact)
                                        Container(
                                          width: 248,
                                          decoration: BoxDecoration(
                                            border: Border(
                                              right: BorderSide(
                                                color: StudioColors(
                                                  context,
                                                ).line,
                                              ),
                                            ),
                                          ),
                                          child: LibraryPanel(
                                            scores: studio.visibleLibrary,
                                            selectedId: practice.score.id,
                                            onSelected: _selectScore,
                                            onRename: _renameScore,
                                            onRemove: _removeScore,
                                            onImport: _open,
                                          ),
                                        ),
                                      Expanded(
                                        child: studio.tuner
                                            ? TunerView(
                                                audio: audio,
                                                practice: practice,
                                                accent: studio.accent,
                                                onOpenSettings: (section) =>
                                                    _settings(
                                                      context,
                                                      section: section,
                                                    ),
                                              )
                                            : PracticeWorkspace(
                                                studio: studio,
                                                onOpenFile: _open,
                                                onPickScore: () =>
                                                    _pickScore(context),
                                                onOpenSettings: (section) =>
                                                    _settings(
                                                      context,
                                                      section: section,
                                                    ),
                                                onSeekFromStaff: (target) {
                                                  _workspaceFocus
                                                      .requestFocus();
                                                  practice.seek(target);
                                                },
                                                onOpenLoopDialog: () =>
                                                    unawaited(
                                                      _openLoopDialog(context),
                                                    ),
                                              ),
                                      ),
                                    ],
                                  ),
                                ),
                                StudioStatusBar(
                                  audio: audio,
                                  practice: practice,
                                  tunerActive: studio.tuner,
                                  onOpenSettings: (section) =>
                                      _settings(context, section: section),
                                ),
                              ],
                            ),
                          if (studio.dragActive)
                            _FileDropOverlay(accent: studio.accent),
                        ],
                      ),
                    ),
                  ),
                ),
              );
              if (defaultTargetPlatform == TargetPlatform.macOS) {
                return PlatformMenuBar(
                  menus: _buildMacMenus(context),
                  child: content,
                );
              }
              return content;
            },
          ),
        );
      },
    );
  }
}

class _GlobalImportStatusBanner extends StatelessWidget {
  const _GlobalImportStatusBanner({required this.studio});

  final StudioController studio;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.errorContainer,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (studio.importing) const LinearProgressIndicator(minHeight: 3),
          if (studio.importError != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 6, 10, 6),
              child: Row(
                children: [
                  Icon(
                    Icons.error_outline_rounded,
                    size: 17,
                    color: scheme.onErrorContainer,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      context.message(studio.importError!),
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: scheme.onErrorContainer,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: context.tr('Закрыть', 'Close'),
                    onPressed: () => studio.setImportError(null),
                    style: IconButton.styleFrom(
                      minimumSize: const Size(28, 28),
                      padding: EdgeInsets.zero,
                    ),
                    icon: Icon(
                      Icons.close_rounded,
                      size: 15,
                      color: scheme.onErrorContainer,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _FileDropOverlay extends StatelessWidget {
  const _FileDropOverlay({required this.accent});

  final Color accent;

  @override
  Widget build(BuildContext context) {
    final c = StudioColors(context);
    return IgnorePointer(
      child: Container(
        key: const ValueKey('file-drop-overlay'),
        color: c.paper.withValues(alpha: 0.90),
        padding: const EdgeInsets.all(28),
        child: Container(
          decoration: BoxDecoration(
            color: c.tint.withValues(alpha: 0.55),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: accent, width: 2),
          ),
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.file_download_outlined,
                  size: 44,
                  color: c.accentText(accent),
                ),
                const SizedBox(height: 14),
                Text(
                  context.tr(
                    'Отпустите файл, чтобы открыть табулатуру',
                    'Drop the file to open the tab',
                  ),
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.4,
                    color: c.ink,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Guitar Pro (.gp, .gp3–.gp5, .gpx) · MIDI (.mid, .midi) · MusicXML · ABC · TXT / TAB',
                  style: TextStyle(fontSize: 12, color: c.muted),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _OpenIntent extends Intent {
  const _OpenIntent();
}

class _SettingsIntent extends Intent {
  const _SettingsIntent();
}

class _ToggleSidebarIntent extends Intent {
  const _ToggleSidebarIntent();
}

class _TogglePracticeIntent extends Intent {
  const _TogglePracticeIntent();
}

class _FocusModeIntent extends Intent {
  const _FocusModeIntent();
}

class _SeekNextIntent extends Intent {
  const _SeekNextIntent();
}

class _SeekPreviousIntent extends Intent {
  const _SeekPreviousIntent();
}

class _GuardedAction<T extends Intent> extends Action<T> {
  _GuardedAction({required this.enabled, required this.onInvoke});
  final bool Function() enabled;
  final VoidCallback onInvoke;

  @override
  bool isEnabled(T intent) => enabled();

  @override
  Object? invoke(T intent) {
    onInvoke();
    return null;
  }
}
