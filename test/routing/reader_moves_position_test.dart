import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:holyquran/data/repositories/app_settings_repository.dart';
import 'package:holyquran/data/repositories/mushaf_page_repository.dart';
import 'package:holyquran/data/repositories/pack_integrity_repository.dart';
import 'package:holyquran/data/repositories/quran_index_repository.dart';
import 'package:holyquran/data/repositories/quran_text_repository.dart';
import 'package:holyquran/data/repositories/reading_position_repository.dart';
import 'package:holyquran/domain/models/edition_map.dart';
import 'package:holyquran/domain/models/pack_text.dart';
import 'package:holyquran/domain/models/quran_address.dart';
import 'package:holyquran/domain/models/reader_mode.dart';
import 'package:holyquran/domain/models/surah_info.dart';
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
import 'package:holyquran/ui/core/reader/position_bar_button.dart';
import 'package:holyquran/ui/core/widgets/button.dart';
import 'package:holyquran/ui/core/widgets/continue_card.dart';
import 'package:holyquran/ui/core/widgets/mode_chips.dart';
import 'package:holyquran/ui/core/widgets/number_field.dart';
import 'package:holyquran/ui/features/home/view_models/home_view_model.dart';
import 'package:holyquran/ui/features/home/views/home_screen.dart';
import 'package:holyquran/ui/features/mushaf/view_models/page_reader_view_model.dart';
import 'package:holyquran/ui/features/mushaf/views/mushaf_screen.dart';
import 'package:holyquran/ui/features/mushaf/views/page_reader_screen.dart';
import 'package:provider/provider.dart';

import '../../testing/fakes/fake_app_settings_repository.dart';
import '../../testing/fakes/fake_quran_index_repository.dart';
import '../../testing/fakes/fake_reading_position_repository.dart';
import '../../testing/open_files.dart';
import '../ui/features/mushaf/mushaf_harness.dart';
import '../ui/features/mushaf/page_reader_rig.dart';

final _l10n = lookupAppLocalizations(const Locale('ar'));

QuranAddress _at(int surah, int ayah) => QuranAddress('hafs', surah, ayah);

