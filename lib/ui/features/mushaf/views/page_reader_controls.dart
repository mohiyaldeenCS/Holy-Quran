import 'package:flutter/widgets.dart';
import 'package:holyquran/l10n/app_localizations.dart';
import 'package:holyquran/ui/core/metrics/reader_screen_metrics.dart';
import 'package:holyquran/ui/core/theme/tokens.g.dart';
import 'package:holyquran/ui/core/widgets/small_button.dart';
import 'package:holyquran/ui/features/mushaf/view_models/page_reader_view_model.dart';
import 'package:holyquran/ui/features/mushaf/views/selected_ayah_toolbar.dart';

/// What stands at the foot of the page reader, under the page: «عُد إلى موضع
/// التلاوة» while a recitation runs that the reader no longer follows
/// (`SY-03`), above the selected ayah's toolbar. They take room from the page
/// rather than float over it, which would hide the page's lower frame and
/// its printed number. «عُد إلى موضع التلاوة» is interface, so
/// distraction-free mode hides it with the rest (`RD-09`).
class PageReaderControls extends StatelessWidget {
  const PageReaderControls({required this.viewModel, super.key});

  final PageReaderViewModel viewModel;

  @override
  Widget build(BuildContext context) {
    final showReturn = viewModel.showReturn && !viewModel.distractionFree;
    final selected = viewModel.selectedAyah;
    if (!showReturn && selected == null) return const SizedBox.shrink();
    return Padding(
      padding: ReaderScreenMetrics.toolbarPadding,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: AppSpacing.space3,
        children: [
          if (showReturn)
            SmallButton(
              label: AppLocalizations.of(context).returnToRecitation,
              onPressed: viewModel.follow.resume,
            ),
          if (selected != null)
            SelectedAyahToolbar(
              tools: viewModel.tools,
              bookmarks: viewModel.bookmarks,
              ayah: selected,
            ),
        ],
      ),
    );
  }
}
