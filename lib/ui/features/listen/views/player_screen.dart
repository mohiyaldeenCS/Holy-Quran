import 'package:flutter/widgets.dart' hide Icon;
import 'package:go_router/go_router.dart';

import 'package:holyquran/domain/models/playback_range.dart';
import 'package:holyquran/domain/models/player_state.dart';
import 'package:holyquran/l10n/app_localizations.dart';
import 'package:holyquran/routing/route_table.dart';
import 'package:holyquran/routing/routes.dart';
import 'package:holyquran/ui/core/l10n/arabic_digits.dart';
import 'package:holyquran/ui/core/l10n/clock_time.dart';
import 'package:holyquran/ui/core/l10n/speed_label.dart';
import 'package:holyquran/ui/core/metrics/index_metrics.dart';
import 'package:holyquran/ui/core/metrics/player_metrics.dart';
import 'package:holyquran/ui/core/theme/theme_context.dart';
import 'package:holyquran/ui/core/theme/tokens.g.dart';
import 'package:holyquran/ui/core/widgets/icon_button.dart';
import 'package:holyquran/ui/core/widgets/icon_paths.g.dart';
import 'package:holyquran/ui/core/widgets/player_panel.dart';
import 'package:holyquran/ui/core/widgets/recitation_card.dart';
import 'package:holyquran/ui/core/widgets/surah_list_item.dart';
import 'package:holyquran/ui/core/widgets/surah_name.dart';
import 'package:holyquran/ui/features/listen/view_models/listen_surahs_view_model.dart';
import 'package:holyquran/ui/features/listen/view_models/player_view_model.dart';

/// The full player (`AU-05`, `AU-06`), the listen screen of the Screens2
/// board: the header with the queue, the reciter card with «تغيير», the
/// surah and ayah heard, and the emerald [PlayerPanel]. The card names the
/// plan's recitation, or before any plan the app's current one; the surahs
/// follow, each played with it on a tap (D-224), below the panel when a
/// plan is loaded. With no [viewModel], or nothing played yet, only the
/// header, the card with «تغيير» and the surahs remain.
class PlayerScreen extends StatelessWidget {
  const PlayerScreen({required this.viewModel, this.surahs, super.key});

  final PlayerViewModel? viewModel;
  final ListenSurahsViewModel? surahs;

  @override
  Widget build(BuildContext context) {
    final viewModel = this.viewModel;
    if (viewModel == null) return _layout(context, null);
    return ListenableBuilder(
      listenable: Listenable.merge([viewModel, surahs]),
      builder: (context, _) => _layout(context, viewModel),
    );
  }

