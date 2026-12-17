import 'package:holyquran/data/repositories/mushaf_page_repository.dart';
import 'package:holyquran/data/repositories/reading_position_repository.dart';
import 'package:holyquran/domain/models/quran_address.dart';
import 'package:holyquran/utils/result.dart';

/// Saves where the page reader has been left (`RD-12`), as the surah reader
/// does: the first ayah of the page the user turned to, in the same
/// repository, so that the mushaf tab and the start at the last position
/// reopen at that page. A reader that was only opened saves nothing, unless
/// the user asked it to go somewhere (see [reached]).
final class PageReadingPosition {
  PageReadingPosition({required this._pages, required this._positions});

  final MushafPageRepository _pages;
  final ReadingPositionRepository _positions;
  int _turns = 0;

  /// The user went to [ayah], by a link, a search result, a bookmark or «اذهب
  /// إلى», and the reader opened at its page. It is saved as it is, as the
  /// surah reader saves the ayah it opened at; an ayah that is already the
  /// position is left alone.
  Future<void> reached(QuranAddress ayah) async {
    _turns++;
    final saved = ayah.ayahAddress;
    if (_positions.last != saved) await _positions.save(saved);
  }

  /// The user turned to [page]. Of several quick turns only the last is
  /// saved; a page with no measured ayat leaves the position as it was.
  Future<void> turned(int page) async {
    final turn = ++_turns;
    final spans = await _pages.spans(page);
    if (turn != _turns) return;
    if (spans case Ok(:final value) when value.isNotEmpty) {
      await _positions.save(value.first.address.ayahAddress);
    }
  }
}
