import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../l10n/app_strings.dart';
import '../services/audio_input.dart';
import 'palette.dart';

enum SettingsSection { input, playback, appearance }

Future<void> showStudioSettings(
  BuildContext context, {
  required AudioInput audio,
  required ThemeMode theme,
  required Color accent,
  required double noiseGate,
  required ValueChanged<ThemeMode> onThemeChanged,
  required ValueChanged<Color> onAccentChanged,
  required ValueChanged<double> onNoiseGateChanged,
  required VoidCallback onChanged,
  required Future<void> Function(PlaybackSound) onPlaybackSoundChanged,
  Future<void> Function()? onPickSoundFont,
  Future<void> Function()? onClearSoundFont,
  AppLanguage language = AppLanguage.system,
  ValueChanged<AppLanguage>? onLanguageChanged,
  bool metronome = false,
  bool countIn = false,
  bool arpeggiateChords = false,
  ValueChanged<bool>? onMetronomeChanged,
  ValueChanged<bool>? onCountInChanged,
  ValueChanged<bool>? onArpeggiateChordsChanged,
  SettingsSection initialSection = SettingsSection.input,
}) => Navigator.of(context, rootNavigator: true).push<void>(
  _SettingsRoute(
    context: context,
    builder: (context) => _StudioSettings(
      audio: audio,
      language: language,
      onLanguageChanged: onLanguageChanged,
      theme: theme,
      accent: accent,
      noiseGate: noiseGate,
      onThemeChanged: onThemeChanged,
      onAccentChanged: onAccentChanged,
      onNoiseGateChanged: onNoiseGateChanged,
      onChanged: onChanged,
      onPlaybackSoundChanged: onPlaybackSoundChanged,
      onPickSoundFont: onPickSoundFont,
      onClearSoundFont: onClearSoundFont,
      metronome: metronome,
      countIn: countIn,
      arpeggiateChords: arpeggiateChords,
      onMetronomeChanged: onMetronomeChanged,
      onCountInChanged: onCountInChanged,
      onArpeggiateChordsChanged: onArpeggiateChordsChanged,
      initialSection: initialSection,
    ),
  ),
);

// DialogRoute normally captures its dismiss label at construction. The user
// can change languages while this dialog is still open, including in VoiceOver.
class _SettingsRoute extends DialogRoute<void> {
  _SettingsRoute({required super.context, required super.builder})
    : super(traversalEdgeBehavior: TraversalEdgeBehavior.closedLoop);

  @override
  String? get barrierLabel {
    final context = navigator?.context;
    return context == null
        ? super.barrierLabel
        : MaterialLocalizations.of(context).modalBarrierDismissLabel;
  }
}

class _StudioSettings extends StatefulWidget {
  const _StudioSettings({
    required this.audio,
    required this.language,
    required this.onLanguageChanged,
    required this.theme,
    required this.accent,
    required this.noiseGate,
    required this.onThemeChanged,
    required this.onAccentChanged,
    required this.onNoiseGateChanged,
    required this.onChanged,
    required this.onPlaybackSoundChanged,
    required this.onPickSoundFont,
    required this.onClearSoundFont,
    required this.metronome,
    required this.countIn,
    required this.arpeggiateChords,
    required this.onMetronomeChanged,
    required this.onCountInChanged,
    required this.onArpeggiateChordsChanged,
    required this.initialSection,
  });

  final AudioInput audio;
  final AppLanguage language;
  final ValueChanged<AppLanguage>? onLanguageChanged;
  final ThemeMode theme;
  final Color accent;
  final double noiseGate;
  final ValueChanged<ThemeMode> onThemeChanged;
  final ValueChanged<Color> onAccentChanged;
  final ValueChanged<double> onNoiseGateChanged;
  final VoidCallback onChanged;
  final Future<void> Function(PlaybackSound) onPlaybackSoundChanged;
  final Future<void> Function()? onPickSoundFont;
  final Future<void> Function()? onClearSoundFont;
  final bool metronome;
  final bool countIn;
  final bool arpeggiateChords;
  final ValueChanged<bool>? onMetronomeChanged;
  final ValueChanged<bool>? onCountInChanged;
  final ValueChanged<bool>? onArpeggiateChordsChanged;
  final SettingsSection initialSection;

  @override
  State<_StudioSettings> createState() => _StudioSettingsState();
}

