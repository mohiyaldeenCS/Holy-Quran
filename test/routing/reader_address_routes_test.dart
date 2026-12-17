import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:holyquran/data/repositories/app_settings_repository.dart';
import 'package:holyquran/data/repositories/mushaf_page_repository.dart';
import 'package:holyquran/data/repositories/pack_integrity_repository.dart';
import 'package:holyquran/data/repositories/quran_index_repository.dart';
import 'package:holyquran/data/repositories/quran_text_repository.dart';
import 'package:holyquran/data/repositories/reading_position_repository.dart';
import 'package:holyquran/domain/models/quran_address.dart';
import 'package:holyquran/domain/models/reader_mode.dart';
import 'package:holyquran/l10n/app_localizations.dart';
import 'package:holyquran/routing/router.dart';
import 'package:holyquran/routing/routes.dart';
import 'package:holyquran/routing/routes/home_routes.dart';
import 'package:holyquran/routing/routes/listen_routes.dart';
import 'package:holyquran/routing/routes/more_routes.dart';
import 'package:holyquran/routing/routes/mushaf_routes.dart';
import 'package:holyquran/routing/routes/study_routes.dart';
import 'package:holyquran/ui/core/app.dart';
import 'package:holyquran/ui/features/mushaf/view_models/mushaf_view_model.dart';
import 'package:holyquran/ui/features/mushaf/views/mushaf_screen.dart';
import 'package:holyquran/ui/features/mushaf/views/page_reader_screen.dart';
import 'package:provider/provider.dart';

import '../../testing/fakes/fake_app_settings_repository.dart';
import '../../testing/fakes/fake_reading_position_repository.dart';
import '../../testing/open_files.dart';
import '../ui/features/mushaf/mushaf_harness.dart';
import '../ui/features/mushaf/page_reader_rig.dart';

final _l10n = lookupAppLocalizations(const Locale('ar'));

QuranAddress _at(int surah, int ayah) => QuranAddress('hafs', surah, ayah);

MushafViewModel _reader(WidgetTester tester) =>
    tester.widget<MushafScreen>(find.byType(MushafScreen)).viewModel;

