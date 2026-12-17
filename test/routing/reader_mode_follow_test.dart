import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:holyquran/data/repositories/app_settings_repository.dart';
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
import 'package:holyquran/routing/routes/index_routes.dart';
import 'package:holyquran/routing/routes/listen_routes.dart';
import 'package:holyquran/routing/routes/more_routes.dart';
import 'package:holyquran/routing/routes/mushaf_routes.dart';
import 'package:holyquran/routing/routes/study_routes.dart';
import 'package:holyquran/ui/core/app.dart';
import 'package:holyquran/ui/features/index/views/index_screen.dart';
import 'package:holyquran/ui/features/mushaf/views/mushaf_screen.dart';
import 'package:holyquran/ui/features/mushaf/views/page_reader_screen.dart';
import 'package:holyquran/ui/features/resources/views/pages_download_prompt.dart';
import 'package:provider/provider.dart';

import '../../testing/fakes/fake_app_settings_repository.dart';
import '../../testing/fakes/fake_reading_position_repository.dart';
import '../../testing/open_files.dart';
import '../ui/features/mushaf/mushaf_harness.dart';
import '../ui/features/mushaf/page_reader_rig.dart';

final _l10n = lookupAppLocalizations(const Locale('ar'));

QuranAddress _at(int surah, int ayah) => QuranAddress('hafs', surah, ayah);

