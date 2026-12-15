import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:holyquran/domain/models/pages_failure.dart';
import 'package:holyquran/domain/models/reader_mode.dart';
import 'package:holyquran/l10n/app_localizations.dart';
import 'package:holyquran/routing/routes.dart';
import 'package:holyquran/ui/core/l10n/megabytes.dart';
import 'package:holyquran/ui/core/widgets/integrity_alert.dart';
import 'package:holyquran/ui/core/widgets/mode_chips.dart';
import 'package:holyquran/ui/core/widgets/progress_bar.dart';
import 'package:holyquran/ui/core/widgets/small_button.dart';
import 'package:holyquran/ui/features/mushaf/view_models/page_reader_view_model.dart';
import 'package:holyquran/ui/features/mushaf/view_models/reader_mode_view_model.dart';
import 'package:holyquran/ui/features/mushaf/views/page_reader_screen.dart';
import 'package:holyquran/ui/features/mushaf/views/reader_mode_switch.dart';
import 'package:holyquran/ui/features/resources/view_models/pages_download_view_model.dart';
import 'package:holyquran/ui/features/resources/views/pages_download_prompt.dart';
import 'package:holyquran/utils/result.dart';
import 'package:provider/provider.dart';

import '../../../../../testing/fakes/fake_app_settings_repository.dart';
import '../../../../../testing/fakes/fake_catalogue_repository.dart';
import '../../../../../testing/fakes/fake_pack_install_repository.dart';
import '../../mushaf/mushaf_harness.dart';
import '../../mushaf/page_reader_fakes.dart';
import '../../mushaf/page_reader_rig.dart';
import '../pages_fixtures.dart';
import '../resources_fixtures.dart';

final _l10n = lookupAppLocalizations(const Locale('ar'));

