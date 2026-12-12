import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../l10n/app_strings.dart';
import '../models/chord_catalog.dart';
import '../models/chord_diagram.dart';
import '../services/audio_input.dart';
import '../services/practice_controller.dart';
import 'palette.dart';
import 'settings_dialog.dart';
import 'transport_bar.dart';

/// Bottom wide chord deck displaying chords detected in the active score,
/// with occurrence counts, prev/next score navigation, and one-click audition.
class ScoreChordDeck extends StatelessWidget {
  const ScoreChordDeck({
    super.key,
    required this.chords,
    required this.currentEventIndex,
    required this.activeChordName,
    required this.accent,
    required this.onPlayChord,
    required this.onSeekToEvent,
    required this.onClose,
  });

  final List<ChordVoicing> chords;
  final int currentEventIndex;
  final String? activeChordName;
  final Color accent;
  final ValueChanged<ChordVoicing> onPlayChord;
  final ValueChanged<int> onSeekToEvent;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final c = StudioColors(context);
    return Container(
      key: const ValueKey('score-chord-deck'),
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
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
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                context.tr('Аккорды партии', 'Track chords'),
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.2,
                  color: c.ink,
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: c.surfaceSubtle,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '${chords.length}',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: c.muted,
                    fontFeatures: tabularFigures,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  context.tr(
                    'Нажмите на схему для прослушивания · стрелки ‹ › переходят по местам аккорда в партии',
                    'Click a diagram to hear the chord · Use ‹ › to jump between occurrences',
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11.5, color: c.muted),
                ),
              ),
              IconButton(
                tooltip: context.tr(
                  'Скрыть аккорды партии',
                  'Hide track chords',
                ),
                onPressed: onClose,
                style: IconButton.styleFrom(
                  minimumSize: const Size(28, 28),
                  padding: EdgeInsets.zero,
                ),
                icon: Icon(Icons.close_rounded, size: 17, color: c.muted),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (chords.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Text(
                context.tr(
                  'В этой партии только одиночные ноты.',
                  'This track contains only single notes.',
                ),
                style: TextStyle(fontSize: 12.5, color: c.muted),
              ),
            )
          else
            LayoutBuilder(
              builder: (context, constraints) {
                return GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 196,
                    mainAxisExtent: 224,
                    mainAxisSpacing: 12,
                    crossAxisSpacing: 12,
                  ),
                  itemCount: chords.length,
                  itemBuilder: (context, idx) {
                    final chord = chords[idx];
                    final activeNum = chord.activeOccurrenceNumber(
                      currentEventIndex,
                    );
                    final isActive =
                        activeNum != null ||
                        (activeChordName != null &&
                            activeChordName == chord.name);
                    return _ScoreChordCard(
                      chord: chord,
                      active: isActive,
                      activeOccurrenceNumber: activeNum,
                      accent: accent,
                      onPlay: () => onPlayChord(chord),
                      onPrev: chord.eventIndices.isEmpty
                          ? null
                          : () {
                              final target = chord.previousOccurrenceBefore(
                                currentEventIndex,
                              );
                              if (target != null) onSeekToEvent(target);
                            },
                      onNext: chord.eventIndices.isEmpty
                          ? null
                          : () {
                              final target = chord.nextOccurrenceAfter(
                                currentEventIndex,
                              );
                              if (target != null) onSeekToEvent(target);
                            },
                    );
                  },
                );
              },
            ),
        ],
      ),
    );
  }
}

class _ScoreChordCard extends StatelessWidget {
  const _ScoreChordCard({
    required this.chord,
    required this.active,
    required this.activeOccurrenceNumber,
    required this.accent,
    required this.onPlay,
    this.onPrev,
    this.onNext,
  });

  final ChordVoicing chord;
  final bool active;
  final int? activeOccurrenceNumber;
  final Color accent;
  final VoidCallback onPlay;
  final VoidCallback? onPrev;
  final VoidCallback? onNext;