// Declining the pages download in page mode chooses surah mode for the whole
// session, whether or not the choice could be stored, and a restart agrees
// (D-282): every way into the mushaf follows the one mode (D-280).
void main() {
  late Directory root;
  late MushafRig surahs;

  setUpAll(() async {
    root = await Directory.systemTemp.createTemp('reader_mode_follow');
    surahs = await MushafRig.load(root);
  });
  tearDownAll(() async {
    surahs.close();
    await deleteExpectingNoOpenFiles(root);
  });

  // The app with no pages pack, so page mode shows the download prompt.
  Future<GoRouter> pumpApp(
    WidgetTester tester,
    AppSettingsRepository settings,
  ) async {
    tester.view
      ..physicalSize = pageReaderPhone
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final router = createRouter(
      features: [
        homeRoutes,
        mushafRoutes,
        indexRoutes,
        listenRoutes,
        studyRoutes,
        moreRoutes,
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AppSettingsRepository>.value(value: settings),
          ChangeNotifierProvider<ReadingPositionRepository>.value(
            value: FakeReadingPositionRepository(last: _at(1, 1)),
          ),
          Provider<QuranTextRepository>.value(value: surahs.text),
          Provider<QuranIndexRepository>.value(value: surahs.index),
          ListenableProvider<PackIntegrityRepository>.value(
            value: surahs.integrity,
          ),
        ],
        child: QuranApp(key: UniqueKey(), router: router),
      ),
    );
    await tester.pumpAndSettle();
    return router;
  }

  Future<void> back(WidgetTester tester) async {
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
  }

  // The index's way into the reader: a push over the index, which page mode
  // turns into the page reader, whose prompt is declined.
  Future<void> declineFromIndex(WidgetTester tester, GoRouter router) async {
    router.go(Routes.mushafIndex);
    await tester.pumpAndSettle();
    expect(find.byType(IndexScreen), findsOneWidget);
    unawaited(router.push<void>(Routes.mushafRead(_at(2, 5))));
    await tester.pumpAndSettle();
    expect(router.state.uri.path, Routes.mushafPageOf(_at(2, 5)));

    await tester.tap(find.text(_l10n.displayModeSurah));
    await tester.pumpAndSettle();
    expect(router.state.uri.path, Routes.mushafRead(_at(2, 5)));
    expect(find.byType(MushafScreen), findsOneWidget);
  }

  void expectSurahReader() {
    expect(find.byType(MushafScreen), findsOneWidget);
    expect(find.byType(PageReaderScreen), findsNothing);
    expect(find.byType(PagesDownloadPrompt), findsNothing);
  }

  testWidgets('declined from a pushed reader, Back to the index then to the '
      'tab shows the surah reader, not the prompt', (tester) async {
    final settings = FakeAppSettingsRepository(readerMode: ReaderMode.page);
    final router = await pumpApp(tester, settings);
    await declineFromIndex(tester, router);
    expect(settings.readerMode, ReaderMode.surah);

    await back(tester);
    expect(find.byType(IndexScreen), findsOneWidget);
    await back(tester);

    expect(router.state.uri.path, Routes.mushaf);
    expectSurahReader();
  });

  testWidgets('declined from a pushed reader, the mushaf tab shows the surah '
      'reader, not the prompt', (tester) async {
    final settings = FakeAppSettingsRepository(readerMode: ReaderMode.page);
    final router = await pumpApp(tester, settings);
    await declineFromIndex(tester, router);

    router.go(Routes.home);
    await tester.pumpAndSettle();
    await tester.tap(find.text(_l10n.tabMushaf));
    await tester.pumpAndSettle();
    await tester.tap(find.text(_l10n.tabMushaf));
    await tester.pumpAndSettle();

    expect(router.state.uri.path, Routes.mushaf);
    expectSurahReader();
  });

  testWidgets('declined, the next ayah opened from the index opens in surah '
      'mode', (tester) async {
    final settings = FakeAppSettingsRepository(readerMode: ReaderMode.page);
    final router = await pumpApp(tester, settings);
    await declineFromIndex(tester, router);
    await back(tester);

    unawaited(router.push<void>(Routes.mushafRead(_at(3, 1))));
    await tester.pumpAndSettle();

    expect(router.state.uri.path, Routes.mushafRead(_at(3, 1)));
    expectSurahReader();
  });

  testWidgets('declined from a page pushed over the tab\'s page reader, Back '
      'shows the surah reader, not the prompt', (tester) async {
    final settings = FakeAppSettingsRepository(readerMode: ReaderMode.page);
    final router = await pumpApp(tester, settings);
    router.go(Routes.mushaf);
    await tester.pumpAndSettle();
    expect(router.state.uri.path, Routes.mushafPageOf(_at(1, 1)));
    // As «اذهب إلى» opened from page mode does.
    unawaited(router.push<void>(Routes.mushafPageOf(_at(2, 5))));
    await tester.pumpAndSettle();

    await tester.tap(find.text(_l10n.displayModeSurah));
    await tester.pumpAndSettle();
    expect(router.state.uri.path, Routes.mushafRead(_at(2, 5)));

    await back(tester);

    expectSurahReader();
  });

  testWidgets('declined from a reader pushed over home, the mushaf tab left '
      'at its page reader shows the surah reader', (tester) async {
    final settings = FakeAppSettingsRepository(readerMode: ReaderMode.page);
    final router = await pumpApp(tester, settings);
    await tester.tap(find.text(_l10n.tabMushaf));
    await tester.pumpAndSettle();
    expect(router.state.uri.path, Routes.mushafPageOf(_at(1, 1)));
    await tester.tap(find.text(_l10n.tabHome));
    await tester.pumpAndSettle();
    // As a bookmark or «تابع القراءة» opens it.
    unawaited(router.push<void>(Routes.mushafRead(_at(2, 5))));
    await tester.pumpAndSettle();
    await tester.tap(find.text(_l10n.displayModeSurah));
    await tester.pumpAndSettle();
    await back(tester);
    expect(router.state.uri.path, Routes.home);

    await tester.tap(find.text(_l10n.tabMushaf));
    await tester.pumpAndSettle();

    expectSurahReader();
  });

  // A restart is a new process: its settings are read back from the store,
  // so it gets a new repository holding only what was stored, and none of
  // the session's choice.
  AppSettingsRepository restarted(FakeAppSettingsRepository stored) =>
      FakeAppSettingsRepository(readerMode: stored.readerMode);

  testWidgets('a restart after the decline opens the tab in surah mode', (
    tester,
  ) async {
    final settings = FakeAppSettingsRepository(readerMode: ReaderMode.page);
    final first = await pumpApp(tester, settings);
    await declineFromIndex(tester, first);

    final router = await pumpApp(tester, restarted(settings));
    router.go(Routes.mushaf);
    await tester.pumpAndSettle();

    expectSurahReader();
  });

  testWidgets('a restart after a decline that could not be stored opens the '
      'tab in the stored page mode', (tester) async {
    final settings = FakeAppSettingsRepository(
      readerMode: ReaderMode.page,
      failWrites: true,
    );
    final first = await pumpApp(tester, settings);
    await declineFromIndex(tester, first);

    final router = await pumpApp(tester, restarted(settings));
    router.go(Routes.mushaf);
    await tester.pumpAndSettle();

    expect(router.state.uri.path, Routes.mushafPageOf(_at(1, 1)));
    expect(find.byType(PageReaderScreen), findsOneWidget);
    expect(find.byType(PagesDownloadPrompt), findsOneWidget);
  });

  testWidgets('when the choice cannot be stored, the session still follows '
      'surah mode', (tester) async {
    final settings = FakeAppSettingsRepository(
      readerMode: ReaderMode.page,
      failWrites: true,
    );
    final router = await pumpApp(tester, settings);
    await declineFromIndex(tester, router);
    expect(settings.readerMode, ReaderMode.page);

    await back(tester);
    await back(tester);
    expect(router.state.uri.path, Routes.mushaf);
    expectSurahReader();

    unawaited(router.push<void>(Routes.mushafRead(_at(3, 1))));
    await tester.pumpAndSettle();
    expect(router.state.uri.path, Routes.mushafRead(_at(3, 1)));
    expectSurahReader();
  });

  group('Android Back on the prompt declines it (D-291)', () {
    late int exits;

    setUp(() => exits = 0);

    void countExits(WidgetTester tester) {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'SystemNavigator.pop') exits++;
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
    }

    testWidgets('at the tab root it opens the surah reader and remembers '
        'surah mode, without leaving the app', (tester) async {
      countExits(tester);
      final settings = FakeAppSettingsRepository(readerMode: ReaderMode.page);
      final router = await pumpApp(tester, settings);
      router.go(Routes.mushaf);
      await tester.pumpAndSettle();
      expect(find.byType(PagesDownloadPrompt), findsOneWidget);

      await back(tester);

      expect(exits, 0);
      expect(settings.readerMode, ReaderMode.surah);
      expectSurahReader();
    });

    testWidgets('on a pushed page reader it opens the surah reader at the '
        'ayah in its place, and a second Back returns to the caller', (
      tester,
    ) async {
      countExits(tester);
      final settings = FakeAppSettingsRepository(readerMode: ReaderMode.page);
      final router = await pumpApp(tester, settings);
      router.go(Routes.mushafIndex);
      await tester.pumpAndSettle();
      unawaited(router.push<void>(Routes.mushafRead(_at(2, 5))));
      await tester.pumpAndSettle();
      expect(find.byType(PagesDownloadPrompt), findsOneWidget);

      await back(tester);

      expect(router.state.uri.path, Routes.mushafRead(_at(2, 5)));
      expect(settings.readerMode, ReaderMode.surah);
      expectSurahReader();

      await back(tester);

      expect(exits, 0);
      expect(find.byType(IndexScreen), findsOneWidget);
    });
  });
}
