import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';

import 'package:holyquran/domain/models/category.dart';
import 'package:holyquran/domain/models/quran_address.dart';
import 'package:holyquran/l10n/app_localizations.dart';
import 'package:holyquran/ui/core/metrics/reader_screen_metrics.dart';
import 'package:holyquran/ui/core/widgets/bookmark_ribbon.dart';

import 'block_layout.dart';
import 'margin_mark.dart';
import 'note_mark.dart';
import 'reader_block.dart';
import 'ribbon_category.dart';

/// What a block shows besides its text (`RD-02`, `RD-15`, `UD-05`): the
/// margin marks of each row of [BlockLayout.marginRows], from the start edge
/// of the text column, in the rows the plan left for them above the line
/// their ayah begins in, so that they never cover the text (D-181, D-183);
/// and a [BookmarkRibbon] at the end side beside the first line of each
/// bookmarked ayah that begins in the block, with a [NoteMark] after it, in
/// the same place, for an ayah that has a note (D-250, 4).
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
          for (final address in {...bookmarks.keys, ...notes})
            if (address.riwaya == text.riwaya &&
                address.surah == text.surah &&
                _beginsHere(address.ayah, firstLine))
              PositionedDirectional(
                end: -ReaderScreenMetrics.ribbonOutset,
                top:
                    layout.topOfAyah(address.ayah)! +
                    (layout.plan.lineHeight -
                            _heightOf(
                              ribbon: bookmarks.containsKey(address),
                              note: notes.contains(address),
                            )) /
                        2,
                child: SizedBox(
                  width: BookmarkRibbon.size.width,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    spacing: ReaderScreenMetrics.noteMarkGap,
                    children: [
                      if (bookmarks.containsKey(address))
                        Semantics(
                          container: true,
                          sortKey: OrdinalSortKey(
                            readingOrder(address.ayah) + 2,
                          ),
                          child: BookmarkRibbon(
                            shape: bookmarks[address] == null
                                ? null
                                : ribbonShapeOf(bookmarks[address]!),
                            label: l10n.ayahRowBookmark,
                            category: bookmarks[address] == null
                                ? null
                                : ribbonCategoryName(l10n, bookmarks[address]!),
                          ),
                        ),
                      if (notes.contains(address))
                        Semantics(
                          container: true,
                          sortKey: OrdinalSortKey(
                            readingOrder(address.ayah) + 2.5,
                          ),
                          child: const NoteMark(),
                        ),
                    ],
                  ),
                ),
              ),
        ],
      ),
    );
  }

  static double _heightOf({required bool ribbon, required bool note}) =>
      switch ((ribbon, note)) {
        (true, true) =>
          BookmarkRibbon.size.height +
              ReaderScreenMetrics.noteMarkGap +
              NoteMark.size.height,
        (true, false) => BookmarkRibbon.size.height,
        _ => NoteMark.size.height,
      };

  bool _beginsHere(int ayah, int firstLine) {
    if (ayah < 1 || ayah > layout.plan.text.ayat.length) return false;
    if (layout.topOfAyah(ayah) == null) return false;
    final line = layout.plan.lineOfAyahText(ayah) - firstLine;
    return line >= 0 && line < layout.lineCount;
  }
}