  static String _countLabel(BuildContext context, int count) {
    if (context.isEnglish) return count == 1 ? '1 time' : '$count times';
    final mod100 = count % 100;
    final mod10 = count % 10;
    if (mod100 >= 11 && mod100 <= 14) return '$count раз';
    if (mod10 >= 2 && mod10 <= 4) return '$count раза';
    return '$count раз';
  }

  @override
  Widget build(BuildContext context) {
    final c = StudioColors(context);
    final bg = active ? c.tint : c.background;
    final stepText = activeOccurrenceNumber != null
        ? context.tr(
            '$activeOccurrenceNumber из ${chord.occurrences}',
            '$activeOccurrenceNumber of ${chord.occurrences}',
          )
        : _countLabel(context, chord.occurrences);

    return Container(
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(12),
        border: active
            ? Border.all(color: accent.withValues(alpha: 0.65), width: 1.5)
            : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: Material(
              color: Colors.transparent,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(12),
              ),
              child: InkWell(
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(12),
                ),
                onTap: onPlay,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              chord.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                                letterSpacing: -0.3,
                                color: active ? c.accentText(accent) : c.ink,
                              ),
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: active
                                  ? accent.withValues(alpha: 0.16)
                                  : c.surfaceSubtle,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              '×${chord.occurrences}',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: active ? c.accentText(accent) : c.muted,
                                fontFeatures: tabularFigures,
                              ),
                            ),
                          ),
                          const SizedBox(width: 5),
                          Icon(
                            Icons.volume_up_rounded,
                            size: 15,
                            color: active ? c.accentText(accent) : c.muted,
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Expanded(
                        child: ChordDiagramCanvas(chord: chord, accent: accent),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          Container(
            height: 34,
            padding: const EdgeInsets.symmetric(horizontal: 4),
            decoration: BoxDecoration(
              color: c.surfaceSubtle.withValues(alpha: c.dark ? 0.55 : 0.7),
              borderRadius: const BorderRadius.vertical(
                bottom: Radius.circular(12),
              ),
            ),
            child: Row(
              children: [
                _StepArrowButton(
                  icon: Icons.chevron_left_rounded,
                  tooltip: context.tr(
                    'Предыдущее вхождение ${chord.name}',
                    'Previous occurrence of ${chord.name}',
                  ),
                  onTap: onPrev,
                ),
                Expanded(
                  child: Text(
                    stepText,
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: activeOccurrenceNumber != null
                          ? FontWeight.w700
                          : FontWeight.w600,
                      color: activeOccurrenceNumber != null
                          ? c.accentText(accent)
                          : c.muted,
                      fontFeatures: tabularFigures,
                    ),
                  ),
                ),
                _StepArrowButton(
                  icon: Icons.chevron_right_rounded,
                  tooltip: context.tr(
                    'Следующее вхождение ${chord.name}',
                    'Next occurrence of ${chord.name}',
                  ),
                  onTap: onNext,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Fullscreen interactive guitar chord encyclopedia with search, root & quality
/// filters, pageable fingering variants per chord, and one-click audition.
class ChordCatalogView extends StatefulWidget {
  const ChordCatalogView({
    super.key,
    required this.accent,
    required this.onPlayChord,
    required this.onClose,
    this.audio,
    this.onOpenSettings,
  });

  final Color accent;
  final ValueChanged<ChordVoicing> onPlayChord;
  final VoidCallback onClose;
  final AudioInput? audio;
  final ValueChanged<SettingsSection>? onOpenSettings;

  @override
  State<ChordCatalogView> createState() => _ChordCatalogViewState();
}

class _ChordCatalogViewState extends State<ChordCatalogView> {
  final TextEditingController _search = TextEditingController();
  int? _selectedRootPitchClass;
  ChordCategory _selectedCategory = ChordCategory.all;
  final Map<String, int> _variantByChord = <String, int>{};
  String? _lastPlayedName;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  List<ChordCatalogEntry> get _filteredEntries {
    final query = _search.text;
    return ChordCatalog.all.where((entry) {
      if (_selectedRootPitchClass != null &&
          entry.rootPitchClass != _selectedRootPitchClass) {
        return false;
      }
      if (_selectedCategory != ChordCategory.all &&
          entry.category != _selectedCategory) {
        return false;
      }
      return entry.matchesQuery(query);
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final c = StudioColors(context);
    final entries = _filteredEntries;
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);
    final width = MediaQuery.sizeOf(context).width;
    final stackedHeader = textScale > 1.35 && width < 1100;
    final hasFilters =
        _selectedRootPitchClass != null ||
        _selectedCategory != ChordCategory.all ||
        _search.text.trim().isNotEmpty;

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): widget.onClose,
      },
      child: Focus(
        autofocus: true,
        child: ColoredBox(
          key: const ValueKey('chord-catalog-fullscreen'),
          color: c.background,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Top header + search bar
              Container(
                color: c.paper,
                padding: const EdgeInsets.fromLTRB(24, 16, 20, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (widget.audio != null)
                      ListenableBuilder(
                        listenable: widget.audio!,
                        builder: (context, _) {
                          if (widget.audio!.playbackError == null) {
                            return const SizedBox.shrink();
                          }
                          return AudioIssueBanner(
                            audio: widget.audio!,
                            practiceMode: PracticeMode.listen,
                            onOpenSettings: widget.onOpenSettings ?? (_) {},
                          );
                        },
                      ),
                    if (stackedHeader) ...[
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              context.tr(
                                'Каталог аккордов (${entries.length})',
                                'Chord catalog (${entries.length})',
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 20,
                                fontWeight: FontWeight.w700,
                                letterSpacing: -0.5,
                                color: c.ink,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          TextButton.icon(
                            onPressed: widget.onClose,
                            style: TextButton.styleFrom(
                              backgroundColor: c.surfaceSubtle,
                              foregroundColor: c.ink,
                              minimumSize: const Size(40, 36),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(9),
                              ),
                            ),
                            icon: const Icon(Icons.close_rounded, size: 17),
                            label: Text(
                              context.tr('Закрыть', 'Close'),
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      SizedBox(
                        height: 38 * textScale.clamp(1.0, 1.35),
                        child: TextField(
                          controller: _search,
                          onChanged: (_) => setState(() {}),
                          style: TextStyle(fontSize: 13, color: c.ink),
                          decoration: InputDecoration(
                            hintText: context.tr(
                              'Поиск: Am, F#m7, Cmaj7, ля…',
                              'Search for Am, F#m7, Cmaj7…',
                            ),
                            hintStyle: TextStyle(
                              fontSize: 12.5,
                              color: c.muted,
                            ),
                            prefixIcon: Icon(
                              Icons.search_rounded,
                              size: 18,
                              color: c.muted,
                            ),
                            suffixIcon: _search.text.isEmpty
                                ? null
                                : IconButton(
                                    tooltip: context.tr(
                                      'Очистить поиск',
                                      'Clear search',
                                    ),
                                    onPressed: () => setState(_search.clear),
                                    icon: Icon(
                                      Icons.close_rounded,
                                      size: 16,
                                      color: c.muted,
                                    ),
                                  ),
                            filled: true,
                            fillColor: c.surfaceSubtle,
                            isDense: true,
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 9,
                            ),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(9),
                              borderSide: BorderSide.none,
                            ),
                          ),
                        ),
                      ),
                    ] else
                      Row(
                        children: [
                          Expanded(
                            child: Row(
                              children: [
                                Text(
                                  context.tr(
                                    'Каталог аккордов',
                                    'Chord catalog',
                                  ),
                                  style: TextStyle(
                                    fontSize: 22,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: -0.5,
                                    color: c.ink,
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 9,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: c.surfaceSubtle,
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Text(
                                    '${entries.length}',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: c.muted,
                                      fontFeatures: tabularFigures,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 14),
                                Flexible(
                                  child: Text(
                                    context.tr(
                                      'Нажмите на карточку, чтобы услышать аккорд · листайте варианты аппликатур стрелками',
                                      'Click a card to hear the chord · Use the arrows to browse fingerings',
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      color: c.muted,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 12),
                          SizedBox(
                            width: 280,
                            height: 36,
                            child: TextField(
                              controller: _search,
                              onChanged: (_) => setState(() {}),
                              style: TextStyle(fontSize: 13, color: c.ink),
                              decoration: InputDecoration(
                                hintText: context.tr(
                                  'Поиск: Am, F#m7, Cmaj7, ля…',
                                  'Search for Am, F#m7, Cmaj7…',
                                ),
                                hintStyle: TextStyle(
                                  fontSize: 12.5,
                                  color: c.muted,
                                ),
                                prefixIcon: Icon(
                                  Icons.search_rounded,
                                  size: 18,
                                  color: c.muted,
                                ),
                                prefixIconConstraints: const BoxConstraints(
                                  minWidth: 36,
                                ),
                                suffixIcon: _search.text.isEmpty
                                    ? null
                                    : IconButton(
                                        tooltip: context.tr(
                                          'Очистить поиск',
                                          'Clear search',
                                        ),
                                        onPressed: () =>
                                            setState(_search.clear),
                                        icon: Icon(
                                          Icons.close_rounded,
                                          size: 16,
                                          color: c.muted,
                                        ),
                                      ),
                                filled: true,
                                fillColor: c.surfaceSubtle,
                                isDense: true,
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 9,
                                ),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(9),
                                  borderSide: BorderSide.none,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          TextButton.icon(
                            onPressed: widget.onClose,
                            style: TextButton.styleFrom(
                              backgroundColor: c.surfaceSubtle,
                              foregroundColor: c.ink,
                              minimumSize: const Size(40, 36),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(9),
                              ),
                            ),
                            icon: const Icon(Icons.close_rounded, size: 17),
                            label: Text(
                              context.tr('Закрыть', 'Close'),
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    const SizedBox(height: 14),
                    // Root filter row
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          Text(
                            context.tr('Тоника', 'Root'),
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: c.muted,
                            ),
                          ),
                          const SizedBox(width: 10),
                          _FilterChipPill(
                            label: context.tr('Все', 'All'),
                            selected: _selectedRootPitchClass == null,
                            accent: widget.accent,
                            onTap: () =>
                                setState(() => _selectedRootPitchClass = null),
                          ),
                          for (final root in ChordCatalog.roots) ...[
                            const SizedBox(width: 5),
                            _FilterChipPill(
                              label: root.display,
                              selected:
                                  _selectedRootPitchClass == root.pitchClass,
                              accent: widget.accent,
                              onTap: () => setState(() {
                                _selectedRootPitchClass =
                                    _selectedRootPitchClass == root.pitchClass
                                    ? null
                                    : root.pitchClass;
                              }),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    // Category filter row
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          Text(
                            context.tr('Тип', 'Type'),
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: c.muted,
                            ),
                          ),
                          const SizedBox(width: 24),
                          for (
                            var i = 0;
                            i < ChordCategory.values.length;
                            i++
                          ) ...[
                            if (i > 0) const SizedBox(width: 5),
                            _FilterChipPill(
                              label: context.tr(
                                ChordCategory.values[i].label,
                                ChordCategory.values[i].englishLabel ??
                                    ChordCategory.values[i].label,
                              ),
                              selected:
                                  _selectedCategory == ChordCategory.values[i],
                              accent: widget.accent,
                              onTap: () => setState(
                                () =>
                                    _selectedCategory = ChordCategory.values[i],
                              ),
                            ),
                          ],
                          if (hasFilters) ...[
                            const SizedBox(width: 12),
                            TextButton(
                              onPressed: () => setState(() {
                                _selectedRootPitchClass = null;
                                _selectedCategory = ChordCategory.all;
                                _search.clear();
                              }),
                              style: TextButton.styleFrom(
                                minimumSize: const Size(0, 28),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                ),
                              ),
                              child: Text(
                                context.tr('Сбросить фильтры', 'Reset filters'),
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: c.accentText(widget.accent),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              Divider(height: 1, color: c.line),
              Expanded(
                child: entries.isEmpty
                    ? Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.search_off_rounded,
                              size: 38,
                              color: c.muted,
                            ),
                            const SizedBox(height: 10),
                            Text(
                              context.tr(
                                'Аккорды по вашему запросу не найдены',
                                'No matching chords',
                              ),
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                                color: c.ink,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              context.tr(
                                'Попробуйте другое название, например Am7, F, Dsus4 или G',
                                'Try a different chord name, such as Am7, F, Dsus4 or G',
                              ),
                              style: TextStyle(fontSize: 12.5, color: c.muted),
                            ),
                          ],
                        ),
                      )
                    : GridView.builder(
                        padding: const EdgeInsets.fromLTRB(24, 20, 24, 28),
                        gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                          maxCrossAxisExtent: 224 * textScale.clamp(1.0, 1.45),
                          mainAxisExtent:
                              266 + (textScale - 1.0).clamp(0.0, 1.2) * 86,
                          mainAxisSpacing: 14,
                          crossAxisSpacing: 14,
                        ),
                        itemCount: entries.length,
                        itemBuilder: (context, index) {
                          final entry = entries[index];
                          final rawVar = _variantByChord[entry.name] ?? 0;
                          final varIdx = rawVar % entry.variants.length;
                          final voicing = entry.variants[varIdx];
                          final highlighted =
                              _lastPlayedName == entry.name &&
                              widget.audio?.playbackError == null;

                          return _CatalogChordCard(
                            entry: entry,
                            voicing: voicing,
                            variantIndex: varIdx,
                            variantCount: entry.variants.length,
                            highlighted: highlighted,
                            accent: widget.accent,
                            onPlay: () {
                              setState(() => _lastPlayedName = entry.name);
                              widget.onPlayChord(voicing);
                            },
                            onPrevVariant: entry.variants.length <= 1
                                ? null
                                : () => setState(() {
                                    _variantByChord[entry.name] =
                                        (varIdx - 1 + entry.variants.length) %
                                        entry.variants.length;
                                  }),
                            onNextVariant: entry.variants.length <= 1
                                ? null
                                : () => setState(() {
                                    _variantByChord[entry.name] =
                                        (varIdx + 1) % entry.variants.length;
                                  }),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CatalogChordCard extends StatelessWidget {
  const _CatalogChordCard({
    required this.entry,
    required this.voicing,
    required this.variantIndex,
    required this.variantCount,
    required this.highlighted,
    required this.accent,
    required this.onPlay,
    this.onPrevVariant,
    this.onNextVariant,
  });

  final ChordCatalogEntry entry;
  final ChordVoicing voicing;
  final int variantIndex;
  final int variantCount;
  final bool highlighted;
  final Color accent;
  final VoidCallback onPlay;
  final VoidCallback? onPrevVariant;
  final VoidCallback? onNextVariant;

  @override
  Widget build(BuildContext context) {
    final c = StudioColors(context);
    return Container(
      decoration: BoxDecoration(
        color: highlighted ? c.tint : c.paper,
        borderRadius: BorderRadius.circular(14),
        border: highlighted
            ? Border.all(color: accent.withValues(alpha: 0.6), width: 1.5)
            : null,
        boxShadow: [
          if (!c.dark)
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.035),
              blurRadius: 10,
              offset: const Offset(0, 2),
            ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: Semantics(
              button: true,
              label: context.isEnglish
                  ? 'Play ${entry.name}, shape ${variantIndex + 1} of $variantCount. ${voicing.describeAccessibility(english: true)}'
                  : 'Прослушать ${entry.name}, вариант ${variantIndex + 1} из $variantCount. ${voicing.describeAccessibility()}',
              child: Material(
                color: Colors.transparent,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(14),
                ),
                child: InkWell(
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(14),
                  ),
                  onTap: onPlay,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                entry.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: -0.4,
                                  color: highlighted
                                      ? c.accentText(accent)
                                      : c.ink,
                                ),
                              ),
                            ),
                            Container(
                              width: 26,
                              height: 26,
                              decoration: BoxDecoration(
                                color: highlighted
                                    ? accent.withValues(alpha: 0.16)
                                    : c.surfaceSubtle,
                                borderRadius: BorderRadius.circular(7),
                              ),
                              child: Icon(
                                Icons.volume_up_rounded,
                                size: 15,
                                color: highlighted
                                    ? c.accentText(accent)
                                    : c.muted,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          context.tr(
                            voicing.variantLabel ?? entry.qualityLabel,
                            voicing.englishVariantLabel ??
                                entry.englishQualityLabel,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 11, color: c.muted),
                        ),
                        const SizedBox(height: 8),
                        Expanded(
                          child: ChordDiagramCanvas(
                            chord: voicing,
                            accent: accent,
                            excludeSemantics: true,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          Container(
            constraints: const BoxConstraints(minHeight: 36),
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
            decoration: BoxDecoration(
              color: c.surfaceSubtle.withValues(alpha: c.dark ? 0.55 : 0.65),
              borderRadius: const BorderRadius.vertical(
                bottom: Radius.circular(14),
              ),
            ),
            child: Row(
              children: [
                _StepArrowButton(
                  icon: Icons.chevron_left_rounded,
                  tooltip: context.tr(
                    'Предыдущий вариант ${entry.name}',
                    'Previous ${entry.name} shape',
                  ),
                  onTap: onPrevVariant,
                ),
                Expanded(
                  child: Text(
                    context.tr(
                      'Вариант ${variantIndex + 1} / $variantCount',
                      'Shape ${variantIndex + 1} / $variantCount',
                    ),
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: c.muted,
                      fontFeatures: tabularFigures,
                    ),
                  ),
                ),
                _StepArrowButton(
                  icon: Icons.chevron_right_rounded,
                  tooltip: context.tr(
                    'Следующий вариант ${entry.name}',
                    'Next ${entry.name} shape',
                  ),
                  onTap: onNextVariant,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _FilterChipPill extends StatelessWidget {
  const _FilterChipPill({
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
        color: selected ? accent : c.surfaceSubtle,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: selected ? readableForeground(accent) : c.ink,
                fontFeatures: tabularFigures,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _StepArrowButton extends StatelessWidget {
  const _StepArrowButton({
    required this.icon,
    required this.tooltip,
    this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = StudioColors(context);
    return Tooltip(
      message: tooltip,
      child: InkWell(
        borderRadius: BorderRadius.circular(7),
        onTap: onTap,
        child: SizedBox(
          width: 28,
          height: 28,
          child: Icon(
            icon,
            size: 18,
            color: onTap == null
                ? c.muted.withValues(alpha: 0.3)
                : c.ink.withValues(alpha: 0.8),
          ),
        ),
      ),
    );
  }
}

class ChordDiagramCanvas extends StatelessWidget {
  const ChordDiagramCanvas({
    super.key,
    required this.chord,
    required this.accent,
    this.excludeSemantics = false,
  });

  final ChordVoicing chord;
  final Color accent;
  final bool excludeSemantics;

  @override
  Widget build(BuildContext context) {
    final noteScale = MediaQuery.textScalerOf(
      context,
    ).scale(1.0).clamp(1.0, 1.32);
    final paint = CustomPaint(
      size: const Size(double.infinity, double.infinity),
      painter: _ChordGridPainter(
        chord: chord,
        colors: StudioColors(context),
        accent: accent,
        noteScale: noteScale,
      ),
    );
    if (excludeSemantics) return paint;
    return Semantics(
      label: chord.describeAccessibility(english: context.isEnglish),
      child: paint,
    );
  }
}

class _ChordGridPainter extends CustomPainter {
  const _ChordGridPainter({
    required this.chord,
    required this.colors,
    required this.accent,
    this.noteScale = 1.0,
  });

  final ChordVoicing chord;
  final StudioColors colors;
  final Color accent;
  final double noteScale;

  void _drawLabel(
    Canvas canvas,
    String text,
    Offset center,
    Color color,
    double size, {
    bool bold = false,
  }) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontFamily: '.AppleSystemUIFont',
          fontSize: size * noteScale,
          fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
          color: color,
          fontFeatures: tabularFigures,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, center - Offset(tp.width / 2, tp.height / 2));
  }

  @override
  void paint(Canvas canvas, Size size) {
    final base = chord.baseFret;
    final left = base > 1 ? 22.0 : 12.0;
    final right = size.width - 10.0;
    const top = 16.0;
    final bottom = size.height - 6.0;
    final gridWidth = right - left;
    final gridHeight = bottom - top;
    if (gridWidth <= 10 || gridHeight <= 10) return;

    final stringStep = gridWidth / 5.0;
    final fretRows = chord.fretSpanRows;
    final fretStep = gridHeight / fretRows;

    // Nut or base fret indicator
    if (base == 1) {
      canvas.drawLine(
        Offset(left - 0.5, top),
        Offset(right + 0.5, top),
        Paint()
          ..color = colors.ink.withValues(alpha: 0.78)
          ..strokeWidth = 3.0
          ..strokeCap = StrokeCap.round,
      );
    } else {
      _drawLabel(
        canvas,
        '$base',
        Offset(8.5, top + fretStep * 0.5),
        colors.muted,
        10.5,
        bold: true,
      );
      canvas.drawLine(
        Offset(left, top),
        Offset(right, top),
        Paint()
          ..color = colors.staffLine
          ..strokeWidth = 1,
      );
    }

    for (var r = 1; r <= fretRows; r++) {
      final y = top + r * fretStep;
      canvas.drawLine(
        Offset(left, y),
        Offset(right, y),
        Paint()
          ..color = colors.staffLine.withValues(alpha: 0.78)
          ..strokeWidth = 1,
      );
    }

    for (var s = 0; s < 6; s++) {
      final x = left + s * stringStep;
      canvas.drawLine(
        Offset(x, top),
        Offset(x, bottom),
        Paint()
          ..color = colors.staffLine
          ..strokeWidth = 0.85 + (5 - s) * 0.14,
      );
    }

    // Draw barre bar when present
    final barre = chord.barreSpan;
    if (barre != null) {
      final relRow = (barre.fret - base).clamp(0, fretRows - 1);
      final cy = top + (relRow + 0.5) * fretStep;
      final startX = left + barre.startString * stringStep;
      final endX = left + barre.endString * stringStep;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTRB(startX - 5, cy - 4.2, endX + 5, cy + 4.2),
          const Radius.circular(5),
        ),
        Paint()..color = accent.withValues(alpha: 0.82),
      );
    }

    for (var s = 0; s < 6; s++) {
      final x = left + s * stringStep;
      final fret = chord.frets[s];
      if (fret < 0) {
        _drawLabel(canvas, '×', Offset(x, top - 8.5), colors.muted, 10.5);
      } else if (fret == 0) {
        canvas.drawCircle(
          Offset(x, top - 8.5),
          3.4,
          Paint()
            ..color = colors.ink.withValues(alpha: 0.72)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.3,
        );
      } else {
        final relRow = (fret - base).clamp(0, fretRows - 1);
        final cy = top + (relRow + 0.5) * fretStep;
        canvas.drawCircle(Offset(x, cy), 5.8, Paint()..color = accent);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _ChordGridPainter oldDelegate) =>
      oldDelegate.chord != chord ||
      oldDelegate.accent != accent ||
      oldDelegate.noteScale != noteScale ||
      oldDelegate.colors.dark != colors.dark;
}
