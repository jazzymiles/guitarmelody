import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../l10n/app_strings.dart';
import '../models/tab_score.dart';
import '../services/audio_input.dart';
import '../services/practice_controller.dart';
import 'palette.dart';
import 'settings_dialog.dart';
import 'transport_bar.dart';

class StudioHeader extends StatelessWidget {
  const StudioHeader({
    super.key,
    required this.tunerActive,
    required this.chordCatalogActive,
    required this.importing,
    required this.sidebarVisible,
    required this.compactLayout,
    required this.accent,
    required this.audio,
    required this.practice,
    required this.onToggleSidebar,
    required this.onSelectPractice,
    required this.onSelectTuner,
    required this.onToggleChordCatalog,
    required this.onOpenFile,
    required this.onOpenSettings,
    required this.onPreferenceChanged,
    this.onOpenTempoDialog,
  });

  final bool tunerActive;
  final bool chordCatalogActive;
  final bool importing;
  final bool sidebarVisible;
  final bool compactLayout;
  final Color accent;
  final AudioInput audio;
  final PracticeController practice;
  final VoidCallback onToggleSidebar;
  final VoidCallback onSelectPractice;
  final VoidCallback onSelectTuner;
  final VoidCallback onToggleChordCatalog;
  final VoidCallback onOpenFile;
  final ValueChanged<SettingsSection> onOpenSettings;
  final VoidCallback onPreferenceChanged;
  final VoidCallback? onOpenTempoDialog;

  @override
  Widget build(BuildContext context) {
    final c = StudioColors(context);
    final width = MediaQuery.sizeOf(context).width;
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);
    final effectiveWidth = width / (textScale > 1.05 ? textScale : 1.0);
    final wide = effectiveWidth >= 1120;
    final medium = effectiveWidth >= 940;
    final tightScaled = textScale >= 1.45 && width < 1080;

