import 'dart:math' as math;

import 'package:flutter/painting.dart';

import 'package:holyquran/ui/core/metrics/reader_metrics.dart';
import 'package:holyquran/ui/core/theme/tokens.g.dart';
import 'package:holyquran/ui/core/widgets/ayah_toolbar.dart';
import 'package:holyquran/ui/core/widgets/reader_player_bar.dart';

/// Surah-mode reader screen metrics the boards draw that are not tokens
/// (docs/DESIGN_SYSTEM.md, "Metrics that are not tokens"). The text column's
/// sides and gaps are [ReaderMetrics]'.
abstract final class ReaderScreenMetrics {
  /// The position bar's row, `padding: 28px 24px 0` (`Screens.dc.html`, the
  /// surah-mode reader).
  static const EdgeInsetsDirectional barPadding =
      EdgeInsetsDirectional.fromSTEB(
        AppSpacing.space5,
        28,
        AppSpacing.space5,
        0,
      );

  /// The mode switch's row under the position bar (`RD-04`). The boards draw
  /// no mode switch: its sides are the bar's (`Screens.dc.html`, the surah-mode
  /// reader, `padding: 28px 24px 0`) and its gap above is `space-2` (lead's
  /// choice, D-279).
  static const EdgeInsetsDirectional modeSwitchPadding =
      EdgeInsetsDirectional.fromSTEB(
        AppSpacing.space5,
        AppSpacing.space2,
        AppSpacing.space5,
        0,
      );

  /// The text column's top, `padding: 18px 28px 0` (`Screens.dc.html`, the
  /// surah-mode reader); its sides are [ReaderMetrics.textInset].
  static const double columnTop = 18;

  /// Below the footer page number, `padding-bottom: 10px` (`Screens.dc.html`
  /// l.87, the surah-mode reader).
  static const EdgeInsetsDirectional footerPadding = EdgeInsetsDirectional.only(
    bottom: 10,
  );

  /// The page reader's foot band, under the page (D-292): sides `space-3`,
  /// top `space-2`, and below it `padding-bottom: 10px`, the footer's
  /// (`Screens.dc.html` l.87). The boards draw no page-mode reader: the sides
  /// and top are readings from the tokens, as the toolbar's room is
  /// ([toolbarPadding]).
  static const EdgeInsetsDirectional pageFootPadding =
      EdgeInsetsDirectional.fromSTEB(
        AppSpacing.space3,
        AppSpacing.space2,
        AppSpacing.space3,
        10,
      );

  /// A surah's header and its text, each inset by the column's sides and
  /// followed by the gap between the column's parts (`Screens.dc.html`,
  /// `gap: 22px`); the gap after the text, before the next surah's header,
  /// is a reading, as the board draws one surah.
  static const EdgeInsetsDirectional blockPadding =
      EdgeInsetsDirectional.fromSTEB(
        ReaderMetrics.textInset,
        0,
        ReaderMetrics.textInset,
        ReaderMetrics.sectionGap,
      );

  /// How many screens of text must lie ahead before the next surah is
  /// appended: an engineering margin, not a drawn value.
  static const double preloadViewports = 2;

  /// Below a row of margin marks, above the line it belongs to (D-181), and
  /// between marks that share the row: `space-3`, the nearest spacing token
  /// not under the `gap: 10px` the board draws between the text and «سجدة»
  /// (`Mushaf.dc.html` l.79, «موضع السجدة»).
  static const double marginRowGap = AppSpacing.space3;

  /// How far the bookmark ribbon's end edge lies beyond the text column's:
  /// the screen's edge (`Mushaf.dc.html`, «علامة مرجعية»: «شريط زمردي في
  /// الهامش»).
  static const double ribbonOutset = ReaderMetrics.textInset;

  /// Between the bookmark ribbon and the note mark when an ayah has both,
  /// the mark standing under the ribbon in the same margin (D-250, 4), and
  /// before the next line's lead mark (D-287): `space-1`, the token the
  /// board's own `gap: 4px` in `.qk-result` and its kin is. The Mushaf board
  /// draws no note mark.
  static const double noteMarkGap = AppSpacing.space1;

  /// Where the ayah toolbar floats over the text in surah mode: `space-3`
  /// from the edges of the reading area. The boards draw no toolbar (PRD §7.6
  /// names it described, not drawn), so this is a reading from the tokens.
  static const EdgeInsets toolbarPadding = EdgeInsets.all(AppSpacing.space3);

  /// How far down the screen the surah that a pinch anchors in is taken to
  /// be: the middle, as the fingers of a pinch usually are. An engineering
  /// choice, not a drawn value.
  static const double pinchFocus = 0.5;

  /// The least share of the height under the page reader's header that the
  /// page box keeps: the foot band and the player bar at the system text
  /// scale are held to the rest, by capping their text scale (D-293). The
  /// header itself is held to this share of the reader's column the same way,
  /// and to what leaves the foot room (D-299), so that it never leaves the
  /// page none. An engineering choice, not a drawn value.
  static const double pageBoxMinShare = 0.5;

