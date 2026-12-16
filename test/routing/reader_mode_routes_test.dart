import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:holyquran/data/repositories/app_settings_repository.dart';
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
import 'package:holyquran/ui/features/mushaf/views/mushaf_screen.dart';
import 'package:holyquran/ui/features/mushaf/views/page_reader_screen.dart';
import 'package:provider/provider.dart';

import '../../testing/fakes/fake_app_settings_repository.dart';
import '../../testing/fakes/fake_quran_index_repository.dart';
import '../../testing/fakes/fake_reading_position_repository.dart';

QuranAddress _at(int surah, int ayah) => QuranAddress('hafs', surah, ayah);

// The reader opens in the mode chosen last (RD-04): the mushaf tab's own
// location, the start at the last position (RD-13) and an ayah address
// (D-280) go to the page reader in page mode; the page locations and any going
// that asks for the surah reader are left as they are.
Future<GoRouter> _start(
  WidgetTester tester, {
  required ReaderMode mode,
  QuranAddress? last,
  bool open = false,
}) async {
  final router = createRouter(
    features: [
      homeRoutes,
      mushafRoutesFor(null),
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
          ),
        ),
        ChangeNotifierProvider<ReadingPositionRepository>.value(
          value: FakeReadingPositionRepository(last: last),
        ),
        Provider<QuranIndexRepository>.value(
          value: FakeQuranIndexRepository.synthetic(),
        ),
      ],
      child: QuranApp(router: router),
    ),
  );
  await tester.pumpAndSettle();
  return router;
}

void main() {
  group('the mushaf tab', () {
    testWidgets('opens the surah reader in surah mode', (tester) async {
      final router = await _start(
        tester,
        mode: ReaderMode.surah,
        last: _at(2, 3),
      );

      router.go(Routes.mushaf);
      await tester.pumpAndSettle();

      expect(router.state.uri.path, Routes.mushaf);
      expect(find.byType(MushafScreen), findsOneWidget);
    });

    testWidgets('opens the page reader at the last position in page mode', (
      tester,
    ) async {
      final router = await _start(
        tester,
        mode: ReaderMode.page,
        last: _at(2, 3),
      );

      router.go(Routes.mushaf);
      await tester.pumpAndSettle();

      expect(router.state.uri.path, Routes.mushafPageOf(_at(2, 3)));
      expect(find.byType(PageReaderScreen), findsOneWidget);
    });

    testWidgets('opens the first page in page mode with no position saved, '
        'in place: no one asked for that page, so it is not a link to it', (
      tester,
    ) async {
      final router = await _start(tester, mode: ReaderMode.page);

      router.go(Routes.mushaf);
      await tester.pumpAndSettle();

      expect(router.state.uri.path, Routes.mushaf);
      expect(find.byType(PageReaderScreen), findsOneWidget);
      expect(find.byType(MushafScreen), findsNothing);
    });

    testWidgets('opens the surah reader in page mode when asked to', (
      tester,
    ) async {
      final router = await _start(
        tester,
        mode: ReaderMode.page,
        last: _at(2, 3),
      );

      router.go(Routes.mushaf, extra: Routes.surahReaderExtra);
      await tester.pumpAndSettle();

      expect(router.state.uri.path, Routes.mushaf);
      expect(find.byType(MushafScreen), findsOneWidget);
    });

    testWidgets('leaves the page locations under it alone, in page mode too', (
      tester,
    ) async {
      final router = await _start(
        tester,
        mode: ReaderMode.page,
        last: _at(2, 3),
      );

      router.go(Routes.mushafPage(7));
      await tester.pumpAndSettle();
      expect(router.state.uri.path, Routes.mushafPage(7));

      router.go(Routes.mushafPageOf(_at(2, 1)));
      await tester.pumpAndSettle();
      expect(router.state.uri.path, Routes.mushafPageOf(_at(2, 1)));
    });
  });

  // D-280: an ayah address opened in page mode opens the page reader at it.
  group('an ayah address under the tab', () {
    testWidgets('goes to the page reader at the ayah in page mode', (
      tester,
    ) async {
      final router = await _start(
        tester,
        mode: ReaderMode.page,
        last: _at(2, 3),
      );

      router.go(Routes.mushafRead(_at(2, 1)));
      await tester.pumpAndSettle();

      expect(router.state.uri.path, Routes.mushafPageOf(_at(2, 1)));
      expect(find.byType(PageReaderScreen), findsOneWidget);
      expect(find.byType(MushafScreen), findsNothing);
    });

    testWidgets('pushed in page mode, opens the page reader over the caller', (
      tester,
    ) async {
      final router = await _start(
        tester,
        mode: ReaderMode.page,
        last: _at(2, 3),
      );

      unawaited(router.push<void>(Routes.mushafRead(_at(2, 1))));
      await tester.pumpAndSettle();

      expect(router.state.uri.path, Routes.mushafPageOf(_at(2, 1)));
      expect(find.byType(PageReaderScreen), findsOneWidget);
      expect(find.byType(MushafScreen, skipOffstage: false), findsNothing);
    });

    testWidgets('opens the surah reader in surah mode', (tester) async {
      final router = await _start(
        tester,
        mode: ReaderMode.surah,
        last: _at(2, 3),
      );

      router.go(Routes.mushafRead(_at(2, 1)));
      await tester.pumpAndSettle();

      expect(router.state.uri.path, Routes.mushafRead(_at(2, 1)));
      expect(find.byType(MushafScreen), findsOneWidget);
      expect(find.byType(PageReaderScreen), findsNothing);
    });

    testWidgets('opens the surah reader in page mode when asked to', (
      tester,
    ) async {
      final router = await _start(
        tester,
        mode: ReaderMode.page,
        last: _at(2, 3),
      );

      router.go(Routes.mushafRead(_at(2, 1)), extra: Routes.surahReaderExtra);
      await tester.pumpAndSettle();

      expect(router.state.uri.path, Routes.mushafRead(_at(2, 1)));
      expect(find.byType(MushafScreen), findsOneWidget);
      expect(find.byType(PageReaderScreen), findsNothing);
    });

    testWidgets('is left to the router when malformed, in page mode too', (
      tester,
    ) async {
      final router = await _start(
        tester,
        mode: ReaderMode.page,
        last: _at(2, 3),
      );

      router.go('${Routes.mushaf}/read/not-an-address');
      await tester.pumpAndSettle();

      expect(router.state.uri.path, Routes.home);
    });
  });

  group('the start at the last position', () {
    testWidgets('goes to the page of it in page mode', (tester) async {
      final router = await _start(
        tester,
        mode: ReaderMode.page,
        last: _at(2, 3),
        open: true,
      );

      expect(router.state.uri.path, Routes.mushafPageOf(_at(2, 3)));
    });

    testWidgets('goes to the surah reader at it in surah mode', (tester) async {
      final router = await _start(
        tester,
        mode: ReaderMode.surah,
        last: _at(2, 3),
        open: true,
      );

      expect(router.state.uri.path, Routes.mushafRead(_at(2, 3)));
    });
  });
}