// Every way the reader is moved by the user (RD-12): a swipe, «اذهب إلى» a
// page, a surah or an ayah. Each leaves the reading position where the user
// went, so that «متابعة القراءة» on the home screen continues from there.
// The pages pack is synthetic: its 604 made-up pages hold two ayat each.
void main() {
  late Directory root;
  late MushafRig surahs;
  late PagesRig packs;

  setUpAll(() async {
    root = await Directory.systemTemp.createTemp('reader_moves_position');
    surahs = await MushafRig.load(root);
    packs = await PagesRig.load(root);
  });
  tearDownAll(() async {
    surahs.close();
    await packs.close();
    expectNoOpenFilesUnder(root);
    await root.delete(recursive: true);
  });

  // The pages pack's own division: page p holds the ayat 2p-1 and 2p of the
  // made-up run of 61 surahs of 20 ayat.
  QuranAddress firstOfPage(int page) =>
      _at((2 * (page - 1)) ~/ 20 + 1, (2 * (page - 1)) % 20 + 1);

  // [withText] gives the surahs the text pack holds the counts it has.
  QuranIndexRepository pagedIndex({bool withText = false}) =>
      FakeQuranIndexRepository(
        surahs: [
          for (var surah = 1; surah <= 61; surah++)
            SurahInfo(
              number: surah,
              name: PackText.fromPack('Synthetic surah $surah'),
              ayahCount: withText && surah <= surahs.index.surahs.length
                  ? surahs.index.surahs[surah - 1].ayahCount
                  : 20,
            ),
        ],
        map: EditionMap(
          edition: 'synthetic-edition',
          starts: {
            Division.juz: [_at(1, 1), _at(31, 1)],
            Division.hizb: [_at(1, 1), _at(11, 1), _at(21, 1)],
            Division.rub: [_at(1, 1)],
            Division.page: [
              for (var page = 1; page <= 604; page++) firstOfPage(page),
            ],
          },
          sajdas: const {},
        ),
      );

  Future<GoRouter> pumpApp(
    WidgetTester tester, {
    required ReaderMode mode,
    required FakeReadingPositionRepository positions,
    bool bothPacks = false,
  }) async {
    tester.view
      ..physicalSize = pageReaderPhone
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final paged = mode == ReaderMode.page || bothPacks;
    final MushafPageRepository? repository = paged
        ? (await tester.runAsync(packs.repository))!
        : null;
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
            value: FakeAppSettingsRepository(readerMode: mode),
          ),
          ChangeNotifierProvider<ReadingPositionRepository>.value(
            value: positions,
          ),
          Provider<QuranIndexRepository>.value(
            value: paged ? pagedIndex(withText: bothPacks) : surahs.index,
          ),
          if (!paged || bothPacks) ...[
            Provider<QuranTextRepository>.value(value: surahs.text),
            ListenableProvider<PackIntegrityRepository>.value(
              value: surahs.integrity,
            ),
          ],
          if (repository != null)
            ListenableProvider<MushafPageRepository>.value(value: repository),
        ],
        child: QuranApp(router: router),
      ),
    );
    router.go(Routes.mushaf);
    await tester.pumpAndSettle();
    return router;
  }

  PageReaderViewModel pageModel(WidgetTester tester) =>
      tester.widget<PageReaderScreen>(find.byType(PageReaderScreen)).viewModel;

  // The saves are made as the pack answers, which takes real time.
  Future<void> saved(
    WidgetTester tester,
    FakeReadingPositionRepository positions,
  ) async {
    for (var i = 0; i < 200 && positions.saved.isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    await tester.pumpAndSettle();
  }

  Future<void> choose(WidgetTester tester, String label) async {
    final chip = find.descendant(
      of: find.byType(ModeChips),
      matching: find.text(label),
    );
    await tester.tap(chip);
    await tester.pumpAndSettle();
  }

  Future<void> type(WidgetTester tester, int field, String text) async {
    await tester.enterText(
      find.descendant(
        of: find.byType(NumberField).at(field),
        matching: find.byType(TextField),
      ),
      text,
    );
    await tester.pump();
  }

  Future<void> goTo(
    WidgetTester tester,
    String choice,
    List<String> numbers,
  ) async {
    await tester.tap(find.byType(PositionBarButton));
    await tester.pumpAndSettle();
    await choose(tester, choice);
    for (final (field, number) in numbers.indexed) {
      await type(tester, field, number);
    }
    await tester.tap(find.widgetWithText(Button, _l10n.goToTitle));
    await tester.pumpAndSettle();
  }

  // What the continue-reading card of the home screen holds.
  ContinueReading? card(WidgetTester tester) => tester
      .element(find.byType(HomeScreen))
      .read<HomeViewModel>()
      .continueReading;

  Future<void> showHome(WidgetTester tester, GoRouter router) async {
    router.go(Routes.home);
    await tester.pumpAndSettle();
    expect(find.byType(ContinueCard), findsOneWidget);
  }

  group('in page mode', () {
    testWidgets('«اذهب إلى» a page makes that page the position «متابعة '
        'القراءة» continues from', (tester) async {
      final positions = FakeReadingPositionRepository(last: _at(1, 1));
      final router = await pumpApp(
        tester,
        mode: ReaderMode.page,
        positions: positions,
      );
      expect(find.byType(PageReaderScreen), findsOneWidget);
      await loaded(tester, pageModel(tester));

      await goTo(tester, _l10n.goToPage, ['7']);
      final model = pageModel(tester);
      await loaded(tester, model);
      await saved(tester, positions);

      expect(model.page, 7);
      expect(positions.last, firstOfPage(7));
      await showHome(tester, router);
      final reading = card(tester)!;
      expect(reading.address, firstOfPage(7));
      expect(reading.page, 7);
    });

    testWidgets('turning to a page by swiping records the same position, '
        'the first ayah of the page', (tester) async {
      final positions = FakeReadingPositionRepository(last: _at(1, 1));
      final router = await pumpApp(
        tester,
        mode: ReaderMode.page,
        positions: positions,
      );
      final model = pageModel(tester);
      await loaded(tester, model);

      await tester.fling(pages, const Offset(300, 0), 1000);
      await loaded(tester, model);
      await saved(tester, positions);

      expect(model.page, 2);
      expect(positions.last, firstOfPage(2));
      await showHome(tester, router);
      expect(card(tester)!.address, firstOfPage(2));
    });

    testWidgets('«اذهب إلى» an ayah makes that ayah the position', (
      tester,
    ) async {
      final positions = FakeReadingPositionRepository(last: _at(1, 1));
      final router = await pumpApp(
        tester,
        mode: ReaderMode.page,
        positions: positions,
      );
      await loaded(tester, pageModel(tester));

      await goTo(tester, _l10n.goToAyah, ['2', '5']);
      await loaded(tester, pageModel(tester));
      await saved(tester, positions);

      expect(positions.last, _at(2, 5));
      await showHome(tester, router);
      expect(card(tester)!.address, _at(2, 5));
    });

    testWidgets('a link to an ayah, as a search result or a bookmark opens '
        'one, makes it the position', (tester) async {
      final positions = FakeReadingPositionRepository(last: _at(1, 1));
      final router = await pumpApp(
        tester,
        mode: ReaderMode.page,
        positions: positions,
      );
      await loaded(tester, pageModel(tester));

      unawaited(router.push(Routes.mushafRead(_at(4, 3))));
      await tester.pumpAndSettle();
      await loaded(tester, pageModel(tester));
      await saved(tester, positions);

      expect(positions.last, _at(4, 3));
    });

    testWidgets('a reader opened at the position leaves it as it was, '
        'mid-page', (tester) async {
      final positions = FakeReadingPositionRepository(last: _at(2, 5));
      await pumpApp(tester, mode: ReaderMode.page, positions: positions);
      await loaded(tester, pageModel(tester));
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));

      expect(positions.saved, isEmpty);
    });
  });

  // Real time for the packs to answer, then the settled frames.
  Future<void> answered(WidgetTester tester) async {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 300)),
    );
    await tester.pumpAndSettle();
  }

  // What a reader only opened, or reached by the mode switch, leaves: nothing
  // (D-106). The reading position is the user's, and is written by a move.
  group('a reader opened, not asked for, saves no position', () {
    testWidgets('the tab in page mode with no position opens the first page '
        'and saves nothing', (tester) async {
      final positions = FakeReadingPositionRepository();
      final router = await pumpApp(
        tester,
        mode: ReaderMode.page,
        positions: positions,
      );
      expect(find.byType(PageReaderScreen), findsOneWidget);
      await loaded(tester, pageModel(tester));
      await answered(tester);

      expect(pageModel(tester).page, 1);
      expect(positions.saved, isEmpty);
      router.go(Routes.home);
      await tester.pumpAndSettle();
      expect(find.byType(ContinueCard), findsNothing);
    });

    testWidgets('the tab in surah mode with no position saves nothing', (
      tester,
    ) async {
      final positions = FakeReadingPositionRepository();
      await pumpApp(tester, mode: ReaderMode.surah, positions: positions);
      expect(find.byType(MushafScreen), findsOneWidget);
      await answered(tester);

      expect(positions.saved, isEmpty);
    });

    testWidgets('the page the mode switch opens with no ayah known, which '
        'keeps the place, saves nothing', (tester) async {
      final positions = FakeReadingPositionRepository();
      final router = await pumpApp(
        tester,
        mode: ReaderMode.page,
        positions: positions,
      );
      await loaded(tester, pageModel(tester));

      router.go(Routes.mushafPage(1), extra: Routes.keepsPlaceExtra);
      await tester.pumpAndSettle();
      await loaded(tester, pageModel(tester));
      await answered(tester);

      expect(pageModel(tester).page, 1);
      expect(positions.saved, isEmpty);
    });

    testWidgets('the mode switch from page to surah leaves the position '
        'where it was', (tester) async {
      final positions = FakeReadingPositionRepository(last: _at(2, 6));
      await pumpApp(
        tester,
        mode: ReaderMode.page,
        positions: positions,
        bothPacks: true,
      );
      await loaded(tester, pageModel(tester));
      await answered(tester);
      expect(positions.saved, isEmpty);

      await choose(tester, _l10n.displayModeSurah);
      expect(find.byType(MushafScreen), findsOneWidget);
      await answered(tester);

      expect(positions.saved, isEmpty);
      expect(positions.last, _at(2, 6));
    });

    testWidgets('the mode switch from surah to page leaves the position '
        'where it was', (tester) async {
      final positions = FakeReadingPositionRepository(last: _at(2, 6));
      await pumpApp(
        tester,
        mode: ReaderMode.surah,
        positions: positions,
        bothPacks: true,
      );
      await answered(tester);

      await choose(tester, _l10n.displayModePage);
      expect(find.byType(PageReaderScreen), findsOneWidget);
      await loaded(tester, pageModel(tester));
      await answered(tester);

      expect(positions.saved, isEmpty);
      expect(positions.last, _at(2, 6));
    });
  });

  group('in surah mode', () {
    testWidgets('«اذهب إلى» an ayah makes that ayah the position', (
      tester,
    ) async {
      final positions = FakeReadingPositionRepository(last: _at(1, 1));
      final router = await pumpApp(
        tester,
        mode: ReaderMode.surah,
        positions: positions,
      );
      expect(find.byType(MushafScreen), findsOneWidget);

      await goTo(tester, _l10n.goToAyah, ['2', '5']);
      await saved(tester, positions);

      expect(positions.last, _at(2, 5));
      await showHome(tester, router);
      expect(card(tester)!.address, _at(2, 5));
    });

    testWidgets('«اذهب إلى» a surah makes its first ayah the position', (
      tester,
    ) async {
      final positions = FakeReadingPositionRepository(last: _at(1, 1));
      await pumpApp(tester, mode: ReaderMode.surah, positions: positions);

      await goTo(tester, _l10n.goToSurah, ['2']);
      await saved(tester, positions);

      expect(positions.last, _at(2, 1));
    });

    testWidgets('a link to an ayah makes it the position', (tester) async {
      final positions = FakeReadingPositionRepository(last: _at(1, 1));
      final router = await pumpApp(
        tester,
        mode: ReaderMode.surah,
        positions: positions,
      );

      unawaited(router.push(Routes.mushafRead(_at(2, 9))));
      await tester.pumpAndSettle();
      await saved(tester, positions);

      expect(positions.last, _at(2, 9));
    });

    testWidgets('the tab opened at the position leaves it as it was', (
      tester,
    ) async {
      final positions = FakeReadingPositionRepository(last: _at(2, 5));
      await pumpApp(tester, mode: ReaderMode.surah, positions: positions);

      expect(positions.saved, isEmpty);
    });
  });
}
