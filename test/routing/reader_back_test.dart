import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
import 'package:holyquran/routing/routes/index_routes.dart';
import 'package:holyquran/routing/routes/listen_routes.dart';
import 'package:holyquran/routing/routes/more_routes.dart';
import 'package:holyquran/routing/routes/mushaf_routes.dart';
import 'package:holyquran/routing/routes/study_routes.dart';
import 'package:holyquran/ui/core/app.dart';
import 'package:holyquran/ui/core/widgets/mode_chips.dart';
import 'package:holyquran/ui/features/home/views/home_screen.dart';
import 'package:holyquran/ui/features/index/views/index_screen.dart';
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

// System Back from a page reader leaves the tab, as it does from the surah
// reader in surah mode (RD-04): the page reader stands in place of the surah
// reader, so none is beneath it, however the page reader was reached.
void main() {
  late Directory root;
  late MushafRig surahs;
  late PagesRig pages;
  late int exits;

  setUpAll(() async {
    root = await Directory.systemTemp.createTemp('reader_back');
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
    required ReaderMode mode,
    bool open = false,
    QuranAddress? last,
    Duration? writeDelay,
  }) async {
    tester.view
      ..physicalSize = pageReaderPhone
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final MushafPageRepository repository = (await tester.runAsync(
      pages.repository,
    ))!;
    exits = 0;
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
          ChangeNotifierProvider<AppSettingsRepository>.value(
            value: FakeAppSettingsRepository(
              readerMode: mode,
              openAtLastPosition: open,
              writeDelay: writeDelay,
            ),
          ),
          ChangeNotifierProvider<ReadingPositionRepository>.value(
            value: FakeReadingPositionRepository(last: last),
          ),
          Provider<QuranTextRepository>.value(value: surahs.text),
          Provider<QuranIndexRepository>.value(value: surahs.index),
          ListenableProvider<PackIntegrityRepository>.value(
            value: surahs.integrity,
          ),
          ListenableProvider<MushafPageRepository>.value(value: repository),
        ],
        child: QuranApp(router: router),
      ),
    );
    await tester.pumpAndSettle();
    return router;
  }

  // The platform's Back, which an empty stack passes on to the system.
  Future<void> back(WidgetTester tester) async {
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
  }

  int selectedMode(WidgetTester tester) =>
      tester.widget<ModeChips>(find.byType(ModeChips)).selectedIndex;

  Future<void> settled(WidgetTester tester) async {
    await loaded(
      tester,
      tester.widget<PageReaderScreen>(find.byType(PageReaderScreen)).viewModel,
    );
  }

  testWidgets('reached by the tab in page mode, it leaves the app', (
    tester,
  ) async {
    final router = await pumpApp(
      tester,
      mode: ReaderMode.page,
      last: _at(1, 1),
    );
    router.go(Routes.mushaf);
    await tester.pumpAndSettle();
    await settled(tester);
    expect(find.byType(MushafScreen), findsNothing);

    await back(tester);

    expect(exits, 1);
    expect(find.byType(MushafScreen), findsNothing);
    expect(find.byType(PageReaderScreen), findsOneWidget);
    expect(selectedMode(tester), ReaderMode.page.index);
  });

  testWidgets('reached by the start at the last position, it leaves the app', (
    tester,
  ) async {
    final router = await pumpApp(
      tester,
      mode: ReaderMode.page,
      open: true,
      last: _at(1, 1),
    );
    await settled(tester);
    expect(router.state.uri.path, Routes.mushafPageOf(_at(1, 1)));

    await back(tester);

    expect(exits, 1);
    expect(find.byType(MushafScreen), findsNothing);
    expect(selectedMode(tester), ReaderMode.page.index);
  });

  testWidgets('reached by the switch, it leaves the app', (tester) async {
    final router = await pumpApp(tester, mode: ReaderMode.surah);
    router.go(Routes.mushafRead(_at(1, 1)));
    await tester.pumpAndSettle();
    expect(find.byType(MushafScreen), findsOneWidget);

    await tester.tap(
      find.descendant(
        of: find.byType(ModeChips),
        matching: find.text(_l10n.displayModePage),
      ),
    );
    await tester.pumpAndSettle();
    await settled(tester);
    expect(find.byType(MushafScreen), findsNothing);

    await back(tester);

    expect(exits, 1);
    expect(find.byType(MushafScreen), findsNothing);
    expect(selectedMode(tester), ReaderMode.page.index);
  });

  testWidgets('the switch to surah mode opens the surah reader at the ayah '
      'before page mode is forgotten, and Back stays in it', (tester) async {
    final router = await pumpApp(
      tester,
      mode: ReaderMode.page,
      last: _at(1, 1),
      writeDelay: const Duration(seconds: 1),
    );
    router.go(Routes.mushafPageOf(_at(1, 1)));
    await tester.pumpAndSettle();
    await settled(tester);

    await tester.tap(
      find.descendant(
        of: find.byType(ModeChips),
        matching: find.text(_l10n.displayModeSurah),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(router.state.uri.path, Routes.mushafRead(_at(1, 1)));
    await tester.pumpAndSettle();

    expect(find.byType(MushafScreen), findsOneWidget);
    expect(find.byType(PageReaderScreen), findsNothing);
    expect(selectedMode(tester), ReaderMode.surah.index);
    await back(tester);
    expect(find.byType(MushafScreen), findsOneWidget);
    expect(find.byType(PageReaderScreen), findsNothing);
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('from the surah reader at the tab, Back leaves the app too', (
    tester,
  ) async {
    final router = await pumpApp(tester, mode: ReaderMode.surah);
    router.go(Routes.mushaf);
    await tester.pumpAndSettle();
    expect(find.byType(MushafScreen), findsOneWidget);

    await back(tester);

    expect(exits, 1);
    expect(selectedMode(tester), ReaderMode.surah.index);
  });

  testWidgets('asked for the surah reader, the tab replaces the page reader', (
    tester,
  ) async {
    final router = await pumpApp(tester, mode: ReaderMode.page);
    router.go(Routes.mushaf);
    await tester.pumpAndSettle();
    await settled(tester);
    expect(selectedMode(tester), ReaderMode.page.index);

    router.go(Routes.mushaf, extra: Routes.surahReaderExtra);
    await tester.pumpAndSettle();
    expect(find.byType(MushafScreen), findsOneWidget);
    expect(find.byType(PageReaderScreen), findsNothing);
    expect(selectedMode(tester), ReaderMode.surah.index);
  });

  group('Back from the reader «تابع القراءة» opened returns home', () {
    Future<void> continueReading(WidgetTester tester) async {
      await tester.tap(find.text(_l10n.continueReadingAction));
      await tester.pumpAndSettle();
    }

    testWidgets('in page mode', (tester) async {
      final router = await pumpApp(
        tester,
        mode: ReaderMode.page,
        last: _at(1, 1),
      );
      await continueReading(tester);
      await settled(tester);
      expect(router.state.uri.path, Routes.mushafPageOf(_at(1, 1)));

      await back(tester);

      expect(exits, 0);
      expect(router.state.uri.path, Routes.home);
      expect(find.byType(HomeScreen), findsOneWidget);
      expect(find.byType(PageReaderScreen), findsNothing);
    });

    testWidgets('in surah mode', (tester) async {
      final router = await pumpApp(
        tester,
        mode: ReaderMode.surah,
        last: _at(1, 1),
      );
      await continueReading(tester);
      expect(router.state.uri.path, Routes.mushafRead(_at(1, 1)));
      expect(find.byType(MushafScreen), findsOneWidget);

      await back(tester);

      expect(exits, 0);
      expect(router.state.uri.path, Routes.home);
      expect(find.byType(HomeScreen), findsOneWidget);
      expect(find.byType(MushafScreen), findsNothing);
    });
  });

  group('Back from a screen stacked over the tab', () {
    testWidgets('the index in page mode lands on the page reader', (
      tester,
    ) async {
      final router = await pumpApp(
        tester,
        mode: ReaderMode.page,
        last: _at(1, 1),
      );
      router.go(Routes.mushafIndex);
      await tester.pumpAndSettle();
      expect(find.byType(IndexScreen), findsOneWidget);

      await back(tester);

      expect(router.state.uri.path, Routes.mushaf);
      expect(find.byType(IndexScreen), findsNothing);
      expect(find.byType(MushafScreen), findsNothing);
      await settled(tester);
      expect(selectedMode(tester), ReaderMode.page.index);
    });

    testWidgets('the index in surah mode lands on the surah reader', (
      tester,
    ) async {
      final router = await pumpApp(tester, mode: ReaderMode.surah);
      router.go(Routes.mushafIndex);
      await tester.pumpAndSettle();

      await back(tester);

      expect(router.state.uri.path, Routes.mushaf);
      expect(find.byType(MushafScreen), findsOneWidget);
      expect(find.byType(PageReaderScreen), findsNothing);
      expect(selectedMode(tester), ReaderMode.surah.index);
    });

    testWidgets('the surah reader the decline asked for, reached by go in '
        'page mode, stays the tab\'s reader', (tester) async {
      final router = await pumpApp(
        tester,
        mode: ReaderMode.page,
        last: _at(1, 1),
      );
      router.go(Routes.mushafRead(_at(1, 1)), extra: Routes.surahReaderExtra);
      await tester.pumpAndSettle();
      expect(find.byType(MushafScreen), findsOneWidget);

      await back(tester);

      // The going asked for the surah reader, and the tab keeps it as it asked.
      expect(router.state.uri.path, Routes.mushaf);
      expect(find.byType(MushafScreen), findsOneWidget);
      expect(find.byType(PageReaderScreen), findsNothing);
    });

    testWidgets('an ayah opened in page mode is the page reader, and Back '
        'leaves the app', (tester) async {
      final router = await pumpApp(
        tester,
        mode: ReaderMode.page,
        last: _at(1, 1),
      );
      router.go(Routes.mushafRead(_at(1, 1)));
      await tester.pumpAndSettle();
      await settled(tester);
      expect(router.state.uri.path, Routes.mushafPageOf(_at(1, 1)));
      expect(find.byType(MushafScreen), findsNothing);

      await back(tester);

      expect(exits, 1);
      expect(find.byType(MushafScreen), findsNothing);
    });

    testWidgets('the surah reader reached by go in surah mode lands on the '
        'tab\'s surah reader', (tester) async {
      final router = await pumpApp(tester, mode: ReaderMode.surah);
      router.go(Routes.mushafRead(_at(1, 1)));
      await tester.pumpAndSettle();

      await back(tester);

      expect(router.state.uri.path, Routes.mushaf);
      expect(find.byType(MushafScreen), findsOneWidget);
      expect(find.byType(PageReaderScreen), findsNothing);
    });

    testWidgets('the index opened over the surah reader the decline asked '
        'for keeps that reader beneath', (tester) async {
      final router = await pumpApp(
        tester,
        mode: ReaderMode.page,
        last: _at(1, 1),
      );
      router.go(Routes.mushaf, extra: Routes.surahReaderExtra);
      await tester.pumpAndSettle();
      expect(find.byType(MushafScreen), findsOneWidget);

      unawaited(router.push(Routes.mushafIndex));
      await tester.pumpAndSettle();
      expect(find.byType(MushafScreen, skipOffstage: false), findsOneWidget);
      expect(find.byType(PageReaderScreen, skipOffstage: false), findsNothing);

      await back(tester);

      expect(find.byType(MushafScreen), findsOneWidget);
      expect(find.byType(PageReaderScreen), findsNothing);
    });
  });
}
