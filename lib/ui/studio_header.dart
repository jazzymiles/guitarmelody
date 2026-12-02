import 'package:flutter/material.dart';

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
    final wide = width >= 1120;
    final medium = width >= 940;

    return Container(
      height: 52,
      padding: EdgeInsets.symmetric(horizontal: compactLayout ? 14 : 18),
      decoration: BoxDecoration(
        color: c.paper,
        border: Border(bottom: BorderSide(color: c.line)),
      ),
      child: Row(
        children: [
          // 1. Far-left: Open Tabs icon button first, then Library sidebar toggle, then Mode switch
          IconButton(
            tooltip: 'Открыть табы · ⌘O',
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
            IconButton(
              tooltip: compactLayout
                  ? 'Библиотека'
                  : sidebarVisible
                  ? 'Скрыть библиотеку'
                  : 'Библиотека',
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
          ],
          const SizedBox(width: 10),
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
                  title: 'Практика',
                  active: !tunerActive && !chordCatalogActive,
                  onPressed: onSelectPractice,
                ),
                const SizedBox(width: 2),
                _NavTabButton(
                  title: 'Тюнер',
                  active: tunerActive && !chordCatalogActive,
                  onPressed: onSelectTuner,
                ),
              ],
            ),
          ),

          const Spacer(),

          // 2. Balanced Center Console: Draggable Measure & BPM + Metronome + Chord Catalog
          _StudioScrubConsole(
            practice: practice,
            accent: accent,
            onPreferenceChanged: onPreferenceChanged,
            onOpenTempoDialog: onOpenTempoDialog,
          ),
          const SizedBox(width: 8),
          _HeaderToolButton(
            tooltip: 'Метроном',
            icon: Icons.av_timer_rounded,
            label: 'Метроном',
            showLabel: wide,
            active: practice.metronome,
            accent: accent,
            onPressed: () {
              practice.setMetronome(!practice.metronome);
              onPreferenceChanged();
            },
          ),
          const SizedBox(width: 6),
          _HeaderToolButton(
            tooltip: 'Каталог аккордов',
            icon: Icons.grid_view_rounded,
            label: wide ? 'Каталог аккордов' : 'Аккорды',
            showLabel: medium,
            active: chordCatalogActive,
            accent: accent,
            onPressed: onToggleChordCatalog,
          ),

          const Spacer(),

          // 3. Clean Right Zone: Unified Input Status (icon on left + Connect Guitar) + Settings
          _HeaderGuitarInputControl(
            audio: audio,
            practice: practice,
            compact: !wide,
            onTap: () => onOpenSettings(
              audio.playbackError != null && audio.error == null
                  ? SettingsSection.playback
                  : SettingsSection.input,
            ),
          ),
          const SizedBox(width: 6),
          IconButton(
            tooltip: 'Настройки · ⌘,',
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
      child: Material(
        color: active ? c.tint : c.surfaceSubtle,
        borderRadius: BorderRadius.circular(9),
        child: InkWell(
          borderRadius: BorderRadius.circular(9),
          onTap: onPressed,
          child: Container(
            height: 34,
            padding: EdgeInsets.symmetric(horizontal: showLabel ? 11 : 9),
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
    );
  }
}

/// Clean studio measure & tempo scrub bar: drag left/right on Measure or BPM!
class _StudioScrubConsole extends StatefulWidget {
  const _StudioScrubConsole({
    required this.practice,
    required this.accent,
    required this.onPreferenceChanged,
    this.onOpenTempoDialog,
  });

  final PracticeController practice;
  final Color accent;
  final VoidCallback onPreferenceChanged;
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

  PracticeController get practice => widget.practice;

  @override
  Widget build(BuildContext context) {
    final c = StudioColors(context);
    final score = practice.score;
    final hasEvents = score.events.isNotEmpty;
    final currentMeasure = hasEvents ? practice.current.measure : 1;
    final totalMeasures = hasEvents ? score.measureCount : 1;

    return Container(
      height: 34,
      padding: const EdgeInsets.symmetric(horizontal: 4),
      decoration: BoxDecoration(
        color: c.surfaceSubtle,
        borderRadius: BorderRadius.circular(9),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Draggable Measure Scrubber
          Tooltip(
            message: 'Перетащите влево/вправо для смены такта',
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
                        final deltaBars = (_measureDragAccum / 14.0).round();
                        final target = (_dragStartMeasure + deltaBars).clamp(
                          1,
                          totalMeasures,
                        );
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
                  height: 28,
                  padding: const EdgeInsets.symmetric(horizontal: 9),
                  decoration: BoxDecoration(
                    color: _draggingMeasure ? c.tint : Colors.transparent,
                    borderRadius: BorderRadius.circular(7),
                  ),
                  alignment: Alignment.center,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'ТАКТ',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0.4,
                          color: c.muted,
                        ),
                      ),
                      const SizedBox(width: 5),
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
          Container(
            width: 1,
            height: 15,
            margin: const EdgeInsets.symmetric(horizontal: 2),
            color: c.line,
          ),
          // Draggable & Tappable Tempo Scrubber
          Tooltip(
            message:
                'Перетащите влево/вправо для изменения BPM · нажмите для настроек темпа и размера',
            child: MouseRegion(
              cursor: SystemMouseCursors.resizeLeftRight,
              child: GestureDetector(
                key: const ValueKey('tempo-scrub'),
                behavior: HitTestBehavior.opaque,
                onTap:
                    widget.onOpenTempoDialog ??
                    () => showTempoDialog(
                      context,
                      practice,
                      onChanged: widget.onPreferenceChanged,
                    ),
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
                  height: 28,
                  padding: const EdgeInsets.symmetric(horizontal: 9),
                  decoration: BoxDecoration(
                    color: _draggingTempo ? c.tint : Colors.transparent,
                    borderRadius: BorderRadius.circular(7),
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
                      if (practice.isSpeedTrainerActive) ...[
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
                        'BPM · ${score.beatsPerBar}/${score.beatUnit}',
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
    required this.onTap,
  });

  final AudioInput audio;
  final PracticeController practice;
  final bool compact;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: audio,
      builder: (context, _) {
        final c = StudioColors(context);
        final scheme = Theme.of(context).colorScheme;
        final hasIssue =
            audio.error != null ||
            audio.deviceError != null ||
            audio.playbackError != null;
        final device = audio.devices
            .where((d) => d.id == audio.selectedDeviceId)
            .firstOrNull;

        final reading = audio.reading;
        final validPitch =
            audio.isRunning &&
            reading?.midi != null &&
            (reading?.confidence ?? 0) >= 0.80 &&
            (reading?.rms ?? 0) >= practice.noiseGate;
        final liveNote = validPitch
            ? midiNoteName(reading!.midi!.round())
            : null;

        final label = audio.isStarting
            ? 'Подключение…'
            : hasIssue
            ? 'Ошибка входа'
            : audio.isRunning
            ? (compact
                  ? 'Вх. ${audio.channel + 1}'
                  : '${device?.name ?? 'Гитара'} · ${audio.channel + 1}')
            : (compact ? 'Гитара' : 'Подключить гитару');

        final statusTooltip = hasIssue
            ? 'Ошибка аудиовхода — нажмите для настройки'
            : !audio.isRunning
            ? 'Вход выключен — подключить гитару'
            : liveNote != null
            ? 'Звучит нота $liveNote'
            : 'Вход: тишина';

        return Tooltip(
          message: statusTooltip,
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
                height: 34,
                constraints: BoxConstraints(maxWidth: compact ? 132 : 216),
                padding: const EdgeInsets.fromLTRB(5, 0, 10, 0),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Left icon slot representing silence / live note / error
                    Container(
                      height: 24,
                      constraints: const BoxConstraints(minWidth: 24),
                      padding: EdgeInsets.symmetric(
                        horizontal: liveNote != null ? 6 : 4,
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
                          if (liveNote != null) ...[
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
    required this.onPressed,
  });

  final String title;
  final bool active;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final c = StudioColors(context);
    return Material(
      color: active ? c.paper : Colors.transparent,
      borderRadius: BorderRadius.circular(7),
      elevation: active && !c.dark ? 0.5 : 0,
      shadowColor: Colors.black26,
      child: InkWell(
        borderRadius: BorderRadius.circular(7),
        onTap: onPressed,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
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
    );
  }
}

class StudioStatusBar extends StatelessWidget {
  const StudioStatusBar({
    super.key,
    required this.audio,
    required this.practice,
    required this.onOpenSettings,
  });

  final AudioInput audio;
  final PracticeController practice;
  final ValueChanged<SettingsSection> onOpenSettings;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: audio,
      builder: (context, _) {
        final c = StudioColors(context);
        final hasStats = practice.correct + practice.mistakes > 0;
        return Container(
          height: 26,
          decoration: BoxDecoration(
            color: c.paper,
            border: Border(top: BorderSide(color: c.line)),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 18),
          child: Row(
            children: [
              if (audio.isRunning) ...[
                Text(
                  'Сигнал',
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
              Expanded(
                child: Text(
                  hasStats
                      ? 'Сыграно: ${practice.correct}  ·  Точность ${practice.accuracy}%'
                      : 'Выделяйте петлю A–B прямо на табулатуре · Прокрутка трекпадом или колесом',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10.5,
                    color: c.muted,
                    fontFeatures: hasStats ? tabularFigures : null,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Text(
                'Пробел — старт/пауза  ·  ←/→ — шаг  ·  ⌘O — открыть файл',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 10.5, color: c.muted),
              ),
            ],
          ),
        );
      },
    );
  }
}
