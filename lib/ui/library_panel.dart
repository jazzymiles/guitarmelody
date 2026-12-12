import 'package:flutter/material.dart';

import '../l10n/app_strings.dart';
import '../models/tab_score.dart';
import 'palette.dart';

class LibraryPanel extends StatefulWidget {
  const LibraryPanel({
    super.key,
    required this.scores,
    required this.selectedId,
    required this.onSelected,
    required this.onRename,
    required this.onRemove,
    required this.onImport,
    this.titles = const {},
    this.sourceNames = const {},
    this.showHeading = true,
  });

  final List<TabScore> scores;
  final String selectedId;
  final ValueChanged<TabScore> onSelected;
  final ValueChanged<TabScore> onRename;
  final ValueChanged<TabScore> onRemove;
  final VoidCallback onImport;
  final Map<String, String> titles;
  final Map<String, String> sourceNames;
  final bool showHeading;

  @override
  State<LibraryPanel> createState() => _LibraryPanelState();
}

class _LibraryPanelState extends State<LibraryPanel> {
  final _search = TextEditingController();
  final _scrollController = ScrollController();

  @override
  void dispose() {
    _scrollController.dispose();
    _search.dispose();
    super.dispose();
  }

  String _title(TabScore score) =>
      widget.titles[score.id] ?? context.scoreTitle(score);
  String _source(TabScore score) =>
      widget.sourceNames[score.id] ?? context.scoreSource(score);

