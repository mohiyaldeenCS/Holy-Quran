import 'dart:async';

import 'package:flutter/widgets.dart';

import 'package:holyquran/domain/models/resource_state.dart';
import 'package:holyquran/l10n/app_localizations.dart';
import 'package:holyquran/ui/core/l10n/arabic_digits.dart';
import 'package:holyquran/ui/core/l10n/megabytes.dart';
import 'package:holyquran/ui/core/metrics/resources_metrics.dart';
import 'package:holyquran/ui/core/theme/theme_context.dart';
import 'package:holyquran/ui/core/theme/tokens.g.dart';
import 'package:holyquran/ui/core/widgets/resource_row.dart';
import 'package:holyquran/ui/core/widgets/sheet_route.dart';
import 'package:holyquran/ui/core/widgets/small_button.dart';
import 'package:holyquran/ui/features/resources/view_models/pack_row_state.dart';
import 'package:holyquran/ui/features/resources/views/pack_row_alert.dart';
import 'package:holyquran/ui/features/resources/views/sections/delete_resource_sheet.dart';

/// One pack (`OF-02`): its [ResourceRow], whose status line carries the
/// size, the catalogue's summary of its sources, the version and, for an
/// update, what it changes (`OF-06`); then, while its job waits for a
/// network, the word for it under the track, which keeps the last
/// percentage; then its alert, and the update and rollback actions of
/// `OF-06`. A download under way offers [onStop], and a stopped one
/// [onResume] (`OF-02`). A callback the owner leaves null is an action the
/// row does not offer. Deleting asks first, as a recitation does, and calls
/// [onDelete] only once the user confirms. The hairline under it is the
/// row's, drawn below them.
class PackRow extends StatelessWidget {
  const PackRow({
    required this.row,
    required this.onDownload,
    this.onDelete,
    required this.onRedownload,
    this.onStop,
    this.onResume,
    this.onUpdate,
    this.onRollback,
    this.title,
    this.divider = true,
    super.key,
  });

  final PackRowState row;
  final VoidCallback onDownload;

  /// Null where the row offers no delete: a recitation's pack is deleted from
  /// the recitation's own header once installed, so its pack row never has
  /// one.
  final VoidCallback? onDelete;
  final VoidCallback onRedownload;
  final VoidCallback? onStop;
  final VoidCallback? onResume;
  final VoidCallback? onUpdate;
  final VoidCallback? onRollback;

  /// The row's name when it is not the pack's own: a recitation is named by
  /// its reciter and style (P1-33).
  final String? title;
  final bool divider;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = context.colors;
    final entry = row.entry;
    final (status, action) = switch (row.state) {
      ResourceAvailable() => (ResourceStatus.available, onDownload),
      ResourceDownloading() => (ResourceStatus.downloading, null),
      ResourceDownloaded() || ResourceUpdateAvailable() => (
        ResourceStatus.downloaded,
        onDelete == null ? null : () => unawaited(_confirmDelete(context)),
      ),
    };
    final update = row.canUpdate ? onUpdate : null;
    final rollback = row.canRollback ? onRollback : null;
    return DecoratedBox(
      decoration: BoxDecoration(
        border: divider ? Border(bottom: BorderSide(color: colors.line)) : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ResourceRow(
            title: title ?? entry.title,
            status: status,
            size: megabytes(l10n, row.bytes),
            // CatalogueEntry refuses an empty source or change summary.
            details: [
              entry.source,
              arabicDigits(entry.version),
              if (row.state is ResourceUpdateAvailable) entry.changes,
            ],
            progress: row.progress,
            onAction: action,
            onStop: row.canStop ? onStop : null,
            onResume: row.canResume ? onResume : null,
            divider: false,
          ),
          if (row.waiting case final waiting?)
            Padding(
              padding: resourcesRowFootPadding,
              child: Text(
                waiting.wifiOnly ? l10n.waitingForWifi : l10n.waitingForNetwork,
                style: resourceRowMetaStyle.copyWith(color: colors.inkMuted),
              ),
            ),
          if (update != null || rollback != null)
            Padding(
              padding: resourcesRowFootPadding,
              child: Wrap(
                spacing: AppSpacing.space3,
                children: [
                  if (update != null)
                    SmallButton(label: l10n.resourceUpdate, onPressed: update),
                  if (rollback != null)
                    SmallButton(
                      label: l10n.resourceRollback,
                      onPressed: rollback,
                      outlined: true,
                    ),
                ],
              ),
            ),
          if (row.alert case final alert?)
            PackRowAlertView(alert: alert, onRedownload: onRedownload),
        ],
      ),
    );
  }

  Future<void> _confirmDelete(BuildContext context) async {
    final l10n = AppLocalizations.of(context);
    final confirmed = await Navigator.of(context).push(
      sheetRoute<bool>(
        context,
        builder: (context) => DeleteResourceSheet(
          title: l10n.resourceDeleteNamed(title ?? row.entry.title),
          size: megabytes(l10n, row.bytes),
        ),
      ),
    );
    if (confirmed ?? false) onDelete?.call();
  }
}
