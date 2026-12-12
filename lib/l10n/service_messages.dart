// These messages cross the native bridge or come from the importers and
// practice controller. Translate only when displaying them, so changing the
// language also updates an open tab and any already visible diagnostics.
const _messages = {
  // Practice feedback and playback voices.
  'Мимо доли': 'Off beat',
  'Готово! Можно сыграть ещё раз.': 'Done! You can play again.',
  'Верно': 'Correct',
  'Попробуйте ещё раз': 'Try again',
  'Акустическая гитара': 'Acoustic guitar',
  'Акустика': 'Acoustic',
  'Классическая гитара (нейлон)': 'Classical guitar (nylon)',
  'Нейлон': 'Nylon',
  'Чистая электрогитара': 'Clean electric guitar',
  'Электрогитара': 'Electric guitar',
  'Электрогитара (драйв)': 'Overdriven electric guitar',
  'Драйв': 'Overdrive',
  'Свой SoundFont (.sf2)': 'Custom SoundFont (.sf2)',
  'Исходный тон': 'Reference tone',
  'Исходный': 'Reference',

  // Generated metadata, never titles or names supplied by an imported score.
  'Перевод из ABC': 'Imported from ABC',
  'Перевод из MIDI': 'Imported from MIDI',
  'Партия': 'Part',
  'Нейлоновая гитара': 'Nylon-string guitar',
  'Бас-партия': 'Bass',
  'Клавиши (в табы)': 'Keyboard (tab)',
  'Струнные (в табы)': 'Strings (tab)',

  // Input devices, microphone permissions and playback.
  'Не удалось получить аудиовходы.': 'Could not list audio inputs.',
  'Аудиовход доступен в приложении для macOS.':
      'Audio input is available in the macOS app.',
  'Поток аудиовхода завершён. Подключите гитару заново.':
      'Audio input stopped. Reconnect your guitar.',
  'Не удалось включить аудиовход.': 'Could not start audio input.',
  'Не удалось загрузить выбранный звук.': 'Could not load the selected sound.',
  'Выбор звука доступен в приложении для macOS.':
      'Sound selection is available in the macOS app.',
  'Не удалось подключить SoundFont (.sf2).':
      'Could not load the SoundFont (.sf2).',
  'Не удалось воспроизвести ноту.': 'Could not play the note.',
  'Подключение отменено.': 'Connection canceled.',
  'Разрешите GuitarMelody доступ к микрофону в Системных настройках → Конфиденциальность и безопасность → Микрофон. Это разрешение нужно и для Line In.':
      'Allow GuitarMelody to use the microphone in System Settings → Privacy & Security → Microphone. Line In also requires this permission.',
  'Аудиовход не найден. Подключите аудиоинтерфейс и обновите список.':
      'Audio input not found. Connect your audio interface and refresh the list.',
  'Выбранный канал отсутствует на этом аудиовходе.':
      'This input does not have the selected channel.',
  'Аудиовход недоступен.': 'Audio input is unavailable.',
  'Аудиовход не предоставил доступный PCM-канал. Проверьте настройки интерфейса.':
      'No PCM channel is available on this input. Check your audio interface settings.',
  'Настройки аудиовхода изменились. Подключите гитару заново.':
      'Audio input settings changed. Reconnect your guitar.',
  'Аудиоинтерфейс отключён. Подключите его и обновите список входов.':
      'Audio interface disconnected. Reconnect it and refresh the input list.',
  'SoundFont больше 250 МБ. Выберите банк меньшего размера.':
      'This SoundFont exceeds 250 MB. Choose a smaller sound bank.',
  'Файл SoundFont не найден или недоступен для чтения.':
      'The SoundFont file is missing or unreadable.',
  'Не удалось смоделировать электрогитарную струну.':
      'Could not model the electric guitar string.',
  'Неизвестный тембр воспроизведения.': 'Unknown playback sound.',
  'Выберите файл SoundFont (.sf2) в настройках воспроизведения.':
      'Choose a SoundFont file (.sf2) in Playback settings.',
  'Гитарный банк звуков недоступен.': 'The guitar sound bank is unavailable.',
  'Для этого тембра SoundFont не используется.':
      'This sound does not use a SoundFont.',
  'Некорректная длительность ноты.': 'Invalid note duration.',
  'Гитарный тембр ещё не загружен.': 'The guitar sound has not loaded yet.',
  'Не удалось настроить формат метронома.':
      'Could not configure the metronome audio format.',
  'Не удалось подготовить клик метронома.':
      'Could not prepare the metronome click.',
  'Не удалось настроить формат воспроизведения.':
      'Could not configure the playback format.',
  'Не удалось подготовить звук.': 'Could not prepare audio.',

  // File handling and library.
  'Часть сохранённых настроек повреждена — применены значения по умолчанию.':
      'Some saved settings were corrupted and have been reset to their defaults.',
  'Не удалось восстановить один из файлов. Его можно открыть заново.':
      'Could not restore a file. You can open it again.',
  'Библиотека недоступна. Новые табы можно открыть вручную.':
      'The library is unavailable. You can still open tabs manually.',
  'Табы открыты, но сохранить их в библиотеке не удалось.':
      'The tab opened but could not be saved to the library.',
  'Не удалось прочитать перетащенный файл.': 'Could not read the dropped file.',
  'Папки не поддерживаются. Перетащите файл табулатуры.':
      'Folders are not supported. Drop a tab file.',
  'Файл больше 8 МБ.': 'The file exceeds 8 MB.',
  'Файл больше 8 МБ. Выберите табулатуру меньшего размера.':
      'The file exceeds 8 MB. Choose a smaller tab.',
  'Файл больше 8 МБ. Выберите отдельную партию или меньший файл.':
      'The file exceeds 8 MB. Choose a single part or a smaller file.',
  'Файл пуст.': 'The file is empty.',
  'Не удалось прочитать файл.': 'Could not read the file.',
  'Не удалось прочитать файл. Проверьте его формат и содержимое.':
      'Could not read the file. Check its format and contents.',
  'Поддерживаются Guitar Pro, MusicXML / MXL, MIDI (.mid), ABC и TXT / TAB.':
      'Supported formats include Guitar Pro, MusicXML / MXL, MIDI (.mid), ABC and TXT / TAB.',
  'Повреждённая кодировка UTF-16.': 'Invalid UTF-16 encoding.',
  'В архиве слишком много файлов.': 'The archive contains too many files.',
  'Слишком большой распакованный архив (лимит 32 МБ).':
      'The unpacked archive exceeds 32 MB.',

  // MIDI, ABC and generated fingerings.
  'Повреждён заголовок MIDI-файла (MThd).': 'Invalid MIDI file header (MThd).',
  'Некорректное деление времени MIDI (0).': 'Invalid MIDI time division (0).',
  'Некорректный формат SMPTE в MIDI-файле.':
      'Invalid SMPTE format in the MIDI file.',
  'Слишком длинная временная шкала в MIDI-файле (превышен лимит тактов).':
      'The MIDI file exceeds the measure limit.',
  'В MIDI-файле не найдены мелодические ноты.':
      'No melodic notes found in the MIDI file.',
  'Импортировано из MIDI: табулатура построена автоматически.':
      'Tab generated automatically from MIDI.',
  'В MIDI-файле есть смены темпа; используется начальный темп.':
      'The MIDI file has tempo changes. Playback uses the initial tempo.',
  'Не удалось перевести ноты MIDI на гриф гитары.':
      'Could not map MIDI notes to the guitar fretboard.',
  'При смене размера в ABC сохраняется начальный размер.':
      'The ABC file has meter changes. The initial time signature is used throughout.',
  'При смене темпа в ABC сохраняется начальный темп.':
      'The ABC file has tempo changes. Playback uses the initial tempo.',
  'В ABC-файле не найдены ноты.': 'No notes found in the ABC file.',
  'Форшлаги и украшения ABC упрощены при построении табулатуры.':
      'Grace notes and ornaments in the ABC file were simplified for tab.',
  'Связанные ноты объединены в одну атаку.':
      'Tied notes count as a single attack.',
  'Импортировано из нотации ABC: табулатура построена автоматически.':
      'Tab generated automatically from ABC notation.',
  'Повреждена временная шкала файла (превышен лимит длительности).':
      'Invalid timeline. The file exceeds the duration limit.',
  'Слишком большое число тактов в файле (максимум 50 000).':
      'The file exceeds the limit of 50,000 measures.',
  'Отдельные крайние ноты приведены к диапазону шестиструнного грифа.':
      'Some high or low notes were shifted into the range of a six-string guitar.',
  'В плотных аккордах часть голосов упрощена под физическую аппликатуру шести струн.':
      'Some dense chords were simplified to make them playable on six strings.',
  'Аппликатура на грифе подобрана автоматически из высот нот.':
      'Fingerings were generated automatically from note pitches.',

  // Text tabs.
  'Слишком большой текст табулатуры.': 'The text tab is too large.',
  'Не найдены шесть строк табулатуры. Используйте строки e|, B|, G|, D|, A|, E| сверху вниз.':
      'Could not find six lines of tab. Use e|, B|, G|, D|, A|, E| from top to bottom.',
  'Строй меняется между строками табулатуры. Разделите файл на отдельные упражнения.':
      'The tuning changes between tab sections. Split the file into separate exercises.',
  'В текстовых табах нет точного ритма: ноты идут восьмыми, такт — минимум 4 доли. Для точного ритма используйте Guitar Pro или MusicXML.':
      'Text tabs lack precise timing. Notes are treated as eighth notes with at least four beats per measure. For exact timing, use Guitar Pro or MusicXML.',
  'Некоторые неполные блоки строк (меньше 6 струн) были пропущены.':
      'Some incomplete blocks with fewer than six strings were skipped.',
  'Приёмы h/p, слайды, бенды и приглушение не оцениваются; распознаётся высота звучащих нот.':
      'Pitch is checked. Hammer-ons, pull-offs, slides, bends and muting are not scored separately.',

  // MusicXML and Guitar Pro.
  'Не удалось запустить импорт табулатуры.':
      'Could not start the tab importer.',
  'Не удалось прочитать Guitar Pro файл.':
      'Could not read the Guitar Pro file.',
  'Импорт Guitar Pro доступен в приложении для macOS.':
      'Guitar Pro import is available in the macOS app.',
  'В файле не найдена партия шестиструнной гитары.':
      'No six-string guitar part found in the file.',
  'В выбранной партии нет сыгрываемых нот.':
      'The selected part has no playable notes.',
  'Повреждён XML-документ. Проверьте файл MusicXML.':
      'Invalid XML document. Check the MusicXML file.',
  'Нужен MusicXML формата score-partwise. Экспортируйте партитуру заново.':
      'Export the score again in MusicXML score-partwise format.',
  'В MusicXML нет партии.': 'No part found in the MusicXML file.',
  'В MXL не найдена партитура MusicXML.':
      'No MusicXML score found in the MXL archive.',
  'В MusicXML номер октавы должен быть от 0 до 9.':
      'The MusicXML octave number must be between 0 and 9.',
  'Не поддерживается дробная высота ноты или повреждено описание строя.':
      'Unsupported fractional pitch or invalid tuning.',
  'В файле не найдены ноты для гитары.': 'No guitar notes found in the file.',
  'Партия адаптирована под шестиструнную гитару.':
      'The part was adapted for six-string guitar.',
  'Смены темпа внутри пьесы пока не воспроизводятся.':
      'Playback does not yet follow tempo changes.',
  'Используется начальный темп; смены темпа внутри пьесы пока не воспроизводятся.':
      'Playback uses the initial tempo and skips tempo changes.',
  'Повторы и вольты показаны в порядке записи; переходы пока не выполняются.':
      'Repeats and alternate endings are shown in written order. Playback skips repeat jumps.',
  'Повторы и вольты показаны в порядке записи; автоматический переход по повторам пока не выполняется.':
      'Repeats and alternate endings are shown in written order. Playback skips repeat jumps.',
  'Для нот без номера струны аппликатура подобрана автоматически.':
      'Fingerings were generated for notes with no string number.',
  'Неисполнимое совпадение двух нот на одной струне адаптировано под шестиструнный гриф.':
      'Two simultaneous notes on the same string were reassigned to fit a six-string guitar.',
  'Форшлаги и специальные приёмы не оцениваются.':
      'Grace notes and special techniques are not scored.',
  'Бенды, слайды, флажолеты, приглушённые и форшлаговые ноты не оцениваются как отдельные приёмы.':
      'Bends, slides, harmonics, muted notes and grace notes are not scored separately.',
  'Связанные ноты требуют только первую атаку; длительность удержания не оценивается.':
      'For tied notes, only the first attack counts. Sustain is not scored.',
  'Поддерживается строй шестиструнной гитары.':
      'Only six-string guitar tunings are supported.',
  'Некорректный ритм или слишком длинная временная шкала в файле.':
      'The file has invalid timing or exceeds the duration limit.',
  'В файле есть ноты вне диапазона гитары.':
      'Some notes are outside the guitar’s range.',
  'В одном аккорде обнаружены две разные ноты на одной струне.':
      'A chord contains two different notes on the same string.',
  'Отдельные сверхвысокие ноты (выше C8) выходят за диапазон распознавания — используйте режим прослушивания.':
      'Notes above C8 are outside the recognition range. Use Listen mode.',
};

