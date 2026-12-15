import 'package:flutter/widgets.dart';
import 'package:holyquran/l10n/app_localizations.dart';
import 'package:holyquran/ui/core/l10n/arabic_digits.dart';
import 'package:holyquran/ui/core/pages/page_pictures.dart';
import 'package:holyquran/ui/core/pages/zoomable_page.dart';
import 'package:holyquran/ui/core/theme/theme_context.dart';
import 'package:holyquran/ui/features/mushaf/view_models/page_reader_view_model.dart';
import 'package:holyquran/ui/features/mushaf/views/pages_pack_alert.dart';

/// One page of the deck: the drawing on the theme's ground, fitted to the
/// slot and magnified by pinch (`RD-07`), in the reading theme's own
/// `quran-ink` and `ground` (D-263), or what stands in its place: nothing
/// while it loads, the integrity alert when its part failed or its drawing
/// cannot be painted. The other pages are not affected by one that fails.
class PageSlot extends StatelessWidget {
  const PageSlot({
    required this.viewModel,
    required this.pictures,
    required this.page,
    required this.onZoomChanged,
    required this.onTap,
    super.key,
  });

  final PageReaderViewModel viewModel;
  final PagePictures pictures;
  final int page;
  final ValueChanged<bool> onZoomChanged;

  /// A tap on the page, at a point of its own units, or off it.
  final ValueChanged<({int x, int y})?> onTap;

  @override
  Widget build(BuildContext context) {
    final size = viewModel.pageSize;
    final content = viewModel.contentOf(page);
    if (size == null || content is PageLoading) return const SizedBox.expand();
    if (content is PageDrawn) {
      final colors = context.colors;
      final picture = pictures.of(
        content.drawing,
        pageSize: size,
        ink: colors.quranInk,
        ground: colors.ground,
      );
      if (picture != null) {
        return Semantics(
          container: true,
          image: true,
          label: AppLocalizations.of(context).pageLabel(arabicDigits(page)),
          child: ExcludeSemantics(
            child: ZoomablePage(
              picture: picture,
              pageSize: size,
              active: viewModel.page == page,
              selection: viewModel.selectionOn(page),
              onZoomChanged: onZoomChanged,
              onTap: onTap,
            ),
          ),
        );
      }
    }
    return const PagesPackAlert();
  }
}
