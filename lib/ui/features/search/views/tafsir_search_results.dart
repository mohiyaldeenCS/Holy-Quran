import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

import 'package:holyquran/l10n/app_localizations.dart';
import 'package:holyquran/routing/routes.dart';
import 'package:holyquran/ui/core/l10n/arabic_digits.dart';
import 'package:holyquran/ui/core/metrics/search_metrics.dart';
import 'package:holyquran/ui/core/tafsir/source_details_sheet.dart';
import 'package:holyquran/ui/core/theme/theme_context.dart';
import 'package:holyquran/ui/core/theme/tokens.g.dart';
import 'package:holyquran/ui/core/widgets/button.dart';
import 'package:holyquran/ui/core/widgets/tafsir_search_result.dart';
import 'package:holyquran/ui/features/search/view_models/tafsir_search_card.dart';
import 'package:holyquran/ui/features/search/view_models/tafsir_search_view_model.dart';
import 'package:holyquran/ui/features/search/views/search_results.dart';

/// What the tafsir mode of the search screen shows under its controls
/// (`TF-07`): the sentence that no tafsir is downloaded with the way to the
/// resource manager, or the passage cards.
List<Widget> tafsirSearchSlivers(
  BuildContext context,
  TafsirSearchViewModel viewModel,
) {
  if (!viewModel.hasTafsirs) {
    return [const SliverToBoxAdapter(child: _NoTafsirs())];
  }
  if (viewModel.typed.trim().isEmpty) return const [];
  return [
    SliverPadding(
      padding: SearchMetrics.results,
      sliver: SliverList.separated(
        itemCount: viewModel.cards.length,
        separatorBuilder: (context, index) =>
            const SizedBox(height: SearchMetrics.resultGap),
        itemBuilder: (context, index) {
          final card = viewModel.cards[index];
          return TafsirSearchResult(
            passage: card.text,
            surahNumber: card.surahNumber,
            firstAyah: card.firstAyah,
            lastAyah: card.lastAyah,
            surahName: card.surahName,
            bookTitle: card.bookTitle,
            bookVersion: card.bookVersion,
            matches: card.matches,
            onContext: () => context.push(Routes.contextSheet(card.ayah)),
            onOpen: () => context.push(Routes.mushafRead(card.ayah)),
            onSource: () => _openSource(context, viewModel, card),
            onReader: () => context.push(Routes.studyTafsir(card.ayah)),
          );
        },
      ),
    ),
  ];
}

Future<void> _openSource(
  BuildContext context,
  TafsirSearchViewModel viewModel,
  TafsirSearchCard card,
) async {
  final page = await viewModel.sourceOf(card);
  if (page == null || !context.mounted) return;
  await showSourceDetails(context, page);
}

/// The count of the places the query occurs in, or the sentence that nothing
/// was found, announced when it appears.
class TafsirSearchSummary extends StatelessWidget {
  const TafsirSearchSummary({required this.viewModel, super.key});

  final TafsirSearchViewModel viewModel;

  @override
  Widget build(BuildContext context) {
    if (viewModel.typed.trim().isEmpty ||
        !viewModel.hasTafsirs ||
        !(viewModel.searched || viewModel.failed)) {
      return const SizedBox.shrink();
    }
    if (viewModel.failed || viewModel.cards.isEmpty) {
      return const SearchNothingFound();
    }
    final places = AppLocalizations.of(
      context,
    ).searchPlaces(viewModel.occurrences, arabicDigits(viewModel.occurrences));
    return Padding(
      padding: SearchMetrics.summary,
      child: Semantics(
        liveRegion: true,
        container: true,
        child: Text(
          places,
          style: AppTextStyles.secondary.copyWith(
            color: context.colors.inkMuted,
          ),
        ),
      ),
    );
  }
}

/// No tafsir book is downloaded: the fixed sentence, and the way to the
/// resource manager where one is downloaded.
class _NoTafsirs extends StatelessWidget {
  const _NoTafsirs();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Padding(
      padding: SearchMetrics.history,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: SearchMetrics.historyGap,
        children: [
          Semantics(
            liveRegion: true,
            container: true,
            child: Text(
              l10n.noTafsirsYet,
              style: AppTextStyles.body.copyWith(
                color: context.colors.inkMuted,
              ),
            ),
          ),
          Button(
            label: l10n.resourceManagerTitle,
            variant: ButtonVariant.tonal,
            onPressed: () => context.go(Routes.resources),
          ),
        ],
      ),
    );
  }
}
