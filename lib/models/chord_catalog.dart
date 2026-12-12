import 'package:flutter/foundation.dart';

import 'chord_diagram.dart';

enum ChordCategory {
  all('Все'),
  major('Мажор'),
  minor('Минор'),
  dom7('Септ (7)'),
  min7('Минорный 7'),
  maj7('Большой maj7'),
  sus('Sus / Add'),
  extended('5 / 6 / 9 / Dim');

  const ChordCategory(this.label);
  final String label;
}

@immutable
class ChordRootInfo {
  const ChordRootInfo({
    required this.pitchClass,
    required this.display,
    required this.aliases,
  });

  final int pitchClass;
  final String display;
  final List<String> aliases;
}

@immutable
class ChordCatalogEntry {
  const ChordCatalogEntry({
    required this.name,
    required this.rootPitchClass,
    required this.rootName,
    required this.suffix,
    required this.qualityLabel,
    required this.category,
    required this.variants,
    required this.searchTokens,
  });

  final String name;
  final int rootPitchClass;
  final String rootName;
  final String suffix;
  final String qualityLabel;
  final ChordCategory category;
  final List<ChordVoicing> variants;
  final String searchTokens;

  bool matchesQuery(String rawQuery) {
    final q = rawQuery.trim().toLowerCase();
    if (q.isEmpty) return true;
    final normalized = q
        .replaceAll('♯', '#')
        .replaceAll('♭', 'b')
        .replaceAll(' ', '');
    return searchTokens.contains(q) || searchTokens.contains(normalized);
  }
}

class ChordCatalog {
  static const _openMidi = <int>[40, 45, 50, 55, 59, 64];

  static const roots = <ChordRootInfo>[
    ChordRootInfo(pitchClass: 0, display: 'C', aliases: ['c', 'до']),
    ChordRootInfo(
      pitchClass: 1,
      display: 'C♯',
      aliases: ['c#', 'c♯', 'db', 'd♭', 'до#', 'додиез', 'реb', 'ребемоль'],
    ),
    ChordRootInfo(pitchClass: 2, display: 'D', aliases: ['d', 'ре']),
    ChordRootInfo(
      pitchClass: 3,
      display: 'D♯',
      aliases: ['d#', 'd♯', 'eb', 'e♭', 'ре#', 'миb', 'мибемоль'],
    ),
    ChordRootInfo(pitchClass: 4, display: 'E', aliases: ['e', 'ми']),
    ChordRootInfo(pitchClass: 5, display: 'F', aliases: ['f', 'фа']),
    ChordRootInfo(
      pitchClass: 6,
      display: 'F♯',
      aliases: ['f#', 'f♯', 'gb', 'g♭', 'фа#', 'фадиез', 'сольb'],
    ),
    ChordRootInfo(pitchClass: 7, display: 'G', aliases: ['g', 'соль']),
    ChordRootInfo(
      pitchClass: 8,
      display: 'G♯',
      aliases: ['g#', 'g♯', 'ab', 'a♭', 'соль#', 'ляb', 'лябемоль'],
    ),
    ChordRootInfo(pitchClass: 9, display: 'A', aliases: ['a', 'ля']),
    ChordRootInfo(
      pitchClass: 10,
      display: 'B♭',
      aliases: ['bb', 'b♭', 'a#', 'a♯', 'сиb', 'сибемоль', 'ля#'],
    ),
    ChordRootInfo(pitchClass: 11, display: 'B', aliases: ['b', 'h', 'си']),
  ];

