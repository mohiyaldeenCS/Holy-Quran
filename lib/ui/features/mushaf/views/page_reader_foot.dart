import 'package:flutter/widgets.dart';
import 'package:holyquran/l10n/app_localizations.dart';
import 'package:holyquran/ui/core/metrics/reader_screen_metrics.dart';
import 'package:holyquran/ui/core/reader/page_mark.dart';
import 'package:holyquran/ui/core/widgets/ayah_toolbar.dart';
import 'package:holyquran/ui/core/widgets/small_button.dart';
import 'package:holyquran/ui/features/mushaf/view_models/page_reader_view_model.dart';
import 'package:holyquran/ui/features/mushaf/views/selected_ayah_toolbar.dart';

/// The foot of the page in the page reader (D-292): the band under the page,
/// always there, that shows one thing at a time. While an ayah is selected it
/// is that ayah's toolbar (D-262); else «عُد إلى موضع التلاوة» while a
/// recitation runs that the reader does not follow (`SY-03`); else the page
/// number.
///
/// Its height never changes with what it shows, so that nothing moves the
/// page: all three are laid out, at the tallest of them at the text scale in
/// use, and only the one shown is painted, takes taps and is read by a
/// screen reader. In distraction-free mode (`RD-09`) it keeps its height and
/// shows only a selected ayah's toolbar. A toolbar taller than the band, with
/// its failure notice, rises from the band's bottom over the page's foot
/// while it is shown.
///
/// In a short window (D-295) the player bar stands in the band too, as a
/// [player] of its own padding, and is the fourth thing it can hold: after
/// the toolbar and the way back, before the page number. The band is then as
/// tall as the tallest of them; the bar is laid out always and shown only
/// while it holds the band.
class PageReaderFoot extends StatelessWidget {
  const PageReaderFoot({required this.viewModel, this.player, super.key});

  final PageReaderViewModel viewModel;

  /// The player bar, with its own padding, for a window where it stands in
  /// the band; null where it stands under it.
  final Widget? player;

  // What the band shows, by the order in which they take it.
  _Holder get _holder {
    if (viewModel.selectedAyah != null) return _Holder.toolbar;
    if (viewModel.distractionFree) return _Holder.none;
    if (viewModel.showReturn) return _Holder.way;
    if (player != null && viewModel.showPlayerBar) return _Holder.player;
    return _Holder.mark;
  }

  @override
  Widget build(BuildContext context) {
    final selected = viewModel.selectedAyah;
    final holder = _holder;
    final player = this.player;
    return Stack(
      key: const ValueKey('foot'),
      // The band's width is the column's, for what it holds and for the
      // toolbar that spans it.
      fit: StackFit.passthrough,
      alignment: Alignment.bottomCenter,
      clipBehavior: Clip.none,
      children: [
        Padding(
          padding: ReaderScreenMetrics.pageFootPadding,
          child: Stack(
            alignment: Alignment.bottomCenter,
            clipBehavior: Clip.none,
            children: [
              const SizedBox(height: AyahToolbar.height),
              Visibility(
                visible: holder == _Holder.mark,
                maintainSize: true,
                maintainAnimation: true,
                maintainState: true,
                child: PageMark(page: viewModel.page),
              ),
              Visibility(
                visible: holder == _Holder.way,
                maintainSize: true,
                maintainAnimation: true,
                maintainState: true,
                child: SmallButton(
                  label: AppLocalizations.of(context).returnToRecitation,
                  onPressed: viewModel.follow.resume,
                ),
              ),
              if (selected != null)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: Center(
                    heightFactor: 1,
                    child: SelectedAyahToolbar(
                      tools: viewModel.tools,
                      bookmarks: viewModel.bookmarks,
                      ayah: selected,
                    ),
                  ),
                ),
            ],
          ),
        ),
        if (player != null)
          Visibility(
            key: const ValueKey('player'),
            visible: holder == _Holder.player,
            maintainSize: true,
            maintainAnimation: true,
            maintainState: true,
            child: player,
          ),
      ],
    );
  }
}

enum _Holder { toolbar, way, player, mark, none }