  /// The height of the page reader's foot at text scale 1 (D-299): the foot
  /// band, the height of the tallest thing it holds, the ayah toolbar, within
  /// its padding, and, with a [playerBar], the player bar within its own.
  static double pageFootHeight({required bool playerBar}) =>
      pageFootPadding.vertical +
      AyahToolbar.height +
      (playerBar ? playerBarPadding.vertical + ReaderPlayerBar.minHeight : 0);

  /// What the page reader's header may take above its height at text scale 1
  /// in a [column] (D-299): [pageBoxMinShare] of it away, and never so much
  /// that twice the foot at scale 1 does not fit under it, so that the page
  /// box keeps half the stage whenever it can. Negative where the foot alone
  /// is more than half the column: the header then stays at 1.
  static double pageHeaderBudget(double column, {required bool playerBar}) =>
      _headerBudget(column, pageFootHeight(playerBar: playerBar));

  /// The height of the surah reader's foot at text scale 1 (D-299): the page
  /// number's line within its padding, and, with a [playerBar], the player
  /// bar within its own. The player bar is counted with the number although
  /// a short window shows it in the number's place (D-298): the larger foot
  /// is the safe one.
  static double surahFootHeight({required bool playerBar}) =>
      footerPadding.vertical +
      AppTextStyles.secondary.fontSize! * AppTextStyles.secondary.height! +
      (playerBar ? playerBarPadding.vertical + ReaderPlayerBar.minHeight : 0);

  /// What the surah reader's header may take above its height at text scale
  /// 1 in a [column] (D-299), as [pageHeaderBudget] does for the page reader,
  /// with the surah reader's foot.
  static double surahHeaderBudget(double column, {required bool playerBar}) =>
      _headerBudget(column, surahFootHeight(playerBar: playerBar));

  static double _headerBudget(double column, double foot) =>
      math.min(column * (1 - pageBoxMinShare), column - 2 * foot);

  /// The height of the window, under the status bar, below which the page
  /// reader is short (D-295): 538 = header 132 + tab bar 92 + 2 × (foot band
  /// 69 + padded player bar 88), at text scale 1 and with no insets. Under
  /// it the page box cannot keep its half with the tab bar and the player
  /// bar under the foot, so the tab bar is held hidden and the player bar
  /// stands in the foot band. An engineering value, not a drawn one.
  static const double pageShortHeight = 538;

  /// The distance between two steps of the ladder of text scale factors the
  /// cap is found on: 1, then steps of this, up to the system factor as the
  /// top step (D-297). An engineering choice, not a drawn value.
  static const double scaleFitRung = 0.05;

  /// How far above a cap a step of that ladder may stand and still count as at
  /// most the cap: steps are sums of a rung with no exact binary form, so 1.15
  /// is stored as 1.1500000000000001 (D-297). An engineering value, not a
  /// drawn one.
  static const double scaleFitStepTolerance = 1e-9;

  /// The player bar under the reader, `margin: 0 16px 20px`
  /// (`Screens.dc.html` l.88, the paper reader with tajweed colours, the bar
  /// `height: 68px`).
  static const EdgeInsetsDirectional playerBarPadding =
      EdgeInsetsDirectional.fromSTEB(16, 0, 16, 20);

  /// How far down the viewport the ayah being recited is put when following
  /// scrolls to it: a quarter, so that the lines just recited stay above it.
  /// An engineering choice, not a drawn value.
  static const double followLead = 0.25;

  /// How many scrolls one ask to follow may take: the scroll's extent can
  /// fall short of the ayah until the blocks above it are laid out, and at
  /// the end of the surahs shown until the next is appended, so a far ayah is
  /// reached in steps. A bound that keeps the loop finite, not a drawn
  /// value.
  static const int followSteps = 8;

  /// The message of a reader with no verified pack, inset as a screen's
  /// body (`Search.dc.html`, «خطة الحفظ» body: `padding: 0 20px`).
  static const EdgeInsetsDirectional messagePadding =
      EdgeInsetsDirectional.symmetric(horizontal: 20);

  /// `.qk-sheet`: `padding: var(--space-3) 22px 22px`.
  static const EdgeInsetsDirectional sheetPadding =
      EdgeInsetsDirectional.fromSTEB(22, AppSpacing.space3, 22, 22);

  /// `.qk-sheet`: `border-radius: var(--radius-sheet) var(--radius-sheet) 0 0`.
  static const BorderRadius sheetRadius = BorderRadius.vertical(
    top: Radius.circular(AppRadius.radiusSheet),
  );

  /// `.qk-sheet`: `gap: var(--space-4)`.
  static const double sheetGap = AppSpacing.space4;

  /// `.qk-sheet-handle`: `width: 44px; height: 5px`.
  static const Size handleSize = Size(44, 5);

  /// `.qk-sheet-handle`: `border-radius: 3px`.
  static const BorderRadius handleRadius = BorderRadius.all(Radius.circular(3));
}
