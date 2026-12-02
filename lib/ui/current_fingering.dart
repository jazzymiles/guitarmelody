import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../models/tab_score.dart';
import 'palette.dart';

/// A fixed-height cue: chords never move the staff or transport controls.
class CurrentFingering extends StatelessWidget {
  const CurrentFingering({
    super.key,
    required this.event,
    required this.matched,
    this.matchedIndices,
    required this.accent,
    this.showProgress = true,
  });

  final TabEvent? event;
  final Set<int> matched;
  final Set<int>? matchedIndices;
  final Color accent;
  final bool showProgress;

  bool _isNoteCompleted(int index) =>
      event?.isNoteMatched(
        index,
        matchedMidis: matched,
        matchedIndices: matchedIndices,
      ) ??
      false;

  @override
  Widget build(BuildContext context) {
    final colors = StudioColors(context);
    final notes = event?.notes ?? const <TabNote>[];
    var done = 0;
    for (var i = 0; i < notes.length; i++) {
      if (_isNoteCompleted(i)) done++;
    }
    final chord = notes.length > 1;
    final heading = notes.isEmpty
        ? 'Пауза'
        : chord
        ? showProgress
              ? 'Аккорд · $done из ${notes.length} струн'
              : 'Текущий аккорд · ${notes.length} струн'
        : 'Текущая нота';
    return SizedBox(
      height: 74,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            liveRegion: true,
            child: Text(
              heading,
              style: TextStyle(
                color: colors.muted,
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                fontFeatures: tabularFigures,
              ),
            ),
          ),
          const SizedBox(height: 6),
          Expanded(
            child: notes.isEmpty
                ? Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'Дайте предыдущей ноте прозвучать',
                      style: TextStyle(color: colors.muted, fontSize: 13),
                    ),
                  )
                : LayoutBuilder(
                    builder: (context, constraints) {
                      final cardWidth = math.max(
                        110.0,
                        math.min(
                          172.0,
                          (constraints.maxWidth - (notes.length - 1) * 8) /
                              notes.length,
                        ),
                      );
                      return ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: notes.length,
                        separatorBuilder: (_, _) => const SizedBox(width: 8),
                        itemBuilder: (context, index) {
                          final note = notes[index];
                          final completed =
                              showProgress && _isNoteCompleted(index);
                          final fill = completed
                              ? Color.alphaBlend(
                                  colors.success.withValues(
                                    alpha: colors.dark ? .16 : .09,
                                  ),
                                  colors.paper,
                                )
                              : Color.alphaBlend(
                                  accent.withValues(
                                    alpha: colors.dark ? .16 : .10,
                                  ),
                                  colors.paper,
                                );
                          final foreground = completed
                              ? readableTextColor(colors.success, fill)
                              : readableTextColor(accent, fill);
                          return Semantics(
                            label:
                                '${note.string}-я струна, '
                                '${note.fret == 0 ? 'открытая, лад 0' : 'лад ${note.fret}'}, '
                                '${note.name}${completed ? ', сыграно' : ''}',
                            child: ExcludeSemantics(
                              child: Tooltip(
                                message: note.fret == 0
                                    ? 'Открытая струна — зажимать лад не нужно'
                                    : '${note.string}-я струна, лад ${note.fret}, ${note.name}',
                                child: Container(
                                  width: cardWidth,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: fill,
                                    borderRadius: BorderRadius.circular(9),
                                    border: Border.all(
                                      color: completed
                                          ? colors.success.withValues(
                                              alpha: .45,
                                            )
                                          : accent.withValues(alpha: .24),
                                    ),
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Row(
                                        children: [
                                          Expanded(
                                            child: Text(
                                              '${note.string}-я струна',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                color: readableTextColor(
                                                  colors.muted,
                                                  fill,
                                                ),
                                                fontSize: 11,
                                                fontFeatures: tabularFigures,
                                              ),
                                            ),
                                          ),
                                          if (completed)
                                            Icon(
                                              Icons.check_circle,
                                              size: 14,
                                              color: foreground,
                                            ),
                                        ],
                                      ),
                                      Row(
                                        children: [
                                          Expanded(
                                            child: FittedBox(
                                              fit: BoxFit.scaleDown,
                                              alignment: Alignment.centerLeft,
                                              child: Text(
                                                'Лад ${note.fret}',
                                                style: TextStyle(
                                                  color: foreground,
                                                  fontSize: 15,
                                                  fontWeight: FontWeight.w700,
                                                  fontFeatures: tabularFigures,
                                                ),
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 4),
                                          Text(
                                            note.name,
                                            style: TextStyle(
                                              color: colors.ink,
                                              fontSize: 11,
                                              fontWeight: FontWeight.w600,
                                              fontFeatures: tabularFigures,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