  @override
  Widget build(BuildContext context) {
    final c = StudioColors(context);
    final primary = Theme.of(context).colorScheme.primary;
    final query = _search.text.trim().toLowerCase();
    final scores = widget.scores.where((score) {
      if (query.isEmpty) return true;
      return '${_title(score)} ${score.title} ${context.scoreArtist(score)} ${_source(score)}'
          .toLowerCase()
          .contains(query);
    }).toList();
    return ColoredBox(
      color: c.paper,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.showHeading)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      context.tr('Библиотека', 'Library'),
                      style: TextStyle(
                        color: c.ink,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.2,
                      ),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: c.surfaceSubtle,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      '${widget.scores.length}',
                      style: TextStyle(
                        color: c.muted,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        fontFeatures: tabularFigures,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 2, 12, 10),
            child: TextField(
              controller: _search,
              onChanged: (_) => setState(() {}),
              style: TextStyle(fontSize: 12.5, color: c.ink),
              decoration: InputDecoration(
                hintText: context.tr(
                  'Поиск по названию или файлу',
                  'Search by title or file',
                ),
                hintStyle: TextStyle(color: c.muted, fontSize: 12),
                prefixIcon: Icon(
                  Icons.search_rounded,
                  size: 17,
                  color: c.muted,
                ),
                prefixIconConstraints: const BoxConstraints(minWidth: 34),
                suffixIcon: query.isEmpty
                    ? null
                    : IconButton(
                        tooltip: context.tr('Очистить поиск', 'Clear search'),
                        icon: Icon(
                          Icons.close_rounded,
                          size: 15,
                          color: c.muted,
                        ),
                        onPressed: () => setState(_search.clear),
                      ),
                filled: true,
                fillColor: c.surfaceSubtle,
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 9,
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                  borderSide: const BorderSide(color: Colors.transparent),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                  borderSide: BorderSide(color: primary, width: 1.2),
                ),
              ),
            ),
          ),
          Expanded(
            child: scores.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Text(
                        query.isEmpty
                            ? context.tr(
                                'Добавьте табы, чтобы начать.',
                                'Add a tab to get started.',
                              )
                            : context.tr(
                                'Ничего не найдено.\nПопробуйте название или имя файла.',
                                'No results.\nTry a title or file name.',
                              ),
                        textAlign: TextAlign.center,
                        style: TextStyle(color: c.muted, fontSize: 12),
                      ),
                    ),
                  )
                : Scrollbar(
                    controller: _scrollController,
                    thumbVisibility: true,
                    trackVisibility: true,
                    interactive: true,
                    thickness: 9,
                    radius: const Radius.circular(5),
                    child: ListView.builder(
                      controller: _scrollController,
                      padding: const EdgeInsets.fromLTRB(10, 0, 14, 0),
                      itemCount: scores.length,
                      itemBuilder: (context, index) =>
                          _scoreRow(context, scores[index], primary),
                    ),
                  ),
          ),
          Container(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: c.line)),
            ),
            child: OutlinedButton.icon(
              onPressed: widget.onImport,
              icon: const Icon(Icons.add_rounded, size: 17),
              label: Text(
                context.tr('Открыть табы', 'Open tab'),
                style: const TextStyle(fontSize: 12.5),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _scoreRow(BuildContext context, TabScore score, Color primary) {
    final c = StudioColors(context);
    final selected = score.id == widget.selectedId;
    final source = _source(score);
    final title = _title(score);
    final bars = score.measureCount;
    final imported = score.id.startsWith('file-');
    final format = imported
        ? (source.contains('.')
              ? source.split('.').last.toUpperCase()
              : context.tr('ФАЙЛ', 'FILE'))
        : context.tr('ЭТЮД', 'STUDY');
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Material(
        color: selected ? c.tint : Colors.transparent,
        borderRadius: BorderRadius.circular(9),
        child: InkWell(
          borderRadius: BorderRadius.circular(9),
          onTap: () => widget.onSelected(score),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(9, 8, 2, 8),
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 3,
                    margin: const EdgeInsets.only(top: 2, bottom: 2, right: 8),
                    decoration: BoxDecoration(
                      color: selected ? primary : Colors.transparent,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  Expanded(
                    child: Semantics(
                      selected: selected,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: selected
                                  ? FontWeight.w700
                                  : FontWeight.w600,
                              color: c.ink,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Tooltip(
                            message: source,
                            child: Text(
                              imported ? source : context.scoreArtist(score),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 11, color: c.muted),
                            ),
                          ),
                          const SizedBox(height: 5),
                          Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 5,
                                  vertical: 1.5,
                                ),
                                decoration: BoxDecoration(
                                  color: selected
                                      ? c.paper.withValues(alpha: 0.7)
                                      : c.surfaceSubtle,
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Text(
                                  format,
                                  style: TextStyle(
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 0.3,
                                    color: c.muted,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  context.tr(
                                    '$bars такт. · ${score.bpm} BPM',
                                    '$bars ${bars == 1 ? 'bar' : 'bars'} · ${score.bpm} BPM',
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    color: c.muted,
                                    fontFeatures: tabularFigures,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                  PopupMenuButton<String>(
                    tooltip: context.tr(
                      'Действия: $title',
                      'Actions for $title',
                    ),
                    icon: Icon(Icons.more_horiz, size: 17, color: c.muted),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(minWidth: 180),
                    style: IconButton.styleFrom(
                      minimumSize: const Size(30, 30),
                      fixedSize: const Size(30, 30),
                      padding: EdgeInsets.zero,
                    ),
                    onSelected: (action) {
                      if (action == 'rename') widget.onRename(score);
                      if (action == 'remove') widget.onRemove(score);
                    },
                    itemBuilder: (_) => [
                      PopupMenuItem(
                        value: 'rename',
                        child: Text(context.tr('Переименовать', 'Rename')),
                      ),
                      PopupMenuItem(
                        value: 'remove',
                        child: Text(
                          context.tr(
                            'Убрать из библиотеки',
                            'Remove from library',
                          ),
                        ),
                      ),
                    ],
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

/// Opens the same searchable library in windows without the sidebar.
Future<void> showLibraryPicker(
  BuildContext context, {
  required List<TabScore> scores,
  required String selectedId,
  required ValueChanged<TabScore> onSelected,
  required ValueChanged<TabScore> onRename,
  required ValueChanged<TabScore> onRemove,
  required VoidCallback onImport,
  Map<String, String> titles = const {},
  Map<String, String> sourceNames = const {},
}) async {
  await showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Row(
        children: [
          Expanded(child: Text(dialogContext.tr('Библиотека', 'Library'))),
          IconButton(
            tooltip: dialogContext.tr('Закрыть', 'Close'),
            onPressed: () => Navigator.pop(dialogContext),
            icon: const Icon(Icons.close),
          ),
        ],
      ),
      contentPadding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
      content: SizedBox(
        width: 480,
        height: 420,
        child: LibraryPanel(
          scores: scores,
          selectedId: selectedId,
          titles: titles,
          sourceNames: sourceNames,
          showHeading: false,
          onSelected: (score) {
            Navigator.pop(dialogContext);
            onSelected(score);
          },
          onRename: (score) {
            Navigator.pop(dialogContext);
            onRename(score);
          },
          onRemove: (score) {
            Navigator.pop(dialogContext);
            onRemove(score);
          },
          onImport: () {
            Navigator.pop(dialogContext);
            onImport();
          },
        ),
      ),
    ),
  );
}
