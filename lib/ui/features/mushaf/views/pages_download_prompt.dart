import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';
import 'package:holyquran/domain/models/reader_mode.dart';
import 'package:holyquran/l10n/app_localizations.dart';
import 'package:holyquran/routing/routes.dart';
import 'package:holyquran/ui/core/metrics/reader_screen_metrics.dart';
import 'package:holyquran/ui/core/theme/tokens.g.dart';
import 'package:holyquran/ui/core/widgets/integrity_alert.dart';
import 'package:holyquran/ui/core/widgets/small_button.dart';
import 'package:holyquran/ui/features/mushaf/view_models/pages_download_view_model.dart';
import 'package:holyquran/ui/features/mushaf/view_models/reader_mode_view_model.dart';
import 'package:holyquran/ui/features/resources/views/pack_row.dart';
import 'package:provider/provider.dart';

/// What page mode shows while there is no pages pack to draw from (`RD-03`,
/// PRD §10.7): the pack as a row of the resource manager, with its size and
/// the download, its progress and its failures, and a way back to surah
/// mode. It shows the way back and nothing else where the app has no
/// catalogue to offer the pack from.
class PagesDownloadPrompt extends StatelessWidget {
  const PagesDownloadPrompt({super.key});

  // The surah reader keeps the position it was left at (`RD-12`), and the
  // tab's root opens at it once surah mode is the one remembered.
  Future<void> _decline(BuildContext context) async {
    final router = GoRouter.maybeOf(context);
    await context.read<ReaderModeViewModel?>()?.remember(ReaderMode.surah);
    router?.go(Routes.mushaf);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final model = context.read<PagesDownloadViewModel?>();
    return Center(
      child: SingleChildScrollView(
        padding: ReaderScreenMetrics.messagePadding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: AppSpacing.space3,
          children: [
            if (model != null)
              ListenableBuilder(
                listenable: model,
                builder: (context, _) {
                  final row = model.row;
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (model.unreachable)
                        IntegrityAlert(title: l10n.connectionFailed),
                      if (row != null)
                        PackRow(
                          row: row,
                          onDownload: () => unawaited(model.download()),
                          onStop: model.stop,
                          onResume: model.resume,
                          onRedownload: () => unawaited(model.download()),
                          divider: false,
                        ),
                    ],
                  );
                },
              ),
            Align(
              child: SmallButton(
                label: l10n.resourceCancel,
                outlined: true,
                onPressed: () => unawaited(_decline(context)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
