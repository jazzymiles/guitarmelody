import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:guitarmelody/l10n/service_messages.dart';
import 'package:guitarmelody/models/tab_score.dart';
import 'package:guitarmelody/services/audio_input.dart';
import 'package:guitarmelody/services/tab_importer.dart';

void main() {
  final russian = RegExp('[А-Яа-яЁё]');
  final importer = TabImporter();

  test('English feedback keeps the actual count and tempo', () {
    expect(englishMessage('Верно'), 'Correct');
    expect(englishMessage('Попробуйте ещё раз'), 'Try again');
    expect(englishMessage('Отсчёт: 2 из 6'), 'Count-in: 2 of 6');
    expect(englishMessage('Цель достигнута: 120 BPM'), 'Goal reached: 120 BPM');
    expect(englishMessage('Чистый проход! Темп 75 BPM'), 'Clean run! 75 BPM');
    expect(englishMessage('Закрепим 80 BPM без ошибок'), contains('80 BPM'));
    for (final sound in PlaybackSound.values) {
      expect(englishMessage(sound.label), isNot(matches(russian)));
      expect(englishMessage(sound.shortLabel), isNot(matches(russian)));
    }
  });

  test('nested native errors keep device names and system details', () {
    expect(
      englishMessage(
        'Не удалось выбрать звук: Гитарный банк звуков недоступен.',
      ),
      'Could not select the sound: The guitar sound bank is unavailable.',
    );
    expect(
      englishMessage('Не удалось выбрать Микрофон (CoreAudio -50).'),
      'Could not select Микрофон (CoreAudio -50).',
    );
    expect(
      englishMessage(
        'Не удалось выбрать звук: Файл не является поддерживаемым SoundFont (.sf2 / .dls): I/O 42',
      ),
      'Could not select the sound: Unsupported SoundFont file (.sf2 / .dls): I/O 42',
    );
    expect(
      englishMessage('Error: В выбранной партии нет сыгрываемых нот.'),
      'Error: The selected part has no playable notes.',
    );
    expect(englishMessage('Мой рифф [C♯m7]'), 'Мой рифф [C♯m7]');
    expect(englishMessage('Неизвестный ответ'), 'Неизвестный ответ');
  });

  test('dynamic importer messages retain fret, note and octave values', () {
    for (final (raw, expected) in [
      ('Каподастр на 3-м ладу; лады отсчитываются от него.', 'fret 3'),
      (
        'Каподастр: 4-й лад. Номера ладов отсчитываются от каподастра.',
        'fret 4',
      ),
      (
        'Партия перенесена на 1 окт. вверх под диапазон гитары.',
        'up 1 octave ',
      ),
      (
        'Партия перенесена на 2 окт. вниз под диапазон гитары.',
        'down 2 octaves',
      ),
      ('Слишком длинная партия: максимум 20 000 событий.', '20,000'),
      ('Лад 99 вне диапазона 0–36. Проверьте выравнивание табов.', 'Fret 99'),
      (
        'Нота F♯1 вне диапазона шестиструнной гитары — перенесена в рабочий регистр.',
        'F♯1',
      ),
      (
        'Ноты вне диапазона шестиструнной гитары (A1, G♯1 и др.) перенесены в рабочий регистр.',
        'A1, G♯1 and others',
      ),
    ]) {
      expect(englishMessage(raw), contains(expected));
      expect(englishMessage(raw), isNot(matches(russian)));
    }
  });

  test('MusicXML part name matching a generated label remains user data', () {
    const xml = '''
<score-partwise>
  <part-list><score-part id="P1"><part-name>Партия 2</part-name></score-part></part-list>
  <part id="P1"><measure number="1">
    <note><pitch><step>A</step><octave>3</octave></pitch><duration>1</duration></note>
  </measure></part>
  <part id="P2"><measure number="1">
    <note><pitch><step>E</step><octave>4</octave></pitch><duration>1</duration></note>
  </measure></part>
</score-partwise>
''';
    final score = TabScore.fromJson(importer.parseMusicXml(xml).toJson());
    final first = score.tracks.first;
    final second = score.tracks.last;
    expect(first.hasGeneratedName, isFalse);
    expect(first.name, 'Партия 2 (1)');
    expect(second.hasGeneratedName, isTrue);
    expect(englishMessage(second.name), 'Part 2 (2)');
    expect(
      score.warnings.map(englishMessage),
      everyElement(isNot(matches(russian))),
    );
  });

  test(
    'ABC keeps explicit composer and title even when identical to app labels',
    () async {
      Future<TabScore> load(String composer) => importer.parse(
        Uint8List.fromList(
          utf8.encode('X:1\nT:Верно\n${composer}K:C\nC D E F|'),
        ),
        filename: 'тест.abc',
      );
      final explicit = await load('C:Перевод из ABC\n');
      expect(explicit.hasGeneratedArtist, isFalse);
      expect(explicit.artist, 'Перевод из ABC');
      expect(explicit.title, 'Верно');
      final generated = TabScore.fromJson((await load('')).toJson());
      expect(generated.hasGeneratedArtist, isTrue);
      expect(englishMessage(generated.artist), 'Imported from ABC');
      expect(generated.copyWith(artist: 'Кино').hasGeneratedArtist, isFalse);
      expect(
        generated.warnings.map(englishMessage),
        everyElement(isNot(matches(russian))),
      );
    },
  );

  test('MIDI only marks unnamed tracks for translation', () async {
    Future<TabScore> load(String name) {
      final label = utf8.encode(name);
      final track = [
        if (label.isNotEmpty) ...[0, 0xff, 3, label.length, ...label],
        0, 0xc0, 25, // Steel-string guitar
        0, 0x90, 60, 100,
        96, 0x80, 60, 0,
        0, 0xff, 0x2f, 0,
      ];
      return importer.parse(
        Uint8List.fromList([
          ...ascii.encode('MThd'),
          0,
          0,
          0,
          6,
          0,
          0,
          0,
          1,
          0,
          96,
          ...ascii.encode('MTrk'),
          0,
          0,
          0,
          track.length,
          ...track,
        ]),
        filename: 'test.mid',
      );
    }

    final generated = await load('');
    final track = generated.tracks.single;
    expect(generated.hasGeneratedArtist, isTrue);
    expect(track.hasGeneratedName, isTrue);
    expect(englishMessage(track.name), 'Acoustic guitar');
    expect(englishMessage('${track.name} (2)'), 'Acoustic guitar (2)');
    final explicit = await load(track.name);
    expect(explicit.tracks.single.hasGeneratedName, isFalse);
    expect(explicit.tracks.single.name, track.name);
  });
}
