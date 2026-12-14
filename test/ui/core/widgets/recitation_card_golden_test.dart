@Tags(['golden'])
library;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:holyquran/l10n/app_localizations.dart';
import 'package:holyquran/ui/core/widgets/recitation_card.dart';

import '../../../../testing/golden.dart';

void main() {
  testWidgets('at rest, selected, downloading, and both (D-240)', (
    tester,
  ) async {
    await expectGoldensInThemes(tester, 'recitation_card', (context) {
      final l10n = AppLocalizations.of(context);
      RecitationCard card({bool selected = false, double? progress}) =>
          RecitationCard(
            reciter: l10n.sampleReciter,
            details: l10n.wordTimingTag,
            selected: selected,
            progress: progress,
          );
      return SizedBox(
        width: 360,
        child: goldenColumn([
          card(),
          card(selected: true),
          card(progress: 0.4),
          card(selected: true, progress: 0.4),
        ]),
      );
    }, surfaceSize: const Size(400, 460));
  });
}
