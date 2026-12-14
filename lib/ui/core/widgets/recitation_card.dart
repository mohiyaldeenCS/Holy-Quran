import 'package:flutter/widgets.dart' hide Icon;

import 'package:holyquran/l10n/app_localizations.dart';
import 'package:holyquran/ui/core/metrics/player_metrics.dart';
import 'package:holyquran/ui/core/metrics/resources_metrics.dart';
import 'package:holyquran/ui/core/theme/theme_context.dart';
import 'package:holyquran/ui/core/theme/tokens.g.dart';
import 'package:holyquran/ui/core/widgets/icon.dart';
import 'package:holyquran/ui/core/widgets/icon_paths.g.dart';
import 'package:holyquran/ui/core/widgets/player_surface_border.dart';
import 'package:holyquran/ui/core/widgets/pressable.dart';
import 'package:holyquran/ui/core/widgets/progress_bar.dart';
import 'package:holyquran/ui/core/widgets/star_outline.dart';

// The selected pattern of ModeChips (D-240): `<Icon name="check"
// size={16} />` in index.jsx, and `.qk-chip { gap: 6px }` before the label.
const double _checkSize = 16;
const double _checkGap = 6;

/// The reciter card of the Screens2 board's listen screen: the star badge,
/// the reciter over a line of details, and «تغيير» when [onChange] is
/// given. A null [reciter] or [details] is hidden, the badge with the
/// reciter.
///
/// A [selected] card takes the selected chip of `ModeChips` (`.qk-chip.is-on`,
/// D-240): the `primary-soft` fill, its border undrawn, and the check before
/// the reciter in `on-primary-soft`, so the choice is not told by colour
/// alone. The caller announces the selection. A non-null [progress], from 0
/// to 1, draws the identity's `ProgressBar` under the details, spaced as in
/// the resource row; the details line speaks for it.
class RecitationCard extends StatelessWidget {
  const RecitationCard({
    this.reciter,
    this.details,
    this.onChange,
    this.selected = false,
    this.progress,
    super.key,
  });

  final String? reciter;
  final String? details;
  final VoidCallback? onChange;
  final bool selected;
  final double? progress;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final reciter = this.reciter;
    final details = this.details;
    final onChange = this.onChange;
    final progress = this.progress;
    // .qk-chip.is-on keeps the border's width and makes it transparent.
    return Container(
      padding: PlayerMetrics.reciterCardPadding,
      decoration: BoxDecoration(
        color: selected ? colors.primarySoft : colors.surface,
        border: Border.all(
          color: colors.line,
          style: selected ? BorderStyle.none : BorderStyle.solid,
        ),
        borderRadius: PlayerMetrics.reciterCardRadius,
      ),
      child: Row(
        spacing: AppSpacing.space3,
        children: [
          if (reciter != null)
            Container(
              width: AppSizes.targetMin,
              height: AppSizes.targetMin,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: colors.player,
                border: playerSurfaceBorder(context),
                shape: BoxShape.circle,
              ),
              child: StarOutline(
                size: PlayerMetrics.reciterStarSize,
                color: colors.playerAccent,
              ),
            ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (reciter != null)
                  Row(
                    spacing: _checkGap,
                    children: [
                      if (selected)
                        Icon(
                          IconName.check,
                          size: _checkSize,
                          color: colors.onPrimarySoft,
                        ),
                      Flexible(
                        child: Text(
                          reciter,
                          style: AppTextStyles.bodyStrong.copyWith(
                            color: selected ? colors.onPrimarySoft : colors.ink,
                          ),
                        ),
                      ),
                    ],
                  ),
                if (details != null && details.isNotEmpty)
                  Text(
                    details,
                    style: PlayerMetrics.smallText.copyWith(
                      color: colors.inkMuted,
                    ),
                  ),
                if (progress != null)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(
                      top: resourceRowMainGap,
                    ),
                    child: ProgressBar(
                      value: progress,
                      label: reciter == null
                          ? null
                          : AppLocalizations.of(context)
                                .resourceDownloading(reciter),
                    ),
                  ),
              ],
            ),
          ),
          if (onChange != null) _ChangeButton(onPressed: onChange),
        ],
      ),
    );
  }
}

/// «تغيير», a text action with a target-min hit area.
class _ChangeButton extends StatelessWidget {
  const _ChangeButton({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final label = AppLocalizations.of(context).playerChange;
    return Semantics(
      container: true,
      label: label,
      child: Pressable(
        onPressed: onPressed,
        focusRadius: PlayerMetrics.changeFocusRadius,
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            minWidth: AppSizes.targetMin,
            minHeight: AppSizes.targetMin,
          ),
          child: Center(
            widthFactor: 1,
            heightFactor: 1,
            child: ExcludeSemantics(
              child: Text(
                label,
                style: PlayerMetrics.changeText.copyWith(
                  color: context.colors.primary,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