  static const _curatedOpenShapes =
      <String, List<({List<int> frets, String label})>>{
        'C': [
          (frets: [-1, 3, 2, 0, 1, 0], label: 'Открытая позиция'),
          (frets: [3, 3, 2, 0, 1, 0], label: 'Открытая с басом G'),
        ],
        'Cmaj7': [
          (frets: [-1, 3, 2, 0, 0, 0], label: 'Открытая позиция'),
        ],
        'C7': [
          (frets: [-1, 3, 2, 3, 1, 0], label: 'Открытая позиция'),
        ],
        'Cadd9': [
          (frets: [-1, 3, 2, 0, 3, 0], label: 'Открытая позиция'),
          (frets: [-1, 3, 2, 0, 3, 3], label: 'Плотная открытая'),
        ],
        'Csus2': [
          (frets: [-1, 3, 0, 0, 1, 3], label: 'Открытая позиция'),
        ],
        'Csus4': [
          (frets: [-1, 3, 3, 0, 1, 1], label: 'Открытая позиция'),
        ],
        'D': [
          (frets: [-1, -1, 0, 2, 3, 2], label: 'Открытая позиция'),
        ],
        'Dm': [
          (frets: [-1, -1, 0, 2, 3, 1], label: 'Открытая позиция'),
        ],
        'D7': [
          (frets: [-1, -1, 0, 2, 1, 2], label: 'Открытая позиция'),
        ],
        'Dm7': [
          (frets: [-1, -1, 0, 2, 1, 1], label: 'Открытая позиция'),
        ],
        'Dmaj7': [
          (frets: [-1, -1, 0, 2, 2, 2], label: 'Открытая позиция'),
        ],
        'Dsus2': [
          (frets: [-1, -1, 0, 2, 3, 0], label: 'Открытая позиция'),
        ],
        'Dsus4': [
          (frets: [-1, -1, 0, 2, 3, 3], label: 'Открытая позиция'),
        ],
        'Dadd9': [
          (frets: [-1, 5, 4, 2, 3, 0], label: 'Открытая позиция'),
          (frets: [2, 0, 0, 2, 3, 0], label: 'Открытая с басом F♯'),
        ],
        'D6': [
          (frets: [-1, -1, 0, 2, 0, 2], label: 'Открытая позиция'),
        ],
        'Dm6': [
          (frets: [-1, -1, 0, 2, 0, 1], label: 'Открытая позиция'),
        ],
        'D5': [
          (frets: [-1, -1, 0, 2, 3, -1], label: 'Открытая квинта'),
        ],
        'E': [
          (frets: [0, 2, 2, 1, 0, 0], label: 'Открытая позиция'),
        ],
        'Em': [
          (frets: [0, 2, 2, 0, 0, 0], label: 'Открытая позиция'),
        ],
        'E7': [
          (frets: [0, 2, 0, 1, 0, 0], label: 'Открытая позиция'),
          (frets: [0, 2, 2, 1, 3, 0], label: 'Открытая с мизинцем D'),
        ],
        'Em7': [
          (frets: [0, 2, 0, 0, 0, 0], label: 'Открытая лёгкая'),
          (frets: [0, 2, 2, 0, 3, 0], label: 'Открытая плотная'),
        ],
        'Emaj7': [
          (frets: [0, 2, 1, 1, 0, 0], label: 'Открытая позиция'),
        ],
        'Esus2': [
          (frets: [0, 2, 4, 4, 0, 0], label: 'Открытая позиция'),
        ],
        'Esus4': [
          (frets: [0, 2, 2, 2, 0, 0], label: 'Открытая позиция'),
        ],
        'Eadd9': [
          (frets: [0, 2, 2, 1, 0, 2], label: 'Открытая позиция'),
        ],
        'E6': [
          (frets: [0, 2, 2, 1, 2, 0], label: 'Открытая позиция'),
        ],
        'Em6': [
          (frets: [0, 2, 2, 0, 2, 0], label: 'Открытая позиция'),
        ],
        'E9': [
          (frets: [0, 2, 0, 1, 0, 2], label: 'Открытая позиция'),
        ],
        'E5': [
          (frets: [0, 2, 2, -1, -1, -1], label: 'Открытая квинта'),
        ],
        'F': [
          (frets: [-1, -1, 3, 2, 1, 1], label: 'Малое баррэ (4 стр.)'),
        ],
        'Fmaj7': [
          (frets: [-1, -1, 3, 2, 1, 0], label: 'Открытая позиция'),
          (frets: [-1, 3, 3, 2, 1, 0], label: 'Открытая широкая'),
        ],
        'G': [
          (frets: [3, 2, 0, 0, 0, 3], label: 'Открытая классическая'),
          (frets: [3, 2, 0, 0, 3, 3], label: 'Открытая рок-форма'),
        ],
        'G7': [
          (frets: [3, 2, 0, 0, 0, 1], label: 'Открытая позиция'),
        ],
        'Gmaj7': [
          (frets: [3, 2, 0, 0, 0, 2], label: 'Открытая позиция'),
        ],
        'Gsus4': [
          (frets: [3, 3, 0, 0, 1, 3], label: 'Открытая позиция'),
        ],
        'Gadd9': [
          (frets: [3, 0, 0, 2, 0, 3], label: 'Открытая позиция'),
        ],
        'G6': [
          (frets: [3, 2, 0, 0, 0, 0], label: 'Открытая позиция'),
        ],
        'A': [
          (frets: [-1, 0, 2, 2, 2, 0], label: 'Открытая позиция'),
        ],
        'Am': [
          (frets: [-1, 0, 2, 2, 1, 0], label: 'Открытая позиция'),
        ],
        'A7': [
          (frets: [-1, 0, 2, 0, 2, 0], label: 'Открытая позиция'),
          (frets: [-1, 0, 2, 2, 2, 3], label: 'Открытая с высокой G'),
        ],
        'Am7': [
          (frets: [-1, 0, 2, 0, 1, 0], label: 'Открытая позиция'),
          (frets: [-1, 0, 2, 2, 1, 3], label: 'Открытая с высокой G'),
        ],
        'Amaj7': [
          (frets: [-1, 0, 2, 1, 2, 0], label: 'Открытая позиция'),
        ],
        'Asus2': [
          (frets: [-1, 0, 2, 2, 0, 0], label: 'Открытая позиция'),
        ],
        'Asus4': [
          (frets: [-1, 0, 2, 2, 3, 0], label: 'Открытая позиция'),
        ],
        'Aadd9': [
          (frets: [-1, 0, 2, 4, 2, 0], label: 'Открытая позиция'),
        ],
        'A6': [
          (frets: [-1, 0, 2, 2, 2, 2], label: 'Открытая позиция'),
        ],
        'Am6': [
          (frets: [-1, 0, 2, 2, 1, 2], label: 'Открытая позиция'),
        ],
        'A9': [
          (frets: [-1, 0, 2, 4, 2, 3], label: 'Открытая позиция'),
        ],
        'A5': [
          (frets: [-1, 0, 2, 2, -1, -1], label: 'Открытая квинта'),
        ],
        'B7': [
          (frets: [-1, 2, 1, 2, 0, 2], label: 'Открытая позиция'),
        ],
      };

