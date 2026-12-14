import 'package:flutter/widgets.dart' hide Icon;

import 'package:holyquran/l10n/app_localizations.dart';
import 'package:holyquran/ui/core/l10n/arabic_digits.dart';
import 'package:holyquran/ui/core/metrics/player_metrics.dart';
import 'package:holyquran/ui/core/theme/theme_context.dart';
import 'package:holyquran/ui/core/theme/tokens.g.dart';
import 'package:holyquran/ui/core/widgets/icon_paths.g.dart';
import 'package:holyquran/ui/core/widgets/mini_player.dart';
import 'package:holyquran/ui/core/widgets/player_panel_chip.dart';
import 'package:holyquran/ui/core/widgets/player_surface_border.dart';
import 'package:holyquran/ui/core/widgets/seek_track.dart';

/// The emerald card at the foot of the Screens2 listen screen: the gold
/// track, shown when [progress] is known and seeking while [onSeek] is
/// given, the position line with the [time] at its start, five
/// buttons (sleep timer, previous ayah, play or pause, next ayah, repeat)
/// and a row of chips: the range, the repeat, the speed and the silence. The
/// range and silence chips are the only way to their sheets, so they always
/// show. A null label hides its part of the position line or the repeat
/// chip; a null [onSleepTimer] hides the sleep timer, leaving its place
/// empty so the other buttons keep theirs. While [buffering], the line says
/// so in place of the time; it and the [repeatCounter] are live regions, so
/// a screen reader announces them when they change, not the time's ticks.
class PlayerPanel extends StatelessWidget {
  const PlayerPanel({
    required this.playing,
    required this.speed,
    required this.range,
    required this.silence,
    required this.onPlayPause,
    required this.onPrevious,
    required this.onNext,
    required this.onStop,
    required this.onPreviousSurah,
    required this.onNextSurah,
    required this.onSpeed,
    required this.onRepeat,
    required this.onRange,
    required this.onSilence,
    this.progress,
    this.onSeek,
    this.onSeekBy,
    this.onSleepTimer,
    this.position,
    this.time,
    this.buffering = false,
    this.repeatCounter,
    this.repeat,
    this.repeatUnlimited = false,
    this.repeatLabel,
    super.key,
  });

  final bool playing;

  /// From 0 to 1; null hides the track.
  final double? progress;
  final ValueChanged<double>? onSeek;
  final ValueChanged<Duration>? onSeekBy;
  final String? position;

  /// The time heard of the segment's length (`AU-05`).
  final String? time;
  final bool buffering;

  /// Which hearing of the repeat is heard (`AU-09`).
  final String? repeatCounter;
  final String speed;

  /// The repeat count drawn on the repeat button.
  final int? repeat;

