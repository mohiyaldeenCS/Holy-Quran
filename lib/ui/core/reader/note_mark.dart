import 'package:flutter/widgets.dart' hide Icon;

import 'package:holyquran/l10n/app_localizations.dart';
import 'package:holyquran/ui/core/theme/theme_context.dart';
import 'package:holyquran/ui/core/theme/tokens.g.dart';
import 'package:holyquran/ui/core/widgets/icon.dart';
import 'package:holyquran/ui/core/widgets/icon_paths.g.dart';

/// The margin mark of an ayah that has a note (`UD-05`, D-250, 4): the
/// approved `note` icon at the icon size and stroke of the set (24, 1.75), in
/// `primary`. The Mushaf board draws only the bookmark ribbon, so the mark is
/// the icon, not a ribbon without an inner shape. A screen reader hears
/// «ملاحظة»; it is not a target of its own.
final class NoteMark extends StatelessWidget {
  const NoteMark({super.key});

  /// The drawn size, which the margin positions it by.
  static const Size size = Size.square(AppSizes.iconSize);

  @override
  Widget build(BuildContext context) => Icon(
    IconName.note,
    color: context.colors.primary,
    semanticLabel: AppLocalizations.of(context).noteLabel,
  );
}