// The audio bridge wraps playback failures, which can in turn contain
// SoundFont errors. Keep platform diagnostics and file paths intact.
const _errorPrefixes = {
  'Не удалось выбрать звук: ': 'Could not select the sound: ',
  'Не удалось воспроизвести ноты: ': 'Could not play the notes: ',
  'Не удалось воспроизвести метроном: ': 'Could not play the metronome: ',
  'Не удалось включить аудиовход: ': 'Could not start audio input: ',
  'Файл не является поддерживаемым SoundFont (.sf2 / .dls): ':
      'Unsupported SoundFont file (.sf2 / .dls): ',
  'Не удалось открыть табулатуру: ': 'Could not open the tab: ',
  'Не удалось сохранить SoundFont: ': 'Could not save the SoundFont: ',
  'Не удалось открыть файл SoundFont: ': 'Could not open the SoundFont file: ',
  'Error: ': 'Error: ', // JavaScriptCore importer
};

String _capo(RegExpMatch match) =>
    'Capo at fret ${match[1]}. Fret numbers are relative to the capo.';

final _templates = <RegExp, String Function(RegExpMatch)>{
  RegExp(r'^Отсчёт: (\d+) из (\d+)$'): (m) => 'Count-in: ${m[1]} of ${m[2]}',
  RegExp(r'^Цель достигнута: (\d+) BPM$'): (m) => 'Goal reached: ${m[1]} BPM',
  RegExp(r'^Чистый проход! Темп (\d+) BPM$'): (m) => 'Clean run! ${m[1]} BPM',
  RegExp(r'^Закрепим (\d+) BPM без ошибок$'): (m) =>
      'Aim for a clean run at ${m[1]} BPM',
  RegExp(r'^Не удалось выбрать (.+) \(CoreAudio (-?\d+)\)\.$'): (m) =>
      'Could not select ${m[1]} (CoreAudio ${m[2]}).',
  RegExp(r'^Партия (\d+)( \(\d+\))?$'): (m) => 'Part ${m[1]}${m[2] ?? ''}',
  RegExp(r'^Дорожка (\d+)( \(\d+\))?$'): (m) => 'Track ${m[1]}${m[2] ?? ''}',
  RegExp(r'^(.+) (\(\d+\))$'): (m) => '${_messages[m[1]] ?? m[1]} ${m[2]}',
  RegExp(r'^Слишком длинная партия: максимум (\d[ \d]*) событий\.$'): (m) =>
      'The part exceeds the limit of ${m[1]!.replaceAll(' ', ',')} events.',
  RegExp(
    r'^Партия перенесена на (\d+) окт\. (вверх|вниз) под диапазон гитары\.$',
  ): (m) {
    final direction = m[2] == 'вверх' ? 'up' : 'down';
    final unit = m[1] == '1' ? 'octave' : 'octaves';
    return 'Part shifted $direction ${m[1]} $unit to fit the guitar’s range.';
  },
  RegExp(
    r'^Лад (\d+) вне диапазона 0–36\. Проверьте выравнивание табов\.$',
  ): (m) =>
      'Fret ${m[1]} is outside the 0–36 range. Check tab alignment.',
  RegExp(r'^Каподастр на (\d+)-м ладу; лады отсчитываются от него\.$'): _capo,
  RegExp(
    r'^Каподастр: (\d+)-й лад\. Номера ладов отсчитываются от каподастра\.$',
  ): _capo,
  RegExp(
    r'^Нота ([A-G]♯?-?\d+) вне диапазона шестиструнной гитары — перенесена в рабочий регистр\.$',
  ): (m) =>
      '${m[1]} was shifted into the range of a six-string guitar.',
  RegExp(
    r'^Ноты вне диапазона шестиструнной гитары \(([A-G♯\d, -]+)( и др\.)?\) перенесены в рабочий регистр\.$',
  ): (m) =>
      'Notes outside the six-string guitar range (${m[1]}${m[2] == null ? '' : ' and others'}) were shifted into range.',
};

/// Localizes app-generated messages only. Never pass song titles, chord names,
/// device names, or other user-supplied metadata through this function.
String englishMessage(String ru) {
  final exact = _messages[ru];
  if (exact != null) return exact;

  var message = ru;
  var prefix = '';
  for (var depth = 0; depth < 3; depth++) {
    final error = _errorPrefixes.entries
        .where((entry) => message.startsWith(entry.key))
        .firstOrNull;
    if (error == null) break;
    prefix += error.value;
    message = message.substring(error.key.length);
    final detail = _messages[message];
    if (detail != null) return prefix + detail;
  }
  for (final template in _templates.entries) {
    final match = template.key.firstMatch(message);
    if (match != null) return prefix + template.value(match);
  }
  return prefix + message;
}
