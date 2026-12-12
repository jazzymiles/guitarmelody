import 'package:flutter/foundation.dart';

import 'chord_diagram.dart';

enum ChordCategory {
  all('Все', 'All'),
  major('Мажор', 'Major'),
  minor('Минор', 'Minor'),
  dom7('Септ (7)', 'Dominant 7'),
  min7('Минорный 7', 'Minor 7'),
  maj7('Большой maj7', 'Major 7'),
  sus('Sus / Add'),
  extended('5 / 6 / 9 / Dim');

  const ChordCategory(this.label, [this.englishLabel]);
  final String? englishLabel;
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
    required this.englishQualityLabel,
    required this.category,
    required this.variants,
    required this.searchTokens,
  });

  final String name;
  final int rootPitchClass;
  final String rootName;
  final String suffix;
  final String qualityLabel;
  final String englishQualityLabel;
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

typedef _Label = ({String ru, String en});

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

  static const _open = (ru: 'Открытая позиция', en: 'Open position');
  static const _openFifth = (ru: 'Открытая квинта', en: 'Open fifth');
  static const _curatedOpenShapes =
      <String, List<({List<int> frets, _Label label})>>{
        'C': [
          (frets: [-1, 3, 2, 0, 1, 0], label: _open),
          (
            frets: [3, 3, 2, 0, 1, 0],
            label: (ru: 'Открытая с басом G', en: 'Open with G bass'),
          ),
        ],
        'Cmaj7': [
          (frets: [-1, 3, 2, 0, 0, 0], label: _open),
        ],
        'C7': [
          (frets: [-1, 3, 2, 3, 1, 0], label: _open),
        ],
        'Cadd9': [
          (frets: [-1, 3, 2, 0, 3, 0], label: _open),
          (
            frets: [-1, 3, 2, 0, 3, 3],
            label: (ru: 'Плотная открытая', en: 'Full open shape'),
          ),
        ],
        'Csus2': [
          (frets: [-1, 3, 0, 0, 1, 3], label: _open),
        ],
        'Csus4': [
          (frets: [-1, 3, 3, 0, 1, 1], label: _open),
        ],
        'D': [
          (frets: [-1, -1, 0, 2, 3, 2], label: _open),
        ],
        'Dm': [
          (frets: [-1, -1, 0, 2, 3, 1], label: _open),
        ],
        'D7': [
          (frets: [-1, -1, 0, 2, 1, 2], label: _open),
        ],
        'Dm7': [
          (frets: [-1, -1, 0, 2, 1, 1], label: _open),
        ],
        'Dmaj7': [
          (frets: [-1, -1, 0, 2, 2, 2], label: _open),
        ],
        'Dsus2': [
          (frets: [-1, -1, 0, 2, 3, 0], label: _open),
        ],
        'Dsus4': [
          (frets: [-1, -1, 0, 2, 3, 3], label: _open),
        ],
        'Dadd9': [
          (frets: [-1, 5, 4, 2, 3, 0], label: _open),
          (
            frets: [2, 0, 0, 2, 3, 0],
            label: (ru: 'Открытая с басом F♯', en: 'Open with F♯ bass'),
          ),
        ],
        'D6': [
          (frets: [-1, -1, 0, 2, 0, 2], label: _open),
        ],
        'Dm6': [
          (frets: [-1, -1, 0, 2, 0, 1], label: _open),
        ],
        'D5': [
          (frets: [-1, -1, 0, 2, 3, -1], label: _openFifth),
        ],
        'E': [
          (frets: [0, 2, 2, 1, 0, 0], label: _open),
        ],
        'Em': [
          (frets: [0, 2, 2, 0, 0, 0], label: _open),
        ],
        'E7': [
          (frets: [0, 2, 0, 1, 0, 0], label: _open),
          (
            frets: [0, 2, 2, 1, 3, 0],
            label: (
              ru: 'Открытая с мизинцем D',
              en: 'Open with D on the pinky',
            ),
          ),
        ],
        'Em7': [
          (
            frets: [0, 2, 0, 0, 0, 0],
            label: (ru: 'Открытая лёгкая', en: 'Easy open shape'),
          ),
          (
            frets: [0, 2, 2, 0, 3, 0],
            label: (ru: 'Открытая плотная', en: 'Full open shape'),
          ),
        ],
        'Emaj7': [
          (frets: [0, 2, 1, 1, 0, 0], label: _open),
        ],
        'Esus2': [
          (frets: [0, 2, 4, 4, 0, 0], label: _open),
        ],
        'Esus4': [
          (frets: [0, 2, 2, 2, 0, 0], label: _open),
        ],
        'Eadd9': [
          (frets: [0, 2, 2, 1, 0, 2], label: _open),
        ],
        'E6': [
          (frets: [0, 2, 2, 1, 2, 0], label: _open),
        ],
        'Em6': [
          (frets: [0, 2, 2, 0, 2, 0], label: _open),
        ],
        'E9': [
          (frets: [0, 2, 0, 1, 0, 2], label: _open),
        ],
        'E5': [
          (frets: [0, 2, 2, -1, -1, -1], label: _openFifth),
        ],
        'F': [
          (
            frets: [-1, -1, 3, 2, 1, 1],
            label: (ru: 'Малое баррэ (4 стр.)', en: 'Four-string barre'),
          ),
        ],
        'Fmaj7': [
          (frets: [-1, -1, 3, 2, 1, 0], label: _open),
          (
            frets: [-1, 3, 3, 2, 1, 0],
            label: (ru: 'Открытая широкая', en: 'Wide open shape'),
          ),
        ],
        'G': [
          (
            frets: [3, 2, 0, 0, 0, 3],
            label: (ru: 'Открытая классическая', en: 'Classic open shape'),
          ),
          (
            frets: [3, 2, 0, 0, 3, 3],
            label: (ru: 'Открытая рок-форма', en: 'Open rock shape'),
          ),
        ],
        'G7': [
          (frets: [3, 2, 0, 0, 0, 1], label: _open),
        ],
        'Gmaj7': [
          (frets: [3, 2, 0, 0, 0, 2], label: _open),
        ],
        'Gsus4': [
          (frets: [3, 3, 0, 0, 1, 3], label: _open),
        ],
        'Gadd9': [
          (frets: [3, 0, 0, 2, 0, 3], label: _open),
        ],
        'G6': [
          (frets: [3, 2, 0, 0, 0, 0], label: _open),
        ],
        'A': [
          (frets: [-1, 0, 2, 2, 2, 0], label: _open),
        ],
        'Am': [
          (frets: [-1, 0, 2, 2, 1, 0], label: _open),
        ],
        'A7': [
          (frets: [-1, 0, 2, 0, 2, 0], label: _open),
          (
            frets: [-1, 0, 2, 2, 2, 3],
            label: (ru: 'Открытая с высокой G', en: 'Open with high G'),
          ),
        ],
        'Am7': [
          (frets: [-1, 0, 2, 0, 1, 0], label: _open),
          (
            frets: [-1, 0, 2, 2, 1, 3],
            label: (ru: 'Открытая с высокой G', en: 'Open with high G'),
          ),
        ],
        'Amaj7': [
          (frets: [-1, 0, 2, 1, 2, 0], label: _open),
        ],
        'Asus2': [
          (frets: [-1, 0, 2, 2, 0, 0], label: _open),
        ],
        'Asus4': [
          (frets: [-1, 0, 2, 2, 3, 0], label: _open),
        ],
        'Aadd9': [
          (frets: [-1, 0, 2, 4, 2, 0], label: _open),
        ],
        'A6': [
          (frets: [-1, 0, 2, 2, 2, 2], label: _open),
        ],
        'Am6': [
          (frets: [-1, 0, 2, 2, 1, 2], label: _open),
        ],
        'A9': [
          (frets: [-1, 0, 2, 4, 2, 3], label: _open),
        ],
        'A5': [
          (frets: [-1, 0, 2, 2, -1, -1], label: _openFifth),
        ],
        'B7': [
          (frets: [-1, 2, 1, 2, 0, 2], label: _open),
        ],
      };

  static const _qualitySpecs =
      <
        ({
          String suffix,
          _Label label,
          ChordCategory category,
          String keywords,
          List<int>? eShape,
          List<int>? aShape,
          List<int>? dShape,
        })
      >[
        (
          suffix: '',
          label: (ru: 'Мажорное трезвучие', en: 'Major triad'),
          category: ChordCategory.major,
          keywords: 'major мажор',
          eShape: [0, 2, 2, 1, 0, 0],
          aShape: [-1, 0, 2, 2, 2, 0],
          dShape: [-1, -1, 0, 2, 3, 2],
        ),
        (
          suffix: 'm',
          label: (ru: 'Минорное трезвучие', en: 'Minor triad'),
          category: ChordCategory.minor,
          keywords: 'minor минор min',
          eShape: [0, 2, 2, 0, 0, 0],
          aShape: [-1, 0, 2, 2, 1, 0],
          dShape: [-1, -1, 0, 2, 3, 1],
        ),
        (
          suffix: '7',
          label: (ru: 'Доминантсептаккорд', en: 'Dominant seventh'),
          category: ChordCategory.dom7,
          keywords: 'dom7 септ септаккорд 7',
          eShape: [0, 2, 0, 1, 0, 0],
          aShape: [-1, 0, 2, 0, 2, 0],
          dShape: [-1, -1, 0, 2, 1, 2],
        ),
        (
          suffix: 'm7',
          label: (ru: 'Малый минорный септаккорд', en: 'Minor seventh'),
          category: ChordCategory.min7,
          keywords: 'min7 минорный септ m7',
          eShape: [0, 2, 0, 0, 0, 0],
          aShape: [-1, 0, 2, 0, 1, 0],
          dShape: [-1, -1, 0, 2, 1, 1],
        ),
        (
          suffix: 'maj7',
          label: (ru: 'Большой мажорный септаккорд', en: 'Major seventh'),
          category: ChordCategory.maj7,
          keywords: 'maj7 большой мажорный джаз',
          eShape: [0, -1, 1, 1, 0, -1],
          aShape: [-1, 0, 2, 1, 2, 0],
          dShape: [-1, -1, 0, 2, 2, 2],
        ),
        (
          suffix: 'sus2',
          label: (ru: 'Задержание секунды', en: 'Suspended second'),
          category: ChordCategory.sus,
          keywords: 'sus2 сус2 задержание',
          eShape: [0, 2, 4, 4, 0, 0],
          aShape: [-1, 0, 2, 2, 0, 0],
          dShape: [-1, -1, 0, 2, 3, 0],
        ),
        (
          suffix: 'sus4',
          label: (ru: 'Задержание кварты', en: 'Suspended fourth'),
          category: ChordCategory.sus,
          keywords: 'sus4 сус4 задержание',
          eShape: [0, 2, 2, 2, 0, 0],
          aShape: [-1, 0, 2, 2, 3, 0],
          dShape: [-1, -1, 0, 2, 3, 3],
        ),
        (
          suffix: 'add9',
          label: (ru: 'Трезвучие с добавленной ноной', en: 'Added ninth'),
          category: ChordCategory.sus,
          keywords: 'add9 нона адд9',
          eShape: [0, 2, 2, 1, 0, 2],
          aShape: [-1, 0, 2, 4, 2, 0],
          dShape: null,
        ),
        (
          suffix: '5',
          label: (ru: 'Квинтаккорд (Power Chord)', en: 'Power chord'),
          category: ChordCategory.extended,
          keywords: 'power квинта 5 рок',
          eShape: [0, 2, 2, -1, -1, -1],
          aShape: [-1, 0, 2, 2, -1, -1],
          dShape: [-1, -1, 0, 2, 3, -1],
        ),
        (
          suffix: '6',
          label: (ru: 'Мажорный секстаккорд', en: 'Major sixth'),
          category: ChordCategory.extended,
          keywords: '6 секстаккорд мажор6',
          eShape: [0, 2, 2, 1, 2, 0],
          aShape: [-1, 0, 2, 2, 2, 2],
          dShape: [-1, -1, 0, 2, 0, 2],
        ),
        (
          suffix: 'm6',
          label: (ru: 'Минорный секстаккорд', en: 'Minor sixth'),
          category: ChordCategory.extended,
          keywords: 'm6 минорный секстаккорд',
          eShape: [0, 2, 2, 0, 2, 0],
          aShape: [-1, 0, 2, 2, 1, 2],
          dShape: [-1, -1, 0, 2, 0, 1],
        ),
        (
          suffix: '9',
          label: (ru: 'Нонаккорд', en: 'Dominant ninth'),
          category: ChordCategory.extended,
          keywords: '9 нонаккорд фанк блюз',
          eShape: [0, 2, 0, 1, 0, 2],
          aShape: [-1, 0, -1, 0, 0, 0],
          dShape: null,
        ),
        (
          suffix: 'dim',
          label: (ru: 'Уменьшённое трезвучие', en: 'Diminished triad'),
          category: ChordCategory.extended,
          keywords: 'dim уменьшенный дим',
          eShape: null,
          aShape: [-1, 0, 1, 2, 1, -1],
          dShape: [-1, -1, 0, 1, 3, 1],
        ),
      ];

  static ChordVoicing _makeVoicing(String name, List<int> frets, _Label label) {
    final midis = <int>[];
    for (var i = 0; i < 6; i++) {
      if (frets[i] >= 0) midis.add(_openMidi[i] + frets[i]);
    }
    return ChordVoicing(
      name: name,
      frets: List<int>.unmodifiable(frets),
      midiNotes: List<int>.unmodifiable(midis),
      variantLabel: label.ru,
      englishVariantLabel: label.en,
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

        void addVariant(List<int> frets, _Label label) {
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
            addVariant(
              [-1, r5, r5 - 1, r5, r5, r5],
              (ru: 'От 5-й струны · $r5 лад', en: 'String 5 · Fret $r5'),
            );
          }
        }

        // Candidate movable positions sorted by comfortable fret region
        final movableCandidates =
            <({int minFret, List<int> frets, _Label label})>[];

        if (spec.eShape != null) {
          final shifted = _transposeTemplate(spec.eShape!, shift6);
          if (shifted != null) {
            final label = spec.eShape!.where((f) => f == 0).length >= 3
                ? (
                    ru: 'Баррэ от 6-й стр. · $shift6 лад',
                    en: 'Barre from string 6 · Fret $shift6',
                  )
                : (
                    ru: 'От 6-й струны · $shift6 лад',
                    en: 'String 6 · Fret $shift6',
                  );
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
                ? (
                    ru: 'Баррэ от 5-й стр. · $shift5 лад',
                    en: 'Barre from string 5 · Fret $shift5',
                  )
                : (
                    ru: 'От 5-й струны · $shift5 лад',
                    en: 'String 5 · Fret $shift5',
                  );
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
              label: (
                ru: 'Верхние струны · $shift4 лад',
                en: 'Upper strings · Fret $shift4',
              ),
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
          ..write(spec.label.ru.toLowerCase())
          ..write(' ')
          ..write(spec.label.en.toLowerCase())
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
            qualityLabel: spec.label.ru,
            englishQualityLabel: spec.label.en,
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