  Widget _layout(BuildContext context, PlayerViewModel? player) {
    final l10n = AppLocalizations.of(context);
    final colors = context.colors;
    final surah = player?.surah;
    final ayah = player?.ayah;
    final page = player?.page;
    final hasPlan = player?.hasPlan ?? false;
    final surahs = this.surahs;
    return SafeArea(
      bottom: false,
      child: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: PlayerMetrics.headerPadding,
              child: Row(
                spacing: AppSpacing.space2,
                children: [
                  const SizedBox.square(dimension: AppSizes.targetMin),
                  Expanded(
                    child: Text(
                      l10n.tabListen,
                      textAlign: TextAlign.center,
                      style: AppTextStyles.bodyStrong.copyWith(
                        color: colors.ink,
                      ),
                    ),
                  ),
                  // The queue is the player's: with none, its sheet has nothing
                  // to open over.
                  if (player != null)
                    IconButton(
                      icon: IconName.indexIcon,
                      label: l10n.queueLabel,
                      tone: IconButtonTone.tint,
                      onPressed: () => context.push(Routes.queueSheet),
                    )
                  else
                    const SizedBox.square(dimension: AppSizes.targetMin),
                ],
              ),
            ),
          ),
          SliverPadding(
            padding: PlayerMetrics.bodyPadding,
            sliver: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: AppSpacing.space3,
                children: [
                  RecitationCard(
                    reciter: hasPlan ? player?.reciter : surahs?.reciter,
                    details: hasPlan ? player?.style : surahs?.style,
                    onChange: () => context.go(Routes.recitations),
                  ),
                  if (surah != null)
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      spacing: AppSpacing.space2,
                      children: [
                        Flexible(
                          child: SurahName(
                            surah.name,
                            format: ayah == null
                                ? SurahNameFormat.name
                                : SurahNameFormat.withAyah,
                            ayah: ayah,
                            style: AppTextStyles.surahHeader.copyWith(
                              color: colors.primary,
                            ),
                          ),
                        ),
                        if (page != null)
                          Text(
                            l10n.pageLabel(arabicDigits(page)),
                            style: PlayerMetrics.smallText.copyWith(
                              color: colors.inkMuted,
                            ),
                          ),
                      ],
                    ),
                  if (player?.error case final error?)
                    // The word is the state; the colour only adds to it.
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        switch (error) {
                          PlayerError.connectionFailed => l10n.connectionFailed,
                          PlayerError.fileMissing => l10n.playerFileMissing,
                          PlayerError.playbackFailed =>
                            l10n.playerPlaybackFailed,
                        },
                        style: AppTextStyles.body.copyWith(color: colors.error),
                      ),
                    ),
                ],
              ),
            ),
          ),
          if (player != null && hasPlan)
            SliverFillRemaining(
              hasScrollBody: false,
              child: Align(
                alignment: Alignment.bottomCenter,
                child: _panelOf(context, player),
              ),
            ),
          // A row that could not play is not offered.
          if (surahs != null && surahs.canPlay && surahs.surahs.isNotEmpty)
            _surahList(context, surahs),
        ],
      ),
    );
  }

  Widget _surahList(BuildContext context, ListenSurahsViewModel surahs) {
    final list = surahs.surahs;
    return SliverPadding(
      padding: IndexMetrics.list.copyWith(bottom: IndexMetrics.listEnd),
      sliver: SliverList.builder(
        itemCount: list.length,
        itemBuilder: (context, index) {
          final info = list[index];
          return SurahListItem(
            number: info.number,
            name: info.name,
            ayahCount: info.ayahCount,
            revelation: info.revelationPlace,
            onPressed: () => surahs.playSurah(info.number),
          );
        },
      ),
    );
  }

  Widget _panelOf(BuildContext context, PlayerViewModel player) {
    final l10n = AppLocalizations.of(context);
    final ayah = player.ayah;
    final total = player.surah?.ayahCount;
    final repeat = player.repeatCount;
    final unlimited = player.repeatUnlimited;
    final silence = player.silenceSeconds;
    final seekable = player.seekable;
    return PlayerPanel(
      playing: player.playing,
      progress: player.progress,
      onSeek: seekable ? player.seekTo : null,
      onSeekBy: seekable ? player.seekBy : null,
      position: ayah != null && total != null
          ? l10n.playerAyahOfTotal(arabicDigits(ayah), arabicDigits(total))
          : null,
      time: switch ((player.elapsed, player.total)) {
        (final elapsed?, final length?) => l10n.playerTimeProgress(
          clockTime(elapsed),
          clockTime(length),
        ),
        _ => null,
      },
      buffering: player.buffering,
      repeatCounter: switch (player.hearing) {
        (:final current, total: final total?) => l10n.repeatCounter(
          arabicDigits(current),
          arabicDigits(total),
        ),
        (:final current, total: null) => l10n.repeatCounterUnlimited(
          arabicDigits(current),
        ),
        null => null,
      },
      speed: speedLabel(l10n, player.speed),
      repeat: repeat,
      repeatUnlimited: unlimited,
      // Both chips open their sheets, so they show with nothing set.
      range: _rangeLabel(l10n, player.range),
      repeatLabel: switch (repeat) {
        _ when unlimited => l10n.playerRepeatUnlimited,
        null => null,
        final count => l10n.playerRepeatTimes(count, arabicDigits(count)),
      },
      silence: l10n.playerSilenceSeconds(arabicDigits(silence ?? 0)),
      onPlayPause: player.playPause,
      onPrevious: player.previousAyah,
      onNext: player.nextAyah,
      onStop: player.stop,
      onPreviousSurah: player.previousSurah,
      onNextSurah: player.nextSurah,
      onSpeed: player.nextSpeed,
      // AU-07 adds the sheet; until its route exists the button is not shown.
      onSleepTimer: hasRoute(GoRouter.of(context), Routes.sleepSheet)
          ? () => context.push(Routes.sleepSheet)
          : null,
      onRepeat: () => context.push(Routes.repeatSheet),
      onRange: () => context.push(Routes.rangeSheet),
      onSilence: () => context.push(Routes.silenceSheet),
    );
  }
}

String _rangeLabel(AppLocalizations l10n, PlaybackRange? range) =>
    switch (range) {
      FromAyahTool(until: AyahToolEnd.ayah) ||
      SingleAyah() => l10n.playOnlyAyah,
      FromAyahTool(until: AyahToolEnd.page) => l10n.playToPageEnd,
      FromAyahTool(until: AyahToolEnd.surah) => l10n.playToSurahEnd,
      FromAyahTool(until: AyahToolEnd.juz) => l10n.playToJuzEnd,
      FromAyahTool(until: AyahToolEnd.untilStopped) => l10n.playUntilStopped,
      SurahSet() => l10n.rangeSurahSet,
      ToEndOfMushaf() => l10n.rangeToEndOfMushaf,
      _ => l10n.rangeSelectorTitle,
    };
