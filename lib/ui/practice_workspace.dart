import 'package:flutter/material.dart';

import '../models/chord_diagram.dart';
import '../models/tab_score.dart';
import '../services/audio_input.dart';
import '../services/practice_controller.dart';
import '../services/studio_controller.dart';
import 'chord_panel.dart';
import 'palette.dart';
import 'settings_dialog.dart';
import 'tab_staff.dart';
import 'transport_bar.dart';

class PracticeWorkspace extends StatelessWidget {
  const PracticeWorkspace({
    super.key,
    required this.studio,
    required this.onOpenFile,
    required this.onPickScore,
    required this.onOpenSettings,
    required this.onSeekFromStaff,
    this.onOpenLoopDialog,
  });

  final StudioController studio;
  final VoidCallback onOpenFile;
  final VoidCallback onPickScore;
  final ValueChanged<SettingsSection> onOpenSettings;
  final ValueChanged<int> onSeekFromStaff;
  final VoidCallback? onOpenLoopDialog;

  void _auditionChord(AudioInput audio, ChordVoicing chord) {
    final voices = chord.voicedNotes;
    if (voices.isEmpty) {
      audio.playNotes(chord.midiNotes, duration: 1.1);
      return;
    }
    audio.playGuitarEvent(
      voices.map((n) => n.midi).toList(),
      duration: 1.1,
      stroke: 'down',
      strings: voices.map((n) => n.string).toList(),
      frets: voices.map((n) => n.fret).toList(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = StudioColors(context);
    final practice = studio.practice;
    final audio = studio.audio;
    final score = practice.score;
    final compact = MediaQuery.sizeOf(context).width < 1080;
    final short = MediaQuery.sizeOf(context).height < 780;
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);
    final scaledWrapToolbar = textScale > 1.35 && compact;
    final horizontal = compact ? 18.0 : 24.0;
    final hasSuggestedStrokes = score.events.any((e) => e.suggestedStroke);

    if (studio.visibleLibrary.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.library_music_outlined, size: 40, color: c.muted),
            const SizedBox(height: 14),
            Text(
              'Библиотека пуста',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: c.ink,
              ),
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: onOpenFile,
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text('Открыть табы'),
            ),
            if (studio.focus) ...[
              const SizedBox(height: 8),
              TextButton.icon(
                onPressed: studio.toggleFocus,
                icon: const Icon(Icons.fullscreen_exit_rounded, size: 18),
                label: const Text('Выйти из фокуса'),
              ),
            ],
          ],
        ),
      );
    }

    final chords = ChordAnalyzer.extractChords(score);
    final currentEvent = practice.current;
    final activeChordName =
        currentEvent.chordName ??
        (currentEvent.notes.length >= 2
            ? ChordAnalyzer.inferChordName(currentEvent.notes)
            : null);
    final completedNotes = practice.completedNotes;
    final safeLoopStart = score.events.isEmpty
        ? 1
        : score
              .events[practice.loopStart.clamp(0, score.events.length - 1)]
              .measure;
    final safeLoopEnd = score.events.isEmpty
        ? 1
        : score.events[practice.endIndex].measure;

    return Column(
      children: [
        Expanded(
          child: SingleChildScrollView(
            key: const ValueKey('practice-scroll'),
            padding: EdgeInsets.fromLTRB(
              horizontal,
              short ? 10 : 16,
              horizontal,
              16,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Score Header Toolbar (adapts gracefully to 1.5x/2x large text scale)
                if (scaledWrapToolbar) ...[
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        score.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: short ? 19 : 22,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.4,
                          color: c.ink,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        score.artist.isEmpty ? score.source : score.artist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: c.muted, fontSize: 12),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (score.hasMultipleTracks)
                            TrackSelectorButton(
                              score: score,
                              accent: studio.accent,
                              onSelected: studio.selectTrack,
                            ),
                          _ToolbarPillToggle(
                            icon: Icons.label_outline_rounded,
                            label: 'В табе',
                            tooltip: studio.showChordHighlights
                                ? 'Скрыть названия аккордов над табулатурой'
                                : 'Показать названия аккордов над табулатурой',
                            active: studio.showChordHighlights,
                            accent: studio.accent,
                            onTap: studio.toggleChordHighlights,
                          ),
                          if (chords.isNotEmpty)
                            _ToolbarPillToggle(
                              icon: Icons.music_note_rounded,
                              label: 'Аккорды · ${chords.length}',
                              tooltip: 'Открыть список аккордов партии внизу',
                              active: studio.showChordPanel,
                              accent: studio.accent,
                              onTap: studio.toggleChordPanel,
                            ),
                          if (studio.focus) ...[
                            _FocusAudioChip(
                              audio: audio,
                              onTap: () =>
                                  onOpenSettings(SettingsSection.input),
                            ),
                            IconButton(
                              tooltip: 'Библиотека',
                              onPressed: onPickScore,
                              icon: Icon(
                                Icons.library_music_outlined,
                                size: 18,
                                color: c.muted,
                              ),
                            ),
                            IconButton(
                              tooltip: 'Открыть табы',
                              onPressed: onOpenFile,
                              icon: Icon(
                                Icons.folder_open_outlined,
                                size: 18,
                                color: c.muted,
                              ),
                            ),
                          ],
                          IconButton(
                            tooltip: studio.focus
                                ? 'Выйти из фокуса'
                                : 'Режим фокуса · ⌘⇧F',
                            onPressed: studio.toggleFocus,
                            icon: Icon(
                              studio.focus
                                  ? Icons.fullscreen_exit_rounded
                                  : Icons.fullscreen_rounded,
                              size: 19,
                              color: c.muted,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ] else
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              score.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: short ? 19 : 22,
                                fontWeight: FontWeight.w700,
                                letterSpacing: -0.4,
                                color: c.ink,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              score.artist.isEmpty
                                  ? score.source
                                  : score.artist,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(color: c.muted, fontSize: 12),
                            ),
                          ],
                        ),
                      ),
                      if (score.hasMultipleTracks) ...[
                        const SizedBox(width: 8),
                        TrackSelectorButton(
                          score: score,
                          accent: studio.accent,
                          onSelected: studio.selectTrack,
                        ),
                      ],
                      const SizedBox(width: 6),
                      _ToolbarPillToggle(
                        icon: Icons.label_outline_rounded,
                        label: compact ? 'В табе' : 'Аккорды в табе',
                        tooltip: studio.showChordHighlights
                            ? 'Скрыть названия аккордов над табулатурой'
                            : 'Показать названия аккордов над табулатурой',
                        active: studio.showChordHighlights,
                        accent: studio.accent,
                        onTap: studio.toggleChordHighlights,
                      ),
                      if (chords.isNotEmpty) ...[
                        const SizedBox(width: 6),
                        _ToolbarPillToggle(
                          icon: Icons.music_note_rounded,
                          label: 'Аккорды партии · ${chords.length}',
                          tooltip: 'Открыть список аккордов партии внизу',
                          active: studio.showChordPanel,
                          accent: studio.accent,
                          onTap: studio.toggleChordPanel,
                        ),
                      ],
                      if (studio.focus) ...[
                        const SizedBox(width: 6),
                        _FocusAudioChip(
                          audio: audio,
                          onTap: () => onOpenSettings(SettingsSection.input),
                        ),
                        IconButton(
                          tooltip: 'Библиотека',
                          onPressed: onPickScore,
                          style: IconButton.styleFrom(
                            minimumSize: const Size(32, 32),
                            padding: EdgeInsets.zero,
                          ),
                          icon: Icon(
                            Icons.library_music_outlined,
                            size: 18,
                            color: c.muted,
                          ),
                        ),
                        IconButton(
                          tooltip: 'Открыть табы',
                          onPressed: onOpenFile,
                          style: IconButton.styleFrom(
                            minimumSize: const Size(32, 32),
                            padding: EdgeInsets.zero,
                          ),
                          icon: Icon(
                            Icons.folder_open_outlined,
                            size: 18,
                            color: c.muted,
                          ),
                        ),
                      ],
                      const SizedBox(width: 4),
                      IconButton(
                        tooltip: studio.focus
                            ? 'Выйти из фокуса'
                            : 'Режим фокуса · ⌘⇧F',
                        onPressed: studio.toggleFocus,
                        style: IconButton.styleFrom(
                          minimumSize: const Size(32, 32),
                          padding: EdgeInsets.zero,
                        ),
                        icon: Icon(
                          studio.focus
                              ? Icons.fullscreen_exit_rounded
                              : Icons.fullscreen_rounded,
                          size: 19,
                          color: c.muted,
                        ),
                      ),
                    ],
                  ),
                SizedBox(height: short ? 8 : 12),
                if (studio.importing)
                  const Padding(
                    padding: EdgeInsets.only(bottom: 8),
                    child: LinearProgressIndicator(minHeight: 3),
                  ),
                if (studio.importError != null)
                  _StudioNotice(
                    text: studio.importError!,
                    kind: _NoticeKind.error,
                    onClose: () => studio.setImportError(null),
                  ),
                if (studio.importWarning != null)
                  _StudioNotice(
                    text: studio.importWarning!,
                    kind: _NoticeKind.warning,
                    onClose: studio.clearImportWarning,
                  ),
                if (studio.libraryError != null)
                  _StudioNotice(
                    text: studio.libraryError!,
                    kind: _NoticeKind.info,
                    onClose: studio.clearLibraryError,
                  ),
                if (score.warnings.isNotEmpty)
                  _ImportWarningsCard(
                    warnings: score.warnings,
                    expanded: studio.warningsExpanded,
                    onToggle: studio.toggleWarningsExpanded,
                  ),

                // Clean Elevated Tablature Deck
                Container(
                  decoration: BoxDecoration(
                    color: c.paper,
                    borderRadius: BorderRadius.circular(14),
                    boxShadow: [
                      if (!c.dark)
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.03),
                          blurRadius: 10,
                          offset: const Offset(0, 2),
                        ),
                    ],
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(14, 6, 14, 6),
                        child: SizedBox(
                          height: ((short ? 28.0 : 22.0) * textScale)
                              .ceilToDouble(),
                          child: Row(
                            children: [
                              if (short)
                                Container(
                                  padding: const EdgeInsets.all(2),
                                  decoration: BoxDecoration(
                                    color: c.surfaceSubtle,
                                    borderRadius: BorderRadius.circular(7),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      _CompactViewToggleButton(
                                        label: 'Табулатура',
                                        selected: !studio.fretboardView,
                                        onPressed: () =>
                                            studio.setFretboardView(false),
                                      ),
                                      const SizedBox(width: 2),
                                      _CompactViewToggleButton(
                                        label: 'Гриф',
                                        selected: studio.fretboardView,
                                        onPressed: () =>
                                            studio.setFretboardView(true),
                                      ),
                                    ],
                                  ),
                                )
                              else
                                Text(
                                  'ТАБУЛАТУРА',
                                  style: TextStyle(
                                    color: c.muted,
                                    fontSize: 10,
                                    letterSpacing: 1.0,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  hasSuggestedStrokes
                                      ? '↓ ↑ — рекомендуемый бой и штрих   ·   выделите мышкой по табе для петли A–B'
                                      : '↓ ↑ — бой   ·   П V — штрих   ·   выделите мышкой по табе для петли A–B',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: c.muted,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              if (practice.loop) ...[
                                Material(
                                  color: c.tint,
                                  borderRadius: BorderRadius.circular(6),
                                  child: InkWell(
                                    borderRadius: BorderRadius.circular(6),
                                    onTap: () {
                                      practice.setLoop(false);
                                      studio.scheduleSave();
                                    },
                                    child: Padding(
                                      padding: const EdgeInsets.fromLTRB(
                                        8,
                                        2,
                                        6,
                                        2,
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Text(
                                            'A–B: такты $safeLoopStart–$safeLoopEnd',
                                            style: TextStyle(
                                              fontSize: 10.5,
                                              height: 1.2,
                                              fontWeight: FontWeight.w600,
                                              color: c.accentText(
                                                studio.accent,
                                              ),
                                              fontFeatures: tabularFigures,
                                            ),
                                          ),
                                          const SizedBox(width: 4),
                                          Icon(
                                            Icons.close_rounded,
                                            size: 13,
                                            color: c.accentText(studio.accent),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                              ],
                              Text(
                                score.tuning.reversed
                                    .map(midiNoteName)
                                    .join('·'),
                                style: TextStyle(
                                  fontSize: 10.5,
                                  color: c.muted,
                                  fontFeatures: tabularFigures,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      Divider(height: 1, color: c.line),
                      short && studio.fretboardView
                          ? SizedBox(
                              height: 210,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                ),
                                child: Center(
                                  child: Fretboard(
                                    score: score,
                                    notes: studio.hints
                                        ? practice.remainingNotes
                                        : const [],
                                    semanticNotes: practice.remainingNotes,
                                    completedNotes: studio.hints
                                        ? completedNotes
                                        : const [],
                                    accent: studio.accent,
                                  ),
                                ),
                              ),
                            )
                          : TabStaff(
                              score: score,
                              index: practice.index,
                              accent: studio.accent,
                              onSeek: onSeekFromStaff,
                              loop: practice.loop,
                              loopStart: practice.loopStart,
                              loopEnd: practice.endIndex,
                              onLoopChanged: (enabled, {start, end}) {
                                practice.setLoop(
                                  enabled,
                                  start: start,
                                  end: end,
                                );
                                studio.scheduleSave();
                              },
                              matched: practice.matched,
                              matchedIndices: practice.matchedNoteIndices,
                              showProgress: practice.usesGuitarInput,
                              showChordHighlights: studio.showChordHighlights,
                              height: short ? 224 : 246,
                            ),
                      Divider(height: 1, color: c.line),
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 6,
                        ),
                        child: _PracticeCueRow(
                          practice: practice,
                          completedCount: completedNotes.length,
                          activeChordName: activeChordName,
                          accent: studio.accent,
                        ),
                      ),
                    ],
                  ),
                ),

                // Fretboard Deck
                if (!short) ...[
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Text(
                        'ГРИФ',
                        style: TextStyle(
                          color: c.muted,
                          fontSize: 10,
                          letterSpacing: 1.0,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Text(
                        'Текущая аппликатура и взятые ноты',
                        style: TextStyle(color: c.muted, fontSize: 11),
                      ),
                      const Spacer(),
                      IconButton(
                        tooltip: studio.hints
                            ? 'Скрыть подсказки на грифе'
                            : 'Показать подсказки на грифе',
                        onPressed: studio.toggleHints,
                        style: IconButton.styleFrom(
                          minimumSize: const Size(30, 30),
                          padding: EdgeInsets.zero,
                        ),
                        icon: Icon(
                          studio.hints
                              ? Icons.lightbulb_rounded
                              : Icons.lightbulb_outline,
                          color: studio.hints
                              ? c.accentText(studio.accent)
                              : c.muted,
                          size: 17,
                        ),
                      ),
                      IconButton(
                        tooltip: studio.showFretboard
                            ? 'Свернуть гриф'
                            : 'Показать гриф',
                        onPressed: studio.toggleFretboard,
                        style: IconButton.styleFrom(
                          minimumSize: const Size(30, 30),
                          padding: EdgeInsets.zero,
                        ),
                        icon: Icon(
                          studio.showFretboard
                              ? Icons.keyboard_arrow_up
                              : Icons.keyboard_arrow_down,
                          size: 18,
                          color: c.muted,
                        ),
                      ),
                    ],
                  ),
                  if (studio.showFretboard)
                    Container(
                      margin: const EdgeInsets.only(top: 2),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: c.paper,
                        borderRadius: BorderRadius.circular(14),
                        boxShadow: [
                          if (!c.dark)
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.025),
                              blurRadius: 8,
                              offset: const Offset(0, 2),
                            ),
                        ],
                      ),
                      child: Fretboard(
                        score: score,
                        notes: studio.hints
                            ? practice.remainingNotes
                            : const [],
                        semanticNotes: practice.remainingNotes,
                        completedNotes: studio.hints
                            ? completedNotes
                            : const [],
                        accent: studio.accent,
                      ),
                    ),
                ],

                // Bottom Wide Score Chords Deck (replaces cramped right sidebar!)
                if (studio.showChordPanel && chords.isNotEmpty)
                  ScoreChordDeck(
                    chords: chords,
                    currentEventIndex: practice.index,
                    activeChordName: activeChordName,
                    accent: studio.accent,
                    onPlayChord: (chord) => _auditionChord(audio, chord),
                    onSeekToEvent: onSeekFromStaff,
                    onClose: studio.toggleChordPanel,
                  ),
              ],
            ),
          ),
        ),
        PinnedTransportBar(
          audio: audio,
          practice: practice,
          accent: studio.accent,
          horizontalPadding: horizontal,
          onPlaybackSoundChanged: studio.changePlaybackSound,
          onOpenSettings: onOpenSettings,
          onPreferenceChanged: studio.scheduleSave,
          onOpenLoopDialog: onOpenLoopDialog,
        ),
      ],
    );
  }
}

