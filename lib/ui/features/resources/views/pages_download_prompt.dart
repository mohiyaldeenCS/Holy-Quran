import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:holyquran/l10n/app_localizations.dart';
import 'package:holyquran/ui/core/metrics/reader_screen_metrics.dart';
import 'package:holyquran/ui/core/theme/tokens.g.dart';
import 'package:holyquran/ui/core/widgets/integrity_alert.dart';
import 'package:holyquran/ui/core/widgets/small_button.dart';
import 'package:holyquran/ui/features/resources/view_models/pages_download_view_model.dart';
import 'package:holyquran/ui/features/resources/views/pack_row.dart';

/// What page mode shows while there is no pages pack to draw from (`RD-03`,
/// PRD §10.7): the pack as a row of the resource manager, with its size and
/// the download, its progress and its failures, and [onDecline], the way back
/// to surah mode. Where there is no pack to offer, because the catalogue lists
/// none or the app has no catalogue ([viewModel] null), or the installed pack
/// does not serve page mode, one title-only alert says so above the way back
/// (D-278); while the first fetch runs the way back is all there is.
class PagesDownloadPrompt extends StatelessWidget {
  const PagesDownloadPrompt({
    required this.viewModel,
    required this.onDecline,
    super.key,
  });

  final PagesDownloadViewModel? viewModel;
  final VoidCallback onDecline;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final model = viewModel;
    return Center(
      child: SingleChildScrollView(
        padding: ReaderScreenMetrics.messagePadding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: AppSpacing.space3,
          children: [
            if (model == null)
              IntegrityAlert(title: l10n.pagesPackUnavailable)
            else
              ListenableBuilder(
                listenable: model,
                builder: (context, _) {
                  final row = model.row;
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (model.unreachable)
                        IntegrityAlert(title: l10n.connectionFailed)
                      else if (model.unavailable)
                        IntegrityAlert(title: l10n.pagesPackUnavailable),
                      if (row != null)
                        PackRow(
                          row: row,
                          onDownload: () => unawaited(model.download()),
                          onUpdate: () => unawaited(model.download()),
                          onDelete: model.delete,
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
                onPressed: onDecline,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
