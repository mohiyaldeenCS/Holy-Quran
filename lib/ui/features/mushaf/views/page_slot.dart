import 'package:flutter/widgets.dart';
import 'package:holyquran/l10n/app_localizations.dart';
import 'package:holyquran/ui/core/l10n/arabic_digits.dart';
import 'package:holyquran/ui/core/theme/theme_context.dart';
import 'package:holyquran/ui/features/mushaf/painting/page_painter.dart';
import 'package:holyquran/ui/features/mushaf/painting/page_pictures.dart';
import 'package:holyquran/ui/features/mushaf/view_models/page_reader_view_model.dart';
import 'package:holyquran/ui/features/mushaf/views/pages_pack_alert.dart';

/// One page of the deck: the drawing on the theme's ground, scaled to fit
/// with the page's proportions, in the reading theme's own `quran-ink` and
/// `ground` (D-263), or what stands in its place: nothing while it loads, the
/// integrity alert when its part failed or its drawing cannot be painted.
/// The other pages are not affected by one that fails.
class PageSlot extends StatelessWidget {
  const PageSlot({
    required this.viewModel,
    required this.pictures,
    required this.page,
    super.key,
  });

  final PageReaderViewModel viewModel;
  final PagePictures pictures;
  final int page;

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
            child: Center(
              child: AspectRatio(
                aspectRatio: size.width / size.height,
                child: RepaintBoundary(
                  child: CustomPaint(
                    painter: PagePainter(picture: picture, pageSize: size),
                  ),
                ),
              ),
            ),
          ),
        );
      }
    }
    return const PagesPackAlert();
  }
}
