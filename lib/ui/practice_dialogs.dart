import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../l10n/app_strings.dart';
import '../services/practice_controller.dart';
import 'palette.dart';

Future<String?> showRenameScoreDialog(
  BuildContext context, {
  required String initialTitle,
}) => showDialog<String>(
  context: context,
  builder: (_) => _RenameScoreDialog(initialTitle: initialTitle),
);

class _RenameScoreDialog extends StatefulWidget {
  const _RenameScoreDialog({required this.initialTitle});

  final String initialTitle;

  @override
  State<_RenameScoreDialog> createState() => _RenameScoreDialogState();
}

class _RenameScoreDialogState extends State<_RenameScoreDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initialTitle,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final trimmed = _controller.text.trim();
    if (trimmed.isNotEmpty) {
      Navigator.pop(context, trimmed);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = StudioColors(context);
    return Dialog(
      child: SizedBox(
        width: 420,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 18, 22, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      context.tr('Название в библиотеке', 'Library title'),
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.3,
                        color: c.ink,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: context.tr('Закрыть', 'Close'),
                    onPressed: () => Navigator.pop(context),
                    style: IconButton.styleFrom(
                      backgroundColor: c.surfaceSubtle,
                      minimumSize: const Size(30, 30),
                      padding: EdgeInsets.zero,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                    icon: Icon(Icons.close_rounded, size: 17, color: c.ink),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _controller,
                autofocus: true,
                maxLength: 120,
                style: TextStyle(fontSize: 14, color: c.ink),
                decoration: InputDecoration(
                  hintText: context.tr(
                    'Введите название партии',
                    'Enter a title',
                  ),
                  counterText: '',
                  filled: true,
                  fillColor: c.surfaceSubtle,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide.none,
                  ),
                ),
                onSubmitted: (_) => _submit(),
              ),
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: Text(context.tr('Отмена', 'Cancel')),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: _submit,
                    child: Text(context.tr('Сохранить', 'Save')),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Future<void> showTempoDialog(
  BuildContext context,
  PracticeController practice, {
  VoidCallback? onChanged,
}) => showDialog<void>(
  context: context,
  builder: (_) => _TempoDialog(practice: practice, onChanged: onChanged),
);

class _TempoDialog extends StatefulWidget {
  const _TempoDialog({required this.practice, this.onChanged});

  final PracticeController practice;
  final VoidCallback? onChanged;

  @override
  State<_TempoDialog> createState() => _TempoDialogState();
}

class _TempoDialogState extends State<_TempoDialog> {
  late final TextEditingController _bpmInput = TextEditingController(
    text: '${widget.practice.tempo.round()}',
  );
  final FocusNode _bpmFocus = FocusNode();
  bool _dirtyText = false;

  PracticeController get practice => widget.practice;

  @override
  void dispose() {
    _bpmFocus.dispose();
    _bpmInput.dispose();
    super.dispose();
  }

  void _syncFromPractice() {
    _dirtyText = false;
    final text = '${practice.tempo.round()}';
    if (_bpmInput.text != text) {
      _bpmInput.text = text;
    }
  }

  void _commitTypedTempo() {
    final parsed = double.tryParse(_bpmInput.text.trim());
    if (parsed != null) {
      practice.setTempo(parsed);
      _syncFromPractice();
      widget.onChanged?.call();
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: practice,
      builder: (context, _) {
        final c = StudioColors(context);
        final currentText = '${practice.tempo.round()}';
        if (!_bpmFocus.hasFocus &&
            !_dirtyText &&
            _bpmInput.text != currentText) {
          _bpmInput.text = currentText;
        }
        return PopScope(
          onPopInvokedWithResult: (_, _) => _commitTypedTempo(),
          child: Dialog(
            child: SizedBox(
              width: 448,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(22, 18, 22, 18),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  context.tr(
                                    'В вашем темпе',
                                    'Tempo and time signature',
                                  ),
                                  style: TextStyle(
                                    fontSize: 17,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: -0.3,
                                    color: c.ink,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  context.tr(
                                    'Точный темп, настукивание ритма и размер такта',
                                    'Enter a tempo in BPM or tap the beat',
                                  ),
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: c.muted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            tooltip: context.tr('Закрыть', 'Close'),
                            onPressed: () {
                              _commitTypedTempo();
                              Navigator.pop(context);
                            },
                            style: IconButton.styleFrom(
                              backgroundColor: c.surfaceSubtle,
                              minimumSize: const Size(30, 30),
                              padding: EdgeInsets.zero,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(8),
                              ),
                            ),
                            icon: Icon(
                              Icons.close_rounded,
                              size: 17,
                              color: c.ink,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),

                      // Group 1: BPM & Tap Tempo
                      Container(
                        padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
                        decoration: BoxDecoration(
                          color: c.background,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Column(
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: SizedBox(
                                    height: 38,
                                    child: TextField(
                                      controller: _bpmInput,
                                      focusNode: _bpmFocus,
                                      keyboardType: TextInputType.number,
                                      inputFormatters: [
                                        FilteringTextInputFormatter.digitsOnly,
                                      ],
                                      style: TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w700,
                                        color: c.ink,
                                        fontFeatures: tabularFigures,
                                      ),
                                      decoration: InputDecoration(
                                        suffixText: 'BPM',
                                        suffixStyle: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                          color: c.muted,
                                        ),
                                        filled: true,
                                        fillColor: c.paper,
                                        contentPadding:
                                            const EdgeInsets.symmetric(
                                              horizontal: 12,
                                              vertical: 9,
                                            ),
                                        border: OutlineInputBorder(
                                          borderRadius: BorderRadius.circular(
                                            9,
                                          ),
                                          borderSide: BorderSide.none,
                                        ),
                                      ),
                                      onChanged: (raw) {
                                        _dirtyText = true;
                                        final v = double.tryParse(raw.trim());
                                        if (v != null && v >= 30 && v <= 240) {
                                          practice.setTempo(v);
                                          widget.onChanged?.call();
                                        }
                                      },
                                      onSubmitted: (_) => _commitTypedTempo(),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                SizedBox(
                                  height: 38,
                                  child: OutlinedButton.icon(
                                    style: OutlinedButton.styleFrom(
                                      backgroundColor: c.paper,
                                    ),
                                    onPressed: () {
                                      practice.registerTapTempo();
                                      _syncFromPractice();
                                      widget.onChanged?.call();
                                    },
                                    icon: const Icon(
                                      Icons.touch_app_outlined,
                                      size: 16,
                                    ),
                                    label: Text(
                                      context.tr(
                                        'Настучать (TAP)',
                                        'Tap tempo',
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Slider(
                              min: 30,
                              max: 240,
                              value: practice.tempo.clamp(30, 240),
                              onChanged: (v) {
                                practice.setTempo(v);
                                _syncFromPractice();
                                widget.onChanged?.call();
                              },
                            ),
                            Row(
                              children: [
                                Text(
                                  context.tr(
                                    'От темпа партии (${practice.score.bpm} BPM):',
                                    'Original tempo (${practice.score.bpm} BPM)',
                                  ),
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: c.muted,
                                    fontFeatures: tabularFigures,
                                  ),
                                ),
                                const Spacer(),
                                for (final factor in const [
                                  0.5,
                                  0.75,
                                  1.0,
                                ]) ...[
                                  const SizedBox(width: 6),
                                  _DialogPillButton(
                                    label: '${(factor * 100).round()}%',
                                    selected:
                                        (practice.tempo -
                                                practice.score.bpm * factor)
                                            .abs() <
                                        1.0,
                                    onTap: () {
                                      practice.setTempo(
                                        practice.score.bpm * factor,
                                      );
                                      _syncFromPractice();
                                      widget.onChanged?.call();
                                    },
                                  ),
                                ],
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),

                      // Group 2: Time Signature
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: c.background,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              context.tr('Размер такта', 'Time signature'),
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: c.ink,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                for (var i = 0; i < _meters.length; i++) ...[
                                  if (i > 0) const SizedBox(width: 6),
                                  Expanded(
                                    child: _DialogPillButton(
                                      label:
                                          '${_meters[i].$1}/${_meters[i].$2}',
                                      selected:
                                          practice.score.beatsPerBar ==
                                              _meters[i].$1 &&
                                          practice.score.beatUnit ==
                                              _meters[i].$2,
                                      onTap: () {
                                        practice.setTimeSignature(
                                          _meters[i].$1,
                                          _meters[i].$2,
                                        );
                                        widget.onChanged?.call();
                                      },
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),

                      // Group 3: Metronome & Count-In
                      Container(
                        decoration: BoxDecoration(
                          color: c.background,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Column(
                          children: [
                            _DialogSwitchRow(
                              title: context.tr('Метроном', 'Metronome'),
                              subtitle: context.tr(
                                'Клик по долям такта',
                                'Click on each beat',
                              ),
                              value: practice.metronome,
                              onChanged: (value) {
                                practice.setMetronome(value);
                                widget.onChanged?.call();
                              },
                            ),
                            Divider(
                              height: 1,
                              indent: 14,
                              endIndent: 14,
                              color: c.line,
                            ),
                            _DialogSwitchRow(
                              title: context.tr(
                                'Отсчёт перед стартом',
                                'Count-in',
                              ),
                              subtitle: context.tr(
                                'Один такт отсчёта перед началом',
                                'Count one bar before starting',
                              ),
                              value: practice.countIn,
                              onChanged: (value) {
                                practice.setCountIn(value);
                                widget.onChanged?.call();
                              },
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      Align(
                        alignment: Alignment.centerRight,
                        child: FilledButton(
                          onPressed: () {
                            _commitTypedTempo();
                            Navigator.pop(context);
                          },
                          child: Text(context.tr('Готово', 'Done')),
                        ),
                      ),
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

  static const _meters = <(int, int)>[
    (4, 4),
    (3, 4),
    (6, 8),
    (2, 4),
    (5, 4),
    (7, 8),
  ];
}

Future<void> showLoopDialog(
  BuildContext context,
  PracticeController practice, {
  VoidCallback? onChanged,
}) {
  if (practice.score.events.isEmpty) return Future<void>.value();
  practice.pause();
  return showDialog<void>(
    context: context,
    builder: (_) => _LoopDialog(practice: practice, onChanged: onChanged),
  );
}

class _LoopDialog extends StatefulWidget {
  const _LoopDialog({required this.practice, this.onChanged});

  final PracticeController practice;
  final VoidCallback? onChanged;

  @override
  State<_LoopDialog> createState() => _LoopDialogState();
}

class _LoopDialogState extends State<_LoopDialog> {
  late double _start;
  late double _end;
  late bool _enabled;
  late bool _trainer;
  late double _startTempo;
  late double _targetTempo;
  late int _step;

  PracticeController get practice => widget.practice;

  @override
  void initState() {
    super.initState();
    final safeStart = practice.loopStart.clamp(
      0,
      practice.score.events.length - 1,
    );
    _start = practice.score.events[safeStart].measure.toDouble();
    _end = math.max(
      _start,
      practice.score.events[practice.endIndex].measure.toDouble(),
    );
    _enabled = practice.loop;
    _trainer = practice.speedTrainer;
    final defaultTarget = math
        .max(practice.tempo, practice.score.bpm.toDouble())
        .clamp(30.0, 240.0);
    _startTempo =
        (practice.speedTrainer
                ? practice.speedTrainerStartTempo
                : (defaultTarget * 0.7).roundToDouble())
            .clamp(30.0, defaultTarget);
    _targetTempo =
        (practice.speedTrainer
                ? practice.speedTrainerTargetTempo
                : defaultTarget)
            .clamp(_startTempo, 240.0);
    _step = practice.speedTrainerStep;
  }

  @override
  Widget build(BuildContext context) {
    final c = StudioColors(context);
    final first = practice.score.events.indexWhere(
      (e) => e.measure >= _start.round(),
    );
    final last = practice.score.events.lastIndexWhere(
      (e) => e.measure <= _end.round(),
    );
    final hasNotes = first != -1 && last != -1 && first <= last;

    return Dialog(
      child: SizedBox(
        width: 448,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 18, 22, 18),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            context.tr('Повторять фрагмент', 'Loop a section'),
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.3,
                              color: c.ink,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            context.tr(
                              'Петлю также можно выделять мышкой прямо в табулатуре',
                              'You can also drag across the tab to set a loop',
                            ),
                            style: TextStyle(fontSize: 12, color: c.muted),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: context.tr('Закрыть', 'Close'),
                      onPressed: () => Navigator.pop(context),
                      style: IconButton.styleFrom(
                        backgroundColor: c.surfaceSubtle,
                        minimumSize: const Size(30, 30),
                        padding: EdgeInsets.zero,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                      icon: Icon(Icons.close_rounded, size: 17, color: c.ink),
                    ),
                  ],
                ),
                const SizedBox(height: 16),

                // Group 1: Loop Range
                Container(
                  decoration: BoxDecoration(
                    color: c.background,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    children: [
                      _DialogSwitchRow(
                        title: context.tr('Повтор A–B', 'A–B loop'),
                        subtitle: context.tr(
                          'С такта ${_start.round()} по такт ${_end.round()}',
                          _start == _end
                              ? 'Bar ${_start.round()}'
                              : 'Bars ${_start.round()}–${_end.round()}',
                        ),
                        value: _enabled,
                        onChanged: (v) => setState(() => _enabled = v),
                      ),
                      if (_enabled && !hasNotes)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
                          child: Text(
                            context.tr(
                              'В выбранных тактах нет нот',
                              'No notes in the selected bars',
                            ),
                            style: TextStyle(
                              fontSize: 12,
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                        ),
                      if (practice.score.measureCount > 1)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                          child: RangeSlider(
                            min: 1,
                            max: practice.score.measureCount.toDouble(),
                            divisions: practice.score.measureCount - 1,
                            values: RangeValues(_start, _end),
                            onChanged: (v) => setState(() {
                              _enabled = true;
                              _start = v.start;
                              _end = v.end;
                            }),
                          ),
                        ),
                    ],
                  ),
                ),

                // Group 2: Speed Trainer
                if (_enabled) ...[
                  const SizedBox(height: 12),
                  Container(
                    decoration: BoxDecoration(
                      color: c.background,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _DialogSwitchRow(
                          title: context.tr(
                            'Автоускорение темпа',
                            'Speed trainer',
                          ),
                          subtitle: context.tr(
                            'Повышать BPM после каждого чистого круга',
                            'Increase the tempo after each mistake-free loop',
                          ),
                          value: _trainer,
                          onChanged: (v) => setState(() => _trainer = v),
                        ),
                        if (_trainer) ...[
                          Divider(
                            height: 1,
                            indent: 14,
                            endIndent: 14,
                            color: c.line,
                          ),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  context.tr(
                                    'Разгон: ${_startTempo.round()} → ${_targetTempo.round()} BPM · шаг +$_step BPM',
                                    'Tempo ${_startTempo.round()} → ${_targetTempo.round()} BPM · +$_step BPM per loop',
                                  ),
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: c.ink,
                                    fontFeatures: tabularFigures,
                                  ),
                                ),
                                RangeSlider(
                                  min: 30,
                                  max: 240,
                                  divisions: 210,
                                  values: RangeValues(
                                    _startTempo,
                                    _targetTempo,
                                  ),
                                  onChanged: (v) => setState(() {
                                    _startTempo = v.start.roundToDouble();
                                    _targetTempo = math.max(
                                      _startTempo,
                                      v.end.roundToDouble(),
                                    );
                                  }),
                                ),
                                Row(
                                  children: [
                                    Text(
                                      context.tr(
                                        'Шаг ускорения:',
                                        'Tempo step',
                                      ),
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        color: c.muted,
                                      ),
                                    ),
                                    const Spacer(),
                                    for (final preset in const [2, 5, 10]) ...[
                                      const SizedBox(width: 6),
                                      _DialogPillButton(
                                        label: '+$preset BPM',
                                        selected: _step == preset,
                                        onTap: () =>
                                            setState(() => _step = preset),
                                      ),
                                    ],
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],

                const SizedBox(height: 16),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: Text(context.tr('Отмена', 'Cancel')),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      onPressed: _enabled && !hasNotes
                          ? null
                          : () {
                              if (_enabled) {
                                practice.setLoop(true, start: first, end: last);
                                practice.configureSpeedTrainer(
                                  enabled: _trainer,
                                  startTempo: _startTempo,
                                  targetTempo: _targetTempo,
                                  step: _step,
                                );
                              } else {
                                practice.setLoop(false);
                              }
                              widget.onChanged?.call();
                              Navigator.pop(context);
                            },
                      child: Text(context.tr('Готово', 'Done')),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _DialogSwitchRow extends StatelessWidget {
  const _DialogSwitchRow({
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
                    style: TextStyle(
                      fontSize: 11.5,
                      color: c.muted,
                      fontFeatures: tabularFigures,
                    ),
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

class _DialogPillButton extends StatelessWidget {
  const _DialogPillButton({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = StudioColors(context);
    final primary = Theme.of(context).colorScheme.primary;
    return Material(
      color: selected ? c.tint : c.paper,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Container(
          height: 32,
          padding: const EdgeInsets.symmetric(horizontal: 11),
          alignment: Alignment.center,
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              color: selected ? c.accentText(primary) : c.ink,
              fontFeatures: tabularFigures,
            ),
          ),
        ),
      ),
    );
  }
}