    return Container(
      constraints: const BoxConstraints(minHeight: 52),
      padding: EdgeInsets.symmetric(
        horizontal: compactLayout ? 12 : 18,
        vertical: 6,
      ),
      decoration: BoxDecoration(
        color: c.paper,
        border: Border(bottom: BorderSide(color: c.line)),
      ),
      child: Row(
        children: [
          // 1. Far-left: Open Tabs icon button first, then Library sidebar toggle, then Mode switch
          IconButton(
            tooltip: context.tr('Открыть табы · ⌘O', 'Open tab · ⌘O'),
            onPressed: importing ? null : onOpenFile,
            style: IconButton.styleFrom(
              backgroundColor: c.surfaceSubtle,
              minimumSize: const Size(34, 34),
              padding: EdgeInsets.zero,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(9),
              ),
            ),
            icon: Icon(Icons.folder_open_outlined, size: 17, color: c.ink),
          ),
          if (!tunerActive) ...[
            const SizedBox(width: 6),
            Semantics(
              button: true,
              toggled: !compactLayout && sidebarVisible,
              child: IconButton(
                tooltip: compactLayout
                    ? context.tr('Библиотека', 'Library')
                    : sidebarVisible
                    ? context.tr('Скрыть библиотеку', 'Hide library')
                    : context.tr('Библиотека', 'Library'),
                onPressed: onToggleSidebar,
                style: IconButton.styleFrom(
                  backgroundColor: !compactLayout && sidebarVisible
                      ? c.tint
                      : c.surfaceSubtle,
                  minimumSize: const Size(34, 34),
                  padding: EdgeInsets.zero,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(9),
                  ),
                ),
                icon: Icon(
                  Icons.view_sidebar_outlined,
                  size: 18,
                  color: !compactLayout && sidebarVisible
                      ? c.accentText(accent)
                      : c.ink,
                ),
              ),
            ),
          ],
          SizedBox(width: tightScaled ? 6 : 10),
          Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: c.surfaceSubtle,
              borderRadius: BorderRadius.circular(9),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _NavTabButton(
                  title: context.tr('Практика', 'Practice'),
                  active: !tunerActive && !chordCatalogActive,
                  compact: tightScaled,
                  onPressed: onSelectPractice,
                ),
                const SizedBox(width: 2),
                _NavTabButton(
                  title: context.tr('Тюнер', 'Tuner'),
                  active: tunerActive && !chordCatalogActive,
                  compact: tightScaled,
                  onPressed: onSelectTuner,
                ),
              ],
            ),
          ),

          const Spacer(),

          // 2. Balanced Center Console: Draggable & Keyboard-Accessible Measure & BPM + Metronome + Chord Catalog
          if (!tunerActive) ...[
            _StudioScrubConsole(
              practice: practice,
              accent: accent,
              compact: tightScaled,
              onPreferenceChanged: onPreferenceChanged,
              onOpenTempoDialog: onOpenTempoDialog,
            ),
            SizedBox(width: tightScaled ? 4 : 8),
            _HeaderToolButton(
              tooltip: context.tr('Метроном', 'Metronome'),
              icon: Icons.av_timer_rounded,
              label: context.tr('Метроном', 'Metronome'),
              showLabel: wide,
              active: practice.metronome,
              accent: accent,
              onPressed: () {
                practice.setMetronome(!practice.metronome);
                onPreferenceChanged();
              },
            ),
            SizedBox(width: tightScaled ? 4 : 6),
          ],
          _HeaderToolButton(
            tooltip: context.tr('Каталог аккордов', 'Chord catalog'),
            icon: Icons.grid_view_rounded,
            label: wide
                ? context.tr('Каталог аккордов', 'Chord catalog')
                : context.tr('Аккорды', 'Chords'),
            showLabel: medium,
            active: chordCatalogActive,
            accent: accent,
            onPressed: onToggleChordCatalog,
          ),

          const Spacer(),

          // 3. Clean Right Zone: Unified Input/Sound Status + Settings
          Flexible(
            flex: 0,
            child: _HeaderGuitarInputControl(
              audio: audio,
              practice: practice,
              compact: !wide,
              ultraCompact: tightScaled,
              onTap: () => onOpenSettings(
                audio.playbackError != null &&
                        audio.error == null &&
                        audio.deviceError == null
                    ? SettingsSection.playback
                    : SettingsSection.input,
              ),
            ),
          ),
          SizedBox(width: tightScaled ? 4 : 6),
          IconButton(
            tooltip: context.tr('Настройки · ⌘,', 'Settings · ⌘,'),
            onPressed: () => onOpenSettings(SettingsSection.input),
            style: IconButton.styleFrom(
              backgroundColor: c.surfaceSubtle,
              minimumSize: const Size(34, 34),
              padding: EdgeInsets.zero,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(9),
              ),
            ),
            icon: Icon(Icons.tune_rounded, size: 18, color: c.ink),
          ),
        ],
      ),
    );
  }
}

class _HeaderToolButton extends StatelessWidget {
  const _HeaderToolButton({
    required this.tooltip,
    required this.icon,
    required this.label,
    required this.showLabel,
    required this.active,
    required this.accent,
    required this.onPressed,
  });

