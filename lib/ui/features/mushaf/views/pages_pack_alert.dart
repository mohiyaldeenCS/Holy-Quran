import 'package:flutter/widgets.dart';
import 'package:holyquran/l10n/app_localizations.dart';
import 'package:holyquran/ui/core/metrics/reader_screen_metrics.dart';
import 'package:holyquran/ui/core/widgets/integrity_alert.dart';

/// The integrity alert (PRD §9.5) for pages that failed their checks: the
/// pack's, or the part holding a page. Pages of other parts still show.
class PagesPackAlert extends StatelessWidget {
  const PagesPackAlert({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Center(
      child: Padding(
        padding: ReaderScreenMetrics.messagePadding,
        child: IntegrityAlert(
          title: l10n.integrityPackTitle,
          body: l10n.integrityPackBody,
        ),
      ),
    );
  }
}
