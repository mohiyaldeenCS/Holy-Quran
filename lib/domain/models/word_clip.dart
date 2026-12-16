import 'quran_address.dart';
import 'recitation.dart';
import 'word_segment.dart';

/// One word of an ayah as a recitation says it (`AU-20`, D-243 (7)): the
/// stretch [start] to [end] of the ayah's own file in [recitation]. It holds
/// no text.
final class WordClip {
  WordClip({
    required this.recitation,
    required this.word,
    required this.start,
    required this.end,
  }) {
    if (!word.isWord) {
      throw ArgumentError.value(word, 'word', 'is not a word address');
    }
    if (start.isNegative || end <= start) {
      throw ArgumentError('clip $start to $end');
    }
  }

  final Recitation recitation;

  /// The word's address, such as `hafs:2:255:3`.
  final QuranAddress word;

  /// Within the ayah's file, as the timing pack states them.
  final Duration start;
  final Duration end;

  /// The ayah whose file holds the clip.
  QuranAddress get ayah => word.ayahAddress;

  @override
  bool operator ==(Object other) =>
      other is WordClip &&
      other.recitation == recitation &&
      other.word == word &&
      other.start == start &&
      other.end == end;

  @override
  int get hashCode => Object.hash(recitation, word, start, end);

  @override
  String toString() => 'WordClip(${recitation.id}, $word, $start-$end)';
}

/// The segment that is [number]'s alone (`first_word` = `last_word`), or null
/// when the ayah has none for it: the word is merged with others in one
/// segment (D-221 (1)), the ayah's word timing was dropped (D-221 (2)) or the
/// timing has no row for it. [segments] are in word order.
WordSegment? ownSegmentOf(List<WordSegment> segments, int number) {
  for (final segment in segments) {
    if (segment.firstWord == number && segment.lastWord == number) {
      return segment;
    }
  }
  return null;
}
