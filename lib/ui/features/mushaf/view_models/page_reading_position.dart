import 'package:holyquran/data/repositories/mushaf_page_repository.dart';
import 'package:holyquran/data/repositories/reading_position_repository.dart';
import 'package:holyquran/utils/result.dart';

/// Saves where the page reader has been left (`RD-12`), as the surah reader
/// does: the first ayah of the page the user turned to, in the same
/// repository, so that the mushaf tab and the start at the last position
/// reopen at that page. A reader that was only opened saves nothing.
final class PageReadingPosition {
  PageReadingPosition({
    required MushafPageRepository pages,
    required ReadingPositionRepository positions,
  }) : _pages = pages,
       _positions = positions;

  final MushafPageRepository _pages;
  final ReadingPositionRepository _positions;
  int _turns = 0;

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
