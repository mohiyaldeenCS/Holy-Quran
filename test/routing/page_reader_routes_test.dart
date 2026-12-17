import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:holyquran/data/repositories/app_settings_repository.dart';
import 'package:holyquran/data/repositories/mushaf_page_repository.dart';
import 'package:holyquran/data/repositories/quran_index_repository.dart';
import 'package:holyquran/data/repositories/reading_position_repository.dart';
import 'package:holyquran/domain/models/quran_address.dart';
import 'package:holyquran/domain/models/reader_mode.dart';
import 'package:holyquran/routing/router.dart';
import 'package:holyquran/routing/routes.dart';
import 'package:holyquran/routing/routes/home_routes.dart';
import 'package:holyquran/routing/routes/listen_routes.dart';
import 'package:holyquran/routing/routes/more_routes.dart';
import 'package:holyquran/routing/routes/mushaf_routes.dart';
import 'package:holyquran/routing/routes/study_routes.dart';
import 'package:holyquran/ui/core/app.dart';
import 'package:holyquran/ui/core/pages/page_painter.dart';
import 'package:holyquran/ui/features/mushaf/view_models/page_reader_view_model.dart';
import 'package:holyquran/ui/features/mushaf/views/mushaf_screen.dart';
import 'package:holyquran/ui/features/mushaf/views/page_reader_screen.dart';
import 'package:provider/provider.dart';

import '../../testing/fakes/fake_app_settings_repository.dart';
import '../../testing/fakes/fake_reading_position_repository.dart';
import '../../testing/open_files.dart';
import '../ui/features/mushaf/page_reader_rig.dart';

// The page reader's routes, over a synthetic pages pack. The made-up pack
// puts the ayat 5 and 6 of surah 1 on its third page.
void main() {
  late Directory root;
  late PagesRig rig;

  setUpAll(() async {
    root = await Directory.systemTemp.createTemp('page_reader_routes');
    rig = await PagesRig.load(root);
  });
  tearDownAll(() async {
    await rig.close();
    expectNoOpenFilesUnder(root);
    await root.delete(recursive: true);
  });

  Future<GoRouter> pumpApp(
    WidgetTester tester,
    String location, {
    bool withPages = true,
    ReadingPositionRepository? positions,
    ReaderMode readerMode = ReaderMode.surah,
  }) async {
    tester.view
      ..physicalSize = pageReaderPhone
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final MushafPageRepository? pages = withPages
        ? await tester.runAsync(rig.repository)
        : null;
    final router = createRouter(
      features: [
        homeRoutes,
        mushafRoutes,
        listenRoutes,
        studyRoutes,
        moreRoutes,
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AppSettingsRepository>.value(
            value: FakeAppSettingsRepository(readerMode: readerMode),
          ),
          Provider<QuranIndexRepository>.value(value: rig.index),
          if (positions != null)
            ChangeNotifierProvider<ReadingPositionRepository>.value(
              value: positions,
            ),
          if (pages != null)
            ListenableProvider<MushafPageRepository>.value(value: pages),
        ],
        child: QuranApp(router: router),
      ),
    );
    router.go(location);
    await tester.pumpAndSettle();
    return router;
  }

  PageReaderViewModel modelOf(WidgetTester tester) =>
      tester.widget<PageReaderScreen>(find.byType(PageReaderScreen)).viewModel;

  Future<PageReaderViewModel> opened(
    WidgetTester tester,
    String location,
  ) async {
    await pumpApp(tester, location);
    final model = modelOf(tester);
    await loaded(tester, model);
    return model;
  }

  final drawn = find.byWidgetPredicate(
    (widget) => widget is CustomPaint && widget.painter is PagePainter,
  );

  group('the locations', () {
    test('are under the mushaf tab, in the canonical form', () {
      expect(Routes.mushafPage(12), '/mushaf/page/12');
      expect(
        Routes.mushafPageOf(QuranAddress('hafs', 2, 255)),
        '/mushaf/page-of/hafs:2:255',
      );
    });

    test('refuse a page below 1', () {
      expect(() => Routes.mushafPage(0), throwsArgumentError);
    });
  });

  testWidgets('a page number opens the reader at that page', (tester) async {
    final model = await opened(tester, Routes.mushafPage(12));

    expect(find.byType(PageReaderScreen), findsOneWidget);
    expect(find.byType(MushafScreen), findsNothing);
    expect(model.page, 12);
    expect(drawn, findsOneWidget);
  });

  testWidgets('an address opens the reader at its page, by the pack', (
    tester,
  ) async {
    final model = await opened(
      tester,
      Routes.mushafPageOf(QuranAddress('hafs', 1, 5)),
    );

    expect(model.page, 3);
  });

  testWidgets('turning a page saves the first ayah of the page turned to, so '
      'that the tab reopens there (RD-12)', (tester) async {
    final positions = FakeReadingPositionRepository();
    await pumpApp(
      tester,
      Routes.mushaf,
      positions: positions,
      readerMode: ReaderMode.page,
    );
    final model = modelOf(tester);
    await loaded(tester, model);
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    // The tab's own reader opened the first page: no one asked for it.
    expect(positions.saved, isEmpty);

    model.turnTo(3);
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pumpAndSettle();

    expect(positions.saved, [QuranAddress('hafs', 1, 5)]);
  });

  testWidgets('a link to a page saves that page\'s first ayah as the '
      'position, once', (tester) async {
    final positions = FakeReadingPositionRepository();
    await pumpApp(tester, Routes.mushafPage(3), positions: positions);
    await loaded(tester, modelOf(tester));
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));

    expect(positions.saved, [QuranAddress('hafs', 1, 5)]);
  });

  testWidgets('a word address in the canonical form opens its ayah\'s '
      'page', (tester) async {
    final model = await opened(tester, '/mushaf/page-of/hafs:1:6:2');

    expect(model.page, 3);
  });

  testWidgets('an address the pack does not have opens the first page', (
    tester,
  ) async {
    final model = await opened(
      tester,
      Routes.mushafPageOf(QuranAddress('hafs', 114, 1)),
    );

    expect(model.page, 1);
  });

  testWidgets('a page past the pack\'s last opens the last', (tester) async {
    final model = await opened(tester, Routes.mushafPage(9999));

    expect(model.page, 604);
  });

  testWidgets('a page that is not a number opens the first page', (
    tester,
  ) async {
    final model = await opened(tester, '/mushaf/page/abc');

    expect(model.page, 1);
  });

  testWidgets('without the pages repository the reader shows nothing, and no '
      'error', (tester) async {
    await pumpApp(tester, Routes.mushafPage(3), withPages: false);

    expect(find.byType(PageReaderScreen), findsOneWidget);
    expect(modelOf(tester).status, PageReaderStatus.unavailable);
    expect(drawn, findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the mushaf tab still opens the surah reader', (tester) async {
    await pumpApp(tester, Routes.mushaf, withPages: false);

    expect(find.byType(MushafScreen), findsOneWidget);
    expect(find.byType(PageReaderScreen), findsNothing);
  });
}
