import 'package:flutter/material.dart' hide IconButton;
import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/data/repositories/app_settings_repository.dart';
import 'package:holyquran/data/repositories/catalogue_repository.dart';
import 'package:holyquran/data/repositories/download_settings_repository.dart';
import 'package:holyquran/data/repositories/pack_install_repository.dart';
import 'package:holyquran/data/repositories/pack_integrity_repository.dart';
import 'package:holyquran/domain/models/install_job.dart';
import 'package:holyquran/domain/models/pack_failure.dart';
import 'package:holyquran/domain/models/pack_integrity.dart';
import 'package:holyquran/domain/models/reading_theme.dart';
import 'package:holyquran/l10n/app_localizations.dart';
import 'package:holyquran/routing/router.dart';
import 'package:holyquran/routing/routes.dart';
import 'package:holyquran/ui/core/app.dart';
import 'package:holyquran/ui/core/l10n/megabytes.dart';
import 'package:holyquran/ui/core/widgets/icon_button.dart';
import 'package:holyquran/ui/core/widgets/integrity_alert.dart';
import 'package:holyquran/ui/core/widgets/progress_bar.dart';
import 'package:holyquran/ui/core/widgets/resource_row.dart';
import 'package:holyquran/ui/core/widgets/small_button.dart';
import 'package:holyquran/ui/core/widgets/storage_bar.dart';
import 'package:holyquran/ui/features/resources/view_models/recitation_section_view_model.dart';
import 'package:holyquran/ui/features/resources/view_models/resources_view_model.dart';
import 'package:holyquran/ui/features/resources/views/pack_row.dart';
import 'package:holyquran/ui/features/resources/views/resources_screen.dart';
import 'package:holyquran/ui/features/resources/views/sections/delete_resource_sheet.dart';
import 'package:holyquran/ui/features/resources/views/storage_summary.dart';
import 'package:provider/provider.dart';

import '../../../../../testing/fakes/fake_app_settings_repository.dart';
import '../../../../../testing/fakes/fake_catalogue_repository.dart';
import '../../../../../testing/fakes/fake_pack_install_repository.dart';
import '../../../../../testing/fakes/fake_pack_integrity_repository.dart';
import '../../../../../testing/fakes/fake_quran_index_repository.dart';
import '../../../../../testing/fakes/fake_recitation_repository.dart';
import '../../../../../testing/golden.dart';
import '../pages_fixtures.dart';
import '../recitation_downloads_fixtures.dart';
import '../resources_fixtures.dart';

final _l10n = lookupAppLocalizations(const Locale('ar'));

Finder _inSheet(String text) => find.descendant(
  of: find.byType(DeleteResourceSheet),
  matching: find.text(text),
);

late FakeCatalogueRepository _catalogue;
late FakePackInstallRepository _installs;
late FakePackIntegrityRepository _integrity;

/// Every state at once: available, downloading at 60 percent, downloaded,
/// an update, a downloaded pack that failed its check, and a job whose
/// download failed.
void _everyState() {
  final catalogue = _catalogue.catalogue!;
  _installs
    ..installed = [
      installedTafsir(downloadedId),
      installedTafsir(updateId, version: 1),
      installedTafsir(failedId, bytes: 2000),
    ]
    ..jobs = [
      jobOf(catalogue, downloadingId, sixtyPercent),
      jobOf(catalogue, offlineId, downloadFailed(offlineId)),
    ];
  _integrity.report(
    failedId,
    const IntegrityFailed(FileHashMismatch(failedId, 'tafsir.sqlite')),
  );
}