class _StudioSettingsState extends State<_StudioSettings> {
  late SettingsSection section = widget.initialSection;
  late AppLanguage language = widget.language;
  late ThemeMode theme = widget.theme;
  late Color accent = widget.accent;
  late double noiseGate = widget.noiseGate;
  late bool metronome = widget.metronome;
  late bool countIn = widget.countIn;
  late bool arpeggiateChords = widget.arpeggiateChords;
  bool refreshing = false;

  AudioInput get audio => widget.audio;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_refreshDevices());
    });
  }

  Future<void> _refreshDevices() async {
    setState(() => refreshing = true);
    await audio.refreshDevices();
    if (mounted) setState(() => refreshing = false);
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: audio,
    builder: (context, _) {
      final c = StudioColors(context);
      final screenSize = MediaQuery.sizeOf(context);
      final compact = screenSize.width < 760;

      return Dialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
        clipBehavior: Clip.antiAlias,
        child: SizedBox(
          width: math.min(736, screenSize.width - 56),
          height: math.min(572, screenSize.height - 48),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Clean macOS-style Left Settings Sidebar
              Container(
                width: compact ? 168 : 204,
                color: c.background,
                padding: const EdgeInsets.fromLTRB(14, 18, 14, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
                      child: Text(
                        context.tr('Настройки', 'Settings'),
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.4,
                          color: c.ink,
                        ),
                      ),
                    ),
                    _SidebarNavItem(
                      icon: Icons.cable_rounded,
                      label: context.tr('Гитара и вход', 'Guitar input'),
                      selected: section == SettingsSection.input,
                      accent: accent,
                      onTap: () =>
                          setState(() => section = SettingsSection.input),
                    ),
                    const SizedBox(height: 4),
                    _SidebarNavItem(
                      icon: Icons.volume_up_rounded,
                      label: context.tr('Воспроизведение', 'Playback'),
                      selected: section == SettingsSection.playback,
                      accent: accent,
                      onTap: () =>
                          setState(() => section = SettingsSection.playback),
                    ),
                    const SizedBox(height: 4),
                    _SidebarNavItem(
                      icon: Icons.palette_outlined,
                      label: context.tr('Оформление', 'Appearance'),
                      selected: section == SettingsSection.appearance,
                      accent: accent,
                      onTap: () =>
                          setState(() => section = SettingsSection.appearance),
                    ),
                    const Spacer(),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: Text(
                        context.tr(
                          'Звук обрабатывается локально на Mac.',
                          'Audio is processed locally on your Mac.',
                        ),
                        style: TextStyle(
                          fontSize: 11,
                          height: 1.35,
                          color: c.muted,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              VerticalDivider(width: 1, thickness: 1, color: c.line),
              // Right Structured Settings Pane
              Expanded(
                child: ColoredBox(
                  color: c.paper,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(24, 16, 16, 12),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    switch (section) {
                                      SettingsSection.input => context.tr(
                                        'Подключение гитары',
                                        'Connect your guitar',
                                      ),
                                      SettingsSection.playback => context.tr(
                                        'Звук и ритм',
                                        'Sound and rhythm',
                                      ),
                                      SettingsSection.appearance => context.tr(
                                        'Внешний вид',
                                        'Interface',
                                      ),
                                    },
                                    style: TextStyle(
                                      fontSize: 17,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: -0.3,
                                      color: c.ink,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(switch (section) {
                                    SettingsSection.input => context.tr(
                                      'Аудиоинтерфейс, проверка сигнала и распознавание нот',
                                      'Audio interface, signal check and note recognition',
                                    ),
                                    SettingsSection.playback => context.tr(
                                      'Гитарный тембр, внешний SoundFont и метроном',
                                      'Guitar sound, custom SoundFont and metronome',
                                    ),
                                    SettingsSection.appearance => context.tr(
                                      'Язык, тема окна и акцентный цвет элементов',
                                      'Language, theme and accent color',
                                    ),
                                  }, style: TextStyle(fontSize: 12, color: c.muted)),
                                ],
                              ),
                            ),
                            IconButton(
                              tooltip: context.tr('Закрыть', 'Close'),
                              onPressed: () => Navigator.pop(context),
                              style: IconButton.styleFrom(
                                backgroundColor: c.surfaceSubtle,
                                minimumSize: const Size(32, 32),
                                padding: EdgeInsets.zero,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(8),
                                ),
                              ),
                              icon: Icon(
                                Icons.close_rounded,
                                size: 18,
                                color: c.ink,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Divider(height: 1, color: c.line),
                      Expanded(
                        child: SingleChildScrollView(
                          key: ValueKey(section),
                          padding: const EdgeInsets.fromLTRB(24, 18, 24, 24),
                          child: switch (section) {
                            SettingsSection.input => _input(context, c),
                            SettingsSection.playback => _playback(context, c),
                            SettingsSection.appearance => _appearance(
                              context,
                              c,
                            ),
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );

  Widget _input(BuildContext context, StudioColors c) {
    final selected = audio.devices
        .where((device) => device.id == audio.selectedDeviceId)
        .firstOrNull;
    final channels = math.max(1, selected?.channels ?? 1);
    final activeChannel = audio.channel.clamp(0, channels - 1);
    final inputError = audio.error;
    final db = (20 * math.log(noiseGate) / math.ln10).round();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (inputError != null) ...[
          _error(context, inputError),
          const SizedBox(height: 12),
        ],
        if (audio.deviceError != null) ...[
          _error(context, audio.deviceError!),
          const SizedBox(height: 12),
        ],

        // Group 1: Live Signal Check & Activation
        _SettingsGroup(
          title: context.tr('ПРОВЕРКА СИГНАЛА', 'SIGNAL CHECK'),
          children: [
            Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  FilledButton.icon(
                    onPressed: audio.isStarting || selected == null
                        ? null
                        : () async {
                            if (audio.isRunning) {
                              await audio.stop();
                            } else {
                              await audio.start(
                                deviceId: audio.selectedDeviceId,
                                channel: audio.channel,
                              );
                            }
                            if (mounted) widget.onChanged();
                          },
                    icon: audio.isStarting
                        ? const SizedBox.square(
                            dimension: 15,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Icon(
                            audio.isRunning
                                ? Icons.stop_rounded
                                : Icons.graphic_eq_rounded,
                            size: 18,
                          ),
                    label: Text(
                      audio.isStarting
                          ? context.tr('Подключение…', 'Connecting…')
                          : audio.isRunning
                          ? context.tr('Выключить вход', 'Disable input')
                          : inputError != null
                          ? context.tr('Повторить подключение', 'Reconnect')
                          : context.tr('Включить вход', 'Enable input'),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Flexible(
                              child: Text(
                                (audio.reading?.peak ?? 0) > .97
                                    ? context.tr(
                                        'Перегруз — убавьте Gain на карте',
                                        'Clipping — lower the input gain',
                                      )
                                    : audio.isRunning
                                    ? context.tr(
                                        'Сыграйте открытую струну для проверки',
                                        'Play an open string to test',
                                      )
                                    : context.tr(
                                        'Аудиовход выключен',
                                        'Audio input is off',
                                      ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w500,
                                  color: c.muted,
                                ),
                              ),
                            ),
                            if (audio.isRunning && audio.reading?.midi != null)
                              Text(
                                audio.reading!.noteName,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: c.success,
                                  fontFeatures: tabularFigures,
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 7),
                        Semantics(
                          label: context.tr(
                            'Уровень входного сигнала',
                            'Input level',
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(4),
                            child: LinearProgressIndicator(
                              minHeight: 6,
                              value: ((audio.reading?.rms ?? 0) * 5).clamp(
                                0,
                                1,
                              ),
                              backgroundColor: c.paper,
                              color: (audio.reading?.peak ?? 0) > .97
                                  ? Theme.of(context).colorScheme.error
                                  : c.success,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),

        // Group 2: Hardware Device, Channel & Noise Gate
        _SettingsGroup(
          title: context.tr(
            'УСТРОЙСТВО И ЧУВСТВИТЕЛЬНОСТЬ',
            'DEVICE AND SENSITIVITY',
          ),
          children: [
            _SettingsRow(
              title: context.tr('Аудиовход', 'Audio input'),
              subtitle: context.tr(
                'Hi-Z / Instrument In или микрофон',
                'Hi-Z instrument input or microphone',
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _StudioSelectButton<String>(
                    width: 210,
                    enabled:
                        !audio.isStarting &&
                        !refreshing &&
                        audio.devices.isNotEmpty,
                    currentLabel:
                        selected?.name ??
                        (refreshing
                            ? context.tr('Поиск устройств…', 'Finding devices…')
                            : context.tr('Нет устройств', 'No devices')),
                    items: [
                      for (final device in audio.devices)
                        (value: device.id, label: device.name),
                    ],
                    selectedValue: selected?.id,
                    onSelected: (value) async {
                      await audio.stop();
                      if (!mounted) return;
                      setState(() {
                        audio.selectedDeviceId = value;
                        audio.channel = 0;
                      });
                      widget.onChanged();
                    },
                  ),
                  const SizedBox(width: 6),
                  IconButton(
                    tooltip: context.tr(
                      'Обновить устройства',
                      'Refresh devices',
                    ),
                    onPressed: refreshing ? null : _refreshDevices,
                    style: IconButton.styleFrom(
                      backgroundColor: c.paper,
                      minimumSize: const Size(36, 36),
                      fixedSize: const Size(36, 36),
                      padding: EdgeInsets.zero,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(9),
                      ),
                    ),
                    icon: refreshing
                        ? const SizedBox.square(
                            dimension: 15,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Icon(Icons.refresh_rounded, size: 17, color: c.ink),
                  ),
                ],
              ),
            ),
            Divider(height: 1, indent: 14, endIndent: 14, color: c.line),
            _SettingsRow(
              title: context.tr('Канал', 'Channel'),
              subtitle: context.tr(
                'Инструментальный вход карты',
                'Instrument input on your interface',
              ),
              trailing: _StudioSelectButton<int>(
                width: 132,
                enabled: !audio.isStarting && selected != null,
                currentLabel: context.tr(
                  'Вход ${activeChannel + 1}',
                  'Input ${activeChannel + 1}',
                ),
                items: [
                  for (var idx = 0; idx < channels; idx++)
                    (
                      value: idx,
                      label: context.tr('Вход ${idx + 1}', 'Input ${idx + 1}'),
                    ),
                ],
                selectedValue: activeChannel,
                onSelected: (value) async {
                  await audio.stop();
                  if (!mounted) return;
                  setState(() => audio.channel = value);
                  widget.onChanged();
                },
              ),
            ),
            Divider(height: 1, indent: 14, endIndent: 14, color: c.line),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 11, 14, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        context.tr(
                          'Порог шума (Noise Gate)',
                          'Noise gate threshold',
                        ),
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: c.ink,
                        ),
                      ),
                      Text(
                        '$db dB',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: c.muted,
                          fontFeatures: tabularFigures,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    context.tr(
                      'Отсекает фоновый гул в паузах между нотами',
                      'Filters out background hum between notes',
                    ),
                    style: TextStyle(fontSize: 11.5, color: c.muted),
                  ),
                  SliderTheme(
                    data: SliderTheme.of(context).copyWith(
                      trackHeight: 4,
                      overlayShape: const RoundSliderOverlayShape(
                        overlayRadius: 12,
                      ),
                    ),
                    child: Slider(
                      min: .001,
                      max: .05,
                      value: noiseGate.clamp(.001, .05),
                      onChanged: (value) {
                        setState(() => noiseGate = value);
                        widget.onNoiseGateChanged(value);
                        widget.onChanged();
                      },
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),

        if (widget.onArpeggiateChordsChanged != null) ...[
          const SizedBox(height: 16),
          _SettingsGroup(
            title: context.tr('РАСПОЗНАВАНИЕ АККОРДОВ', 'CHORD RECOGNITION'),
            children: [
              _SettingsSwitchRow(
                title: context.tr(
                  'Проверять аккорды по одной ноте (перебором)',
                  'Check chords one note at a time',
                ),
                subtitle: context.tr(
                  'Выключено: аккорд проверяется целиком боем по основным тонам созвучия. Включите для поочерёдной проверки каждой струны.',
                  'Turn this on to check each string as you pick it. Leave it off to check the main notes of a strummed chord together.',
                ),
                value: arpeggiateChords,
                onChanged: (value) {
                  setState(() => arpeggiateChords = value);
                  widget.onArpeggiateChordsChanged!(value);
                  widget.onChanged();
                },
              ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _playback(BuildContext context, StudioColors c) {
    final activeSound =
        audio.availablePlaybackSounds.contains(audio.playbackSound)
        ? audio.playbackSound
        : PlaybackSound.acoustic;
    String soundLabel(PlaybackSound sound) =>
        sound == PlaybackSound.custom && audio.customSoundFontName != null
        ? context.tr(
            'Свой SoundFont: ${audio.customSoundFontName}',
            'Custom SoundFont · ${audio.customSoundFontName}',
          )
        : context.message(sound.label);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (audio.playbackError != null) ...[
          _error(context, audio.playbackError!),
          const SizedBox(height: 12),
        ],
        _SettingsGroup(
          title: context.tr('ГИТАРНЫЙ ТЕМБР', 'GUITAR SOUND'),
          children: [
            _SettingsRow(
              title: context.tr('Тембр', 'Sound'),
              subtitle: context.tr(
                'Звук партии и аккордов',
                'For tracks and chords',
              ),
              trailing: _StudioSelectButton<PlaybackSound>(
                key: const ValueKey('settings-sound-selector'),
                width: 248,
                enabled: !audio.isChangingPlaybackSound,
                currentLabel: soundLabel(activeSound),
                items: [
                  for (final sound in audio.availablePlaybackSounds)
                    (value: sound, label: soundLabel(sound)),
                ],
                selectedValue: activeSound,
                onSelected: (sound) {
                  unawaited(widget.onPlaybackSoundChanged(sound));
                },
              ),
            ),
            Divider(height: 1, indent: 14, endIndent: 14, color: c.line),
            _SettingsRow(
              title: context.tr('Проверка звучания', 'Sound check'),
              subtitle: context.tr(
                'Открытый аккорд Em выбранным инструментом',
                'An open Em chord with the selected sound',
              ),
              trailing: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(backgroundColor: c.paper),
                onPressed: audio.isChangingPlaybackSound
                    ? null
                    : () => audio.playGuitarEvent(
                        const [40, 47, 52, 55, 59, 64],
                        duration: 1.5,
                        stroke: 'down',
                        strings: const [6, 5, 4, 3, 2, 1],
                        frets: const [0, 2, 2, 0, 0, 0],
                      ),
                icon: audio.isChangingPlaybackSound
                    ? const SizedBox.square(
                        dimension: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.volume_up_rounded, size: 17),
                label: Text(
                  audio.isChangingPlaybackSound
                      ? context.tr('Загрузка…', 'Loading…')
                      : context.tr('Послушать звук', 'Preview sound'),
                ),
              ),
            ),
            if (widget.onPickSoundFont != null) ...[
              Divider(height: 1, indent: 14, endIndent: 14, color: c.line),
              _SettingsRow(
                title: context.tr(
                  'Внешний банк (.sf2)',
                  'Custom SoundFont (.sf2)',
                ),
                subtitle:
                    audio.customSoundFontName ??
                    context.tr(
                      'Подключите собственный гитарный SoundFont',
                      'Load your own guitar SoundFont',
                    ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (audio.customSoundFontName != null &&
                        widget.onClearSoundFont != null) ...[
                      IconButton(
                        tooltip: context.tr(
                          'Убрать ${audio.customSoundFontName}',
                          'Remove ${audio.customSoundFontName}',
                        ),
                        onPressed: audio.isChangingPlaybackSound
                            ? null
                            : () => unawaited(widget.onClearSoundFont!()),
                        style: IconButton.styleFrom(
                          backgroundColor: c.paper,
                          minimumSize: const Size(34, 34),
                          padding: EdgeInsets.zero,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                        icon: Icon(
                          Icons.delete_outline_rounded,
                          size: 17,
                          color: c.muted,
                        ),
                      ),
                      const SizedBox(width: 6),
                    ],
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(backgroundColor: c.paper),
                      onPressed: audio.isChangingPlaybackSound
                          ? null
                          : () => unawaited(widget.onPickSoundFont!()),
                      icon: const Icon(Icons.folder_open_outlined, size: 16),
                      label: Text(context.tr('Загрузить .sf2…', 'Load .sf2…')),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
        if (widget.onMetronomeChanged != null ||
            widget.onCountInChanged != null) ...[
          const SizedBox(height: 16),
          _SettingsGroup(
            title: context.tr('РИТМ И ОТСЧЁТ', 'RHYTHM AND COUNT-IN'),
            children: [
              if (widget.onMetronomeChanged != null)
                _SettingsSwitchRow(
                  title: context.tr('Метроном', 'Metronome'),
                  subtitle: context.tr(
                    'Ровный клик по долям такта во время практики',
                    'Play a click on each beat during practice',
                  ),
                  value: metronome,
                  onChanged: (value) {
                    setState(() => metronome = value);
                    widget.onMetronomeChanged!(value);
                    widget.onChanged();
                  },
                ),
              if (widget.onMetronomeChanged != null &&
                  widget.onCountInChanged != null)
                Divider(height: 1, indent: 14, endIndent: 14, color: c.line),
              if (widget.onCountInChanged != null)
                _SettingsSwitchRow(
                  title: context.tr('Отсчёт перед стартом', 'Count-in'),
                  subtitle: context.tr(
                    'Один такт отсчёта перед началом игры',
                    'Count one bar before you start playing',
                  ),
                  value: countIn,
                  onChanged: (value) {
                    setState(() => countIn = value);
                    widget.onCountInChanged!(value);
                    widget.onChanged();
                  },
                ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _appearance(BuildContext context, StudioColors c) {
    String languageLabel(AppLanguage value) => switch (value) {
      AppLanguage.system => context.tr('Как в macOS', 'System default'),
      AppLanguage.english => 'English',
      AppLanguage.russian => 'Русский',
    };

    final pairs = <List<StudioSchemePreset>>[];
    for (var i = 0; i < studioSchemePresets.length; i += 2) {
      pairs.add(
        studioSchemePresets.sublist(
          i,
          math.min(i + 2, studioSchemePresets.length),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SettingsGroup(
          title: context.tr('ЯЗЫК И ТЕМА', 'LANGUAGE AND THEME'),
          children: [
            if (widget.onLanguageChanged != null) ...[
              _SettingsRow(
                title: context.tr('Язык', 'Language'),
                trailing: _StudioSelectButton<AppLanguage>(
                  key: const ValueKey('settings-language-selector'),
                  width: 168,
                  enabled: true,
                  currentLabel: languageLabel(language),
                  items: [
                    for (final value in AppLanguage.values)
                      (value: value, label: languageLabel(value)),
                  ],
                  selectedValue: language,
                  onSelected: (value) {
                    setState(() => language = value);
                    widget.onLanguageChanged!(value);
                    widget.onChanged();
                  },
                ),
              ),
              Divider(height: 1, indent: 14, endIndent: 14, color: c.line),
            ],
            _SettingsRow(
              title: context.tr('Тема интерфейса', 'Theme'),
              subtitle: context.tr(
                'Светлая, тёмная или по настройкам macOS',
                'Light, dark or match macOS',
              ),
              trailing: Container(
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  color: c.paper,
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final entry in [
                      (ThemeMode.light, context.tr('Светлая', 'Light')),
                      (ThemeMode.dark, context.tr('Тёмная', 'Dark')),
                      (ThemeMode.system, context.tr('Системная', 'System')),
                    ])
                      _ThemeSegmentPill(
                        label: entry.$2,
                        selected: theme == entry.$1,
                        accent: accent,
                        onTap: () {
                          setState(() => theme = entry.$1);
                          widget.onThemeChanged(theme);
                          widget.onChanged();
                        },
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        _SettingsGroup(
          title: context.tr('АКЦЕНТНЫЙ ЦВЕТ', 'ACCENT COLOR'),
          children: [
            Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                children: [
                  for (var r = 0; r < pairs.length; r++) ...[
                    if (r > 0) const SizedBox(height: 10),
                    Row(
                      children: [
                        for (var col = 0; col < pairs[r].length; col++) ...[
                          if (col > 0) const SizedBox(width: 10),
                          Expanded(
                            child: _SchemePresetCard(
                              preset: pairs[r][col],
                              selected:
                                  accent.toARGB32() ==
                                  pairs[r][col].accent.toARGB32(),
                              onTap: () {
                                setState(() => accent = pairs[r][col].accent);
                                widget.onAccentChanged(accent);
                                widget.onChanged();
                              },
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _error(BuildContext context, String message) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: colors.errorContainer,
          borderRadius: BorderRadius.circular(11),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              Icons.error_outline_rounded,
              size: 18,
              color: colors.onErrorContainer,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                context.message(message),
                style: TextStyle(fontSize: 12, color: colors.onErrorContainer),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SidebarNavItem extends StatelessWidget {
  const _SidebarNavItem({
    required this.icon,
    required this.label,
    required this.selected,
    required this.accent,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = StudioColors(context);
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: Material(
        color: selected ? c.paper : Colors.transparent,
        borderRadius: BorderRadius.circular(9),
        elevation: selected && !c.dark ? 0.5 : 0,
        shadowColor: Colors.black26,
        child: InkWell(
          borderRadius: BorderRadius.circular(9),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
            child: Row(
              children: [
                Icon(
                  icon,
                  size: 17,
                  color: selected ? c.accentText(accent) : c.muted,
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                      color: selected ? c.ink : c.muted,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SettingsGroup extends StatelessWidget {
  const _SettingsGroup({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final c = StudioColors(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 7),
          child: Text(
            title,
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.8,
              color: c.muted,
            ),
          ),
        ),
        Container(
          decoration: BoxDecoration(
            color: c.background,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: children,
          ),
        ),
      ],
    );
  }
}

class _SettingsRow extends StatelessWidget {
  const _SettingsRow({
    required this.title,
    this.subtitle,
    required this.trailing,
  });

  final String title;
  final String? subtitle;
  final Widget trailing;

  @override
  Widget build(BuildContext context) {
    final c = StudioColors(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: c.ink,
                  ),
                ),
                if (subtitle != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    subtitle!,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11.5, color: c.muted),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 12),
          trailing,
        ],
      ),
    );
  }
}

class _SettingsSwitchRow extends StatelessWidget {
  const _SettingsSwitchRow({
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = StudioColors(context);
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => onChanged(!value),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: c.ink,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: TextStyle(fontSize: 11.5, color: c.muted),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Switch(value: value, onChanged: onChanged),
          ],
        ),
      ),
    );
  }
}

/// Controlled stateless popup selector that ALWAYS reflects external state
/// and never suffers from stale internal FormField values.
class _StudioSelectButton<T> extends StatelessWidget {
  const _StudioSelectButton({
    super.key,
    required this.width,
    required this.enabled,
    required this.currentLabel,
    required this.items,
    required this.selectedValue,
    required this.onSelected,
  });

  final double width;
  final bool enabled;
  final String currentLabel;
  final List<({T value, String label})> items;
  final T? selectedValue;
  final ValueChanged<T> onSelected;

  @override
  Widget build(BuildContext context) {
    final c = StudioColors(context);
    final primary = Theme.of(context).colorScheme.primary;
    return PopupMenuButton<T>(
      enabled: enabled && items.isNotEmpty,
      initialValue: selectedValue,
      tooltip: '',
      constraints: BoxConstraints(minWidth: width),
      onSelected: onSelected,
      itemBuilder: (_) => [
        for (final item in items)
          PopupMenuItem<T>(
            value: item.value,
            height: 36,
            child: Row(
              children: [
                Icon(
                  Icons.check_rounded,
                  size: 16,
                  color: item.value == selectedValue
                      ? primary
                      : Colors.transparent,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    item.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: item.value == selectedValue
                          ? FontWeight.w600
                          : FontWeight.w400,
                      color: c.ink,
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
      child: Container(
        width: width,
        height: 36,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: c.paper,
          borderRadius: BorderRadius.circular(9),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                currentLabel,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w500,
                  color: enabled ? c.ink : c.muted,
                ),
              ),
            ),
            const SizedBox(width: 6),
            Icon(Icons.unfold_more_rounded, size: 16, color: c.muted),
          ],
        ),
      ),
    );
  }
}

class _ThemeSegmentPill extends StatelessWidget {
  const _ThemeSegmentPill({
    required this.label,
    required this.selected,
    required this.accent,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = StudioColors(context);
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: Material(
        color: selected ? c.tint : Colors.transparent,
        borderRadius: BorderRadius.circular(7),
        child: InkWell(
          borderRadius: BorderRadius.circular(7),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: selected ? c.accentText(accent) : c.muted,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SchemePresetCard extends StatelessWidget {
  const _SchemePresetCard({
    required this.preset,
    required this.selected,
    required this.onTap,
  });

  final StudioSchemePreset preset;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = StudioColors(context);
    final title = context.tr(preset.title, preset.englishTitle);
    return Semantics(
      selected: selected,
      button: true,
      label: title,
      child: Material(
        color: selected ? c.tint : c.paper,
        borderRadius: BorderRadius.circular(11),
        child: InkWell(
          borderRadius: BorderRadius.circular(11),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(11),
              border: Border.all(
                color: selected
                    ? preset.accent.withValues(alpha: 0.7)
                    : Colors.transparent,
                width: 1.5,
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: preset.accent,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(
                    selected ? Icons.check_rounded : Icons.circle_outlined,
                    size: 17,
                    color: readableForeground(preset.accent),
                  ),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: c.ink,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        context.tr(preset.subtitle, preset.englishSubtitle),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 11, color: c.muted),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
