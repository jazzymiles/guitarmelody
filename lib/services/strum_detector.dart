import 'dart:math' as math;

import '../models/tab_score.dart';
import 'audio_input.dart';

/// Measures one sweep from the target fingering and audio alone. Neither
/// the expected arrow nor the order of notes in the file is a timing cue.
class StrumDetector {
  final _frames = <({DateTime time, List<double> levels})>[];
  final _attacks = <int, DateTime>{};
  DateTime? _transient;
  bool _tracksTransients = false;
  static const _window = Duration(milliseconds: 130);

  void reset() {
    _frames.clear();
    _attacks.clear();
    _transient = null;
    _tracksTransients = false;
  }

  void observe(
    DateTime time,
    List<double> levels,
    List<PitchCandidate> pitches, {
    double? spectralOnset,
    bool closeToPrevious = false,
  }) {
    final cutoff = time.subtract(_window);
    _attacks.removeWhere((_, at) => at.isBefore(cutoff));
    _frames.removeWhere((f) => f.time.isBefore(cutoff));
    if (levels.length == 62) {
      if (_transient != null &&
          time.difference(_transient!).inMilliseconds > 100) {
        _transient = null;
      }
      if (spectralOnset != null) {
        _tracksTransients = true;
        // A weak fluctuation just after a hit is often the same strings
        // beating against one another, especially on repeated chords.
        if (spectralOnset >= (closeToPrevious ? .25 : .05)) _transient ??= time;
      }
      _frames.add((time: time, levels: levels));
    } else {
      for (final p in pitches) {
        if (p.onset >= .38 && p.confidence >= .48 && p.cents.abs() <= 49) {
          // Native onset pulses can be held for several frames.
          _attacks.putIfAbsent(p.midi, () => time);
        }
      }
    }
  }

  bool get hasLevels => _frames.isNotEmpty;
  bool get tracksTransients => hasLevels && _tracksTransients;
  bool get hasTransient => _transient != null;

  // Four native hops after the broad-band pick transient normally cover
  // all six strings. A legacy source can only report confirmed pitches.
  bool ready(DateTime now, DateTime matchedAt) =>
      !hasLevels ||
      now.difference(_transient ?? matchedAt).inMilliseconds >= 62;

  StrokeKind? direction(List<TabNote> notes) {
    final start = _transient;
    if (start != null) {
      _frames.removeWhere((f) {
        final offset = f.time.difference(start).inMilliseconds;
        return offset < -34 || offset > 66;
      });
    }
    if (notes.map((n) => n.midi).toSet().length != notes.length ||
        notes.map((n) => n.string).toSet().length != notes.length) {
      return null;
    }
    final times = <int, double>{};
    for (final note in notes) {
      final time = hasLevels
          ? _riseTime(note.midi - 35)
          : _attacks[note.midi]?.microsecondsSinceEpoch.toDouble();
      if (time != null) times[note.string] = time;
    }
    if (times.length < 2) return null;
    // On a ringing octave chord the upper fundamental can be just the
    // second harmonic of the bass. With fewer than three independent
    // pitches there is too little additional evidence to penalize a sweep.
    final classes = notes.map((n) => n.midi % 12).toSet();
    if (hasLevels &&
        classes.length < 3 &&
        classes.length < notes.length &&
        notes.any(
          (n) =>
              n.midi >= 35 &&
              n.midi <= 96 &&
              _frames.first.levels[n.midi - 35] > .001,
        )) {
      return null;
    }
    final slopes = <double>[];
    for (final bass in times.entries) {
      for (final treble in times.entries) {
        if (bass.key <= treble.key) continue;
        final delay = treble.value - bass.value;
        if (delay.abs() < 4000) continue;
        slopes.add(delay / (bass.key - treble.key));
      }
    }
    if (slopes.isEmpty) return null;
    // Robust slope in microseconds per string. A single loud harmonic
    // must not reverse the decision of the rest of the chord.
    slopes.sort();
    final slope =
        (slopes[(slopes.length - 1) ~/ 2] + slopes[slopes.length ~/ 2]) / 2;
    final agreeing = slopes.where((s) => s.sign == slope.sign).length;
    if (hasLevels) {
      if (times.length < math.min(notes.length, 3) ||
          slope.abs() < 4000 ||
          agreeing * 3 < slopes.length * 2 ||
          times.values.reduce(math.max) - times.values.reduce(math.min) <
              12000) {
        return null;
      }
    } else if (agreeing != slopes.length) {
      return null;
    }
    return slope > 0 ? StrokeKind.down : StrokeKind.up;
  }

  // Centroid of the strongest rises, interpolating between ~16 ms hops.
  // Normalizing each string independently avoids preferring loud bass notes.
  double? _riseTime(int bin) {
    if (bin < 0 || bin >= 62 || _frames.length < 3) return null;
    double gain(int i) => _frames[i].levels[bin] - _frames[i - 1].levels[bin];
    var peak = 0.0;
    for (var i = 1; i < _frames.length; i++) {
      peak = math.max(peak, gain(i));
    }
    if (peak < .0004) return null;
    var weight = 0.0;
    var time = 0.0;
    for (var i = 1; i < _frames.length; i++) {
      final rise = gain(i);
      if (rise < peak / 2) continue;
      weight += rise;
      time +=
          rise * _frames[i].time.difference(_frames.first.time).inMicroseconds;
    }
    return time / weight;
  }
}
