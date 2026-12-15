import 'package:flutter/widgets.dart';
import 'package:holyquran/domain/models/ayah_span.dart';
import 'package:holyquran/l10n/app_localizations.dart';
import 'package:holyquran/ui/core/l10n/arabic_digits.dart';
import 'package:holyquran/ui/core/pages/page_ayah_semantics.dart';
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
///
/// A screen reader meets the page as its image, labelled with its number, and
/// on the page shown each of its ayat after it in the mushaf's order, as in
/// surah mode (`AX-01`, D-169); a tap on the page itself acts as a tap off
/// the ayat does.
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
        final active = viewModel.page == page;
        return Semantics(
          container: true,
          image: true,
          label: AppLocalizations.of(context).pageLabel(arabicDigits(page)),
          onTap: () => onTap(null),
          child: ZoomablePage(
            picture: picture,
            pageSize: size,
            active: active,
            selection: viewModel.selectionOn(page),
            recited: viewModel.recitedOn(page),
            ayat: active ? _ayat(context, content.spans) : const [],
            onZoomChanged: onZoomChanged,
            onTap: onTap,
          ),
        );
      }
    }
    return const PagesPackAlert();
  }

  // As the surah reader labels an ayah: its stored text where it is read,
  // and its number after it; the number alone while the text is not there.
  List<PageAyah> _ayat(BuildContext context, List<AyahSpan>? spans) {
    if (spans == null) return const [];
    final l10n = AppLocalizations.of(context);
    final ayat = <PageAyah>[];
    for (final span in spans) {
      ayat.add(
        PageAyah(
          key: span.address,
          span: span,
          text: viewModel.textOf(span.address),
          number: l10n.ayahMarkerLabel(arabicDigits(span.address.ayah)),
          selected: viewModel.selectedAyah == span.address,
          onActivate: () => viewModel.select(span.address),
        ),
      );
    }
    return ayat;
  }
}