// Page mode with no pages pack (RD-03, PRD §10.7): the pack is offered with
// its size, downloads through the installer, and declining returns to surah
// mode.
void main() {
  late FakeMushafPageRepository fake;
  late FakeCatalogueRepository catalogue;
  late FakePackInstallRepository installs;
  late FakeAppSettingsRepository settings;
  late List<String> went;

  setUp(() {
    fake = FakeMushafPageRepository()
      ..layoutResult = const Failure(PagesPackNotInstalled());
    catalogue = FakeCatalogueRepository(pagesCatalogue());
    installs = FakePackInstallRepository();
    settings = FakeAppSettingsRepository(readerMode: ReaderMode.page);
    went = [];
  });
  tearDown(() => fake.dispose());

  Future<void> open(
    WidgetTester tester, {
    bool offered = true,
    double textScale = 1,
  }) async {
    tester.view
      ..physicalSize = pageReaderPhone
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final model = PageReaderViewModel(pages: fake);
    addTearDown(model.dispose);
    final router = GoRouter(
      initialLocation: '/reader',
      routes: [
        GoRoute(
          path: '/reader',
          builder: (context, state) => MultiProvider(
            providers: [
              Provider<ReaderModeViewModel?>.value(
                value: ReaderModeViewModel(settings),
              ),
              ChangeNotifierProvider<PagesDownloadViewModel?>(
                create: (_) => offered
                    ? PagesDownloadViewModel(
                        catalogue: catalogue,
                        installs: installs,
                      )
                    : null,
              ),
            ],
            child: PageReaderScreen(
              viewModel: model,
              unavailableBuilder: (context) => PagesDownloadPrompt(
                viewModel: context.read<PagesDownloadViewModel?>(),
                onDecline: () => unawaited(returnToSurahMode(context)),
              ),
            ),
          ),
        ),
        GoRoute(
          path: Routes.mushaf,
          builder: (context, state) {
            went.add(state.uri.path);
            expect(state.extra, Routes.surahReaderExtra);
            return const SizedBox();
          },
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(readerRouterApp(router, textScale: textScale));
    await loaded(tester, model);
  }

  Finder inPrompt(Finder finder) =>
      find.descendant(of: find.byType(PageReaderScreen), matching: finder);

  testWidgets('offers the pack with its size, and downloads it through the '
      'installer', (tester) async {
    await open(tester);

    expect(find.text('Synthetic pages title'), findsOneWidget);
    expect(
      find.textContaining(
        _l10n.resourceAvailableMeta(megabytes(_l10n, 6000000)),
      ),
      findsOneWidget,
    );
    expect(pages, findsNothing);
    expect(find.byType(ModeChips), findsNothing);

    await tester.tap(find.text(_l10n.resourceDownload));
    await tester.pump();

    expect(installs.calls, [('install', pagesId)]);
  });

  testWidgets('shows the progress of a download under way, which can be '
      'stopped', (tester) async {
    installs.jobs = [jobOf(catalogue.catalogue!, pagesId, sixtyPercent)];
    await open(tester);

    expect(inPrompt(find.byType(ProgressBar)), findsOneWidget);
    await tester.tap(find.text(_l10n.resourceStop));
    await tester.pump();

    expect(installs.calls, [('pause', pagesId)]);
  });

  testWidgets('a download that failed says so, with the existing words, and '
      'can be tried again', (tester) async {
    installs.jobs = [
      jobOf(catalogue.catalogue!, pagesId, downloadFailed(pagesId)),
    ];
    await open(tester);

    expect(find.text(_l10n.connectionFailed), findsOneWidget);
    await tester.tap(find.text(_l10n.resourceDownload));
    await tester.pump();

    expect(installs.calls, [('install', pagesId)]);
  });

  testWidgets('with no catalogue reachable it says the connection failed', (
    tester,
  ) async {
    catalogue.catalogue = null;
    await open(tester);
    await tester.pumpAndSettle();

    expect(find.byType(IntegrityAlert), findsOneWidget);
    expect(find.text(_l10n.connectionFailed), findsOneWidget);
    expect(find.text(_l10n.resourceDownload), findsNothing);
  });

  group('with a catalogue kept from before the pages pack was listed', () {
    setUp(() => catalogue = FakeCatalogueRepository(catalogueWith()));

    testWidgets('it is fetched again and the pack offered', (tester) async {
      catalogue.refreshes = () => Ok(pagesCatalogue());
      await open(tester);
      await tester.pumpAndSettle();

      expect(catalogue.refreshCount, 1);
      expect(find.text(_l10n.resourceDownload), findsOneWidget);
      expect(find.byType(IntegrityAlert), findsNothing);
    });

    testWidgets('when it cannot be fetched it says the connection failed, '
        'with the way back', (tester) async {
      await open(tester);
      await tester.pumpAndSettle();

      expect(catalogue.refreshCount, 1);
      expect(find.text(_l10n.connectionFailed), findsOneWidget);
      expect(find.text(_l10n.resourceDownload), findsNothing);
      expect(find.text(_l10n.resourceCancel), findsOneWidget);
    });

    testWidgets('when the fetched one lists no pack either, only the way '
        'back is shown', (tester) async {
      catalogue.refreshes = () => Ok(catalogueWith());
      await open(tester);
      await tester.pumpAndSettle();

      expect(find.byType(IntegrityAlert), findsNothing);
      expect(find.text(_l10n.resourceDownload), findsNothing);
      expect(find.byType(SmallButton), findsOneWidget);
      await tester.tap(find.text(_l10n.resourceCancel));
      await tester.pumpAndSettle();
      expect(went, [Routes.mushaf]);
    });
  });

  testWidgets('declining returns to surah mode, remembered', (tester) async {
    await open(tester);

    await tester.tap(find.text(_l10n.resourceCancel));
    await tester.pumpAndSettle();

    expect(settings.readerMode, ReaderMode.surah);
    expect(went, [Routes.mushaf]);
  });

  testWidgets('where the app offers no pack, the way back is all there is', (
    tester,
  ) async {
    await open(tester, offered: false);

    expect(find.byType(SmallButton), findsOneWidget);
    await tester.tap(find.text(_l10n.resourceCancel));
    await tester.pumpAndSettle();

    expect(went, [Routes.mushaf]);
  });

  testWidgets('lays out at 200% text without overflow', (tester) async {
    await open(tester, textScale: 2);

    expect(tester.takeException(), isNull);
    expect(find.text(_l10n.resourceDownload), findsOneWidget);
    expect(find.text(_l10n.resourceCancel), findsOneWidget);
  });
}
