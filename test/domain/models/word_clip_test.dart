import 'package:flutter_test/flutter_test.dart';

import 'package:holyquran/domain/models/quran_address.dart';
import 'package:holyquran/domain/models/recitation.dart';
import 'package:holyquran/domain/models/word_clip.dart';
import 'package:holyquran/domain/models/word_segment.dart';

WordSegment _segment(int first, int last, int startMs, int endMs) =>
    WordSegment(
      firstWord: first,
      lastWord: last,
      start: Duration(milliseconds: startMs),
      end: Duration(milliseconds: endMs),
    );

final _recitation = Recitation(
  id: 'synthetic-listed',
  reciter: 'Reciter A',
  riwaya: 'x',
  style: 'Style A',
  unit: RecitationUnit.ayah,
  hasWordTiming: true,
  rightsComplete: true,
);

void main() {
  group('ownSegmentOf', () {
    // Words 3 and 4 share one segment, as joined words do (D-221 (1)).
    final segments = [
      _segment(1, 1, 0, 400),
      _segment(2, 2, 400, 900),
      _segment(3, 4, 950, 1500),
      _segment(5, 5, 1500, 2100),
    ];

    test('finds the segment that is the word\'s alone', () {
      expect(ownSegmentOf(segments, 1), segments[0]);
      expect(ownSegmentOf(segments, 5), segments[3]);
    });

    test('finds none for a word merged with another', () {
      expect(ownSegmentOf(segments, 3), isNull);
      expect(ownSegmentOf(segments, 4), isNull);
    });

    test('finds none for a word without a segment, or without timing', () {
      expect(ownSegmentOf(segments, 6), isNull);
      expect(ownSegmentOf(const [], 1), isNull);
    });
  });

  group('WordClip', () {
    test('names the ayah whose file holds it', () {
      final clip = WordClip(
        recitation: _recitation,
        word: QuranAddress('x', 2, 5, 3),
        start: const Duration(milliseconds: 100),
        end: const Duration(milliseconds: 600),
      );

      expect(clip.ayah, QuranAddress('x', 2, 5));
    });

    test('refuses an ayah address, and an empty or negative stretch', () {
      Duration ms(int n) => Duration(milliseconds: n);
      expect(
        () => WordClip(
          recitation: _recitation,
          word: QuranAddress('x', 2, 5),
          start: ms(0),
          end: ms(5),
        ),
        throwsArgumentError,
      );
      for (final (start, end) in [(5, 5), (6, 5), (-1, 5)]) {
        expect(
          () => WordClip(
            recitation: _recitation,
            word: QuranAddress('x', 2, 5, 1),
            start: ms(start),
            end: ms(end),
          ),
          throwsArgumentError,
        );
      }
    });
  });
}
