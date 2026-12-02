import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../models/tab_score.dart';
import 'palette.dart';

String describeTabNotes(List<TabNote> notes) => notes.isEmpty
    ? 'Пауза'
    : notes
          .map(
            (note) =>
                '${note.string}-я струна, '
                '${note.fret == 0 ? 'открытая, лад 0' : 'лад ${note.fret}'}, '
                '${note.name}',
          )
          .join('; ');

class Fretboard extends StatelessWidget {
  const Fretboard({
    super.key,
    required this.score,
    required this.notes,
    this.completedNotes = const [],
    required this.accent,
  });

  final TabScore score;
  final List<TabNote> notes;
  final List<TabNote> completedNotes;
  final Color accent;

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Аппликатура. ${describeTabNotes(notes)}',
    child: LayoutBuilder(
      builder: (context, constraints) => CustomPaint(
        size: Size(constraints.maxWidth, 138),
        painter: _FretPainter(
          score: score,
          notes: notes,
          completedNotes: completedNotes,
          accent: accent,
          colors: StudioColors(context),
        ),
      ),
    ),
  );
}

class _FretPainter extends CustomPainter {
  const _FretPainter({
    required this.score,
    required this.notes,
    required this.completedNotes,
    required this.accent,
    required this.colors,
  });

  final TabScore score;
  final List<TabNote> notes;
  final List<TabNote> completedNotes;
  final Color accent;
  final StudioColors colors;

  void _drawText(Canvas c, String s, Offset p, Color color, double size) {
    final t = TextPainter(
      text: TextSpan(
        text: s,
        style: TextStyle(
          color: color,
          fontSize: size,
          fontFamily: '.AppleSystemUIFont',
          fontWeight: FontWeight.w600,
          fontFeatures: tabularFigures,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    t.paint(c, p - Offset(t.width / 2, t.height / 2));
  }

  @override
  void paint(Canvas canvas, Size size) {
    final allNotes = [...notes, ...completedNotes];
    final maxFret = allNotes.fold<int>(0, (m, n) => math.max(m, n.fret));
    final fretted = allNotes.where((n) => n.fret > 0);
    final minPositiveFret = fretted.isEmpty
        ? 1
        : fretted.fold<int>(36, (m, n) => math.min(m, n.fret));
    final firstFret = maxFret > 12
        ? math.min(minPositiveFret, maxFret - 11)
        : 1;
    final fretCount = math.max(12, maxFret - firstFret + 1);
    const openLaneLeft = 40.0;
    const nutX = 68.0;
    final width = (size.width - nutX - 12) / fretCount;

    final openRect = RRect.fromRectAndCorners(
      const Rect.fromLTWH(openLaneLeft, 26, nutX - openLaneLeft, 92),
      topLeft: const Radius.circular(6),
      bottomLeft: const Radius.circular(6),
    );
    canvas.drawRRect(openRect, Paint()..color = colors.surfaceSubtle);
    _drawText(canvas, '0', const Offset(54, 14), colors.muted, 10.5);

    final board = RRect.fromRectAndCorners(
      Rect.fromLTWH(nutX, 26, size.width - nutX - 12, 92),
      topRight: const Radius.circular(6),
      bottomRight: const Radius.circular(6),
    );
    canvas.drawRRect(board, Paint()..color = colors.fretboardSurface);

    for (var f = 0; f <= fretCount; f++) {
      final fx = nutX + f * width;
      final isNut = f == 0 && firstFret == 1;
      canvas.drawLine(
        Offset(fx, 26),
        Offset(fx, 118),
        Paint()
          ..color = isNut ? colors.muted.withValues(alpha: 0.7) : colors.line
          ..strokeWidth = isNut ? 3.2 : 1,
      );
      if (f < fretCount) {
        final number = firstFret + f;
        final x = nutX + (f + .5) * width;
        _drawText(canvas, '$number', Offset(x, 14), colors.muted, 10.5);
        if (const [3, 5, 7, 9, 15, 17, 19, 21].contains(number)) {
          canvas.drawCircle(
            Offset(x, 72),
            3.2,
            Paint()..color = colors.muted.withValues(alpha: 0.25),
          );
        }
        if (number == 12 || number == 24) {
          canvas.drawCircle(
            Offset(x, 54),
            3.2,
            Paint()..color = colors.muted.withValues(alpha: 0.25),
          );
          canvas.drawCircle(
            Offset(x, 90),
            3.2,
            Paint()..color = colors.muted.withValues(alpha: 0.25),
          );
        }
      }
    }
    for (var s = 0; s < 6; s++) {
      final y = 29.0 + s * 17.2;
      _drawText(
        canvas,
        midiNoteName(score.tuning[s]),
        Offset(20, y),
        colors.muted,
        10,
      );
      canvas.drawLine(
        Offset(openLaneLeft, y),
        Offset(size.width - 12, y),
        Paint()
          ..color = colors.muted.withValues(alpha: .42)
          ..strokeWidth = .7 + s * .22,
      );
    }

    void drawDot(TabNote note, Color fill, String labelText) {
      final x = note.fret == 0
          ? (openLaneLeft + nutX) / 2
          : nutX + (note.fret - firstFret + .5) * width;
      final y = 29.0 + (note.string - 1) * 17.2;
      canvas.drawCircle(Offset(x, y), 9.5, Paint()..color = fill);
      _drawText(
        canvas,
        labelText,
        Offset(x, y),
        readableForeground(fill),
        10.5,
      );
    }

    for (final note in completedNotes) {
      drawDot(note, colors.success, '✓');
    }
    for (final note in notes) {
      drawDot(note, accent, '${note.fret}');
    }
  }

  @override
  bool shouldRepaint(covariant _FretPainter oldDelegate) =>
      oldDelegate.accent != accent ||
      oldDelegate.colors.dark != colors.dark ||
      !listEquals(oldDelegate.score.tuning, score.tuning) ||
      !listEquals(oldDelegate.notes, notes) ||
      !listEquals(oldDelegate.completedNotes, completedNotes);
}