  static const _qualitySpecs =
      <
        ({
          String suffix,
          String label,
          ChordCategory category,
          String keywords,
          List<int>? eShape,
          List<int>? aShape,
          List<int>? dShape,
        })
      >[
        (
          suffix: '',
          label: 'Мажорное трезвучие',
          category: ChordCategory.major,
          keywords: 'major мажор',
          eShape: [0, 2, 2, 1, 0, 0],
          aShape: [-1, 0, 2, 2, 2, 0],
          dShape: [-1, -1, 0, 2, 3, 2],
        ),
        (
          suffix: 'm',
          label: 'Минорное трезвучие',
          category: ChordCategory.minor,
          keywords: 'minor минор min',
          eShape: [0, 2, 2, 0, 0, 0],
          aShape: [-1, 0, 2, 2, 1, 0],
          dShape: [-1, -1, 0, 2, 3, 1],
        ),
        (
          suffix: '7',
          label: 'Доминантсептаккорд',
          category: ChordCategory.dom7,
          keywords: 'dom7 септ септаккорд 7',
          eShape: [0, 2, 0, 1, 0, 0],
          aShape: [-1, 0, 2, 0, 2, 0],
          dShape: [-1, -1, 0, 2, 1, 2],
        ),
        (
          suffix: 'm7',
          label: 'Малый минорный септаккорд',
          category: ChordCategory.min7,
          keywords: 'min7 минорный септ m7',
          eShape: [0, 2, 0, 0, 0, 0],
          aShape: [-1, 0, 2, 0, 1, 0],
          dShape: [-1, -1, 0, 2, 1, 1],
        ),
        (
          suffix: 'maj7',
          label: 'Большой мажорный септаккорд',
          category: ChordCategory.maj7,
          keywords: 'maj7 большой мажорный джаз',
          eShape: [0, -1, 1, 1, 0, -1],
          aShape: [-1, 0, 2, 1, 2, 0],
          dShape: [-1, -1, 0, 2, 2, 2],
        ),
        (
          suffix: 'sus2',
          label: 'Задержание секунды',
          category: ChordCategory.sus,
          keywords: 'sus2 сус2 задержание',
          eShape: [0, 2, 4, 4, 0, 0],
          aShape: [-1, 0, 2, 2, 0, 0],
          dShape: [-1, -1, 0, 2, 3, 0],
        ),
        (
          suffix: 'sus4',
          label: 'Задержание кварты',
          category: ChordCategory.sus,
          keywords: 'sus4 сус4 задержание',
          eShape: [0, 2, 2, 2, 0, 0],
          aShape: [-1, 0, 2, 2, 3, 0],
          dShape: [-1, -1, 0, 2, 3, 3],
        ),
        (
          suffix: 'add9',
          label: 'Трезвучие с добавленной ноной',
          category: ChordCategory.sus,
          keywords: 'add9 нона адд9',
          eShape: [0, 2, 2, 1, 0, 2],
          aShape: [-1, 0, 2, 4, 2, 0],
          dShape: null,
        ),
        (
          suffix: '5',
          label: 'Квинтаккорд (Power Chord)',
          category: ChordCategory.extended,
          keywords: 'power квинта 5 рок',
          eShape: [0, 2, 2, -1, -1, -1],
          aShape: [-1, 0, 2, 2, -1, -1],
          dShape: [-1, -1, 0, 2, 3, -1],
        ),
        (
          suffix: '6',
          label: 'Мажорный секстаккорд',
          category: ChordCategory.extended,
          keywords: '6 секстаккорд мажор6',
          eShape: [0, 2, 2, 1, 2, 0],
          aShape: [-1, 0, 2, 2, 2, 2],
          dShape: [-1, -1, 0, 2, 0, 2],
        ),
        (
          suffix: 'm6',
          label: 'Минорный секстаккорд',
          category: ChordCategory.extended,
          keywords: 'm6 минорный секстаккорд',
          eShape: [0, 2, 2, 0, 2, 0],
          aShape: [-1, 0, 2, 2, 1, 2],
          dShape: [-1, -1, 0, 2, 0, 1],
        ),
        (
          suffix: '9',
          label: 'Нонаккорд',
          category: ChordCategory.extended,
          keywords: '9 нонаккорд фанк блюз',
          eShape: [0, 2, 0, 1, 0, 2],
          aShape: [-1, 0, -1, 0, 0, 0],
          dShape: null,
        ),
        (
          suffix: 'dim',
          label: 'Уменьшённое трезвучие',
          category: ChordCategory.extended,
          keywords: 'dim уменьшенный дим',
          eShape: null,
          aShape: [-1, 0, 1, 2, 1, -1],
          dShape: [-1, -1, 0, 1, 3, 1],
        ),
      ];

