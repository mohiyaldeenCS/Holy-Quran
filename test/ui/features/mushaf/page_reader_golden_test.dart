@Tags(['golden'])
library;

import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/domain/models/reading_theme.dart';
import 'package:holyquran/ui/features/mushaf/view_models/page_reader_view_model.dart';

import 'page_reader_rig.dart';

// The page reader on the phone of the reader boards (390 wide), over the
// synthetic pages pack, in each theme: the made-up page of the pack on the
// theme's ground in quran-ink with its white shapes in the ground, under the
// position bar and above the page number; at 200% system text; and with
// everything but the page hidden. The images are made by the CI task
// `goldens` (D-056), never by hand.
void main() {
  late Directory root;
  late PagesRig rig;

  setUpAll(() async {
    root = await Directory.systemTemp.createTemp('page_reader_golden');
    rig = await PagesRig.load(root);
  });
  tearDownAll(() async {
    await rig.close();
    await root.delete(recursive: true);
  });

  Future<void> expectReader(
    WidgetTester tester,
    String name,
    ReadingTheme theme, {
    double textScale = 1,
    bool distractionFree = false,
  }) async {
    tester.view
      ..physicalSize = pageReaderPhone
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final repository = await tester.runAsync(rig.repository);
    // Page 3 holds the made-up ayat 1:5 and 1:6, so the bar has a surah.
    final model = PageReaderViewModel(
      pages: repository,
      index: rig.index,
      page: 3,
    );
    addTearDown(model.dispose);
    await tester.pumpWidget(
      pageReaderApp(model, theme: theme, textScale: textScale),
    );
    await loaded(tester, model);
    model.setDistractionFree(distractionFree);
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(WidgetsApp),
      matchesGoldenFile('goldens/page_reader_${name}_${theme.name}.png'),
    );
  }

  for (final theme in ReadingTheme.values) {
    testWidgets('the page reader in ${theme.name}', (tester) async {
      await expectReader(tester, 'page', theme);
    });

    testWidgets('the page reader at 200% in ${theme.name}', (tester) async {
      await expectReader(tester, 'page_200', theme, textScale: 2);
    });

    testWidgets('the page reader without distraction in ${theme.name}', (
      tester,
    ) async {
      await expectReader(tester, 'page_free', theme, distractionFree: true);
    });
  }
}