  /// A repeat without end: the repeat button takes its set state with no
  /// count (D-204). [repeat] is ignored while it is true.
  final bool repeatUnlimited;
  final String range;
  final String? repeatLabel;
  final String silence;
  final VoidCallback onPlayPause;
  final VoidCallback onPrevious;
  final VoidCallback onNext;
  final VoidCallback onStop;
  final VoidCallback onPreviousSurah;
  final VoidCallback onNextSurah;
  final VoidCallback onSpeed;
  final VoidCallback? onSleepTimer;
  final VoidCallback onRepeat;
  final VoidCallback onRange;
  final VoidCallback onSilence;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = context.colors;
    final progress = this.progress;
    final lineStyle = PlayerMetrics.smallText.copyWith(
      color: colors.onPlayerMuted,
    );
    final lead = buffering
        ? Semantics(
            liveRegion: true,
            child: Text(l10n.playerBuffering, style: lineStyle),
          )
        : switch (time) {
            final time? => Text(time, style: lineStyle),
            null => null,
          };
    final line = [
      ?lead,
      if (repeatCounter case final counter?)
        Semantics(liveRegion: true, child: Text(counter, style: lineStyle)),
      if (position case final position?) Text(position, style: lineStyle),
    ];
    final repeat = repeatUnlimited ? null : this.repeat;
    final repeatSet = repeatUnlimited || repeat != null;
    final repeatLabel = this.repeatLabel;
    return Container(
      width: double.infinity,
      padding: PlayerMetrics.panelPadding,
      decoration: BoxDecoration(
        color: colors.player,
        border: playerSurfaceBorder(context),
        borderRadius: PlayerMetrics.panelRadius,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: PlayerMetrics.panelGap,
        children: [
          if (progress != null || line.isNotEmpty)
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: PlayerMetrics.trackGap,
              children: [
                if (progress != null)
                  SeekTrack(
                    progress: progress,
                    onSeek: onSeek,
                    onSeekBy: onSeekBy,
                  ),
                if (line.isNotEmpty)
                  // Screens2 spreads the line's spans from the time at the
                  // start to the ayah at the end; without a time the ayah
                  // keeps the end.
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    spacing: AppSpacing.space2,
                    children: [
                      if (lead == null) const SizedBox.shrink(),
                      ...line,
                    ],
                  ),
              ],
            ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              if (onSleepTimer case final onSleepTimer?)
                PlayerButton(
                  icon: IconName.night,
                  label: l10n.playerSleepTimer,
                  onPressed: onSleepTimer,
                )
              else
                const SizedBox.square(dimension: AppSizes.targetMin),
              PlayerButton(
                icon: IconName.previous,
                label: l10n.playerPreviousAyah,
                onPressed: onPrevious,
              ),
              PlayerButton.main(
                playing: playing,
                label: playing ? l10n.playerPause : l10n.playerPlay,
                onPressed: onPlayPause,
                size: PlayerMetrics.mainButtonSize,
                iconSize: PlayerMetrics.mainIconSize,
              ),
              PlayerButton(
                icon: IconName.next,
                label: l10n.playerNextAyah,
                onPressed: onNext,
              ),
              // The board tints the repeat button while a repeat is set.
              DecoratedBox(
                decoration: BoxDecoration(
                  color: repeatSet
                      ? colors.onPlayer.withValues(
                          alpha: PlayerMetrics.tintOpacity,
                        )
                      : null,
                  shape: BoxShape.circle,
                ),
                child: PlayerButton(
                  icon: IconName.repeat,
                  label: switch (repeat) {
                    _ when repeatUnlimited => l10n.playerRepeatUnlimited,
                    null => l10n.playerRepeat,
                    final count => l10n.playerRepeatTimes(
                      count,
                      arabicDigits(count),
                    ),
                  },
                  onPressed: onRepeat,
                  count: repeat,
                  accented: repeatSet,
                ),
              ),
            ],
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const SizedBox.square(dimension: AppSizes.targetMin),
              PlayerButton(
                icon: IconName.previousSurah,
                label: l10n.previousSurah,
                onPressed: onPreviousSurah,
              ),
              SizedBox(
                width: PlayerMetrics.mainButtonSize,
                child: Center(
                  child: PlayerButton(
                    icon: IconName.stop,
                    label: l10n.playerStop,
                    onPressed: onStop,
                  ),
                ),
              ),
              PlayerButton(
                icon: IconName.nextSurah,
                label: l10n.nextSurah,
                onPressed: onNextSurah,
              ),
              const SizedBox.square(dimension: AppSizes.targetMin),
            ],
          ),
          Wrap(
            spacing: AppSpacing.space2,
            runSpacing: AppSpacing.space2,
            children: [
              PlayerPanelChip(label: range, onPressed: onRange, active: true),
              if (repeatLabel != null)
                PlayerPanelChip(label: repeatLabel, onPressed: onRepeat),
              PlayerPanelChip(label: speed, onPressed: onSpeed),
              PlayerPanelChip(label: silence, onPressed: onSilence),
            ],
          ),
        ],
      ),
    );
  }
}