class _ToolbarPillToggle extends StatelessWidget {
  const _ToolbarPillToggle({
    required this.icon,
    required this.label,
    required this.tooltip,
    required this.active,
    required this.accent,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final String tooltip;
  final bool active;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = StudioColors(context);
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        selected: active,
        label: label,
        child: Material(
          color: active ? c.tint : c.surfaceSubtle,
          borderRadius: BorderRadius.circular(9),
          child: InkWell(
            borderRadius: BorderRadius.circular(9),
            onTap: onTap,
            child: Container(
              constraints: const BoxConstraints(minHeight: 32),
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    icon,
                    size: 15,
                    color: active ? c.accentText(accent) : c.muted,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                      color: active ? c.accentText(accent) : c.ink,
                      fontFeatures: tabularFigures,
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

class TrackSelectorButton extends StatelessWidget {
  const TrackSelectorButton({
    super.key,
    required this.score,
    required this.accent,
    required this.onSelected,
  });

  final TabScore score;
  final Color accent;
  final ValueChanged<int> onSelected;

  static String _pluralNotes(int count) {
    final mod100 = count % 100;
    final mod10 = count % 10;
    if (mod100 >= 11 && mod100 <= 14) return '$count нот';
    if (mod10 == 1) return '$count нота';
    if (mod10 >= 2 && mod10 <= 4) return '$count ноты';
    return '$count нот';
  }

  @override
  Widget build(BuildContext context) {
    final c = StudioColors(context);
    final activeIndex = score.selectedTrackIndex.clamp(
      0,
      score.tracks.length - 1,
    );
    final activeTrack = score.tracks[activeIndex];
    return PopupMenuButton<int>(
      tooltip: 'Выбрать дорожку',
      initialValue: activeIndex,
      onSelected: onSelected,
      itemBuilder: (_) => [
        for (var i = 0; i < score.tracks.length; i++)
          CheckedPopupMenuItem<int>(
            value: i,
            checked: i == activeIndex,
            child: Text(
              '${i + 1}. ${score.tracks[i].name} · ${_pluralNotes(score.tracks[i].events.length)}',
            ),
          ),
      ],
      child: Container(
        height: 32,
        padding: const EdgeInsets.symmetric(horizontal: 11),
        decoration: BoxDecoration(
          color: c.surfaceSubtle,
          borderRadius: BorderRadius.circular(9),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.queue_music_rounded,
              size: 15,
              color: c.accentText(accent),
            ),
            const SizedBox(width: 6),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 148),
              child: Text(
                activeTrack.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: c.ink,
                ),
              ),
            ),
            const SizedBox(width: 5),
            Text(
              '${activeIndex + 1}/${score.tracks.length}',
              style: TextStyle(
                fontSize: 11,
                color: c.muted,
                fontFeatures: tabularFigures,
              ),
            ),
            Icon(Icons.expand_more, size: 15, color: c.muted),
          ],
        ),
      ),
    );
  }
}

class _CompactViewToggleButton extends StatelessWidget {
  const _CompactViewToggleButton({
    required this.label,
    required this.selected,
    required this.onPressed,
  });

