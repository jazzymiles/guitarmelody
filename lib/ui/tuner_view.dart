import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../l10n/app_strings.dart';
import '../models/tab_score.dart';
import '../services/audio_input.dart';
import '../services/practice_controller.dart';
import 'palette.dart';
import 'settings_dialog.dart';
import 'transport_bar.dart';

class TunerView extends StatelessWidget {
  const TunerView({
    super.key,
    required this.audio,
    required this.practice,
    required this.accent,
    required this.onOpenSettings,
  });

  final AudioInput audio;
  final PracticeController practice;
  final Color accent;
  final ValueChanged<SettingsSection> onOpenSettings;

  static String _formatCents(BuildContext context, int value) {
    final abs = value.abs();
    final mod100 = abs % 100;
    final mod10 = abs % 10;
    final String noun;
    if (context.isEnglish) {
      noun = abs == 1 ? 'cent' : 'cents';
    } else if (mod100 >= 11 && mod100 <= 14) {
      noun = 'центов';
    } else if (mod10 == 1) {
      noun = 'цент';
    } else if (mod10 >= 2 && mod10 <= 4) {
      noun = 'цента';
    } else {
      noun = 'центов';
    }
    final prefix = value > 0
        ? '+'
        : value < 0
        ? '−'
        : '';
    return '$prefix$abs $noun';
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: audio,
      builder: (context, _) => _buildContent(context),
    );
  }

  Widget _buildContent(BuildContext context) {
    final c = StudioColors(context);
    final reading = audio.reading;
    final valid =
        audio.isRunning &&
        reading?.midi != null &&
        reading?.frequency != null &&
        (reading?.confidence ?? 0) >= .8 &&
        (reading?.rms ?? 0) >= practice.noiseGate;
    final cents = valid ? reading!.cents ?? 0 : 0.0;
    final inTune = valid && cents.abs() < 5;
    final hz = context.tr('Гц', 'Hz');
    final tuning = practice.score.tuning.length == 6
        ? practice.score.tuning
        : standardGuitarTuning;
    final standard = listEquals(tuning, standardGuitarTuning);
    final detectedMidi = valid ? reading!.midi!.round() : null;

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(28, 22, 28, 20),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          context.tr('Настройте гитару', 'Tune your guitar'),
                          style: TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.5,
                            color: c.ink,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          context.tr(
                            'Сыграйте открытую струну — тюнер покажет отклонение в центах.',
                            'Play an open string to see how far off pitch it is in cents.',
                          ),
                          style: TextStyle(color: c.muted, fontSize: 12.5),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: c.surfaceSubtle,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      standard
                          ? context.tr('Стандарт E–E', 'Standard E–E')
                          : context.tr('Строй партии', 'Track tuning'),
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: c.muted,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              Container(
                padding: const EdgeInsets.fromLTRB(28, 24, 28, 22),
                decoration: BoxDecoration(
                  color: c.paper,
                  borderRadius: BorderRadius.circular(16),
                  border: inTune
                      ? Border.all(
                          color: c.success.withValues(alpha: 0.55),
                          width: 1.5,
                        )
                      : null,
                  boxShadow: [
                    if (!c.dark)
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.03),
                        blurRadius: 12,
                        offset: const Offset(0, 3),
                      ),
                  ],
                ),
                child: Column(
                  children: [
                    Text(
                      valid ? reading!.noteName : '—',
                      style: TextStyle(
                        fontSize: 62,
                        height: 1.05,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -1.5,
                        fontFeatures: tabularFigures,
                        color: inTune ? c.success : c.ink,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Semantics(
                      liveRegion: true,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: inTune
                              ? c.success.withValues(alpha: 0.12)
                              : c.surfaceSubtle,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          !audio.isRunning
                              ? context.tr(
                                  'Включите аудиовход',
                                  'Enable audio input',
                                )
                              : !valid
                              ? context.tr(
                                  'Сыграйте открытую струну',
                                  'Play an open string',
                                )
                              : inTune
                              ? context.tr('Струна настроена', 'In tune')
                              : cents < 0
                              ? context.tr(
                                  'Ниже эталона — чуть подтяните',
                                  'Flat — tighten the string slightly',
                                )
                              : context.tr(
                                  'Выше эталона — чуть ослабьте',
                                  'Sharp — loosen the string slightly',
                                ),
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: inTune ? c.success : c.muted,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 20),
                    SizedBox(
                      height: 76,
                      child: LayoutBuilder(
                        builder: (context, box) {
                          final usable = box.maxWidth - 24;
                          final needleX =
                              12 +
                              (0.5 + cents.clamp(-50.0, 50.0) / 100.0) * usable;
                          return Stack(
                            children: [
                              // Center ±5 cents in-tune zone
                              Positioned(
                                top: 8,
                                left: 12 + usable * 0.45,
                                width: usable * 0.10,
                                height: 38,
                                child: Container(
                                  decoration: BoxDecoration(
                                    color: c.success.withValues(
                                      alpha: inTune ? 0.18 : 0.08,
                                    ),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                ),
                              ),
                              Positioned(
                                top: 12,
                                left: 12,
                                right: 12,
                                child: Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: List.generate(21, (i) {
                                    final center = i == 10;
                                    final major = i % 5 == 0;
                                    return Container(
                                      width: center ? 2.5 : 1.5,
                                      height: center
                                          ? 30
                                          : major
                                          ? 20
                                          : 11,
                                      decoration: BoxDecoration(
                                        color: center
                                            ? c.success
                                            : major
                                            ? c.muted.withValues(alpha: 0.65)
                                            : c.line,
                                        borderRadius: BorderRadius.circular(1),
                                      ),
                                    );
                                  }),
                                ),
                              ),
                              if (audio.isRunning)
                                Positioned(
                                  top: 4,
                                  left: (needleX - 2).clamp(
                                    0.0,
                                    box.maxWidth - 4,
                                  ),
                                  child: Container(
                                    width: 4,
                                    height: 44,
                                    decoration: BoxDecoration(
                                      color: !valid
                                          ? c.muted.withValues(alpha: 0.4)
                                          : inTune
                                          ? c.success
                                          : accent,
                                      borderRadius: BorderRadius.circular(2),
                                    ),
                                  ),
                                ),
                              Positioned(
                                bottom: 0,
                                left: 8,
                                right: 8,
                                child: Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Text(
                                      '−50',
                                      style: TextStyle(
                                        fontSize: 10.5,
                                        color: c.muted,
                                        fontFeatures: tabularFigures,
                                      ),
                                    ),
                                    Text(
                                      _formatCents(context, cents.round()),
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w600,
                                        color: c.ink,
                                        fontFeatures: tabularFigures,
                                      ),
                                    ),
                                    Text(
                                      '+50',
                                      style: TextStyle(
                                        fontSize: 10.5,
                                        color: c.muted,
                                        fontFeatures: tabularFigures,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      valid
                          ? '${reading!.frequency!.toStringAsFixed(1)} $hz  ·  A4 = 440 $hz'
                          : context.tr(
                              'Эталон A4 = 440 Гц',
                              'Reference A4 = 440 Hz',
                            ),
                      style: TextStyle(
                        color: c.muted,
                        fontSize: 11.5,
                        fontFeatures: tabularFigures,
                      ),
                    ),
                    const SizedBox(height: 18),
                    FilledButton.icon(
                      onPressed: audio.isStarting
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
                            },
                      icon: Icon(
                        audio.isRunning
                            ? Icons.stop_rounded
                            : Icons.mic_none_rounded,
                        size: 19,
                      ),
                      label: Text(
                        audio.isStarting
                            ? context.tr('Подключение…', 'Connecting…')
                            : audio.isRunning
                            ? context.tr('Выключить вход', 'Disable input')
                            : context.tr('Включить вход', 'Enable input'),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (var idx = 0; idx < 6; idx++) ...[
                    if (idx > 0) const SizedBox(width: 8),
                    Expanded(
                      child: _ReferenceStringButton(
                        stringNumber: 6 - idx,
                        midi: tuning[5 - idx],
                        active:
                            detectedMidi != null &&
                            (detectedMidi - tuning[5 - idx]).abs() <= 2,
                        accent: accent,
                        onPressed: () => audio.playGuitarEvent(
                          [tuning[5 - idx]],
                          duration: 1.4,
                          strings: [6 - idx],
                          frets: const [0],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 10),
              Center(
                child: Text(
                  context.tr(
                    'Нажмите на струну, чтобы прослушать эталонную ноту',
                    'Click a string to hear its reference pitch',
                  ),
                  style: TextStyle(color: c.muted, fontSize: 11),
                ),
              ),
              if (audio.error != null || audio.playbackError != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: AudioIssueBanner(
                    audio: audio,
                    practiceMode: practice.mode,
                    onOpenSettings: onOpenSettings,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ReferenceStringButton extends StatelessWidget {
  const _ReferenceStringButton({
    required this.stringNumber,
    required this.midi,
    required this.active,
    required this.accent,
    required this.onPressed,
  });

  final int stringNumber;
  final int midi;
  final bool active;
  final Color accent;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final c = StudioColors(context);
    return OutlinedButton(
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(
        backgroundColor: active ? c.tint : c.paper,
        side: active
            ? BorderSide(color: accent.withValues(alpha: 0.65), width: 1.5)
            : BorderSide.none,
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            context.tr('$stringNumber стр.', 'String $stringNumber'),
            style: TextStyle(
              fontSize: 10,
              color: c.muted,
              fontFeatures: tabularFigures,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            midiNoteName(midi),
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: c.ink,
              fontFeatures: tabularFigures,
            ),
          ),
        ],
      ),
    );
  }
}
