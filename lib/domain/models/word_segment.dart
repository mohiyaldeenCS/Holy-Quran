/// The words [firstWord] to [lastWord] of an ayah, both included and numbered
/// from 1 as the text pack's `word` table numbers them, are spoken between
/// [start] and [end], measured from the start of the ayah's audio file. It
/// holds no text.
final class WordSegment {
  WordSegment({
    required this.firstWord,
    required this.lastWord,
    required this.start,
    required this.end,
  }) : assert(1 <= firstWord && firstWord <= lastWord),
       assert(!start.isNegative && start < end);

  final int firstWord;
  final int lastWord;
  final Duration start;
  final Duration end;

  @override
  bool operator ==(Object other) =>
      other is WordSegment &&
      other.firstWord == firstWord &&
      other.lastWord == lastWord &&
      other.start == start &&
      other.end == end;

  @override
  int get hashCode => Object.hash(firstWord, lastWord, start, end);

  @override
  String toString() => 'WordSegment($firstWord-$lastWord, $start-$end)';
}
