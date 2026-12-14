import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart' hide Icon;

import 'package:holyquran/domain/models/pack_text.dart';
import 'package:holyquran/domain/models/search_match.dart';
import 'package:holyquran/l10n/app_localizations.dart';
import 'package:holyquran/ui/core/l10n/arabic_digits.dart';
import 'package:holyquran/ui/core/theme/theme_context.dart';
import 'package:holyquran/ui/core/theme/tokens.g.dart';
import 'package:holyquran/ui/core/widgets/icon_button.dart';
import 'package:holyquran/ui/core/widgets/icon_paths.g.dart';
import 'package:holyquran/ui/core/widgets/search_result.dart';
import 'package:holyquran/ui/core/widgets/source_badge.dart';
import 'package:holyquran/ui/core/widgets/surah_name.dart';
import 'package:holyquran/ui/core/widgets/tafsir_text.dart';

// The screen reader's order (AX-01, as in SearchResult): the reference, the
// passage, then the actions and the footer.
const double _referenceOrder = 0;
const double _passageOrder = 1;
const double _actionsOrder = 2;
const double _footerOrder = 3;

/// One tafsir passage a search found (`TF-07`), on the card of
/// [SearchResult] (`.qk-result`): the surah's name with the first ayah the
/// passage explains, the context and open-in-the-mushaf buttons, the passage
/// in the tafsir style, and under it the book it is from as the identity's
/// `SourceBadge` (`TF-05`), with the way to the tafsir reader as the card's own
/// link, `.qk-result-more`. The identity draws no tafsir result; this takes the
/// Quran result's frame and sets the text as every tafsir text is set.
///
/// [passage] is drawn whole and unchanged by [TafsirText]; [matches] are
/// painted behind it (D-088). A passage on a surah as a whole has no
/// [firstAyah]; it is headed by `tafsirAboutSurah` (D-184). A card whose
/// [surahName] is null names the surah and ayah by number, as the bookmarks
/// card does (D-149); [bookTitle] that is null leaves the badge out.
class TafsirSearchResult extends StatelessWidget {
  const TafsirSearchResult({
    required this.passage,
    required this.surahNumber,
    required this.firstAyah,
    required this.lastAyah,
    required this.surahName,
    required this.bookTitle,
    required this.bookVersion,
    required this.matches,
    required this.onContext,
    required this.onOpen,
    required this.onSource,
    required this.onReader,
    super.key,
  });

  final PackText passage;
  final int surahNumber;
  final int? firstAyah;
  final int? lastAyah;
  final PackText? surahName;
  final PackText? bookTitle;
  final int bookVersion;
  final List<SearchMatch> matches;
  final VoidCallback onContext;
  final VoidCallback onOpen;
  final VoidCallback onSource;
  final VoidCallback onReader;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = AppLocalizations.of(context);
    final first = firstAyah;
    final last = lastAyah;
    final name = surahName;
    final title = bookTitle;
    return Semantics(
      container: true,
      explicitChildNodes: true,
      child: Container(
        decoration: BoxDecoration(
          color: colors.surface,
          border: Border.all(color: colors.line),
          borderRadius: SearchResult.radius,
        ),
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.space4,
          AppSpacing.space3,
          AppSpacing.space4,
          SearchResult.bottomInset,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: AppSpacing.space1,
          children: [
            Row(
              children: [
                Expanded(
                  child: Semantics(
                    container: true,
                    sortKey: const OrdinalSortKey(_referenceOrder),
                    child: name == null
                        ? Text(
                            first == null
                                ? l10n.surahTitle(arabicDigits(surahNumber))
                                : l10n.surahTitleAyahReference(
                                    arabicDigits(surahNumber),
                                    arabicDigits(first),
                                  ),
                            style: SearchResult.referenceStyle.copyWith(
                              color: colors.primary,
                            ),
                          )
                        : SurahName(
                            name,
                            format: first == null
                                ? SurahNameFormat.titled
                                : SurahNameFormat.withAyah,
                            ayah: first,
                            style: SearchResult.referenceStyle.copyWith(
                              color: colors.primary,
                            ),
                          ),
                  ),
                ),
                Semantics(
                  container: true,
                  sortKey: const OrdinalSortKey(_actionsOrder),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: SearchResult.actionsGap,
                    children: [
                      IconButton(
                        icon: IconName.context,
                        label: l10n.searchResultContext,
                        iconSize: SearchResult.actionIconSize,
                        onPressed: onContext,
                      ),
                      IconButton(
                        icon: IconName.mushaf,
                        label: l10n.searchResultOpen,
                        iconSize: SearchResult.actionIconSize,
                        onPressed: onOpen,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (first == null)
              Text(
                l10n.tafsirAboutSurah,
                style: AppTextStyles.bodyStrong.copyWith(
                  color: colors.inkMuted,
                ),
              )
            else if (last != null && last != first)
              Text(
                l10n.tafsirRange(arabicDigits(first), arabicDigits(last)),
                style: AppTextStyles.secondary.copyWith(color: colors.inkMuted),
              ),
            Semantics(
              container: true,
              sortKey: const OrdinalSortKey(_passageOrder),
              child: TafsirText(passage, matches: matches),
            ),
            Semantics(
              container: true,
              sortKey: const OrdinalSortKey(_footerOrder),
              child: Row(
                spacing: AppSpacing.space2,
                children: [
                  Expanded(
                    child: title == null
                        ? const SizedBox.shrink()
                        : SourceBadge(
                            name: title,
                            version: bookVersion,
                            onPressed: onSource,
                          ),
                  ),
                  SearchResultLink(
                    label: l10n.tafsirReaderTitle,
                    onPressed: onReader,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
