import 'package:flutter/widgets.dart';

import 'package:holyquran/l10n/app_localizations.dart';
import 'package:holyquran/ui/core/l10n/arabic_digits.dart';
import 'package:holyquran/ui/core/theme/theme_context.dart';
import 'package:holyquran/ui/core/theme/tokens.g.dart';

/// The mark of a reference-page boundary inside a surah-mode line (`RD-06`,
/// D-071): the number of the page that begins there, as the boards write a
/// page number (`secondary` at weight 600 in `accent`: `Mushaf.dc.html`,
/// «رقم الصفحة»; the reader's footer on `Screens.dc.html`), centred in a
/// marker's place so the text keeps flowing, and shrunk rather than cut if it
/// does not fit. Read as «صفحة n».
final class PageMark extends StatelessWidget {
  const PageMark({required this.page, super.key}) : _drawn = true;

  /// Only read, not drawn: where the interface gives the number's place to
  /// something else, the page is still named to a screen reader (AX-02,
  /// D-300). It takes no room.
  const PageMark.announced({required this.page, super.key}) : _drawn = false;

  final int page;
  final bool _drawn;

  @override
  Widget build(BuildContext context) {
    final digits = arabicDigits(page);
    return Semantics(
      container: true,
      label: AppLocalizations.of(context).pageLabel(digits),
      child: !_drawn
          ? const SizedBox.shrink()
          : ExcludeSemantics(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  digits,
                  maxLines: 1,
                  softWrap: false,
                  style: AppTextStyles.secondary.copyWith(
                    fontWeight: FontWeight.w600,
                    color: context.colors.accent,
                  ),
                ),
              ),
            ),
    );
  }
}