  final String tooltip;
  final IconData icon;
  final String label;
  final bool showLabel;
  final bool active;
  final Color accent;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final c = StudioColors(context);
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        selected: active,
        label: tooltip,
        child: Material(
          color: active ? c.tint : c.surfaceSubtle,
          borderRadius: BorderRadius.circular(9),
          child: InkWell(
            borderRadius: BorderRadius.circular(9),
            onTap: onPressed,
            child: Container(
              constraints: const BoxConstraints(minHeight: 34),
              padding: EdgeInsets.symmetric(
                horizontal: showLabel ? 11 : 9,
                vertical: 6,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    icon,
                    size: 16.5,
                    color: active ? c.accentText(accent) : c.muted,
                  ),
                  if (showLabel) ...[
                    const SizedBox(width: 6),
                    Text(
                      label,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                        color: active ? c.accentText(accent) : c.ink,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Clean studio measure & tempo scrub bar: drag left/right on Measure or BPM!
class _StudioScrubConsole extends StatefulWidget {
  const _StudioScrubConsole({
    required this.practice,
    required this.accent,
    required this.onPreferenceChanged,
    this.compact = false,
    this.onOpenTempoDialog,
  });

  final PracticeController practice;
  final Color accent;
  final VoidCallback onPreferenceChanged;
  final bool compact;
  final VoidCallback? onOpenTempoDialog;

  @override
  State<_StudioScrubConsole> createState() => _StudioScrubConsoleState();
}

class _StudioScrubConsoleState extends State<_StudioScrubConsole> {
  double _dragStartTempo = 80;
  double _tempoDragAccum = 0;
  int _dragStartMeasure = 1;
  double _measureDragAccum = 0;
  bool _draggingMeasure = false;
  bool _draggingTempo = false;
  bool _measureFocused = false;
  bool _tempoFocused = false;

  PracticeController get practice => widget.practice;

  void _stepMeasure(int delta, int currentMeasure, int totalMeasures) {
    if (practice.score.events.isEmpty) return;
    final next = (currentMeasure + delta).clamp(1, totalMeasures);
    practice.seekToMeasure(next);
    widget.onPreferenceChanged();
  }

  void _stepTempo(double delta) {
    practice.setTempo(practice.tempo + delta);
    widget.onPreferenceChanged();
  }

  void _activateTempoDialog() {
    final open = widget.onOpenTempoDialog;
    if (open != null) {
      open();
    } else {
      showTempoDialog(context, practice, onChanged: widget.onPreferenceChanged);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = StudioColors(context);
    final score = practice.score;
    final hasEvents = score.events.isNotEmpty;
    final currentMeasure = hasEvents ? practice.current.measure : 1;
    final totalMeasures = hasEvents ? score.measureCount : 1;
    String barPosition(int bar) =>
        context.tr('$bar из $totalMeasures', '$bar of $totalMeasures');

    return Container(
      constraints: const BoxConstraints(minHeight: 34),
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
      decoration: BoxDecoration(
        color: c.surfaceSubtle,
        borderRadius: BorderRadius.circular(9),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Draggable & Keyboard-Accessible Measure Scrubber
          Tooltip(
            message: context.tr(
              'Такт: перетащите мышкой или используйте стрелки ↑/↓ при фокусе',
              'Drag or use ↑/↓ to change the bar',
            ),
            child: Semantics(
              label: context.tr('Такт', 'Bar'),
              value: barPosition(currentMeasure),
              increasedValue: barPosition(
                (currentMeasure + 1).clamp(1, totalMeasures),
              ),
              decreasedValue: barPosition(
                (currentMeasure - 1).clamp(1, totalMeasures),
              ),
              onIncrease: hasEvents && currentMeasure < totalMeasures
                  ? () => _stepMeasure(1, currentMeasure, totalMeasures)
                  : null,
              onDecrease: hasEvents && currentMeasure > 1
                  ? () => _stepMeasure(-1, currentMeasure, totalMeasures)
                  : null,
              child: Focus(
                onFocusChange: (f) => setState(() => _measureFocused = f),
                onKeyEvent: (_, event) {
                  if (!hasEvents || event is! KeyDownEvent) {
                    return KeyEventResult.ignored;
                  }
                  if (event.logicalKey == LogicalKeyboardKey.arrowUp ||
                      event.logicalKey == LogicalKeyboardKey.arrowRight) {
                    _stepMeasure(1, currentMeasure, totalMeasures);
                    return KeyEventResult.handled;
                  }
                  if (event.logicalKey == LogicalKeyboardKey.arrowDown ||
                      event.logicalKey == LogicalKeyboardKey.arrowLeft) {
                    _stepMeasure(-1, currentMeasure, totalMeasures);
                    return KeyEventResult.handled;
                  }
                  return KeyEventResult.ignored;
                },
                child: MouseRegion(
                  cursor: hasEvents
                      ? SystemMouseCursors.resizeLeftRight
                      : SystemMouseCursors.basic,
                  child: GestureDetector(
                    key: const ValueKey('measure-scrub'),
                    behavior: HitTestBehavior.opaque,
                    onHorizontalDragStart: !hasEvents
                        ? null
                        : (_) {
                            setState(() => _draggingMeasure = true);
                            _dragStartMeasure = currentMeasure;
                            _measureDragAccum = 0;
                          },
                    onHorizontalDragUpdate: !hasEvents
                        ? null
                        : (details) {
                            _measureDragAccum += details.delta.dx;
                            final deltaBars = (_measureDragAccum / 14.0)
                                .round();
                            final target = (_dragStartMeasure + deltaBars)
                                .clamp(1, totalMeasures);
                            practice.seekToMeasure(target);
                          },
                    onHorizontalDragEnd: !hasEvents
                        ? null
                        : (_) {
                            setState(() => _draggingMeasure = false);
                            widget.onPreferenceChanged();
                          },
                    onHorizontalDragCancel: () =>
                        setState(() => _draggingMeasure = false),
                    child: Container(
                      constraints: const BoxConstraints(minHeight: 28),
                      padding: EdgeInsets.symmetric(
                        horizontal: widget.compact ? 6 : 9,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: _draggingMeasure || _measureFocused
                            ? c.tint
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(7),
                        border: _measureFocused
                            ? Border.all(
                                color: widget.accent.withValues(alpha: 0.7),
                              )
                            : null,
                      ),
                      alignment: Alignment.center,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (!widget.compact) ...[
                            Text(
                              context.tr('ТАКТ', 'BAR'),
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w600,
                                letterSpacing: 0.4,
                                color: c.muted,
                              ),
                            ),
                            const SizedBox(width: 5),
                          ],
                          Text(
                            '${currentMeasure.toString().padLeft(2, '0')}/${totalMeasures.toString().padLeft(2, '0')}',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: _draggingMeasure
                                  ? c.accentText(widget.accent)
                                  : c.ink,
                              fontFeatures: tabularFigures,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          Container(
            width: 1,
            height: 15,
            margin: const EdgeInsets.symmetric(horizontal: 2),
            color: c.line,
          ),
          // Draggable, Tappable & Keyboard-Accessible Tempo Scrubber
          Tooltip(
            message: context.tr(
              'Темп: перетащите мышкой, стрелки ↑/↓ при фокусе или нажмите для настроек',
              'Drag or use ↑/↓ to adjust the tempo. Click for settings.',
            ),
            child: Semantics(
              button: true,
              label: context.tr(
                'Темп и размер такта',
                'Tempo and time signature',
              ),
              value:
                  '${practice.tempo.round()} BPM, ${score.beatsPerBar}/${score.beatUnit}',
              increasedValue:
                  '${(practice.tempo.round() + 1).clamp(30, 240)} BPM',
              decreasedValue:
                  '${(practice.tempo.round() - 1).clamp(30, 240)} BPM',
              onTap: _activateTempoDialog,
              onIncrease: practice.tempo < 240 ? () => _stepTempo(1) : null,
              onDecrease: practice.tempo > 30 ? () => _stepTempo(-1) : null,
              child: Focus(
                onFocusChange: (f) => setState(() => _tempoFocused = f),
                onKeyEvent: (_, event) {
                  if (event is! KeyDownEvent) return KeyEventResult.ignored;
                  final step = HardwareKeyboard.instance.isShiftPressed
                      ? 5.0
                      : 1.0;
                  if (event.logicalKey == LogicalKeyboardKey.arrowUp ||
                      event.logicalKey == LogicalKeyboardKey.arrowRight) {
                    _stepTempo(step);
                    return KeyEventResult.handled;
                  }
                  if (event.logicalKey == LogicalKeyboardKey.arrowDown ||
                      event.logicalKey == LogicalKeyboardKey.arrowLeft) {
                    _stepTempo(-step);
                    return KeyEventResult.handled;
                  }
                  if (event.logicalKey == LogicalKeyboardKey.enter ||
                      event.logicalKey == LogicalKeyboardKey.numpadEnter) {
                    _activateTempoDialog();
                    return KeyEventResult.handled;
                  }
                  return KeyEventResult.ignored;
                },
                child: MouseRegion(
                  cursor: SystemMouseCursors.resizeLeftRight,
                  child: GestureDetector(
                    key: const ValueKey('tempo-scrub'),
                    behavior: HitTestBehavior.opaque,
                    onTap: _activateTempoDialog,
                    onHorizontalDragStart: (_) {
                      setState(() => _draggingTempo = true);
                      _dragStartTempo = practice.tempo;
                      _tempoDragAccum = 0;
                    },
                    onHorizontalDragUpdate: (details) {
                      _tempoDragAccum += details.delta.dx;
                      final deltaBpm = (_tempoDragAccum / 3.5).roundToDouble();
                      practice.setTempo(_dragStartTempo + deltaBpm);
                    },
                    onHorizontalDragEnd: (_) {
                      setState(() => _draggingTempo = false);
                      widget.onPreferenceChanged();
                    },
                    onHorizontalDragCancel: () =>
                        setState(() => _draggingTempo = false),
                    child: Container(
                      constraints: const BoxConstraints(minHeight: 28),
                      padding: EdgeInsets.symmetric(
                        horizontal: widget.compact ? 6 : 9,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: _draggingTempo || _tempoFocused
                            ? c.tint
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(7),
                        border: _tempoFocused
                            ? Border.all(
                                color: widget.accent.withValues(alpha: 0.7),
                              )
                            : null,
                      ),
                      alignment: Alignment.center,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '${practice.tempo.round()}',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: _draggingTempo
                                  ? c.accentText(widget.accent)
                                  : c.ink,
                              fontFeatures: tabularFigures,
                            ),
                          ),
                          if (practice.isSpeedTrainerActive &&
                              !widget.compact) ...[
                            const SizedBox(width: 2),
                            Text(
                              '→${practice.speedTrainerTargetTempo.round()}',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: c.accentText(widget.accent),
                                fontFeatures: tabularFigures,
                              ),
                            ),
                          ],
                          const SizedBox(width: 4),
                          Text(
                            widget.compact
                                ? 'BPM'
                                : 'BPM · ${score.beatsPerBar}/${score.beatUnit}',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w500,
                              color: c.muted,
                              fontFeatures: tabularFigures,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Unified right-side guitar input control: left side shows an icon for input
/// silence / live detected note, right side shows guitar connection status.
class _HeaderGuitarInputControl extends StatelessWidget {
  const _HeaderGuitarInputControl({
    required this.audio,
    required this.practice,
    required this.compact,
    this.ultraCompact = false,
    required this.onTap,
  });

  final AudioInput audio;
  final PracticeController practice;
  final bool compact;
  final bool ultraCompact;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: audio,
      builder: (context, _) {
        final c = StudioColors(context);
        final scheme = Theme.of(context).colorScheme;
        final hasInputIssue = audio.error != null || audio.deviceError != null;
        final hasPlaybackOnlyIssue =
            !hasInputIssue && audio.playbackError != null;
        final hasIssue = hasInputIssue || hasPlaybackOnlyIssue;
        final device = audio.devices
            .where((d) => d.id == audio.selectedDeviceId)
            .firstOrNull;

        final reading = audio.reading;
        final validPitch =
            audio.isRunning &&
            reading?.midi != null &&
            (reading?.confidence ?? 0) >= 0.75 &&
            (reading?.rms ?? 0) >= practice.noiseGate;
        final liveNote = validPitch
            ? midiNoteName(reading!.midi!.round())
            : null;

        final label = audio.isStarting
            ? context.tr('Подключение…', 'Connecting…')
            : hasPlaybackOnlyIssue
            ? context.tr('Ошибка звука', 'Playback error')
            : hasInputIssue
            ? context.tr('Ошибка входа', 'Input error')
            : audio.isRunning
            ? (compact
                  ? context.tr(
                      'Вх. ${audio.channel + 1}',
                      'In ${audio.channel + 1}',
                    )
                  : '${device?.name ?? context.tr('Гитара', 'Guitar')} · ${audio.channel + 1}')
            : (compact
                  ? context.tr('Гитара', 'Guitar')
                  : context.tr('Подключить гитару', 'Connect guitar'));

        final statusTooltip = hasPlaybackOnlyIssue
            ? context.tr(
                'Ошибка воспроизведения — нажмите для настройки звука',
                'Playback error · Click to adjust playback settings',
              )
            : hasInputIssue
            ? context.tr(
                'Ошибка аудиовхода — нажмите для настройки',
                'Input error · Click to adjust input settings',
              )
            : !audio.isRunning
            ? context.tr(
                'Вход выключен — подключить гитару',
                'Input is off · Click to connect your guitar',
              )
            : liveNote != null
            ? context.tr('Звучит нота $liveNote', 'Detected note $liveNote')
            : context.tr('Вход: тишина', 'No input signal');

        return Tooltip(
          message: statusTooltip,
          child: Semantics(
            button: true,
            label: '$label. $statusTooltip',
            child: Material(
              color: hasIssue
                  ? scheme.errorContainer.withValues(alpha: 0.65)
                  : audio.isRunning
                  ? c.tint
                  : c.surfaceSubtle,
              borderRadius: BorderRadius.circular(9),
              child: InkWell(
                key: const ValueKey('header-guitar-input'),
                borderRadius: BorderRadius.circular(9),
                onTap: onTap,
                child: Container(
                  constraints: BoxConstraints(
                    minHeight: 34,
                    maxWidth: ultraCompact
                        ? 106
                        : compact
                        ? 132
                        : 216,
                  ),
                  padding: EdgeInsets.fromLTRB(5, 4, ultraCompact ? 6 : 10, 4),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Left icon slot representing silence / live note / error
                      Container(
                        constraints: const BoxConstraints(
                          minHeight: 24,
                          minWidth: 24,
                        ),
                        padding: EdgeInsets.symmetric(
                          horizontal: liveNote != null ? 6 : 4,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: liveNote != null
                              ? c.success.withValues(alpha: 0.16)
                              : c.paper.withValues(alpha: c.dark ? 0.55 : 0.75),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              hasIssue
                                  ? Icons.error_outline_rounded
                                  : !audio.isRunning
                                  ? Icons.mic_off_outlined
                                  : liveNote != null
                                  ? Icons.graphic_eq_rounded
                                  : Icons.hearing_disabled_outlined,
                              size: 14,
                              color: hasIssue
                                  ? scheme.error
                                  : liveNote != null
                                  ? c.success
                                  : c.muted,
                            ),
                            if (liveNote != null && !ultraCompact) ...[
                              const SizedBox(width: 4),
                              Text(
                                liveNote,
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                  color: c.success,
                                  fontFeatures: tabularFigures,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      if (!ultraCompact) ...[
                        const SizedBox(width: 7),
                        Flexible(
                          child: Text(
                            label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: hasIssue ? scheme.onErrorContainer : c.ink,
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                              fontFeatures: tabularFigures,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _NavTabButton extends StatelessWidget {
  const _NavTabButton({
    required this.title,
    required this.active,
    this.compact = false,
    required this.onPressed,
  });

  final String title;
  final bool active;
  final bool compact;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final c = StudioColors(context);
    return Semantics(
      button: true,
      selected: active,
      label: title,
      child: Material(
        color: active ? c.paper : Colors.transparent,
        borderRadius: BorderRadius.circular(7),
        elevation: active && !c.dark ? 0.5 : 0,
        shadowColor: Colors.black26,
        child: InkWell(
          borderRadius: BorderRadius.circular(7),
          onTap: onPressed,
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: compact ? 8 : 12,
              vertical: 6,
            ),
            child: Text(
              title,
              style: TextStyle(
                fontSize: 12,
                color: active ? c.ink : c.muted,
                fontWeight: active ? FontWeight.w600 : FontWeight.w500,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class StudioStatusBar extends StatelessWidget {
  const StudioStatusBar({
    super.key,
    required this.audio,
    required this.practice,
    required this.onOpenSettings,
    this.tunerActive = false,
  });

  final AudioInput audio;
  final PracticeController practice;
  final ValueChanged<SettingsSection> onOpenSettings;
  final bool tunerActive;

  @override
  Widget build(BuildContext context) {
    final checked = practice.correctStrokes + practice.wrongStrokes;
    final unclear = practice.unclearStrokes;
    final showStrokes =
        !tunerActive && practice.usesGuitarInput && checked + unclear > 0;
    final hasStats = practice.correct + practice.mistakes > 0;
    final total = tunerActive
        ? context.tr(
            'Тюнер гитары · Эталон A4 = 440 Гц',
            'Guitar tuner · Reference A4 = 440 Hz',
          )
        : hasStats
        ? context.tr(
            'Зачтено ${practice.correct}  ·  Точность ${practice.accuracy}%',
            'Hits ${practice.correct}  ·  Accuracy ${practice.accuracy}%',
          )
        : context.tr(
            'Выделяйте петлю A–B прямо на табулатуре · Прокрутка трекпадом или колесом',
            'Drag on the tab to loop a section · Scroll with the trackpad or mouse wheel',
          );
    var status = total;
    String? details;
    if (showStrokes) {
      final ratio = checked == 0 ? '—' : '${practice.correctStrokes}/$checked';
      final directions = context.tr(
        'Направление $ratio  ·  Неясно $unclear',
        'Direction $ratio  ·  Unclear $unclear',
      );
      final hits = context.tr('Зачтено', 'Hits');
      status = hasStats
          ? '$hits ${practice.correct} (${practice.accuracy}%)  ·  $directions'
          : directions;
      details = context.tr(
        'Направление боя. Верно ${practice.correctStrokes}, ошибок ${practice.wrongStrokes}, '
            'без оценки $unclear. За неясные удары штрафа нет.',
        'Strum direction. ${practice.correctStrokes} correct, ${practice.wrongStrokes} wrong, '
            '$unclear unclear. Unclear strokes carry no penalty.',
      );
    }
    final label = Text(
      status,
      semanticsLabel: details != null && hasStats
          ? '$total. $details'
          : details,
      maxLines: showStrokes ? 2 : 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: 10.5,
        color: StudioColors(context).muted,
        fontFeatures: hasStats || showStrokes ? tabularFigures : null,
      ),
    );
    return ListenableBuilder(
      listenable: audio,
      child: details == null
          ? label
          : Tooltip(message: details, excludeFromSemantics: true, child: label),
      builder: (context, child) {
        final c = StudioColors(context);
        final textScale = MediaQuery.textScalerOf(context).scale(1.0);
        return Container(
          constraints: const BoxConstraints(minHeight: 26),
          decoration: BoxDecoration(
            color: c.paper,
            border: Border(top: BorderSide(color: c.line)),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 3),
          child: Row(
            children: [
              if (audio.isRunning) ...[
                Text(
                  context.tr('Сигнал', 'Signal'),
                  style: TextStyle(fontSize: 10.5, color: c.muted),
                ),
                const SizedBox(width: 7),
                SizedBox(
                  width: 64,
                  height: 4,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(2),
                    child: LinearProgressIndicator(
                      value: ((audio.reading?.rms ?? 0) * 5).clamp(0, 1),
                      backgroundColor: c.surfaceSubtle,
                      color: (audio.reading?.peak ?? 0) > .97
                          ? Theme.of(context).colorScheme.error
                          : c.success,
                    ),
                  ),
                ),
                const SizedBox(width: 14),
              ],
              Expanded(flex: showStrokes ? 2 : 1, child: child!),
              if (textScale < 1.55 && (!showStrokes || textScale < 1.2)) ...[
                const SizedBox(width: 12),
                Flexible(
                  child: Text(
                    tunerActive
                        ? context.tr(
                            '⌘, — настройки входа и звука  ·  ⌘O — открыть файл',
                            '⌘, input and playback settings  ·  ⌘O open file',
                          )
                        : context.tr(
                            'Пробел — старт/пауза  ·  ←/→ — шаг  ·  ⌘O — открыть файл',
                            'Space start/pause  ·  ←/→ step  ·  ⌘O open file',
                          ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 10.5, color: c.muted),
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}
