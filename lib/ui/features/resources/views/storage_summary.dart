import 'package:flutter/widgets.dart';

import 'package:holyquran/l10n/app_localizations.dart';
import 'package:holyquran/ui/core/l10n/megabytes.dart';
import 'package:holyquran/ui/core/metrics/resources_metrics.dart';
import 'package:holyquran/ui/core/theme/theme_context.dart';

/// What the downloaded resources use and what the device has left (`OF-03`),
/// in the meta style of the manager's rows. The screen leaves it out while the
/// free space is not known.
class StorageSummary extends StatelessWidget {
  const StorageSummary({
    required this.usedBytes,
    required this.freeBytes,
    super.key,
  });

  final int usedBytes;
  final int freeBytes;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Text(
      l10n.storageSummary(
        megabytes(l10n, usedBytes),
        megabytes(l10n, freeBytes),
      ),
      style: resourceRowMetaStyle.copyWith(color: context.colors.inkMuted),
    );
  }
}
