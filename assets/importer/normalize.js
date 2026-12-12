/* GuitarMelody adapter. alphaTab itself is an unmodified MPL-2.0 dependency. */
function importGuitarPro(byteValues, filename) {
  const settings = new alphaTab.Settings();
  settings.importer.maxDecodingBufferSize = 16000000;
  const input = byteValues instanceof Uint8Array ? byteValues : new Uint8Array(byteValues);
  const score = alphaTab.importer.ScoreLoader.loadScoreFromBytes(input, settings);
  const candidates = [];
  for (const track of score.tracks) {
    const program = track.playbackInfo ? track.playbackInfo.program : -1;
    const isGuitarProgram = program >= 24 && program <= 31;
    for (const staff of track.staves) {
      if (!staff.isPercussion && staff.tuning.length === 6) {
        candidates.push({track, staff, isGuitarProgram, showTab: staff.showTablature !== false});
      }
    }
  }
  if (!candidates.length) throw new Error('В файле не найдена партия шестиструнной гитары.');
  function collectStaff(staff) {
    const grouped = new Map();
    let effects = false;
    let ties = false;
    for (const bar of staff.bars) {
      for (const voice of bar.voices) {
        for (const beat of voice.beats) {
          if (beat.graceType !== 0) { effects = true; continue; }
          const tick = Math.max(0, Math.round(beat.absolutePlaybackStart));
          const at = tick / 960;
          const notes = [];
          for (const n of beat.notes) {
            if (n.isTieDestination) { ties = true; continue; }
            if (n.isDead || !n.isStringed || n.fret < 0 || n.fret > 36) { effects = true; continue; }
            if (n.hasBend || n.harmonicType || n.slideInType || n.slideOutType || n.isHammerPullOrigin) effects = true;
            const rawMidi = Number.isFinite(n.realValueWithoutHarmonic) ? n.realValueWithoutHarmonic : n.realValue;
            notes.push({string: 7 - n.string, fret: n.fret, midi: Math.round(rawMidi)});
          }
          if (!notes.length) continue;
          let stroke = 'none';
          if (beat.brushType === 3 || beat.brushType === 4) stroke = 'arpeggio';
          else if (beat.pickStroke === 2 || beat.brushType === 2) stroke = 'down';
          else if (beat.pickStroke === 1 || beat.brushType === 1) stroke = 'up';
          const chordName = beat.chord && beat.chord.name ? String(beat.chord.name).trim() : undefined;
          if (!grouped.has(tick)) grouped.set(tick, {beat:at, duration:Math.max(1/64, beat.playbackDuration/960), measure:bar.index+1, notes:[], stroke, chordName});
          const event = grouped.get(tick);
          event.duration = Math.max(event.duration, beat.playbackDuration/960);
          if (event.stroke === 'none' && stroke !== 'none') event.stroke = stroke;
          if (!event.chordName && chordName) event.chordName = chordName;
          for (const n of notes) if (!event.notes.some(x => x.string === n.string && x.fret === n.fret)) event.notes.push(n);
        }
      }
    }
    const events = Array.from(grouped.values()).sort((a,b) => a.beat-b.beat);
    return {events, effects, ties};
  }
  const evaluated = candidates.map((c, idx) => ({...c, idx, parsed: collectStaff(c.staff)}));
  const withNotes = evaluated.filter(c => c.parsed.events.length > 0);
  if (!withNotes.length) throw new Error('В выбранной партии нет сыгрываемых нот.');
  withNotes.sort((a, b) => {
    const rankA = (a.isGuitarProgram ? 2 : 0) + (a.showTab ? 1 : 0);
    const rankB = (b.isGuitarProgram ? 2 : 0) + (b.showTab ? 1 : 0);
    return rankB !== rankA ? rankB - rankA : a.idx - b.idx;
  });
  const withinLimit = withNotes.filter(c => c.parsed.events.length <= 20000);
  if (!withinLimit.length) throw new Error('Слишком длинная партия: максимум 20 000 событий.');

  const sharedWarnings = [];
  if (score.masterBars.some(b => b.isRepeatStart || b.repeatCount > 0 || b.alternateEndings)) {
    sharedWarnings.push('Повторы и вольты показаны в порядке записи; автоматический переход по повторам пока не выполняется.');
  }
  if (score.masterBars.some(b => b.tempoAutomations && b.tempoAutomations.some(t => Math.round(t.value) !== Math.round(score.tempo)))) {
    sharedWarnings.push('Используется начальный темп; смены темпа внутри пьесы пока не воспроизводятся.');
  }

  const rawNames = withinLimit.map((c, i) => (c.track.name || '').trim() || ('Партия ' + (i + 1)));
  const nameCounts = new Map();
  for (const name of rawNames) nameCounts.set(name, (nameCounts.get(name) || 0) + 1);
  const seenNames = new Map();

  const tracks = withinLimit.map((c, i) => {
    const baseName = rawNames[i];
    const seen = (seenNames.get(baseName) || 0) + 1;
    seenNames.set(baseName, seen);
    const name = nameCounts.get(baseName) > 1 ? baseName + ' (' + seen + ')' : baseName;
    const tuning = c.staff.tuning.map(v => v + c.staff.capo - c.staff.transpositionPitch);
    const warnings = [];
    if (c.staff.capo) warnings.push('Каподастр: ' + c.staff.capo + '-й лад. Номера ладов отсчитываются от каподастра.');
    for (const w of sharedWarnings) warnings.push(w);
    if (c.parsed.effects) warnings.push('Бенды, слайды, флажолеты, приглушённые и форшлаговые ноты не оцениваются как отдельные приёмы.');
    if (c.parsed.ties) warnings.push('Связанные ноты требуют только первую атаку; длительность удержания не оценивается.');
    const hasGeneratedName = !(c.track.name || '').trim();
    return {id: 'track-' + i, name, hasGeneratedName, tuning, events: c.parsed.events, warnings};
  });

  const primary = tracks[0];
  const primaryTrack = withinLimit[0].track;
  const cleanTitle = (score.title || '').trim() || filename.replace(/\.[^.]+$/, '') || filename;
  const cleanArtist = (score.artist || '').trim() || (score.music || '').trim() || (primaryTrack.name || '').trim() || '';
  return JSON.stringify({
    id: 'file-' + filename,
    title: cleanTitle,
    artist: cleanArtist,
    source: filename,
    bpm: Math.max(20, Math.min(300, Math.round(score.tempo || 80))),
    beatsPerBar: score.masterBars[0]?.timeSignatureNumerator || 4,
    beatUnit: score.masterBars[0]?.timeSignatureDenominator || 4,
    tuning: primary.tuning,
    events: primary.events,
    warnings: primary.warnings,
    tracks,
    selectedTrackIndex: 0
  });
}
