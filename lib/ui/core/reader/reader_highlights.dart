import 'package:flutter/foundation.dart';

import 'package:holyquran/domain/models/quran_address.dart';
import 'package:holyquran/domain/models/spoken_range.dart';

/// What the reader highlights inside the text, by address
/// (`docs/DESIGN_SYSTEM.md`, "Highlights inside Quran text"). Painted behind
/// the glyphs; the text is never changed.
final class ReaderHighlights {
  const ReaderHighlights({
    this.selectedAyah,
    this.recitedAyah,
    this.spokenWords,
    this.searchMatches = const {},
  });

  static const none = ReaderHighlights();

  /// The ayah a long press selected: tinted, with a thin frame.
  final QuranAddress? selectedAyah;

  /// The ayah being recited: tinted, with its marker filled.
  final QuranAddress? recitedAyah;

  /// The words being spoken: a stronger tint with a 2 px underline, over the
  /// range as over one word.
  final SpokenRange? spokenWords;

  /// The words a search matched: a tint with an underline in `info`.
  final Set<QuranAddress> searchMatches;

  bool get isEmpty =>
      selectedAyah == null &&
      recitedAyah == null &&
      spokenWords == null &&
      searchMatches.isEmpty;

  @override
  bool operator ==(Object other) =>
      other is ReaderHighlights &&
      other.selectedAyah == selectedAyah &&
      other.recitedAyah == recitedAyah &&
      other.spokenWords == spokenWords &&
      setEquals(other.searchMatches, searchMatches);

  @override
  int get hashCode => Object.hash(
    selectedAyah,
    recitedAyah,
    spokenWords,
    Object.hashAllUnordered(searchMatches),
  );
}
