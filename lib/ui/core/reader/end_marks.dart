import 'package:holyquran/ui/core/metrics/reader_screen_metrics.dart';
import 'package:holyquran/ui/core/widgets/bookmark_ribbon.dart';

import 'note_mark.dart';
import 'surah_layout.dart';

/// Where the marks of one ayah stand on the end side of a surah's text, and
/// which of them are drawn (`UD-05`, D-287).
///
/// A mark that is not drawn keeps its place so that it keeps its semantics
/// node, sized as the mark and centred on the ayah's first line.
final class EndMarkSpot {
  const EndMarkSpot({
    required this.ribbonTop,
    required this.noteTop,
    required this.ribbonDrawn,
    required this.noteDrawn,
  });

  /// The top of the bookmark ribbon in the surah's sliver: always centred on
  /// the ayah's first line.
  final double ribbonTop;

  /// The top of the note mark: a [ReaderScreenMetrics.noteMarkGap] under the
  /// ribbon when both are drawn, otherwise centred on the first line.
  final double noteTop;

  final bool ribbonDrawn;
  final bool noteDrawn;
}

/// The marks of the ayat of a surah that have a bookmark ribbon, a note mark
/// or both, by ayah (`UD-05`, D-287, amending D-250, 4).
///
/// The end side holds one column of marks per line, and no mark is moved: of
/// the ayat that begin on a line, the first with a bookmark has its ribbon
/// drawn there, else the first with a note has its note mark, centred on the
/// line. Under a ribbon, the same ayah's note mark is drawn a
/// [ReaderScreenMetrics.noteMarkGap] below it only when it ends, with that
/// gap, at or above the top of the next line's lead mark, and at or above the
/// bottom of the surah's last line. Every other mark is not drawn. So a mark
/// lies at most `lineHeight / 2 + 48` below the top of its line, and never
/// beside another line's lead mark.
///
/// Reads the plan across blocks, so the result is the same whichever block
/// asks.
Map<int, EndMarkSpot> endMarks(
  SurahLayout plan, {
  required Set<int> ribbons,
  required Set<int> notes,
}) {
  final ayat =
      {
          ...ribbons,
          ...notes,
        }.where((ayah) => ayah >= 1 && ayah <= plan.text.ayat.length).toList()
        ..sort();
  final byLine = <int, List<int>>{};
  for (final ayah in ayat) {
    (byLine[plan.lineOfAyahText(ayah)] ??= []).add(ayah);
  }
  final leads = <int, int>{
    for (final MapEntry(:key, :value) in byLine.entries)
      key: value.firstWhere(ribbons.contains, orElse: () => value.first),
  };

  double centred(int line, double height) =>
      plan.lineTop(line) + (plan.lineHeight - height) / 2;
  double leadTop(int line) => centred(
    line,
    ribbons.contains(leads[line])
        ? BookmarkRibbon.size.height
        : NoteMark.size.height,
  );

  final surahEnd = plan.lineBottom(plan.lines.length - 1);
  final spots = <int, EndMarkSpot>{};
  for (final ayah in ayat) {
    final line = plan.lineOfAyahText(ayah);
    final lead = leads[line] == ayah;
    final ribbon = ribbons.contains(ayah);
    final note = notes.contains(ayah);
    final ribbonTop = centred(line, BookmarkRibbon.size.height);
    var noteTop = centred(line, NoteMark.size.height);
    var noteDrawn = lead && !ribbon;
    if (lead && ribbon && note) {
      final below =
          ribbonTop +
          BookmarkRibbon.size.height +
          ReaderScreenMetrics.noteMarkGap;
      final bottom = below + NoteMark.size.height;
      final room =
          bottom + ReaderScreenMetrics.noteMarkGap <=
              (leads.containsKey(line + 1)
                  ? leadTop(line + 1)
                  : double.infinity) &&
          bottom <= surahEnd;
      if (room) {
        noteTop = below;
        noteDrawn = true;
      }
    }
    spots[ayah] = EndMarkSpot(
      ribbonTop: ribbonTop,
      noteTop: noteTop,
      ribbonDrawn: lead && ribbon,
      noteDrawn: noteDrawn,
    );
  }
  return spots;
}