  final String label;
  final bool selected;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final c = StudioColors(context);
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: Material(
        color: selected ? c.paper : Colors.transparent,
        borderRadius: BorderRadius.circular(6),
        child: InkWell(
          borderRadius: BorderRadius.circular(6),
          onTap: onPressed,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            child: Text(
              label,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                color: selected ? c.ink : c.muted,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ImportWarningsCard extends StatelessWidget {
  const _ImportWarningsCard({
    required this.warnings,
    required this.expanded,
    required this.onToggle,
  });

  final List<String> warnings;
  final bool expanded;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final c = StudioColors(context);
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: c.surfaceSubtle,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: onToggle,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Row(
                children: [
                  Icon(Icons.info_outline_rounded, size: 16, color: c.muted),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Особенности импорта · ${warnings.length}',
                      style: TextStyle(
                        color: c.ink,
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        fontFeatures: tabularFigures,
                      ),
                    ),
                  ),
                  Icon(
                    expanded ? Icons.expand_less : Icons.expand_more,
                    size: 17,
                    color: c.muted,
                  ),
                ],
              ),
            ),
          ),
          if (expanded)
            Padding(
              padding: const EdgeInsets.fromLTRB(36, 0, 14, 10),
              child: Text(
                warnings.join('\n'),
                style: TextStyle(color: c.muted, fontSize: 11.5, height: 1.45),
              ),
            ),
        ],
      ),
    );
  }
}

