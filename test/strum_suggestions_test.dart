import 'package:flutter_test/flutter_test.dart';
import 'package:guitarmelody/models/chord_diagram.dart';
import 'package:guitarmelody/models/tab_score.dart';

const down = StrokeKind.down;
const up = StrokeKind.up;
const chord = [
  TabNote(string: 6, fret: 0, midi: 40),
  TabNote(string: 5, fret: 2, midi: 47),
  TabNote(string: 4, fret: 2, midi: 52),
];

TabEvent hit(
  double beat, {
  int measure = 1,
  StrokeKind stroke = StrokeKind.none,
  List<TabNote> notes = chord,
}) => TabEvent(
  beat: beat,
  duration: .25,
  measure: measure,
  notes: notes,
  stroke: stroke,
);

void main() {
  test('sixteenth strums follow time through skips and reset next bar', () {
    final events = ChordAnalyzer.enrichEvents([
      for (final beat in <double>[0, .50, .75, 1, 1.25, 1.50, 2.50, 3.75])
        hit(beat),
      for (final beat in <double>[4, 4.50, 5, 5.50]) hit(beat, measure: 2),
    ]);
    expect(events.map((e) => e.stroke), [
      down,
      down,
      up,
      down,
      up,
      down,
      down,
      up,
      down,
      up,
      down,
      up,
    ]);
    expect(events.every((e) => e.suggestedStroke), isTrue);
  });

  test('written strokes are retained and dyads follow the same pulse', () {
    final events = ChordAnalyzer.enrichEvents([
      hit(0, stroke: up),
      hit(.25, stroke: down),
      hit(.50, notes: chord.take(2).toList()),
      hit(.75),
      hit(1, stroke: StrokeKind.arpeggio),
      hit(
        1.50,
        notes: [chord.first, const TabNote(string: 1, fret: 0, midi: 64)],
      ),
      hit(2.50, notes: [chord.first]),
    ]);
    expect(events.map((e) => e.stroke), [
      up,
      down,
      down,
      up,
      StrokeKind.arpeggio,
      StrokeKind.arpeggio,
      up,
    ]);
    expect(events.map((e) => e.suggestedStroke), [
      false,
      false,
      true,
      true,
      false,
      true,
      true,
    ]);
  });

  test('odd subdivisions require a consistent, sustained chord rhythm', () {
    for (final pattern in [
      [hit(0), hit(.25), hit(.50), hit(1)],
      [hit(0), hit(.25), hit(.50), hit(.75), hit(4 / 3), hit(5 / 3)],
      [
        hit(0),
        hit(.25, notes: [chord.first]),
        hit(.50),
        hit(.75, notes: [chord.first]),
      ],
      [
        hit(0),
        hit(.25, stroke: StrokeKind.arpeggio),
        hit(.50),
        hit(.75, stroke: StrokeKind.arpeggio),
      ],
      [hit(0), hit(.25), hit(.50), hit(2.75)],
    ]) {
      expect(ChordAnalyzer.enrichEvents(pattern)[2].stroke, up);
    }
  });

  test('small MIDI deviations are tolerated, 6/8 keeps its beat unit', () {
    final events = [hit(.01), hit(.23), hit(.51), hit(.75), hit(1.25)];
    expect(ChordAnalyzer.enrichEvents(events, beatsPerBar: 3)[2].stroke, down);
    final compound = ChordAnalyzer.enrichEvents(
      events,
      beatsPerBar: 6,
      beatUnit: 8,
    );
    expect(compound.map((e) => e.stroke), [down, up, down, up, up]);
  });
}
