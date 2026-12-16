import 'package:flutter/material.dart' hide IconButton;

import 'package:holyquran/l10n/app_localizations.dart';
import 'package:holyquran/ui/core/metrics/resources_metrics.dart';
import 'package:holyquran/ui/core/theme/theme_context.dart';
import 'package:holyquran/ui/core/widgets/icon_button.dart';
import 'package:holyquran/ui/core/widgets/icon_paths.g.dart';

/// The header of a screen pushed from a hub, as «خطة الحفظ» of the Search board
/// draws it: a back button, then the [title] announced as a heading. Shared by
/// the resource manager and the pages download prompt (D-291).
class ResourcesHeader extends StatelessWidget {
  const ResourcesHeader({required this.title, required this.onBack, super.key});

  final String title;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Padding(
      padding: resourcesHeaderPadding,
      child: Row(
        spacing: resourcesHeaderGap,
        children: [
          IconButton(
            icon: IconName.previous,
            label: AppLocalizations.of(context).back,
            tone: IconButtonTone.tint,
            onPressed: onBack,
          ),
          Expanded(
            child: Semantics(
              header: true,
              child: Text(
                title,
                style: resourcesTitleStyle.copyWith(color: colors.ink),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
