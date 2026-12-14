import 'package:holyquran/domain/models/pack_text.dart';
import 'package:holyquran/domain/models/quran_address.dart';
import 'package:holyquran/domain/models/search_match.dart';

/// What one tafsir result card shows (`TF-07`): the passage as the book
/// stores it, where the query matched in it (offsets into [text]), the
/// surah's number and name, and the book's title and version. Nothing of the text is changed or cut.
///
/// A passage on a surah as a whole (D-184) has no [firstAyah]; [ayah] is
/// then the first ayah of the surah, where the passage is read.
final class TafsirSearchCard {
  TafsirSearchCard({
    required this.ayah,
    required this.bookId,
    required this.bookVersion,
    required this.surahNumber,
    required this.firstAyah,
    required this.lastAyah,
    required this.surahName,
    required this.bookTitle,
    required this.text,
    required List<SearchMatch> matches,
  }) : matches = List.unmodifiable(matches);

  /// The ayah the card leads to: the first the passage explains.
  final QuranAddress ayah;

  /// The id and version of the book's pack, for the source badge (`TF-05`).
  final String bookId;
  final int bookVersion;

  final int surahNumber;

  /// The ayah numbers the passage explains; both null for a passage on a
  /// surah as a whole.
  final int? firstAyah;
  final int? lastAyah;

  /// Null when the pack of the Quran has no name for the surah.
  final PackText? surahName;

  /// Null when the book's own facts could not be read.
  final PackText? bookTitle;
  final PackText text;
  final List<SearchMatch> matches;

  bool get surahLevel => firstAyah == null;
}