class _PracticeCueRow extends StatelessWidget {
  const _PracticeCueRow({
    required this.practice,
    required this.completedCount,
    required this.activeChordName,
    required this.accent,
  });

  final PracticeController practice;
  final int completedCount;
  final String? activeChordName;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final c = StudioColors(context);
    final notes = practice.current.notes;
    final isChord = notes.length > 1;
    final showStringProgress =
        isChord &&
        practice.usesGuitarInput &&
        (practice.arpeggiateChords || completedCount > 0);
    final chordBadge = showStringProgress
        ? 'Аккорд · $completedCount из ${notes.length} струн'
        : activeChordName != null
        ? 'Аккорд $activeChordName'
        : isChord
        ? 'Аккорд · ${notes.length} стр.'
        : null;

    String compactPositions(List<TabNote> list) {
      final ordered = [...list]..sort((a, b) => b.string.compareTo(a.string));
      return ordered.map((n) => '${n.string} стр. лад ${n.fret}').join(', ');
    }

    final remaining = practice.remainingNotes;
    final posSummary = notes.isEmpty
        ? ''
        : compactPositions(remaining.isNotEmpty ? remaining : notes);

    final text = practice.isCountingIn
        ? 'Отсчёт перед стартом · доля ${practice.currentCountInBeat} из ${practice.countInTotal}'
        : practice.completed
        ? 'Отличная работа. Ещё один круг?'
        : notes.isEmpty
        ? 'Пауза — дайте предыдущей ноте дозвучать'
        : practice.mode == PracticeMode.listen
        ? 'Прослушивание партии · 0 — открытая струна'
        : practice.mode == PracticeMode.rhythm
        ? 'Игра в темпе ${practice.tempo.round()} BPM · $posSummary'
        : isChord
        ? (practice.arpeggiateChords
              ? 'Переберите по очереди: $posSummary'
              : activeChordName != null
              ? 'Аккорд $activeChordName ($posSummary)'
              : 'Сыграйте аккорд ($posSummary)')
        : 'Сыграйте ноту (${notes.single.string}-я струна, лад ${notes.single.fret}, ${notes.single.name})';