  static ChordVoicing _makeVoicing(String name, List<int> frets, String label) {
    final midis = <int>[];
    for (var i = 0; i < 6; i++) {
      if (frets[i] >= 0) midis.add(_openMidi[i] + frets[i]);
    }
    return ChordVoicing(
      name: name,
      frets: List<int>.unmodifiable(frets),
      midiNotes: List<int>.unmodifiable(midis),
      variantLabel: label,
    );
  }

  static List<int>? _transposeTemplate(List<int> tpl, int shift) {
    if (shift <= 0) return null;
    final shifted = <int>[];
    for (final f in tpl) {
      if (f < 0) {
        shifted.add(-1);
      } else {
        final next = f + shift;
        if (next < 1 || next > 16) return null;
        shifted.add(next);
      }
    }
    return shifted;
  }

  static List<ChordCatalogEntry>? _cachedAll;

  static List<ChordCatalogEntry> get all => _cachedAll ??= _buildCatalog();

  static List<ChordCatalogEntry> _buildCatalog() {
    final entries = <ChordCatalogEntry>[];

    for (final root in roots) {
      final fret6 = (root.pitchClass - 4 + 12) % 12;
      final shift6 = fret6 == 0 ? 12 : fret6;
      final fret5 = (root.pitchClass - 9 + 12) % 12;
      final shift5 = fret5 == 0 ? 12 : fret5;
      final fret4 = (root.pitchClass - 2 + 12) % 12;
      final shift4 = fret4 == 0 ? 12 : fret4;

      for (final spec in _qualitySpecs) {
        final chordName = '${root.display}${spec.suffix}';
        final variants = <ChordVoicing>[];
        final seenKeys = <String>{};

        void addVariant(List<int> frets, String label) {
          final key = frets.join(',');
          if (seenKeys.add(key)) {
            variants.add(_makeVoicing(chordName, frets, label));
          }
        }

        final curated = _curatedOpenShapes[chordName];
        if (curated != null) {
          for (final item in curated) {
            addVariant(item.frets, item.label);
          }
        }

        // Special funk/jazz movable 9th shape [-1, f, f-1, f, f, f] on 5th string
        if (spec.suffix == '9') {
          final r5 = fret5 == 0 ? 12 : fret5;
          if (r5 >= 2 && r5 <= 12) {
            addVariant([-1, r5, r5 - 1, r5, r5, r5], 'От 5-й струны · $r5 лад');
          }
        }

        // Candidate movable positions sorted by comfortable fret region
        final movableCandidates =
            <({int minFret, List<int> frets, String label})>[];

        if (spec.eShape != null) {
          final shifted = _transposeTemplate(spec.eShape!, shift6);
          if (shifted != null) {
            final label = spec.eShape!.where((f) => f == 0).length >= 3
                ? 'Баррэ от 6-й стр. · $shift6 лад'
                : 'От 6-й струны · $shift6 лад';
            movableCandidates.add((
              minFret: shift6,
              frets: shifted,
              label: label,
            ));
          }
        }

        if (spec.aShape != null && spec.suffix != '9') {
          final shifted = _transposeTemplate(spec.aShape!, shift5);
          if (shifted != null) {
            final label = spec.aShape!.where((f) => f == 0).length >= 2
                ? 'Баррэ от 5-й стр. · $shift5 лад'
                : 'От 5-й струны · $shift5 лад';
            movableCandidates.add((
              minFret: shift5,
              frets: shifted,
              label: label,
            ));
          }
        }

        if (spec.dShape != null) {
          final shifted = _transposeTemplate(spec.dShape!, shift4);
          if (shifted != null) {
            movableCandidates.add((
              minFret: shift4,
              frets: shifted,
              label: 'Верхние струны · $shift4 лад',
            ));
          }
        }

        movableCandidates.sort((a, b) => a.minFret.compareTo(b.minFret));
        for (final cand in movableCandidates) {
          addVariant(cand.frets, cand.label);
        }

        if (variants.isEmpty) continue;

        final searchBuf = StringBuffer()
          ..write(chordName.toLowerCase())
          ..write(' ')
          ..write(
            chordName.toLowerCase().replaceAll('♯', '#').replaceAll('♭', 'b'),
          )
          ..write(' ')
          ..write(spec.label.toLowerCase())
          ..write(' ')
          ..write(spec.keywords.toLowerCase());
        for (final alias in root.aliases) {
          searchBuf
            ..write(' ')
            ..write(alias)
            ..write(spec.suffix.toLowerCase());
        }

        entries.add(
          ChordCatalogEntry(
            name: chordName,
            rootPitchClass: root.pitchClass,
            rootName: root.display,
            suffix: spec.suffix,
            qualityLabel: spec.label,
            category: spec.category,
            variants: List<ChordVoicing>.unmodifiable(variants),
            searchTokens: searchBuf.toString(),
          ),
        );
      }
    }

    return List<ChordCatalogEntry>.unmodifiable(entries);
  }
}
