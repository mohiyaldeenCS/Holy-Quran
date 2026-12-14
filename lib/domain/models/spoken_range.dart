import 'quran_address.dart';
import 'word_segment.dart';

/// The words of the ayah at [ayah] the recitation speaks now (`SY-02`): the
/// words [firstWord] to [lastWord], both included and numbered from 1 as the
/// text pack's `word` table and [WordSpan.number] number them. It holds no
/// text.
final class SpokenRange {
  SpokenRange({
    required this.ayah,
    required this.firstWord,
    required this.lastWord,
  }) : assert(1 <= firstWord && firstWord <= lastWord);

  final QuranAddress ayah;
  final int firstWord;
  final int lastWord;

  /// Whether word [number] of [ayah] is spoken.
  bool contains(int number) => firstWord <= number && number <= lastWord;

  @override
  bool operator ==(Object other) =>
      other is SpokenRange &&
      other.ayah == ayah &&
      other.firstWord == firstWord &&
      other.lastWord == lastWord;

  @override
  int get hashCode => Object.hash(ayah, firstWord, lastWord);

  @override
  String toString() => 'SpokenRange($ayah, $firstWord-$lastWord)';
}

/// The segment of [segments], in word order, being spoken at [position] in
/// the ayah's file: the one with `start <= position < end` (D-221 (4)); null
/// between segments, before the first and from the end of the last.
WordSegment? segmentAt(List<WordSegment> segments, Duration position) {
  for (final segment in segments) {
    if (position < segment.start) return null;
    if (position < segment.end) return segment;
  }
  return null;
}

/// The first time after [position] at which [segmentAt] may answer
/// otherwise: the end of the segment spoken, else the start of the next one;
/// null when no segment starts or ends after [position].
Duration? nextChangeAfter(List<WordSegment> segments, Duration position) {
  for (final segment in segments) {
    if (position < segment.start) return segment.start;
    if (position < segment.end) return segment.end;
  }
  return null;
}