Future<ResourcesViewModel> _pump(
  WidgetTester tester, {
  ReadingTheme theme = ReadingTheme.paper,
  double textScale = 1,
  Size size = const Size(400, 2000),
  int? free = 6000,
}) async {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final viewModel = ResourcesViewModel(
    catalogue: _catalogue,
    installs: _installs,
    integrity: _integrity,
    freeBytes: () async => free,
  );
  addTearDown(viewModel.dispose);
  await tester.pumpWidget(
    goldenApp(
      theme,
      Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: ResourcesScreen(viewModel: viewModel),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return viewModel;
}

Finder _row(String id) => find.byWidgetPredicate(
  (widget) => widget is PackRow && widget.row.entry.id == id,
);

Finder _inRow(String id, Finder finder) =>
    find.descendant(of: _row(id), matching: finder);

void main() {
  setUp(() {
    _catalogue = FakeCatalogueRepository(catalogueWith());
    _installs = FakePackInstallRepository();
    _integrity = FakePackIntegrityRepository();
  });

  testWidgets('titles the screen and each category that holds packs', (
    tester,
  ) async {
    await _pump(tester);
    expect(find.text(_l10n.resourceManagerTitle), findsOneWidget);
    expect(find.text(_l10n.resourceCategoryTafsirs), findsOneWidget);
    expect(find.text(_l10n.resourceCategoryRiwayat), findsOneWidget);
    expect(find.text(_l10n.resourceCategoryRecitations), findsNothing);
    expect(
      find.bySemanticsLabel(_l10n.resourceCategoryTafsirs),
      findsNWidgets(2),
    );
  });

  testWidgets('shows each pack in words: name, state, size, source, version', (
    tester,
  ) async {
    _everyState();
    await _pump(tester);
    final entry = _catalogue.catalogue!.pack(firstUseId)!;
    final size = megabytes(_l10n, entry.bytes);
    String line(String state) =>
        [state, 'Synthetic source summary', '٢'].join(_l10n.dataSeparator);

    final available = tester.widget<ResourceRow>(
      _inRow(firstUseId, find.byType(ResourceRow)),
    );
    expect(available.title, 'Synthetic tafsir title');
    expect(available.status, ResourceStatus.available);
    expect(
      _inRow(firstUseId, find.text(line(_l10n.resourceAvailableMeta(size)))),
      findsOne,
    );
    expect(_inRow(firstUseId, find.text(_l10n.resourceDownload)), findsOne);

    final downloading = tester.widget<ResourceRow>(
      _inRow(downloadingId, find.byType(ResourceRow)),
    );
    expect(downloading.status, ResourceStatus.downloading);
    expect(downloading.progress, closeTo(0.6, 1e-9));
    expect(_inRow(downloadingId, find.text('٦٠٪')), findsOneWidget);

    for (final id in [downloadedId, failedId]) {
      expect(
        _inRow(id, find.text(line(_l10n.resourceDownloadedMeta(size)))),
        findsOneWidget,
        reason: id,
      );
      expect(_inRow(id, find.text(_l10n.resourceDelete)), findsOne);
    }
  });

  testWidgets('an update shows what it changes, last on the line', (
    tester,
  ) async {
    _everyState();
    await _pump(tester);
    final size = megabytes(_l10n, _catalogue.catalogue!.pack(updateId)!.bytes);
    expect(
      _inRow(
        updateId,
        find.text(
          [
            _l10n.resourceDownloadedMeta(size),
            'Synthetic source summary',
            '٢',
            'Synthetic change summary',
          ].join(_l10n.dataSeparator),
        ),
      ),
      findsOne,
    );
    expect(find.textContaining('Synthetic change summary'), findsOneWidget);
    expect(_inRow(updateId, find.text(_l10n.resourceDelete)), findsOne);
  });

  testWidgets('a pack that failed its check shows the alert', (tester) async {
    _everyState();
    await _pump(tester);
    expect(_inRow(failedId, find.byType(IntegrityAlert)), findsOneWidget);
    expect(_inRow(failedId, find.text(_l10n.resourceRedownload)), findsOne);
    expect(_inRow(downloadedId, find.byType(IntegrityAlert)), findsNothing);
    expect(_inRow(offlineId, find.text(_l10n.connectionFailed)), findsOne);
  });

  testWidgets('the actions call the installer', (tester) async {
    _everyState();
    await _pump(tester);

    await tester.tap(_inRow(firstUseId, find.text(_l10n.resourceDownload)));
    await tester.tap(_inRow(downloadedId, find.text(_l10n.resourceDelete)));
    await tester.pumpAndSettle();
    await tester.tap(_inSheet(_l10n.resourceDelete));
    await tester.pumpAndSettle();
    await tester.ensureVisible(
      _inRow(failedId, find.text(_l10n.resourceRedownload)),
    );
    await tester.tap(_inRow(failedId, find.text(_l10n.resourceRedownload)));
    await tester.pumpAndSettle();

    expect(_installs.calls, [
      ('install', firstUseId),
      ('delete', downloadedId),
      ('delete', failedId),
      ('install', failedId),
    ]);
  });

  testWidgets('each category has its storage bar out of what resources use', (
    tester,
  ) async {
    _everyState();
    final viewModel = await _pump(tester);
    final bars = tester.widgetList<StorageBar>(find.byType(StorageBar));
    expect(
      [for (final bar in bars) bar.label],
      [_l10n.resourceCategoryTafsirs, _l10n.resourceCategoryRiwayat],
    );
    expect([for (final bar in bars) bar.usedBytes], [4000, 0]);
    expect(
      {for (final bar in bars) bar.totalBytes},
      {viewModel.installedBytes},
    );
    expect(viewModel.installedBytes, 4000);
    expect(
      tester.getSemantics(find.byType(StorageBar).first).value,
      _l10n.percentValue('١٠٠'),
    );
  });

  testWidgets('recitation audio counts in the total every bar is out of', (
    tester,
  ) async {
    final downloads = FakeRecitationDownloadRepository()
      ..onDevice = {ayahPath(64, 1, 1), ayahPath(64, 1, 2)};
    _installs.installed = [
      installedRecitationPack(),
      installedTafsir(downloadedId),
    ];
    final recitations = RecitationSectionViewModel(
      recitations: FakeRecitationRepository(_catalogue.catalogue!.recitations),
      catalogue: _catalogue,
      installs: _installs,
      integrity: _integrity,
      downloads: downloads,
      settings: InMemoryDownloadSettingsRepository(),
      index: FakeQuranIndexRepository.synthetic(),
      refreshEvery: Duration.zero,
    );
    addTearDown(recitations.dispose);
    tester.view
      ..physicalSize = const Size(400, 2400)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final viewModel = ResourcesViewModel(
      catalogue: _catalogue,
      installs: _installs,
      integrity: _integrity,
      freeBytes: () async => 6000000,
    );
    addTearDown(viewModel.dispose);
    await tester.pumpWidget(
      goldenApp(
        ReadingTheme.paper,
        ResourcesScreen(viewModel: viewModel, recitations: recitations),
      ),
    );
    await tester.pumpAndSettle();

    const audio = 2 * fileBytes;
    expect(recitations.audioBytes, audio);
    StorageBar bar(String label) => tester.widget<StorageBar>(
      find.byWidgetPredicate(
        (widget) => widget is StorageBar && widget.label == label,
      ),
    );
    final tafsirs = bar(_l10n.resourceCategoryTafsirs);
    final recitationBar = bar(_l10n.resourceCategoryRecitations);
    expect(tafsirs.usedBytes, 1000);
    expect(tafsirs.totalBytes, 1000 + audio);
    expect(recitationBar.totalBytes, 1000 + audio);
    expect(recitationBar.usedBytes, audio);
    expect(tafsirs.usedBytes / tafsirs.totalBytes, lessThan(0.01));
    expect(
      recitationBar.usedBytes,
      lessThanOrEqualTo(recitationBar.totalBytes),
    );
  });

  testWidgets('deleting a pack asks first, and cancelling deletes nothing', (
    tester,
  ) async {
    _everyState();
    await _pump(tester);

    await tester.tap(_inRow(downloadedId, find.text(_l10n.resourceDelete)));
    await tester.pumpAndSettle();
    expect(find.byType(DeleteResourceSheet), findsOneWidget);
    expect(_installs.calls, isEmpty);
    expect(
      _inSheet(
        _l10n.resourceDeleteNamed(
          _catalogue.catalogue!.pack(downloadedId)!.title,
        ),
      ),
      findsOneWidget,
    );
    expect(find.text(_l10n.deletePackBody), findsOneWidget);

    await tester.tap(_inSheet(_l10n.resourceCancel));
    await tester.pumpAndSettle();
    expect(find.byType(DeleteResourceSheet), findsNothing);
    expect(_installs.calls, isEmpty);
  });

  testWidgets('says «تعذّر الاتصال» when no catalogue can be had', (
    tester,
  ) async {
    _catalogue.catalogue = null;
    await _pump(tester);
    expect(find.text(_l10n.connectionFailed), findsOneWidget);
    expect(find.byType(PackRow), findsNothing);
  });

  testWidgets('without its repositories it shows its title alone', (
    tester,
  ) async {
    await tester.pumpWidget(
      goldenApp(ReadingTheme.paper, const ResourcesScreen(viewModel: null)),
    );
    expect(find.text(_l10n.resourceManagerTitle), findsOneWidget);
    expect(find.byType(PackRow), findsNothing);
  });

  testWidgets('the back button is labelled and 48 square', (tester) async {
    await _pump(tester);
    final back = find.byType(IconButton);
    expect(tester.widget<IconButton>(back).label, _l10n.back);
    final size = tester.getSize(back);
    expect(size.width, greaterThanOrEqualTo(48));
    expect(size.height, greaterThanOrEqualTo(48));
    expect(find.bySemanticsLabel(_l10n.back), findsOneWidget);
  });

  testWidgets('a download reads its percentage in Arabic-Indic digits', (
    tester,
  ) async {
    _everyState();
    await _pump(tester);
    final bar = _inRow(downloadingId, find.byType(ProgressBar));
    expect(
      tester.getSemantics(bar),
      matchesSemantics(
        label: _l10n.resourceDownloading(titleOf(downloadingId)),
        value: '٦٠٪',
      ),
    );
  });

  testWidgets('a screen opened while a job already waits for its network '
      'shows the percentage reached beside the wait', (tester) async {
    _installs.jobs = [
      jobOf(_catalogue.catalogue!, downloadingId, waitingAtSixtyPercent),
    ];
    await _pump(tester);

    expect(
      _inRow(downloadingId, find.text(_l10n.waitingForNetwork)),
      findsOneWidget,
    );
    expect(
      _inRow(downloadingId, find.text(_l10n.percentValue('٦٠'))),
      findsOneWidget,
    );
    expect(
      _inRow(downloadingId, find.text(_l10n.percentValue('٠'))),
      findsNothing,
    );
  });

  testWidgets('a download under way offers stop, named for its pack', (
    tester,
  ) async {
    _installs.jobs = [
      jobOf(_catalogue.catalogue!, downloadingId, sixtyPercent),
    ];
    await _pump(tester);
    expect(
      _inRow(downloadingId, find.text(_l10n.resourceResume)),
      findsNothing,
    );
    final label = _l10n.resourceStopNamed(titleOf(downloadingId));
    expect(find.bySemanticsLabel(label), findsOneWidget);
    final size = tester.getSize(
      _inRow(downloadingId, find.byType(SmallButton)),
    );
    expect(size.height, greaterThanOrEqualTo(48));

    await tester.tap(_inRow(downloadingId, find.text(_l10n.resourceStop)));
    expect(_installs.calls, [('pause', downloadingId)]);
  });

  testWidgets('a stopped download offers resume, named for its pack', (
    tester,
  ) async {
    _installs.jobs = [
      jobOf(_catalogue.catalogue!, downloadingId, stoppedAtSixtyPercent),
    ];
    await _pump(tester);
    expect(_inRow(downloadingId, find.text(_l10n.resourceStop)), findsNothing);
    expect(
      find.bySemanticsLabel(_l10n.resourceResumeNamed(titleOf(downloadingId))),
      findsOneWidget,
    );
    await tester.tap(_inRow(downloadingId, find.text(_l10n.resourceResume)));
    expect(_installs.calls, [('resume', downloadingId)]);
  });

  testWidgets('a job stopped for space says so and offers resume', (
    tester,
  ) async {
    _installs.jobs = [
      jobOf(_catalogue.catalogue!, downloadingId, stoppedForSpace),
    ];
    await _pump(tester);
    expect(_inRow(downloadingId, find.text(_l10n.lowSpace)), findsOne);
    expect(_inRow(downloadingId, find.text(_l10n.resourceResume)), findsOne);
  });

  testWidgets('a pack being verified offers no stop', (tester) async {
    _installs.jobs = [
      jobOf(_catalogue.catalogue!, downloadingId, const InstallVerifying()),
    ];
    await _pump(tester);
    expect(_inRow(downloadingId, find.byType(SmallButton)), findsNothing);
  });

  testWidgets('an older installed version offers the update', (tester) async {
    _everyState();
    await _pump(tester);
    expect(_inRow(updateId, find.text(_l10n.resourceUpdate)), findsOne);
    expect(_inRow(downloadedId, find.text(_l10n.resourceUpdate)), findsNothing);
    expect(_inRow(updateId, find.text(_l10n.resourceRollback)), findsNothing);

    await tester.tap(_inRow(updateId, find.text(_l10n.resourceUpdate)));
    expect(_installs.calls, [('install', updateId)]);
  });

  testWidgets('after a rollback the row offers the update, which installs', (
    tester,
  ) async {
    _installs.installed = [
      installedTafsir(updateId, version: 1, previousVersion: 2),
    ];
    await _pump(tester);
    expect(_inRow(updateId, find.text(_l10n.resourceRollback)), findsNothing);

    await tester.tap(_inRow(updateId, find.text(_l10n.resourceUpdate)));
    expect(_installs.calls, [('install', updateId)]);
  });

  testWidgets('a rollback that failed says so on its row', (tester) async {
    _installs.installed = [
      installedTafsir(downloadedId, previousVersion: 1),
      installedTafsir(updateId, version: 1),
    ];
    await _pump(tester);
    expect(find.text(_l10n.resourceRollbackFailed), findsNothing);

    await tester.tap(_inRow(downloadedId, find.text(_l10n.resourceRollback)));
    await tester.pumpAndSettle();
    await tester.tap(find.text(_l10n.resourceRollbackConfirmAction));
    await tester.pumpAndSettle();

    expect(_installs.calls, [('rollback', downloadedId)]);
    expect(
      _inRow(downloadedId, find.text(_l10n.resourceRollbackFailed)),
      findsOne,
    );
    expect(
      _inRow(updateId, find.text(_l10n.resourceRollbackFailed)),
      findsNothing,
    );
  });

  testWidgets('a kept previous version offers rollback behind a sheet', (
    tester,
  ) async {
    _installs.installed = [
      installedTafsir(downloadedId, previousVersion: 1),
      installedTafsir(updateId, version: 1),
    ];
    await _pump(tester);
    expect(_inRow(updateId, find.text(_l10n.resourceRollback)), findsNothing);
    final rollback = _inRow(downloadedId, find.text(_l10n.resourceRollback));
    expect(rollback, findsOne);

    await tester.tap(rollback);
    await tester.pumpAndSettle();
    expect(find.text(_l10n.resourceRollbackConfirmTitle), findsOne);
    expect(find.text(_l10n.resourceRollbackConfirmBody), findsOne);
    expect(_installs.calls, isEmpty);

    await tester.tap(find.text(_l10n.resourceCancel));
    await tester.pumpAndSettle();
    expect(_installs.calls, isEmpty);
    expect(find.text(_l10n.resourceRollbackConfirmTitle), findsNothing);

    await tester.tap(rollback);
    await tester.pumpAndSettle();
    await tester.tap(find.text(_l10n.resourceRollbackConfirmAction));
    await tester.pumpAndSettle();
    expect(_installs.calls, [('rollback', downloadedId)]);
    expect(find.text(_l10n.resourceRollbackConfirmTitle), findsNothing);
  });

  testWidgets('shows the used and the free space in Arabic-Indic digits', (
    tester,
  ) async {
    _installs.installed = [installedTafsir(downloadedId, bytes: 2500000)];
    await _pump(tester);
    expect(
      find.text(
        _l10n.storageSummary(megabytes(_l10n, 2500000), megabytes(_l10n, 6000)),
      ),
      findsOneWidget,
    );
    expect(find.textContaining('٢٫٥'), findsOneWidget);
  });

  testWidgets('leaves the summary out while the free space is unknown', (
    tester,
  ) async {
    await _pump(tester, free: null);
    expect(find.byType(StorageSummary), findsNothing);
  });

  for (final theme in ReadingTheme.values) {
    testWidgets('lays out at 200% text on 360 wide in ${theme.name}', (
      tester,
    ) async {
      _everyState();
      await _pump(
        tester,
        theme: theme,
        textScale: 2,
        size: const Size(360, 800),
      );
      expect(tester.takeException(), isNull);
      await tester.dragUntilVisible(
        find.text(_l10n.resourceCategoryRiwayat),
        find.byType(ListView),
        const Offset(0, -300),
      );
      expect(tester.takeException(), isNull);
    });
  }

  group('the route', () {
    Future<void> pumpApp(WidgetTester tester, {required bool provided}) async {
      final router = createRouter();
      addTearDown(router.dispose);
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AppSettingsRepository>.value(
              value: FakeAppSettingsRepository(),
            ),
            if (provided) ...[
              ListenableProvider<CatalogueRepository>.value(value: _catalogue),
              ListenableProvider<PackInstallRepository>.value(value: _installs),
              ListenableProvider<PackIntegrityRepository>.value(
                value: _integrity,
              ),
            ],
          ],
          child: QuranApp(router: router),
        ),
      );
      await tester.pumpAndSettle();
      router.go(Routes.resources);
      await tester.pumpAndSettle();
    }

    testWidgets('opens the manager over the provided repositories', (
      tester,
    ) async {
      await pumpApp(tester, provided: true);
      expect(find.byType(ResourcesScreen), findsOneWidget);
      expect(find.byType(PackRow), findsWidgets);
      expect(_catalogue.refreshCount, 1);
    });

    testWidgets('opens it empty while they are not provided', (tester) async {
      await pumpApp(tester, provided: false);
      expect(find.byType(ResourcesScreen), findsOneWidget);
      expect(find.byType(PackRow), findsNothing);
    });

    testWidgets('back returns to «المزيد»', (tester) async {
      await pumpApp(tester, provided: false);
      await tester.tap(find.bySemanticsLabel(_l10n.back));
      await tester.pumpAndSettle();
      expect(find.byType(ResourcesScreen), findsNothing);
    });
  });

  group('the pages pack (OF-01, B0.3)', () {
    setUp(() => _catalogue.catalogue = pagesCatalogue());

    testWidgets('is a row of the page mushaf category, with its whole size, '
        'and downloads through the installer', (tester) async {
      await _pump(tester);

      expect(find.text(_l10n.resourceCategoryPageMushaf), findsOneWidget);
      final size = megabytes(_l10n, 6000000);
      expect(
        _inRow(pagesId, find.textContaining(_l10n.resourceAvailableMeta(size))),
        findsOneWidget,
      );

      await tester.tap(_inRow(pagesId, find.text(_l10n.resourceDownload)));
      await tester.pump();
      expect(_installs.calls, [('install', pagesId)]);
    });

    testWidgets('an update shows the size of the parts still to fetch, and '
        'an installed pack offers its removal', (tester) async {
      _catalogue.catalogue = pagesCatalogue(version: 2);
      _installs.installed = [
        installedPages(parts: [1, 3]),
      ];
      await _pump(tester);

      expect(
        _inRow(pagesId, find.textContaining(megabytes(_l10n, partBytes(2)))),
        findsOneWidget,
      );

      _installs.installed = [installedPages()];
      _catalogue.catalogue = pagesCatalogue();
      await tester.pumpAndSettle();
      await tester.tap(_inRow(pagesId, find.text(_l10n.resourceDelete)));
      await tester.pumpAndSettle();
      expect(_installs.calls, isEmpty);
      await tester.tap(_inSheet(_l10n.resourceDelete));
      await tester.pumpAndSettle();
      expect(_installs.calls, [('delete', pagesId)]);
    });
  });
}
