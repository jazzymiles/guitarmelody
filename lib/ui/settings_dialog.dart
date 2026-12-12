import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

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
  bool metronome = false,
  bool countIn = false,
  bool arpeggiateChords = false,
  ValueChanged<bool>? onMetronomeChanged,
  ValueChanged<bool>? onCountInChanged,
  ValueChanged<bool>? onArpeggiateChordsChanged,
  SettingsSection initialSection = SettingsSection.input,
}) => showDialog<void>(
  context: context,
  builder: (context) => _StudioSettings(
    audio: audio,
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
);

class _StudioSettings extends StatefulWidget {
  const _StudioSettings({
    required this.audio,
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
                        'Настройки',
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
                      label: 'Гитара и вход',
                      selected: section == SettingsSection.input,
                      accent: accent,
                      onTap: () =>
                          setState(() => section = SettingsSection.input),
                    ),
                    const SizedBox(height: 4),
                    _SidebarNavItem(
                      icon: Icons.volume_up_rounded,
                      label: 'Воспроизведение',
                      selected: section == SettingsSection.playback,
                      accent: accent,
                      onTap: () =>
                          setState(() => section = SettingsSection.playback),
                    ),
                    const SizedBox(height: 4),
                    _SidebarNavItem(
                      icon: Icons.palette_outlined,
                      label: 'Оформление',
                      selected: section == SettingsSection.appearance,
                      accent: accent,
                      onTap: () =>
                          setState(() => section = SettingsSection.appearance),
                    ),
                    const Spacer(),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: Text(
                        'Звук обрабатывается локально на Mac.',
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
                                      SettingsSection.input =>
                                        'Подключение гитары',
                                      SettingsSection.playback => 'Звук и ритм',
                                      SettingsSection.appearance =>
                                        'Внешний вид',
                                    },
                                    style: TextStyle(
                                      fontSize: 17,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: -0.3,
                                      color: c.ink,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    switch (section) {
                                      SettingsSection.input =>
                                        'Аудиоинтерфейс, проверка сигнала и распознавание нот',
                                      SettingsSection.playback =>
                                        'Гитарный тембр, внешний SoundFont и метроном',
                                      SettingsSection.appearance =>
                                        'Тема окна и акцентный цвет элементов',
                                    },
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: c.muted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              tooltip: 'Закрыть',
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
          title: 'ПРОВЕРКА СИГНАЛА',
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
                          ? 'Подключение…'
                          : audio.isRunning
                          ? 'Выключить вход'
                          : inputError != null
                          ? 'Повторить подключение'
                          : 'Включить вход',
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
                                    ? 'Перегруз — убавьте Gain на карте'
                                    : audio.isRunning
                                    ? 'Сыграйте открытую струну для проверки'
                                    : 'Аудиовход выключен',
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
                          label: 'Уровень входного сигнала',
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
          title: 'УСТРОЙСТВО И ЧУВСТВИТЕЛЬНОСТЬ',
          children: [
            _SettingsRow(
              title: 'Аудиовход',
              subtitle: 'Hi-Z / Instrument In или микрофон',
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
                        (refreshing ? 'Поиск устройств…' : 'Нет устройств'),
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
                    tooltip: 'Обновить устройства',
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
              title: 'Канал',
              subtitle: 'Инструментальный вход карты',
              trailing: _StudioSelectButton<int>(
                width: 132,
                enabled: !audio.isStarting && selected != null,
                currentLabel: 'Вход ${activeChannel + 1}',
                items: [
                  for (var idx = 0; idx < channels; idx++)
                    (value: idx, label: 'Вход ${idx + 1}'),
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
                        'Порог шума (Noise Gate)',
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
                    'Отсекает фоновый гул в паузах между нотами',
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
            title: 'РАСПОЗНАВАНИЕ АККОРДОВ',
            children: [
              _SettingsSwitchRow(
                title: 'Проверять аккорды по одной ноте (перебором)',
                subtitle:
                    'Выключено: аккорд проверяется целиком боем по основным тонам созвучия. Включите для поочерёдной проверки каждой струны.',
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
    final activeLabel =
        activeSound == PlaybackSound.custom && audio.customSoundFontName != null
        ? 'Свой SoundFont: ${audio.customSoundFontName}'
        : activeSound.label;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (audio.playbackError != null) ...[
          _error(context, audio.playbackError!),
          const SizedBox(height: 12),
        ],
        _SettingsGroup(
          title: 'ГИТАРНЫЙ ТЕМБР',
          children: [
            _SettingsRow(
              title: 'Тембр',
              subtitle: 'Звук партии и аккордов',
              trailing: _StudioSelectButton<PlaybackSound>(
                key: const ValueKey('settings-sound-selector'),
                width: 248,
                enabled: !audio.isChangingPlaybackSound,
                currentLabel: activeLabel,
                items: [
                  for (final sound in audio.availablePlaybackSounds)
                    (
                      value: sound,
                      label:
                          sound == PlaybackSound.custom &&
                              audio.customSoundFontName != null
                          ? 'Свой SoundFont: ${audio.customSoundFontName}'
                          : sound.label,
                    ),
                ],
                selectedValue: activeSound,
                onSelected: (sound) {
                  unawaited(widget.onPlaybackSoundChanged(sound));
                },
              ),
            ),
            Divider(height: 1, indent: 14, endIndent: 14, color: c.line),
            _SettingsRow(
              title: 'Проверка звучания',
              subtitle: 'Открытый аккорд Em выбранным инструментом',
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
                      ? 'Загрузка…'
                      : 'Послушать звук',
                ),
              ),
            ),
            if (widget.onPickSoundFont != null) ...[
              Divider(height: 1, indent: 14, endIndent: 14, color: c.line),
              _SettingsRow(
                title: 'Внешний банк (.sf2)',
                subtitle:
                    audio.customSoundFontName ??
                    'Подключите собственный гитарный SoundFont',
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (audio.customSoundFontName != null &&
                        widget.onClearSoundFont != null) ...[
                      IconButton(
                        tooltip: 'Убрать ${audio.customSoundFontName}',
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
                      label: const Text('Загрузить .sf2…'),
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
            title: 'РИТМ И ОТСЧЁТ',
            children: [
              if (widget.onMetronomeChanged != null)
                _SettingsSwitchRow(
                  title: 'Метроном',
                  subtitle: 'Ровный клик по долям такта во время практики',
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
                  title: 'Отсчёт перед стартом',
                  subtitle: 'Один такт отсчёта перед началом игры',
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
          title: 'РЕЖИМ ТЕМЫ',
          children: [
            _SettingsRow(
              title: 'Тема интерфейса',
              subtitle: 'Светлая, тёмная или по настройкам macOS',
              trailing: Container(
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  color: c.paper,
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final entry in const [
                      (ThemeMode.light, 'Светлая'),
                      (ThemeMode.dark, 'Тёмная'),
                      (ThemeMode.system, 'Системная'),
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
          title: 'АКЦЕНТНЫЙ ЦВЕТ',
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
                message,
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
    return Semantics(
      selected: selected,
      button: true,
      label: preset.title,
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
                        preset.title,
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
                        preset.subtitle,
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
