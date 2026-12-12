#!/usr/bin/env python3
"""Measure live Swift pitch candidates on GuitarSet without opening a microphone.

Use original audio_mono-mic.zip and annotation.zip in the same directory.
See docs/recognition-audit.md for scoring, source and limitations.
"""
import argparse
import hashlib
import io
import json
from pathlib import Path
import subprocess
import tempfile
import wave
import zipfile
from collections import Counter

ROOT = Path(__file__).resolve().parents[2]


def replay(executable, wav):
    with wave.open(io.BytesIO(wav)) as audio:
        if audio.getnchannels() != 1 or audio.getsampwidth() != 2:
            raise ValueError('Expected 16-bit mono PCM')
        rate = audio.getframerate()
        frames = audio.readframes(audio.getnframes())
    output = subprocess.check_output([executable, str(rate)], input=frames)
    for line in output.splitlines():
        time, rms, midi, confidence, attack, *poly = map(float, line.split())
        # Fixed thresholds corresponding to the input of practice matching.
        notes = set()
        attacks = set()
        primary = None
        if rms >= 0.006:
            if midi >= 0 and confidence >= (0.54 if poly else 0.78):
                if abs(midi - round(midi)) <= (0.485 if poly else 0.45):
                    primary = round(midi)
                    notes.add(primary)
            for i in range(0, len(poly), 4):
                pitch, cents, strength, onset = poly[i:i + 4]
                if strength >= 0.48 and abs(cents) <= 49:
                    notes.add(int(pitch))
                    if onset >= 0.38:
                        attacks.add(int(pitch))
            if attack and primary is not None and not attacks:
                attacks.add(primary)
        yield time, primary, notes, attacks
    # Align the last grid point even if the last hop ends before EOF.
    yield len(frames) / (rate * 2), None, set(), set()


def score_track(packets, jams):
    events = sorted(
        (note['time'], note['time'] + note['duration'], round(note['value']))
        for annotation in jams['annotations'] if annotation['namespace'] == 'note_midi'
        for note in annotation['data']
    )
    if not events:
        raise ValueError('Missing note_midi annotations')
    stats = Counter(reference_onsets=len(events))
    # Evaluate at the same 20 ms grid for all hop sizes, using only data
    # already available at that point. Allow a fixed 48 ms analysis delay.
    grid = 0
    active = []
    cursor = 0
    last = (None, set())
    previous_attacks = set()
    unmatched = set(range(len(events)))
    for time, primary, notes, attacks in packets:
        while grid * 0.020 + 0.048 < time:
            t = grid * 0.020
            grid += 1
            while cursor < len(events) and events[cursor][0] <= t:
                active.append(events[cursor])
                cursor += 1
            active = [event for event in active if event[1] > t]
            reference = {pitch for _, _, pitch in active}
            top, candidates = last
            stats['hits'] += len(reference & candidates)
            stats['predictions'] += len(candidates)
            stats['targets'] += len(reference)
            if len(reference) == 1:
                stats['mono'] += 1
                stats['mono_hits'] += top in reference
            elif reference:
                stats['poly'] += 1
                stats['exact_poly'] += candidates == reference
            else:
                stats['empty'] += 1
                stats['extra'] += bool(candidates)
        last = primary, notes
        # A held onset pulse is one event. Match exact pitch one-to-one
        # within 50 ms of the delay-compensated annotation.
        for pitch in attacks - previous_attacks:
            stats['predicted_onsets'] += 1
            matches = [(abs(time - 0.048 - events[i][0]), i)
                       for i in unmatched if events[i][2] == pitch]
            if matches:
                distance, index = min(matches)
                if distance <= 0.050:
                    stats['onset_hits'] += 1
                    unmatched.remove(index)
        previous_attacks = attacks
    return stats


def report(label, stats):
    def percent(n, d):
        return f'{100 * n / max(d, 1):5.1f}'
    print(f'{label:6}  mono {percent(stats["mono_hits"], stats["mono"])}%', end='')
    for name, hits, predicted, reference in [
        ('frame', stats['hits'], stats['predictions'], stats['targets']),
        ('onset', stats['onset_hits'], stats['predicted_onsets'], stats['reference_onsets']),
    ]:
        print(f'  {name} P/R/F1 {percent(hits, predicted)} / {percent(hits, reference)}'
              f' / {percent(2 * hits, predicted + reference)}% ({hits}/{predicted}/{reference})', end='')
    print(f'  exact poly {percent(stats["exact_poly"], stats["poly"])}%'
          f'  extra on empty {percent(stats["extra"], stats["empty"])}%')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('directory', type=Path)
    parser.add_argument('--offset', type=int, default=0)
    parser.add_argument('--count', type=int, default=20)
    parser.add_argument('--detector', type=Path, default=ROOT / 'macos/Runner/GuitarPitchDetector.swift')
    args = parser.parse_args()
    with tempfile.TemporaryDirectory() as tmp, \
            zipfile.ZipFile(args.directory / 'audio_mono-mic.zip') as audio, \
            zipfile.ZipFile(args.directory / 'annotation.zip') as annotations:
        tracks = [f for f in audio.namelist() if f.endswith('_mic.wav')]
        if args.offset < 0 or args.count < 1 or args.offset + args.count > len(tracks):
            parser.error('Invalid range for this archive')
        exe = Path(tmp) / 'replay'
        subprocess.run(['xcrun', 'swiftc', '-O', args.detector, Path(__file__).with_name('pitch_replay.swift'),
                        '-o', exe], check=True)
        totals = {'solo': Counter(), 'comp': Counter()}
        selection = tracks[args.offset:args.offset + args.count]
        digest = hashlib.sha256('\n'.join(selection).encode()).hexdigest()[:16]
        print(f'{len(selection)} tracks, offset {args.offset}, name hash {digest}')
        for name in selection:
            key = name[:-len('_mic.wav')]
            jams = json.loads(annotations.read(key + '.jams'))
            totals[key.split('_')[-1]].update(score_track(replay(exe, audio.read(name)), jams))
        for group, stats in totals.items():
            report(group, stats)
        report('total', totals['solo'] + totals['comp'])


if __name__ == '__main__':
    main()