    final textScale = MediaQuery.textScalerOf(context).scale(1.0);
    return SizedBox(
      height: (24.0 * textScale).ceilToDouble(),
      child: Row(
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(color: accent, shape: BoxShape.circle),
          ),
          const SizedBox(width: 9),
          if (chordBadge != null) ...[
            Semantics(
              liveRegion: true,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: c.tint,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  chordBadge,
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: 11,
                    height: 1.2,
                    fontWeight: FontWeight.w700,
                    color: c.accentText(accent),
                    fontFeatures: tabularFigures,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
          ],
          Expanded(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                height: 1.25,
                color: c.ink,
                fontFeatures: tabularFigures,
              ),
            ),
          ),
          if (practice.feedback != null &&
              !practice.completed &&
              !practice.isCountingIn)
            Semantics(
              liveRegion: true,
              child: Text(
                practice.feedback!,
                maxLines: 1,
                style: TextStyle(
                  fontSize: 11.5,
                  height: 1.25,
                  fontWeight: FontWeight.w600,
                  fontFeatures: tabularFigures,
                  color: practice.feedback == 'Верно'
                      ? c.success
                      : c.accentText(accent),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _FocusAudioChip extends StatelessWidget {
  const _FocusAudioChip({required this.audio, required this.onTap});

  final AudioInput audio;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: audio,
      builder: (context, _) {
        final c = StudioColors(context);
        return Material(
          color: audio.isRunning ? c.tint : c.surfaceSubtle,
          borderRadius: BorderRadius.circular(8),
          child: InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: onTap,
            child: Container(
              height: 30,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    audio.isRunning
                        ? Icons.graphic_eq_rounded
                        : Icons.mic_off_outlined,
                    size: 14,
                    color: audio.isRunning ? c.success : c.muted,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    audio.isRunning ? 'Вход включён' : 'Вход',
                    style: TextStyle(color: c.ink, fontSize: 11),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

enum _NoticeKind { info, warning, error }

class _StudioNotice extends StatelessWidget {
  const _StudioNotice({
    required this.text,
    this.kind = _NoticeKind.info,
    this.onClose,
  });

  final String text;
  final _NoticeKind kind;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final colors = StudioColors(context);
    final Color background;
    final Color foreground;
    final IconData icon;
    switch (kind) {
      case _NoticeKind.error:
        background = scheme.errorContainer;
        foreground = scheme.onErrorContainer;
        icon = Icons.error_outline_rounded;
      case _NoticeKind.warning:
        background = colors.dark
            ? const Color(0xff352814)
            : const Color(0xfffff7e6);
        foreground = colors.dark
            ? const Color(0xfffcd34d)
            : const Color(0xff92400e);
        icon = Icons.warning_amber_rounded;
      case _NoticeKind.info:
        background = colors.surfaceSubtle;
        foreground = colors.ink;
        icon = Icons.info_outline_rounded;
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(12, 8, 6, 8),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          Icon(icon, size: 17, color: foreground),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: foreground,
              ),
            ),
          ),
          if (onClose != null)
            IconButton(
              onPressed: onClose,
              style: IconButton.styleFrom(
                minimumSize: const Size(28, 28),
                padding: EdgeInsets.zero,
              ),
              icon: Icon(Icons.close_rounded, size: 15, color: foreground),
              tooltip: 'Закрыть',
            ),
        ],
      ),
    );
  }
}
