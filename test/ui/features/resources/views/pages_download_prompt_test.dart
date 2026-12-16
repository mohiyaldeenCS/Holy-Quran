import 'dart:async';

import 'package:flutter/material.dart' hide IconButton;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:holyquran/data/repositories/catalogue_repository.dart';
import 'package:holyquran/domain/models/catalogue.dart';
import 'package:holyquran/domain/models/pages_failure.dart';
import 'package:holyquran/domain/models/reader_mode.dart';
import 'package:holyquran/domain/models/reading_theme.dart';
import 'package:holyquran/l10n/app_localizations.dart';
import 'package:holyquran/routing/routes.dart';
import 'package:holyquran/ui/core/l10n/megabytes.dart';
import 'package:holyquran/ui/core/widgets/icon_button.dart';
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
import '../../../../../testing/golden.dart';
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
    CatalogueRepository? using,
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
                        catalogue: using ?? catalogue,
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
      expect(find.text(_l10n.displayModeSurah), findsOneWidget);
    });

    testWidgets('while the first fetch runs, only the way back is shown', (
      tester,
    ) async {
      final slow = _SlowCatalogue(catalogueWith());
      await open(tester, using: slow);

      expect(find.byType(IntegrityAlert), findsNothing);
      expect(find.byType(SmallButton), findsOneWidget);

      slow.answer.complete(Ok(catalogueWith()));
      await tester.pumpAndSettle();

      expect(find.text(_l10n.pagesPackUnavailable), findsOneWidget);
    });

    testWidgets('when the fetched one lists no pack either, it says page '
        'mode is unavailable above the way back, and not the connection '
        'failure (D-278)', (tester) async {
      catalogue.refreshes = () => Ok(catalogueWith());
      await open(tester);
      await tester.pumpAndSettle();

      expect(find.byType(IntegrityAlert), findsOneWidget);
      expect(find.text(_l10n.pagesPackUnavailable), findsOneWidget);
      expect(find.text(_l10n.connectionFailed), findsNothing);
      expect(find.text(_l10n.resourceDownload), findsNothing);
      expect(find.byType(SmallButton), findsOneWidget);
      expect(
        tester.getBottomLeft(find.byType(IntegrityAlert)).dy,
        lessThan(tester.getTopLeft(find.byType(SmallButton)).dy),
      );
      await tester.tap(find.text(_l10n.displayModeSurah));
      await tester.pumpAndSettle();
      expect(went, [Routes.mushaf]);
    });
  });

  testWidgets('an installed pack that page mode does not use says it is '
      'unavailable, with the way back', (tester) async {
    installs.installed = [installedPages()];
    await open(tester);

    expect(find.text(_l10n.pagesPackUnavailable), findsOneWidget);
    expect(find.text(_l10n.connectionFailed), findsNothing);
    expect(find.text(_l10n.resourceDownload), findsNothing);
    expect(find.text(_l10n.displayModeSurah), findsOneWidget);
  });

  testWidgets('an installed pack with an update offers the update', (
    tester,
  ) async {
    catalogue.catalogue = pagesCatalogue(version: 2);
    installs.installed = [installedPages()];
    await open(tester);

    expect(find.text(_l10n.pagesPackUnavailable), findsNothing);
    expect(find.text(_l10n.resourceUpdate), findsOneWidget);
    await tester.tap(find.text(_l10n.resourceUpdate));
    await tester.pump();

    expect(installs.calls, [('install', pagesId)]);
  });

  testWidgets('declining returns to surah mode, remembered', (tester) async {
    await open(tester);

    await tester.tap(find.text(_l10n.displayModeSurah));
    await tester.pumpAndSettle();

    expect(settings.readerMode, ReaderMode.surah);
    expect(went, [Routes.mushaf]);
  });

  testWidgets('where the app has no catalogue, it says page mode is '
      'unavailable above the way back (D-278)', (tester) async {
    await open(tester, offered: false);

    expect(find.byType(IntegrityAlert), findsOneWidget);
    expect(find.text(_l10n.pagesPackUnavailable), findsOneWidget);
    expect(find.text(_l10n.connectionFailed), findsNothing);
    expect(find.byType(SmallButton), findsOneWidget);
    await tester.tap(find.text(_l10n.displayModeSurah));
    await tester.pumpAndSettle();

    expect(went, [Routes.mushaf]);
  });

  group('for a screen reader', () {
    // The prompt is all the screen holds: the labels of its nodes in the order
    // a screen reader meets them.
    List<String> focusOrder(WidgetTester tester) => [
      for (final node in tester.semantics.simulatedAccessibilityTraversal())
        node.label,
    ];

    final header = [_l10n.back, _l10n.displayModePage];

    testWidgets('the alert comes before the way back', (tester) async {
      final handle = tester.ensureSemantics();
      await open(tester, offered: false);

      expect(focusOrder(tester), [
        ...header,
        _l10n.pagesPackPromptBody,
        _l10n.pagesPackUnavailable,
        _l10n.displayModeSurah,
      ]);
      handle.dispose();
    });

    testWidgets('the connection failure comes before the way back', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      catalogue.catalogue = null;
      await open(tester);
      await tester.pumpAndSettle();

      expect(focusOrder(tester), [
        ...header,
        _l10n.pagesPackPromptBody,
        _l10n.connectionFailed,
        _l10n.displayModeSurah,
      ]);
      handle.dispose();
    });

    testWidgets('the row, then its failure, then the way back', (tester) async {
      final handle = tester.ensureSemantics();
      installs.jobs = [
        jobOf(catalogue.catalogue!, pagesId, downloadFailed(pagesId)),
      ];
      await open(tester);

      final order = focusOrder(tester);

      expect(order.take(header.length), header);
      expect(order[header.length], _l10n.pagesPackPromptBody);
      expect(order[header.length + 1], 'Synthetic pages title');
      expect(order.last, _l10n.displayModeSurah);
      expect(
        order.indexOf(_l10n.resourceDownload),
        allOf(greaterThan(0), lessThan(order.indexOf(_l10n.connectionFailed))),
      );
      expect(order.indexOf(_l10n.connectionFailed), order.length - 2);
      handle.dispose();
    });
  });

  group('the pushed-screen header and the way back (D-291)', () {
    testWidgets('the title «وضع الصفحة» is a heading', (tester) async {
      final handle = tester.ensureSemantics();
      await open(tester);

      expect(
        tester.getSemantics(find.text(_l10n.displayModePage)),
        matchesSemantics(
          label: _l10n.displayModePage,
          isHeader: true,
          textDirection: TextDirection.rtl,
        ),
      );
      handle.dispose();
    });

    testWidgets('«رجوع» declines, once', (tester) async {
      await open(tester);

      await tester.tap(find.bySemanticsLabel(_l10n.back));
      await tester.pumpAndSettle();

      expect(went, [Routes.mushaf]);
      expect(settings.readerMode, ReaderMode.surah);
    });

    testWidgets('Android Back declines, once, and does not pop', (
      tester,
    ) async {
      await open(tester);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      expect(went, [Routes.mushaf]);
      expect(settings.readerMode, ReaderMode.surah);
    });

    testWidgets('«وضع السورة» is the way back and «إلغاء» is gone', (
      tester,
    ) async {
      await open(tester);

      expect(
        find.descendant(
          of: find.byType(SmallButton),
          matching: find.text(_l10n.displayModeSurah),
        ),
        findsOneWidget,
      );
      expect(find.text(_l10n.resourceCancel), findsNothing);
      expect(find.byType(IconButton), findsOneWidget);
    });

    testWidgets('each of the three calls onDecline exactly once and a '
        'running download is not stopped', (tester) async {
      installs.jobs = [jobOf(catalogue.catalogue!, pagesId, sixtyPercent)];
      var declined = 0;
      await tester.pumpWidget(
        goldenApp(
          ReadingTheme.paper,
          PagesDownloadPrompt(
            viewModel: PagesDownloadViewModel(
              catalogue: catalogue,
              installs: installs,
            ),
            onDecline: () => declined++,
          ),
        ),
      );
      await tester.pump();

      await tester.tap(find.bySemanticsLabel(_l10n.back));
      expect(declined, 1);
      await tester.tap(find.text(_l10n.displayModeSurah));
      expect(declined, 2);
      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(declined, 3);
      expect(installs.calls, isEmpty);
    });
  });

  testWidgets('lays out at 200% text without overflow', (tester) async {
    await open(tester, textScale: 2);

    expect(tester.takeException(), isNull);
    expect(find.text(_l10n.pagesPackPromptBody), findsOneWidget);
    expect(find.text(_l10n.resourceDownload), findsOneWidget);
    expect(find.text(_l10n.displayModeSurah), findsOneWidget);
  });

  group('the sentence under the header shows in every state (D-291)', () {
    Finder sentence() => find.text(_l10n.pagesPackPromptBody);

    testWidgets('available', (tester) async {
      await open(tester);
      expect(sentence(), findsOneWidget);
      expect(
        tester.getBottomLeft(sentence()).dy,
        lessThan(tester.getTopLeft(find.text('Synthetic pages title')).dy),
      );
    });

    testWidgets('downloading', (tester) async {
      installs.jobs = [jobOf(catalogue.catalogue!, pagesId, sixtyPercent)];
      await open(tester);
      expect(sentence(), findsOneWidget);
    });

    testWidgets('failed', (tester) async {
      installs.jobs = [
        jobOf(catalogue.catalogue!, pagesId, downloadFailed(pagesId)),
      ];
      await open(tester);
      expect(sentence(), findsOneWidget);
    });

    testWidgets('offline', (tester) async {
      catalogue.catalogue = null;
      await open(tester);
      await tester.pumpAndSettle();
      expect(sentence(), findsOneWidget);
      expect(
        tester.getBottomLeft(sentence()).dy,
        lessThan(tester.getTopLeft(find.byType(IntegrityAlert)).dy),
      );
    });

    testWidgets('loading', (tester) async {
      await open(tester, using: _SlowCatalogue(catalogueWith()));
      expect(sentence(), findsOneWidget);
    });

    testWidgets('unavailable', (tester) async {
      installs.installed = [installedPages()];
      await open(tester);
      expect(sentence(), findsOneWidget);
    });

    testWidgets('no catalogue in the app', (tester) async {
      await open(tester, offered: false);
      expect(sentence(), findsOneWidget);
    });
  });
}

/// A catalogue that keeps [catalogue] and answers its refresh when told to.
final class _SlowCatalogue extends ChangeNotifier
    implements CatalogueRepository {
  _SlowCatalogue(this._kept);

  Catalogue _kept;
  final Completer<Result<Catalogue>> answer = Completer();

  @override
  Catalogue? get catalogue => _kept;

  @override
  Future<Result<Catalogue>> refresh() async {
    final result = await answer.future;
    if (result case Ok(:final value)) {
      _kept = value;
      notifyListeners();
    }
    return result;
  }
}
