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
class PageReaderFoot extends StatelessWidget {
  const PageReaderFoot({required this.viewModel, super.key});

  final PageReaderViewModel viewModel;

  @override
  Widget build(BuildContext context) {
    final selected = viewModel.selectedAyah;
    final free = viewModel.distractionFree;
    final showReturn = selected == null && !free && viewModel.showReturn;
    final showMark = selected == null && !free && !showReturn;
    return Padding(
      key: const ValueKey('foot'),
      padding: ReaderScreenMetrics.pageFootPadding,
      child: Stack(
        alignment: Alignment.bottomCenter,
        clipBehavior: Clip.none,
        children: [
          const SizedBox(height: AyahToolbar.height),
          Visibility(
            visible: showMark,
            maintainSize: true,
            maintainAnimation: true,
            maintainState: true,
            child: PageMark(page: viewModel.page),
          ),
          Visibility(
            visible: showReturn,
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
    );
  }
}
