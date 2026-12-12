import 'package:flutter/material.dart';

import '../l10n/app_strings.dart';
import '../services/audio_input.dart';
import '../services/practice_controller.dart';
import 'palette.dart';
import 'practice_dialogs.dart';
import 'settings_dialog.dart';

export 'practice_dialogs.dart';

class AudioIssueBanner extends StatelessWidget {
  const AudioIssueBanner({
    super.key,
    required this.audio,
    required this.practiceMode,
    required this.onOpenSettings,
  });

  final AudioInput audio;
  final PracticeMode practiceMode;
  final ValueChanged<SettingsSection> onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final playback =
        audio.playbackError != null &&
        (practiceMode == PracticeMode.listen || audio.error == null);
    final message = playback ? audio.playbackError! : audio.error!;
    final scheme = Theme.of(context).colorScheme;
    return Container(
      key: const ValueKey('audio-issue'),
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(12, 6, 8, 6),
      decoration: BoxDecoration(
        color: scheme.errorContainer,
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: scheme.error.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          Icon(Icons.error_outline, size: 18, color: scheme.onErrorContainer),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              context.message(message),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, color: scheme.onErrorContainer),
            ),
          ),
          TextButton(
            onPressed: () => onOpenSettings(
              playback ? SettingsSection.playback : SettingsSection.input,
            ),
            child: Text(
              playback
                  ? context.tr('Настроить звук', 'Playback settings')
                  : context.tr('Настроить вход', 'Input settings'),
              style: TextStyle(
                color: scheme.onErrorContainer,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class PinnedTransportBar extends StatelessWidget {
  const PinnedTransportBar({
    super.key,
    required this.audio,
    required this.practice,
    required this.accent,
    required this.horizontalPadding,
    required this.onPlaybackSoundChanged,
    required this.onOpenSettings,
    required this.onPreferenceChanged,
    this.onOpenLoopDialog,
  });

  final AudioInput audio;
  final PracticeController practice;
  final Color accent;
  final double horizontalPadding;
  final Future<void> Function(PlaybackSound) onPlaybackSoundChanged;
  final ValueChanged<SettingsSection> onOpenSettings;
  final VoidCallback onPreferenceChanged;
  final VoidCallback? onOpenLoopDialog;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: audio,
      builder: (context, _) {
        final c = StudioColors(context);
        final score = practice.score;
        final isBusyStarting = audio.isStarting || practice.isStarting;

        final modeSwitch = Container(
          decoration: BoxDecoration(
            color: c.surfaceSubtle,
            borderRadius: BorderRadius.circular(9),
          ),
          padding: const EdgeInsets.all(3),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _ModeButton(
                text: context.tr('Играть самому', 'Wait'),
                tooltip: context.tr(
                  'Режим ожидания: лента ждёт каждую взятую ноту',
                  'Wait for each note or chord before moving on',
                ),
                selected: practice.mode == PracticeMode.wait,
                onPressed: () => practice.setMode(PracticeMode.wait),
              ),
              const SizedBox(width: 2),
              _ModeButton(
                text: context.tr('В темпе', 'Rhythm'),
                tooltip: context.tr(
                  'Игра в BPM: лента движется строго в ритме и слушает гитару',
                  'Play along as the tab scrolls at the set tempo',
                ),
                selected: practice.mode == PracticeMode.rhythm,
                onPressed: () => practice.setMode(PracticeMode.rhythm),
              ),
              const SizedBox(width: 2),
              _ModeButton(
                text: context.tr('Слушать партию', 'Listen'),
                tooltip: context.tr(
                  'Прослушать партию выбранным гитарным тембром',
                  'Hear the part with the selected guitar sound',
                ),
                selected: practice.mode == PracticeMode.listen,
                onPressed: () => practice.setMode(PracticeMode.listen),
              ),
            ],
          ),
        );

        final transportControls = Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              tooltip: context.tr('В начало', 'Restart'),
              onPressed: practice.restart,
              style: IconButton.styleFrom(
                minimumSize: const Size(34, 34),
                padding: EdgeInsets.zero,
              ),
              icon: Icon(Icons.skip_previous_rounded, size: 21, color: c.ink),
            ),
            IconButton(
              tooltip: context.tr('Предыдущая нота', 'Previous note'),
              onPressed: score.events.isEmpty || practice.index <= 0
                  ? null
                  : () => practice.seek(practice.index - 1),
              style: IconButton.styleFrom(
                minimumSize: const Size(30, 34),
                padding: EdgeInsets.zero,
              ),
              icon: const Icon(Icons.chevron_left_rounded, size: 21),
            ),
            const SizedBox(width: 4),
            FilledButton.icon(
              onPressed:
                  isBusyStarting ||
                      audio.isChangingPlaybackSound ||
                      score.events.isEmpty
                  ? null
                  : practice.toggle,
              key: const ValueKey('play-button'),
              icon: isBusyStarting || audio.isChangingPlaybackSound
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Icon(
                      practice.running
                          ? Icons.pause_rounded
                          : practice.usesGuitarInput
                          ? Icons.mic_none_rounded
                          : Icons.play_arrow_rounded,
                      size: 19,
                    ),
              label: Text(
                isBusyStarting
                    ? context.tr('Подключение…', 'Connecting…')
                    : audio.isChangingPlaybackSound
                    ? context.tr('Загрузка звука…', 'Loading sound…')
                    : practice.running
                    ? context.tr('Пауза', 'Pause')
                    : practice.completed
                    ? context.tr('Ещё раз', 'Play again')
                    : practice.mode == PracticeMode.wait
                    ? context.tr('Начать игру', 'Start')
                    : practice.mode == PracticeMode.rhythm
                    ? context.tr('Играть в BPM', 'Play in time')
                    : context.tr('Воспроизвести', 'Play'),
              ),
            ),
            const SizedBox(width: 4),
            IconButton(
              tooltip: context.tr('Следующая нота', 'Next note'),
              onPressed:
                  score.events.isEmpty ||
                      practice.index >= score.events.length - 1
                  ? null
                  : () => practice.seek(practice.index + 1),
              style: IconButton.styleFrom(
                minimumSize: const Size(30, 34),
                padding: EdgeInsets.zero,
              ),
              icon: const Icon(Icons.chevron_right_rounded, size: 21),
            ),
          ],
        );

        final rightTools = Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            PopupMenuButton<PlaybackSound>(
              tooltip: context.tr('Звук воспроизведения', 'Playback sound'),
              enabled: !audio.isChangingPlaybackSound,
              initialValue: audio.playbackSound,
              onSelected: onPlaybackSoundChanged,
              itemBuilder: (_) => audio.availablePlaybackSounds
                  .map(
                    (sound) => CheckedPopupMenuItem<PlaybackSound>(
                      value: sound,
                      checked: audio.playbackSound == sound,
                      child: Text(
                        sound == PlaybackSound.custom &&
                                audio.customSoundFontName != null
                            ? 'SoundFont: ${audio.customSoundFontName}'
                            : context.message(sound.label),
                      ),
                    ),
                  )
                  .toList(),
              child: Container(
                height: 34,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                decoration: BoxDecoration(
                  color: c.surfaceSubtle,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.volume_up_outlined, size: 15, color: c.muted),
                    const SizedBox(width: 6),
                    Text(
                      context.message(audio.playbackSound.shortLabel),
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w500,
                        color: c.ink,
                      ),
                    ),
                    const SizedBox(width: 2),
                    Icon(Icons.expand_more, size: 14, color: c.muted),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 6),
            _ToggleToolButton(
              tooltip: context.tr('Повтор фрагмента A–B', 'A–B loop'),
              icon: Icons.repeat_rounded,
              label: 'A–B',
              active: practice.loop,
              accent: accent,
              onPressed:
                  onOpenLoopDialog ??
                  () => showLoopDialog(
                    context,
                    practice,
                    onChanged: onPreferenceChanged,
                  ),
            ),
          ],
        );

        final eventCount = score.events.length;
        final english = context.isEnglish;
        String noteProgress(double value) {
          if (eventCount == 0) return english ? 'No notes' : 'Нет нот';
          final index = (value * (eventCount - 1)).round() + 1;
          return english
              ? 'Note $index of $eventCount'
              : 'Нота $index из $eventCount';
        }

        final displayStep = eventCount == 0
            ? 0
            : practice.completed
            ? eventCount
            : practice.index.clamp(0, eventCount - 1) + 1;

        return Container(
          key: const ValueKey('pinned-transport'),
          padding: EdgeInsets.fromLTRB(
            horizontalPadding,
            7,
            horizontalPadding,
            7,
          ),
          decoration: BoxDecoration(
            color: c.paper,
            border: Border(top: BorderSide(color: c.line)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (audio.error != null || audio.playbackError != null)
                AudioIssueBanner(
                  audio: audio,
                  practiceMode: practice.mode,
                  onOpenSettings: onOpenSettings,
                ),
              LayoutBuilder(
                builder: (context, constraints) {
                  final textScale = MediaQuery.textScalerOf(context).scale(1.0);
                  if (constraints.maxWidth >=
                      800 * (textScale > 1.05 ? textScale : 1.0)) {
                    return Row(
                      children: [
                        modeSwitch,
                        const Spacer(),
                        transportControls,
                        const Spacer(),
                        rightTools,
                      ],
                    );
                  }
                  return Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 10,
                    runSpacing: 8,
                    children: [modeSwitch, transportControls, rightTools],
                  );
                },
              ),
              const SizedBox(height: 3),
              Row(
                children: [
                  Expanded(
                    child: SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        trackHeight: 3,
                        thumbShape: const RoundSliderThumbShape(
                          enabledThumbRadius: 5,
                        ),
                        overlayShape: const RoundSliderOverlayShape(
                          overlayRadius: 10,
                        ),
                      ),
                      child: SizedBox(
                        height: 20,
                        child: Slider(
                          value: practice.progress,
                          semanticFormatterCallback: noteProgress,
                          onChanged: eventCount == 0
                              ? null
                              : (v) => practice.seek(
                                  (v * (eventCount - 1)).round(),
                                ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  ConstrainedBox(
                    constraints: const BoxConstraints(minWidth: 52),
                    child: Text(
                      '$displayStep / $eventCount',
                      textAlign: TextAlign.right,
                      style: TextStyle(
                        fontSize: 11,
                        color: c.muted,
                        fontFeatures: tabularFigures,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

class _ToggleToolButton extends StatelessWidget {
  const _ToggleToolButton({
    required this.tooltip,
    required this.icon,
    required this.label,
    required this.active,
    required this.accent,
    required this.onPressed,
  });

  final String tooltip;
  final IconData icon;
  final String label;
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
              height: 34,
              padding: const EdgeInsets.symmetric(horizontal: 11),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    icon,
                    size: 17,
                    color: active ? c.accentText(accent) : c.muted,
                  ),
                  const SizedBox(width: 5),
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: active ? c.accentText(accent) : c.ink,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ModeButton extends StatelessWidget {
  const _ModeButton({
    required this.text,
    required this.tooltip,
    required this.selected,
    required this.onPressed,
  });

  final String text;
  final String tooltip;
  final bool selected;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final c = StudioColors(context);
    return Tooltip(
      message: tooltip,
      child: Material(
        color: selected ? c.paper : Colors.transparent,
        borderRadius: BorderRadius.circular(7),
        elevation: selected && !c.dark ? 0.5 : 0,
        shadowColor: Colors.black26,
        child: InkWell(
          borderRadius: BorderRadius.circular(7),
          onTap: onPressed,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
            child: Semantics(
              selected: selected,
              child: Text(
                text,
                style: TextStyle(
                  fontSize: 11.5,
                  color: selected ? c.ink : c.muted,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
