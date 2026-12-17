@Tags(['golden'])
library;

import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/domain/models/ayah_span.dart';
import 'package:holyquran/domain/models/reading_theme.dart';
import 'package:holyquran/ui/features/mushaf/view_models/mushaf_view_model.dart';
import 'package:holyquran/ui/features/mushaf/view_models/page_reader_view_model.dart';
import 'package:holyquran/utils/result.dart';

import '../../../../testing/fakes/fake_bookmark_repository.dart';
import '../../../../testing/fakes/fake_category_repository.dart';
import '../../../../testing/fakes/fake_player_repository.dart';
import '../../../../testing/open_files.dart';
import 'page_reader_rig.dart';
import 'page_reader_touch_rig.dart';
import 'recitation_fixture.dart';

// The page reader on the phone of the reader boards (390 wide), over the
// synthetic pages pack, in each theme: the made-up page of the pack on the
// theme's ground in quran-ink with its white shapes in the ground, under the
// position bar and above the page number; at 200% system text; and with
// everything but the page hidden; in landscape (844 by 390), where the page
// fills the width and is scrolled; with an ayah selected, its rectangles
// behind the page and the toolbar, with every tool working, over it; and with
// an ayah recited, its background and the line under each rectangle of it
// behind the page (SY-01, AX-05, D-277). The
// images are made by the CI task `goldens` (D-056), never by hand.
void main() {
  late Directory root;
  late PagesRig rig;

  setUpAll(() async {
    root = await Directory.systemTemp.createTemp('page_reader_golden');
    rig = await PagesRig.load(root);
  });
  tearDownAll(() async {
    await rig.close();
    expectNoOpenFilesUnder(root);
    await root.delete(recursive: true);
  });

  Future<void> expectReader(
    WidgetTester tester,
    String name,
    ReadingTheme theme, {
    double textScale = 1,
    bool distractionFree = false,
    bool selected = false,
    bool recited = false,
    Size size = pageReaderPhone,
  }) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final repository = await tester.runAsync(rig.repository);
    // Page 3 holds the made-up ayat 1:5 and 1:6, so the bar has a surah.
    // The toolbar of a selected ayah has its real buttons only with the
    // tools that work, the bookmark stores and the sheets to open.
    final store = selected ? FakeBookmarkRepository() : null;
    if (store != null) addTearDown(store.dispose);
    final player = recited ? FakePlayerRepository() : null;
    final model = PageReaderViewModel(
      pages: repository,
      player: player,
      index: rig.index,
      page: 3,
      bookmarks: store,
      categories: selected ? FakeCategoryRepository() : null,
      tools: selected
          ? const AyahTools(play: true, copy: true, share: true)
          : AyahTools.none,
    );
    addTearDown(model.dispose);
    final router = selected ? sheetRoutes() : null;
    if (router != null) addTearDown(router.dispose);
    await tester.pumpWidget(
      pageReaderApp(
        model,
        theme: theme,
        textScale: textScale,
        size: size,
        router: router,
      ),
    );
    await loaded(tester, model);
    if (selected) {
      final spans = await tester.runAsync(() => repository!.spans(3));
      final box = (spans! as Ok<List<AyahSpan>>).value.first.boxes.first;
      model.tap(3, (
        x: (box.left + box.right) ~/ 2,
        y: (box.top + box.bottom) ~/ 2,
      ));
    }
    if (player != null) {
      final spans = await tester.runAsync(() => repository!.spans(3));
      final address = (spans! as Ok<List<AyahSpan>>).value.first.address;
      player.reach(recitationPlan(), ayahSegment(address.surah, address.ayah));
    }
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

    testWidgets('the page reader in landscape in ${theme.name}', (
      tester,
    ) async {
      await expectReader(
        tester,
        'page_landscape',
        theme,
        size: pageReaderLandscape,
      );
    });

    testWidgets('the page reader with an ayah selected in ${theme.name}', (
      tester,
    ) async {
      await expectReader(tester, 'page_selected', theme, selected: true);
    });
  }

  for (final theme in ReadingTheme.values) {
    testWidgets('the page reader with an ayah recited in ${theme.name}', (
      tester,
    ) async {
      await expectReader(tester, 'page_recited', theme, recited: true);
    });
  }
}
