import 'package:flutter/widgets.dart' hide Icon;
import 'package:go_router/go_router.dart';
import 'package:holyquran/domain/models/install_job.dart';
import 'package:holyquran/domain/models/resource_state.dart';
import 'package:holyquran/l10n/app_localizations.dart';
import 'package:holyquran/ui/core/l10n/arabic_digits.dart';
import 'package:holyquran/ui/core/metrics/player_metrics.dart';
import 'package:holyquran/ui/core/theme/theme_context.dart';
import 'package:holyquran/ui/core/theme/tokens.g.dart';
import 'package:holyquran/ui/core/widgets/icon_button.dart';
import 'package:holyquran/ui/core/widgets/icon_paths.g.dart';
import 'package:holyquran/ui/core/widgets/integrity_alert.dart';
import 'package:holyquran/ui/core/widgets/pressable.dart';
import 'package:holyquran/ui/core/widgets/recitation_card.dart';
import 'package:holyquran/ui/features/listen/view_models/recitation_picker_view_model.dart';
import 'package:holyquran/utils/result.dart';

/// The recitation picker (`AU-01`), an extension screen that follows the
/// listen screen of the Screens2 board: each recitation is the board's
/// reciter card, with its style, download state and «توقيت كلمات» where it
/// has word timing. A tap chooses the recitation and goes back to the
/// player; a choice that cannot be stored keeps the screen open above the
/// alert of a change not saved. The one in use takes the selected pattern
/// of `ModeChips` and is marked selected for screen readers, and a card
/// whose pack downloads shows its progress (D-240). With no
/// recitation the list is empty: the empty state's sentence is not written
/// yet.
class RecitationPickerScreen extends StatelessWidget {
  const RecitationPickerScreen({required this.viewModel, super.key});

  final RecitationPickerViewModel viewModel;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return SafeArea(
      bottom: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: PlayerMetrics.headerPadding,
            child: Row(
              spacing: AppSpacing.space2,
              children: [
                IconButton(
                  icon: IconName.previous,
                  label: l10n.back,
                  tone: IconButtonTone.tint,
                  onPressed: () => context.pop(),
                ),
                Expanded(
                  child: Text(
                    l10n.resourceCategoryRecitations,
                    textAlign: TextAlign.center,
                    style: AppTextStyles.bodyStrong.copyWith(
                      color: context.colors.ink,
                    ),
                  ),
                ),
                const SizedBox.square(dimension: AppSizes.targetMin),
              ],
            ),
          ),
          Expanded(
            child: ListenableBuilder(
              listenable: viewModel,
              builder: (context, _) {
                final listings = viewModel.listings;
                final alerts = viewModel.choiceNotSaved ? 1 : 0;
                return ListView.separated(
                  padding: PlayerMetrics.bodyPadding,
                  itemCount: alerts + listings.length,
                  separatorBuilder: (_, _) =>
                      const SizedBox(height: AppSpacing.space3),
                  itemBuilder: (context, index) {
                    if (index < alerts) {
                      return IntegrityAlert(title: l10n.changeNotSaved);
                    }
                    final (:recitation, :state, :partial, :packProgress) =
                        listings[index - alerts];
                    final details = recitation.recitation;
                    final selected = details.id == viewModel.currentId;
                    return Semantics(
                      container: true,
                      checked: selected,
                      inMutuallyExclusiveGroup: true,
                      child: Pressable(
                        onPressed: viewModel.canChoose
                            ? () => _choose(context, details.id)
                            : null,
                        focusRadius: PlayerMetrics.reciterCardRadius,
                        child: RecitationCard(
                          reciter: details.reciter,
                          selected: selected,
                          progress: packProgress,
                          details: [
                            details.style,
                            ?_stateWord(l10n, state, partial: partial),
                            if (details.hasWordTiming) l10n.wordTimingTag,
                          ].join(l10n.dataSeparator),
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _choose(BuildContext context, String recitationId) async {
    if (await viewModel.choose(recitationId) is! Ok<void>) return;
    if (context.mounted && context.canPop()) context.pop();
  }
}

String? _stateWord(
  AppLocalizations l10n,
  ResourceState? state, {
  required bool partial,
}) => switch (state) {
  ResourceDownloaded() => l10n.resourceDownloaded,
  ResourceUpdateAvailable() => l10n.updateAvailable,
  ResourceAvailable() when partial => l10n.recitationPartial,
  ResourceAvailable() => l10n.resourceAvailable,
  ResourceDownloading(:final percent?) => l10n.percentValue(
    arabicDigits(percent),
  ),
  ResourceDownloading(job: InstallQueued()) => l10n.resourceQueued,
  ResourceDownloading(job: InstallWaitingForNetwork(:final wifiOnly)) =>
    wifiOnly ? l10n.waitingForWifi : l10n.waitingForNetwork,
  ResourceDownloading() || null => null,
};
