import 'package:flutter/widgets.dart';

import 'package:holyquran/l10n/app_localizations.dart';
import 'package:holyquran/ui/core/gallery/gallery_section.dart';
import 'package:holyquran/ui/core/theme/tokens.g.dart';
import 'package:holyquran/ui/core/widgets/integrity_alert.dart';
import 'package:holyquran/ui/core/widgets/resource_row.dart';
import 'package:holyquran/ui/core/widgets/small_button.dart';
import 'package:holyquran/ui/core/widgets/storage_bar.dart';
import 'package:holyquran/ui/core/widgets/unapproved_copy_banner.dart';

// Sample shares of a whole, in bytes: two categories that use some of it,
// one that uses none.
const int _sampleTotal = 1000;
const int _sampleTafsirs = 120;
const int _sampleRiwayat = 40;

// A download shown at 60 percent, as the gallery's `ResourceRow` is.
const double _sampleProgress = 0.6;

/// The gallery's resource-manager section: the storage bar and the
/// integrity alert (PRD §7.7), on sample strings, the states of a pack's row
/// that the manager adds to `ResourceRow` (stop, resume, the low-space alert,
/// update and rollback; `OF-02`, `OF-06`), and the strip that marks the
/// unapproved test copy (D-164). The alert's own wording awaits the owner
/// (docs/plans/PHASE1.md, Appendix C).
class ResourcesGallery extends StatelessWidget {
  const ResourcesGallery({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return GallerySection(
      title: l10n.resourceManagerTitle,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppSpacing.space5,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: AppSpacing.space3,
            children: [
              StorageBar(
                label: l10n.resourceCategoryTafsirs,
                usedBytes: _sampleTafsirs,
                totalBytes: _sampleTotal,
              ),
              StorageBar(
                label: l10n.resourceCategoryRiwayat,
                usedBytes: _sampleRiwayat,
                totalBytes: _sampleTotal,
              ),
              StorageBar(
                label: l10n.resourceCategoryPageMushaf,
                usedBytes: 0,
                totalBytes: _sampleTotal,
              ),
            ],
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ResourceRow(
                title: l10n.sampleResourceTitle,
                status: ResourceStatus.downloading,
                progress: _sampleProgress,
                onStop: _none,
              ),
              ResourceRow(
                title: l10n.sampleResourceTitle,
                status: ResourceStatus.downloading,
                progress: _sampleProgress,
                onResume: _none,
                divider: false,
              ),
              IntegrityAlert(title: l10n.lowSpace),
              Wrap(
                spacing: AppSpacing.space3,
                children: [
                  SmallButton(label: l10n.resourceUpdate, onPressed: _none),
                  SmallButton(
                    label: l10n.resourceRollback,
                    onPressed: _none,
                    outlined: true,
                  ),
                ],
              ),
            ],
          ),
          IntegrityAlert(
            title: l10n.sampleRowLabel,
            body: l10n.sampleLongText,
            action: (label: l10n.resourceRedownload, onPressed: _none),
          ),
          IntegrityAlert(
            action: (label: l10n.resourceRedownload, onPressed: _none),
          ),
          IntegrityAlert(title: l10n.connectionFailed),
          const UnapprovedCopyBanner(),
        ],
      ),
    );
  }
}

void _none() {}
