import 'dart:async';

import 'package:flutter/widgets.dart';

import 'package:holyquran/domain/models/pack_manifest.dart';
import 'package:holyquran/l10n/app_localizations.dart';
import 'package:holyquran/ui/core/theme/theme_context.dart';
import 'package:holyquran/ui/core/theme/tokens.g.dart';
import 'package:holyquran/ui/core/widgets/sheet_route.dart';
import 'package:holyquran/ui/core/widgets/storage_bar.dart';
import 'package:holyquran/ui/features/resources/view_models/pack_row_state.dart';
import 'package:holyquran/ui/features/resources/view_models/resources_view_model.dart';
import 'package:holyquran/ui/features/resources/views/pack_row.dart';
import 'package:holyquran/ui/features/resources/views/sections/rollback_pack_sheet.dart';

/// One category of the resource manager (`OF-01`): its name, the space its
/// packs use out of [storageBytes] (`OF-03`), and its packs.
class PackCategorySection extends StatelessWidget {
  const PackCategorySection({
    required this.section,
    required this.storageBytes,
    required this.viewModel,
    super.key,
  });

  final PackSection section;
  final int storageBytes;
  final ResourcesViewModel viewModel;

  @override
  Widget build(BuildContext context) {
    final title = categoryTitle(AppLocalizations.of(context), section.kind);
    final rows = section.rows;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppSpacing.space2,
      children: [
        Semantics(
          header: true,
          child: Text(
            title,
            style: AppTextStyles.sectionTitle.copyWith(
              color: context.colors.ink,
            ),
          ),
        ),
        StorageBar(
          label: title,
          usedBytes: section.usedBytes,
          totalBytes: storageBytes,
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (index, row) in rows.indexed)
              PackRow(
                key: ValueKey(row.entry.id),
                row: row,
                onDownload: () => viewModel.download(row.entry.id),
                onDelete: () => viewModel.delete(row.entry.id),
                onStop: () => viewModel.stop(row.entry.id),
                onResume: () => viewModel.resume(row.entry.id),
                onUpdate: () => viewModel.download(row.entry.id),
                onRollback: () => unawaited(_confirmRollback(context, row)),
                onRedownload: () =>
                    unawaited(viewModel.redownload(row.entry.id)),
                divider: index < rows.length - 1,
              ),
          ],
        ),
      ],
    );
  }

  Future<void> _confirmRollback(BuildContext context, PackRowState row) async {
    final confirmed = await Navigator.of(context).push(
      sheetRoute<bool>(
        context,
        builder: (context) => const RollbackPackSheet(),
      ),
    );
    if (confirmed ?? false) await viewModel.rollback(row.entry.id);
  }
}

/// The category name of `OF-01` that holds packs of [kind]: a text pack is
/// the text of a riwaya, and a timing pack installs with its recitation. The
/// resource manager lists no pages pack yet (B0.3, P-4 gives it a row).
String categoryTitle(AppLocalizations l10n, PackKind kind) => switch (kind) {
  PackKind.tafsir => l10n.resourceCategoryTafsirs,
  PackKind.text => l10n.resourceCategoryRiwayat,
  PackKind.recitation || PackKind.timing => l10n.resourceCategoryRecitations,
  PackKind.pages => throw UnsupportedError('A pages pack has no category yet'),
};
