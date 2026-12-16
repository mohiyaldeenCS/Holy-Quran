import 'dart:math' as math;

import 'package:holyquran/ui/core/metrics/reader_screen_metrics.dart';
import 'package:holyquran/ui/core/widgets/bookmark_ribbon.dart';

import 'note_mark.dart';
import 'surah_layout.dart';

/// Where the marks on the end side of a surah's text stand (`UD-05`, D-250,
/// 4): for each ayah with a bookmark ribbon, a note mark or both, the top of
/// the column its marks make, in the surah's sliver.
///
/// A ribbon is centred on the first line of its ayah and a note mark under
/// it, or centred there when the ayah has no ribbon, so the ribbon stands
/// where it does with or without a note. Marks are taller than the lines at
/// the smaller text steps, so a column that would meet the one before it is
/// moved down until a [ReaderScreenMetrics.noteMarkGap] lies between them: no
/// two marks overlap at any step. Sizes, colours and the distance from the
/// text are the marks' own.
///
/// Only ayat up to [lastLine] are placed, as a column depends on the ones
/// before it alone.
Map<int, double> endMarkTops(
  SurahLayout plan, {
  required Set<int> ribbons,
  required Set<int> notes,
  required int lastLine,
}) {
  final ayat =
      {
          ...ribbons,
          ...notes,
        }.where((ayah) => ayah >= 1 && ayah <= plan.text.ayat.length).toList()
        ..sort();
  final tops = <int, double>{};
  var free = double.negativeInfinity;
  for (final ayah in ayat) {
    final line = plan.lineOfAyahText(ayah);
    if (line > lastLine) break;
    final ribbon = ribbons.contains(ayah);
    final note = notes.contains(ayah);
    final lead = ribbon ? BookmarkRibbon.size.height : NoteMark.size.height;
    final top = math.max(
      plan.lineTop(line) + (plan.lineHeight - lead) / 2,
      free,
    );
    tops[ayah] = top;
    free =
        top +
        (ribbon && note
            ? BookmarkRibbon.size.height +
                  ReaderScreenMetrics.noteMarkGap +
                  NoteMark.size.height
            : lead) +
        ReaderScreenMetrics.noteMarkGap;
  }
  return tops;
}
