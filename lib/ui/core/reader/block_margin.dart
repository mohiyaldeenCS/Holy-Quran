import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';

import 'package:holyquran/domain/models/category.dart';
import 'package:holyquran/domain/models/quran_address.dart';
import 'package:holyquran/l10n/app_localizations.dart';
import 'package:holyquran/ui/core/metrics/reader_screen_metrics.dart';
import 'package:holyquran/ui/core/widgets/bookmark_ribbon.dart';

import 'block_layout.dart';
import 'end_marks.dart';
import 'margin_mark.dart';
import 'note_mark.dart';
import 'reader_block.dart';
import 'ribbon_category.dart';

/// What a block shows besides its text (`RD-02`, `RD-15`, `UD-05`): the
/// margin marks of each row of [BlockLayout.marginRows], from the start edge
/// of the text column, in the rows the plan left for them above the line
/// their ayah begins in, so that they never cover the text (D-181, D-183);
/// and a [BookmarkRibbon] at the end side beside the first line of each
/// bookmarked ayah that begins in the block, with a [NoteMark] under it for an
/// ayah that has a note (D-250, 4); [endMarks] says where and which are drawn:
/// one column per line, no mark moved (D-287). A mark that is not drawn keeps
/// its semantics.
///
/// It takes no part in taps. A screen reader reads a mark before the ayah it
/// belongs to, and a ribbon and a note mark after it.
final class BlockMargin extends StatelessWidget {
  const BlockMargin({
    required this.layout,
    this.bookmarks = const {},
    this.notes = const {},
    super.key,
  });

  final BlockLayout layout;

  /// The category of each bookmarked ayah, by address; null where it is not
  /// known.
  final Map<QuranAddress, BuiltinCategory?> bookmarks;

  /// The ayat that have a note.
  final Set<QuranAddress> notes;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final text = layout.plan.text;
    final firstLine = layout.block.firstLine;
    bool inSurah(QuranAddress a) =>
        a.riwaya == text.riwaya && a.surah == text.surah;
    final spots = endMarks(
      layout.plan,
      ribbons: {for (final a in bookmarks.keys.where(inSurah)) a.ayah},
      notes: {for (final a in notes.where(inSurah)) a.ayah},
    );
    return IgnorePointer(
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          for (final (marks, row) in layout.marginRows)
            PositionedDirectional(
              start: 0,
              top: row.top,
              height: row.height,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: ReaderScreenMetrics.marginRowGap,
                children: [
                  for (final mark in marks)
                    Semantics(
                      container: true,
                      sortKey: OrdinalSortKey(readingOrder(mark.ayah) - 2),
                      child: MarginMarkView(mark),
                    ),
                ],
              ),
            ),
          for (final MapEntry(key: ayah, value: spot) in spots.entries)
            if (_beginsHere(ayah, firstLine))
              ..._column(l10n, text.addressOf(ayah), spot),
        ],
      ),
    );
  }

  /// The ribbon and the note mark of [address], each in the end margin, where
  /// [spot] puts it and drawn or not as it says.
  List<Widget> _column(
    AppLocalizations l10n,
    QuranAddress address,
    EndMarkSpot spot,
  ) {
    final ayah = address.ayah;
    final blockTop = layout.plan.blockTop(layout.index);
    Widget mark(double top, bool drawn, Widget child) => PositionedDirectional(
      end: -ReaderScreenMetrics.ribbonOutset,
      top: top - blockTop,
      child: SizedBox(
        width: BookmarkRibbon.size.width,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Visibility(
              visible: drawn,
              maintainSize: true,
              maintainAnimation: true,
              maintainState: true,
              maintainSemantics: true,
              child: child,
            ),
          ],
        ),
      ),
    );
    final category = bookmarks[address];
    return [
      if (bookmarks.containsKey(address))
        mark(
          spot.ribbonTop,
          spot.ribbonDrawn,
          Semantics(
            container: true,
            sortKey: OrdinalSortKey(readingOrder(ayah) + 2),
            child: BookmarkRibbon(
              shape: category == null ? null : ribbonShapeOf(category),
              label: l10n.ayahRowBookmark,
              category: category == null
                  ? null
                  : ribbonCategoryName(l10n, category),
            ),
          ),
        ),
      if (notes.contains(address))
        mark(
          spot.noteTop,
          spot.noteDrawn,
          Semantics(
            container: true,
            sortKey: OrdinalSortKey(readingOrder(ayah) + 2.5),
            child: const NoteMark(),
          ),
        ),
    ];
  }

  bool _beginsHere(int ayah, int firstLine) {
    if (ayah < 1 || ayah > layout.plan.text.ayat.length) return false;
    if (layout.topOfAyah(ayah) == null) return false;
    final line = layout.plan.lineOfAyahText(ayah) - firstLine;
    return line >= 0 && line < layout.lineCount;
  }
}