// An ayah opened through /mushaf/read/:address in page mode (D-280, RD-04):
// the page reader opens at it over the caller, and wherever page mode cannot
// serve the ayah the surah reader opens at it in the page reader's place, so
// that Back still returns to the caller.
void main() {
  late Directory root;
  late MushafRig surahs;
  late PagesRig pages;

  setUpAll(() async {
    root = await Directory.systemTemp.createTemp('reader_address');
    surahs = await MushafRig.load(root);
    pages = await PagesRig.load(root);
  });
  tearDownAll(() async {
    surahs.close();
    await pages.close();
    expectNoOpenFilesUnder(root);
    await root.delete(recursive: true);
  });

  Future<GoRouter> pumpApp(
    WidgetTester tester, {
    required bool withPages,
    QuranAddress? last,
  }) async {
    tester.view
      ..physicalSize = pageReaderPhone
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final MushafPageRepository? repository = withPages
        ? (await tester.runAsync(pages.repository))!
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
            value: FakeAppSettingsRepository(readerMode: ReaderMode.page),
          ),
          ChangeNotifierProvider<ReadingPositionRepository>.value(
            value: FakeReadingPositionRepository(last: last ?? _at(1, 1)),
          ),
          Provider<QuranTextRepository>.value(value: surahs.text),
          Provider<QuranIndexRepository>.value(value: surahs.index),
          ListenableProvider<PackIntegrityRepository>.value(
            value: surahs.integrity,
          ),
          if (repository != null)
            ListenableProvider<MushafPageRepository>.value(value: repository),
        ],
        child: QuranApp(router: router),
      ),
    );
    await tester.pumpAndSettle();
    return router;
  }

  Future<void> back(WidgetTester tester) async {
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
  }

  Future<void> until(WidgetTester tester, bool Function() done) async {
    for (var i = 0; i < 500 && !done(); i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    await tester.pumpAndSettle();
  }

  testWidgets('pushed in page mode, the page reader at the ayah returns to '
      'the caller on Back', (tester) async {
    final router = await pumpApp(tester, withPages: true);
    expect(router.state.uri.path, Routes.home);

    unawaited(router.push<void>(Routes.mushafRead(_at(1, 1))));
    await tester.pumpAndSettle();
    await until(
      tester,
      () =>
          find.byType(PageReaderScreen).evaluate().isNotEmpty &&
          tester
                  .widget<PageReaderScreen>(find.byType(PageReaderScreen))
                  .viewModel
                  .pageCount >
              0,
    );
    expect(router.state.uri.path, Routes.mushafPageOf(_at(1, 1)));
    expect(find.byType(PageReaderScreen), findsOneWidget);

    await back(tester);

    expect(router.state.uri.path, Routes.home);
    expect(find.byType(PageReaderScreen), findsNothing);
    expect(find.byType(MushafScreen), findsNothing);
  });

  group('with no pages pack, the prompt of the page reader at the ayah', () {
    Future<void> decline(WidgetTester tester) async {
      expect(find.text(_l10n.displayModeSurah), findsOneWidget);
      await tester.tap(find.text(_l10n.displayModeSurah));
      await tester.pumpAndSettle();
    }

    testWidgets('declined, opens the surah reader at the ayah in its place, '
        'and Back returns to the caller', (tester) async {
      final router = await pumpApp(tester, withPages: false);
      unawaited(router.push<void>(Routes.mushafRead(_at(1, 1))));
      await tester.pumpAndSettle();
      expect(router.state.uri.path, Routes.mushafPageOf(_at(1, 1)));

      await decline(tester);

      expect(router.state.uri.path, Routes.mushafRead(_at(1, 1)));
      expect(find.byType(MushafScreen), findsOneWidget);
      expect(find.byType(PageReaderScreen, skipOffstage: false), findsNothing);

      await back(tester);

      expect(router.state.uri.path, Routes.home);
      expect(find.byType(MushafScreen, skipOffstage: false), findsNothing);
    });

    testWidgets('declined, reached by go, opens the surah reader at the ayah, '
        'not at the last position', (tester) async {
      final router = await pumpApp(tester, withPages: false);
      router.go(Routes.mushafRead(_at(2, 5)));
      await tester.pumpAndSettle();
      expect(router.state.uri.path, Routes.mushafPageOf(_at(2, 5)));

      await decline(tester);

      expect(router.state.uri.path, Routes.mushafRead(_at(2, 5)));
      expect(find.byType(MushafScreen), findsOneWidget);
    });

    testWidgets('declined from the tab root at the last position, leaves one '
        'surah reader there and nothing beneath it', (tester) async {
      final router = await pumpApp(tester, withPages: false, last: _at(2, 5));
      router.go(Routes.mushaf);
      await tester.pumpAndSettle();
      expect(router.state.uri.path, Routes.mushafPageOf(_at(2, 5)));

      await decline(tester);

      expect(router.state.uri.path, Routes.mushaf);
      expect(find.byType(MushafScreen, skipOffstage: false), findsOneWidget);
      expect(find.byType(PageReaderScreen, skipOffstage: false), findsNothing);
      await until(tester, () => _reader(tester).position != null);
      expect(_reader(tester).position?.address, _at(2, 5));
      expect(router.canPop(), isFalse);
    });

    testWidgets('declined from the start at the last position, leaves one '
        'surah reader there', (tester) async {
      final router = await pumpApp(tester, withPages: false, last: _at(2, 5));
      router.go(Routes.mushafPageOf(_at(2, 5)));
      await tester.pumpAndSettle();

      await decline(tester);

      expect(find.byType(MushafScreen, skipOffstage: false), findsOneWidget);
      expect(router.canPop(), isFalse);
    });

    testWidgets('declined from the tab root with nothing to return to, opens '
        'the tab\'s reader', (tester) async {
      final router = await pumpApp(tester, withPages: false);
      router.go(Routes.mushafPage(1));
      await tester.pumpAndSettle();

      await decline(tester);

      expect(router.state.uri.path, Routes.mushaf);
      expect(find.byType(MushafScreen), findsOneWidget);
    });
  });

  testWidgets('a last position the pages pack has no page for opens one '
      'surah reader at it from the tab root, not the first page', (
    tester,
  ) async {
    final missing = _at(100, 1);
    final router = await pumpApp(tester, withPages: true, last: missing);

    router.go(Routes.mushaf);
    await tester.pumpAndSettle();
    await until(tester, () => router.state.uri.path == Routes.mushaf);
    await until(
      tester,
      () =>
          find.byType(MushafScreen, skipOffstage: false).evaluate().isNotEmpty,
    );

    expect(find.byType(MushafScreen, skipOffstage: false), findsOneWidget);
    expect(find.byType(PageReaderScreen, skipOffstage: false), findsNothing);
    expect(router.canPop(), isFalse);
  });

  testWidgets('an ayah the pages pack has no page for opens the surah reader '
      'at it, not the first page', (tester) async {
    final router = await pumpApp(tester, withPages: true);
    final missing = _at(100, 1);

    unawaited(router.push<void>(Routes.mushafRead(missing)));
    await tester.pumpAndSettle();
    await until(
      tester,
      () => router.state.uri.path == Routes.mushafRead(missing),
    );

    expect(router.state.uri.path, Routes.mushafRead(missing));
    expect(find.byType(MushafScreen), findsOneWidget);
    expect(find.byType(PageReaderScreen, skipOffstage: false), findsNothing);

    await back(tester);

    expect(router.state.uri.path, Routes.home);
  });
}
