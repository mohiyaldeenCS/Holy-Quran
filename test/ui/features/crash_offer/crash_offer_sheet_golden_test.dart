@Tags(['golden'])
library;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:holyquran/ui/features/crash_offer/view_models/crash_offer_view_model.dart';
import 'package:holyquran/ui/features/crash_offer/views/crash_offer_sheet.dart';
import 'package:provider/provider.dart';

import '../../../../testing/golden.dart';

void main() {
  testWidgets('the crash offer sheet in each theme', (tester) async {
    await expectGoldensInThemes(
      tester,
      'crash_offer_sheet',
      (context) => ChangeNotifierProvider(
        create: (context) => CrashOfferViewModel(),
        child: const SizedBox(width: 360, child: CrashOfferSheet()),
      ),
      surfaceSize: const Size(400, 480),
    );
  });
}
