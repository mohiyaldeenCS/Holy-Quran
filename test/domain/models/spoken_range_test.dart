import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/domain/models/quran_address.dart';
import 'package:holyquran/domain/models/spoken_range.dart';
import 'package:holyquran/domain/models/word_segment.dart';

// The spoken segment is the one with start <= position < end (D-221 (4)).
// The timing is synthetic.

Duration _ms(int value) => Duration(milliseconds: value);

WordSegment _words(int first, int last, int startMs, int endMs) => WordSegment(
  firstWord: first,
  lastWord: last,
  start: _ms(startMs),
  end: _ms(endMs),
);

void main() {
  final timed = [
    _words(1, 1, 0, 500),
    _words(2, 3, 500, 1400),
    _words(5, 5, 1600, 2000),
  ];

  test('segmentAt and nextChangeAfter give the segment with start <= '
      'position < end, and the next boundary', () {
    for (final (at, segment, next) in [
      (0, timed[0], 500),
      (499, timed[0], 500),
      (500, timed[1], 1400),
      (1400, null, 1600),
      (1599, null, 1600),
      (1600, timed[2], 2000),
      (2000, null, null),
    ]) {
      expect(segmentAt(timed, _ms(at)), segment, reason: '$at ms');
      expect(
        nextChangeAfter(timed, _ms(at)),
        next == null ? null : _ms(next),
        reason: '$at ms',
      );
    }
  });

  test('an ayah without segments gives nothing', () {
    expect(segmentAt(const [], Duration.zero), isNull);
    expect(nextChangeAfter(const [], Duration.zero), isNull);
  });

  test('a range holds its words, and equals a range of the same words', () {
    final ayah = QuranAddress('hafs', 2, 1);
    final range = SpokenRange(ayah: ayah, firstWord: 2, lastWord: 3);
    expect(
      [for (var n = 1; n <= 4; n++) range.contains(n)],
      [false, true, true, false],
    );
    expect(range, SpokenRange(ayah: ayah, firstWord: 2, lastWord: 3));
    expect(range, isNot(SpokenRange(ayah: ayah, firstWord: 2, lastWord: 4)));
  });
}
