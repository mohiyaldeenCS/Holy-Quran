import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/data/repositories/download_settings_repository.dart';
import 'package:holyquran/domain/models/install_job.dart';
import 'package:holyquran/domain/models/installed_pack.dart';
import 'package:holyquran/domain/models/pack_failure.dart';
import 'package:holyquran/domain/models/pack_integrity.dart';
import 'package:holyquran/domain/models/pack_manifest.dart';
import 'package:holyquran/domain/models/resource_state.dart';
import 'package:holyquran/ui/features/resources/view_models/pack_row_state.dart';
import 'package:holyquran/ui/features/resources/view_models/resources_view_model.dart';
import 'package:holyquran/utils/result.dart';

import '../../../../../testing/fakes/fake_catalogue_repository.dart';
import '../../../../../testing/fakes/fake_pack_install_repository.dart';
import '../../../../../testing/fakes/fake_pack_integrity_repository.dart';
import '../resources_fixtures.dart';

void main() {
  late FakeCatalogueRepository catalogue;
  late FakePackInstallRepository installs;
  late FakePackIntegrityRepository integrity;

  ResourcesViewModel viewModel({int? free = 3000}) {
    final model = ResourcesViewModel(
      catalogue: catalogue,
      installs: installs,
      integrity: integrity,
      freeBytes: () async => free,
    );
    addTearDown(model.dispose);
    return model;
  }

  PackRowState rowOf(ResourcesViewModel model, String id) => model.sections
      .expand((section) => section.rows)
      .singleWhere((row) => row.entry.id == id);

  void failCheck(String id) => integrity.report(
    id,
    IntegrityFailed(FileHashMismatch(id, 'tafsir.sqlite')),
  );

  setUp(() {
    catalogue = FakeCatalogueRepository(catalogueWith());
    installs = FakePackInstallRepository();
    integrity = FakePackIntegrityRepository();
  });

  test('lists tafsirs, then riwayat, and leaves recitations out', () {
    final model = viewModel();
    expect(
      [for (final s in model.sections) s.kind],
      [PackKind.tafsir, PackKind.text],
    );
    expect(
      [for (final row in model.sections.first.rows) row.entry.id],
      [firstUseId, ...extraTafsirs],
    );
    expect(catalogue.refreshCount, 1);
  });

  test('a job already waiting for its network keeps its progress', () {
    installs.jobs = [
      jobOf(catalogue.catalogue!, downloadingId, waitingAtSixtyPercent),
    ];

    final row = rowOf(viewModel(), downloadingId);

    expect(row.waiting, isNotNull);
    expect(row.progress, closeTo(0.6, 1e-9));
  });

  test('joins each pack with its install and its job', () {
    final cat = catalogue.catalogue!;
    installs
      ..installed = [
        installedTafsir(downloadedId),
        installedTafsir(updateId, version: 1),
        installedTafsir(failedId),
      ]
      ..jobs = [
        jobOf(cat, downloadingId, sixtyPercent),
        jobOf(cat, offlineId, downloadFailed(offlineId)),
      ];
    failCheck(failedId);
    final model = viewModel();

    expect(rowOf(model, firstUseId).state, isA<ResourceAvailable>());
    expect(rowOf(model, downloadingId).state, isA<ResourceDownloading>());
    expect(rowOf(model, downloadingId).progress, closeTo(0.6, 1e-9));
    expect(rowOf(model, downloadedId).state, isA<ResourceDownloaded>());
    expect(rowOf(model, updateId).state, isA<ResourceUpdateAvailable>());
    expect(rowOf(model, failedId).alert, PackRowAlert.integrity);
    expect(rowOf(model, offlineId).alert, PackRowAlert.connection);
    expect(rowOf(model, downloadedId).alert, isNull);
  });

  test('a job of unknown size is at the start of its track', () {
    installs.jobs = [
      jobOf(catalogue.catalogue!, downloadingId, const InstallQueued()),
    ];
    expect(rowOf(viewModel(), downloadingId).progress, 0);
  });

  test('a pack that failed its check at install shows the alert', () {
    installs.jobs = [
      jobOf(catalogue.catalogue!, failedId, verificationFailed(failedId)),
    ];
    final model = viewModel();
    expect(rowOf(model, failedId).state, isA<ResourceAvailable>());
    expect(rowOf(model, failedId).alert, PackRowAlert.integrity);
  });

  test('a failed check of a pack not installed shows no alert', () {
    failCheck(failedId);
    expect(rowOf(viewModel(), failedId).alert, isNull);
  });

  test('the space of each category and the free space add up', () async {
    installs.installed = [
      installedTafsir(downloadedId, bytes: 700),
      installedTafsir(updateId, version: 1, bytes: 300),
    ];
    final model = viewModel();
    await pumpEventQueue();

    final [tafsirs, riwayat] = model.sections;
    expect(tafsirs.usedBytes, 1000);
    expect(riwayat.usedBytes, 0);
    expect(model.installedBytes, 1000);
    expect(model.freeBytes, 3000);
  });

  test('an unknown free space is null', () async {
    installs.installed = [installedTafsir(downloadedId, bytes: 700)];
    final model = viewModel(free: null);
    await pumpEventQueue();
    expect(model.freeBytes, isNull);
    expect(model.installedBytes, 700);
  });

  test('download, delete and download again call the installer', () async {
    installs.installed = [installedTafsir(failedId)];
    failCheck(failedId);
    final model = viewModel();

    model
      ..download(firstUseId)
      ..delete(downloadedId);
    await model.redownload(offlineId);
    await model.redownload(failedId);
    await pumpEventQueue();

    expect(installs.calls, [
      ('install', firstUseId),
      ('delete', downloadedId),
      ('install', offlineId),
      ('delete', failedId),
      ('install', failedId),
    ]);
  });

  group('Wi-Fi only (OF-04, D-248)', () {
    late List<bool> requested;

    setUp(() {
      requested = [];
      installs.installs = (request) {
        requested.add(request.wifiOnly);
        return Failure(AlreadyQueued(request.packId));
      };
    });

    for (final wifiOnly in [true, false]) {
      test('a download follows the setting, $wifiOnly', () async {
        final model = ResourcesViewModel(
          catalogue: catalogue,
          installs: installs,
          integrity: integrity,
          freeBytes: () async => null,
          settings: InMemoryDownloadSettingsRepository(wifiOnly: wifiOnly),
        );
        addTearDown(model.dispose);
        model.download(firstUseId);
        await pumpEventQueue();
        expect(requested, [wifiOnly]);
      });
    }

    test('a change of the setting applies to the next download', () async {
      final settings = InMemoryDownloadSettingsRepository();
      final model = ResourcesViewModel(
        catalogue: catalogue,
        installs: installs,
        integrity: integrity,
        freeBytes: () async => null,
        settings: settings,
      );
      addTearDown(model.dispose);
      model.download(firstUseId);
      await settings.setWifiOnly(false);
      model.download(firstUseId);
      await pumpEventQueue();
      expect(requested, [true, false]);
    });

    test('without a setting the default holds', () async {
      viewModel().download(firstUseId);
      await pumpEventQueue();
      expect(requested, [DownloadSettingsRepository.wifiOnlyDefault]);
    });
  });

  test('stop, resume and rollback call the installer', () async {
    final model = viewModel();
    model
      ..stop(downloadingId)
      ..resume(downloadingId);
    await model.rollback(downloadedId);
    expect(installs.calls, [
      ('pause', downloadingId),
      ('resume', downloadingId),
      ('rollback', downloadedId),
    ]);
  });

  test('says which actions a row offers from its state', () {
    final cat = catalogue.catalogue!;
    installs
      ..installed = [
        installedTafsir(downloadedId, previousVersion: 1),
        installedTafsir(updateId, version: 1, previousVersion: 0),
        installedTafsir(failedId),
      ]
      ..jobs = [
        jobOf(cat, downloadingId, sixtyPercent),
        jobOf(cat, offlineId, stoppedAtSixtyPercent),
        jobOf(cat, firstUseId, stoppedForSpace),
      ];
    final model = viewModel();

    final running = rowOf(model, downloadingId);
    expect((running.canStop, running.canResume), (true, false));
    final stopped = rowOf(model, offlineId);
    expect((stopped.canStop, stopped.canResume), (false, true));
    final lowSpace = rowOf(model, firstUseId);
    expect((lowSpace.canStop, lowSpace.canResume), (false, true));
    expect(lowSpace.alert, PackRowAlert.lowSpace);

    expect(rowOf(model, downloadedId).canRollback, isTrue);
    expect(rowOf(model, downloadedId).canUpdate, isFalse);
    expect(rowOf(model, updateId).canUpdate, isTrue);
    expect(rowOf(model, updateId).canRollback, isTrue);
    expect(rowOf(model, failedId).canRollback, isFalse);
    expect(running.canRollback, isFalse);
  });

  test('after a rollback the row offers the update, not another rollback', () {
    installs.installed = [
      installedTafsir(updateId, version: 1, previousVersion: 2),
      installedTafsir(downloadedId, previousVersion: 1),
    ];
    final model = viewModel();

    final rolledBack = rowOf(model, updateId);
    expect(rolledBack.canUpdate, isTrue);
    expect(rolledBack.canRollback, isFalse);
    expect(rowOf(model, downloadedId).canRollback, isTrue);
  });

  test('the update after a rollback installs the catalogue version', () {
    installs.installed = [
      installedTafsir(updateId, version: 1, previousVersion: 2),
    ];
    viewModel().download(updateId);
    expect(installs.calls, [('install', updateId)]);
  });

  group('a failed rollback', () {
    test('is shown on its row, and only on its row', () async {
      installs.installed = [
        installedTafsir(downloadedId, previousVersion: 1),
        installedTafsir(updateId, version: 1, previousVersion: 0),
      ];
      final model = viewModel();
      var notified = 0;
      model.addListener(() => notified++);

      await model.rollback(downloadedId);

      expect(rowOf(model, downloadedId).alert, PackRowAlert.rollbackFailed);
      expect(rowOf(model, updateId).alert, isNull);
      expect(notified, greaterThan(0));
    });

    test('is not shown when the rollback worked', () async {
      installs
        ..installed = [installedTafsir(downloadedId, previousVersion: 1)]
        ..rollbacks = (id) => Ok(installedTafsir(id, version: 1));
      final model = viewModel();

      await model.rollback(downloadedId);

      expect(rowOf(model, downloadedId).alert, isNull);
    });

    test('is not set by a second request that is already queued', () async {
      var calls = 0;
      installs
        ..installed = [installedTafsir(downloadedId, previousVersion: 1)]
        ..rollbacks = (id) => ++calls == 1
            ? Ok(installedTafsir(id, version: 1))
            : Failure(AlreadyQueued(id));
      final model = viewModel();

      await Future.wait([
        model.rollback(downloadedId),
        model.rollback(downloadedId),
      ]);

      expect(rowOf(model, downloadedId).alert, isNull);
    });

    test('is cleared by a later rollback that worked', () async {
      installs.installed = [installedTafsir(downloadedId, previousVersion: 1)];
      final model = viewModel();
      await model.rollback(downloadedId);
      expect(rowOf(model, downloadedId).alert, PackRowAlert.rollbackFailed);

      installs.rollbacks = (id) => Ok(installedTafsir(id, version: 1));
      await model.rollback(downloadedId);

      expect(rowOf(model, downloadedId).alert, isNull);
    });

    test('from a first rollback ending late is cleared by a second that '
        'worked', () async {
      final first = Completer<Result<InstalledPack>>();
      final second = Completer<Result<InstalledPack>>();
      final answers = [first, second];
      installs
        ..installed = [installedTafsir(downloadedId, previousVersion: 1)]
        ..rollbacks = (id) => answers.removeAt(0).future;
      final model = viewModel();

      final a = model.rollback(downloadedId);
      final b = model.rollback(downloadedId);
      first.complete(const Failure(NoPreviousVersion(downloadedId)));
      await a;
      expect(rowOf(model, downloadedId).alert, PackRowAlert.rollbackFailed);

      second.complete(Ok(installedTafsir(downloadedId, version: 1)));
      await b;

      expect(rowOf(model, downloadedId).alert, isNull);
    });

    test('goes at the next rollback, download or delete of the pack', () async {
      installs.installed = [installedTafsir(downloadedId, previousVersion: 1)];
      final model = viewModel();

      await model.rollback(downloadedId);
      installs.rollbacks = (id) => Ok(installedTafsir(id, version: 1));
      await model.rollback(downloadedId);
      expect(rowOf(model, downloadedId).alert, isNull);

      installs.rollbacks = (id) => Failure(NoPreviousVersion(id));
      await model.rollback(downloadedId);
      expect(rowOf(model, downloadedId).alert, PackRowAlert.rollbackFailed);
      model.download(downloadedId);
      expect(rowOf(model, downloadedId).alert, isNull);

      await model.rollback(downloadedId);
      model.delete(downloadedId);
      expect(rowOf(model, downloadedId).alert, isNull);
    });

    test(
      'a rollback that ends after the model is gone changes nothing',
      () async {
        final model = ResourcesViewModel(
          catalogue: catalogue,
          installs: installs,
          integrity: integrity,
          freeBytes: () async => null,
        );
        final pending = model.rollback(downloadedId);
        model.dispose();
        await pending;
      },
    );
  });

  test('the used and the free space', () async {
    installs.installed = [
      installedTafsir(downloadedId, bytes: 700),
      installedTafsir(updateId, version: 1, bytes: 300),
    ];
    final model = viewModel();
    expect(model.freeBytes, isNull);
    await pumpEventQueue();
    expect((model.installedBytes, model.freeBytes), (1000, 3000));
  });

  test('a delete that fails is not followed by an install', () async {
    installs
      ..installed = [installedTafsir(failedId)]
      ..deletes = (id) => Failure(AlreadyQueued(id));
    failCheck(failedId);
    final model = viewModel();
    await model.redownload(failedId);
    expect(installs.calls, [('delete', failedId)]);
  });

  test('a failed update job never deletes the working copy', () async {
    installs
      ..installed = [installedTafsir(updateId, version: 1)]
      ..jobs = [
        jobOf(catalogue.catalogue!, updateId, verificationFailed(updateId)),
      ];
    final model = viewModel();
    expect(rowOf(model, updateId).alert, PackRowAlert.integrity);
    await model.redownload(updateId);
    expect(installs.calls, [('install', updateId)]);
  });

  test('the copy downloaded again is not blamed for the old failure', () async {
    installs.installed = [installedTafsir(failedId)];
    failCheck(failedId);
    final model = viewModel();
    await model.redownload(failedId);
    installs.installed = [installedTafsir(failedId)];
    expect(rowOf(model, failedId).alert, isNull);

    failCheck(failedId);
    expect(rowOf(model, failedId).alert, PackRowAlert.integrity);
  });

  test('a pack being verified is at the end of its track', () {
    installs.jobs = [
      jobOf(catalogue.catalogue!, downloadingId, const InstallVerifying()),
    ];
    expect(rowOf(viewModel(), downloadingId).progress, 1);
  });

  test(
    'reads the free space again only when the installed packs change',
    () async {
      var reads = 0;
      final model = ResourcesViewModel(
        catalogue: catalogue,
        installs: installs,
        integrity: integrity,
        freeBytes: () async => 3000 - 100 * reads++,
      );
      addTearDown(model.dispose);
      await pumpEventQueue();
      expect(reads, 1);

      installs.jobs = [
        jobOf(catalogue.catalogue!, downloadingId, sixtyPercent),
      ];
      await pumpEventQueue();
      expect(reads, 1);

      installs.installed = [installedTafsir(downloadedId, bytes: 500)];
      await pumpEventQueue();
      expect(reads, 2);
      expect(model.freeBytes, 2900);
    },
  );

  test('a free-space answer overtaken by a later read is dropped', () async {
    final answers = <Completer<int?>>[];
    final model = ResourcesViewModel(
      catalogue: catalogue,
      installs: installs,
      integrity: integrity,
      freeBytes: () => (answers..add(Completer<int?>())).last.future,
    );
    addTearDown(model.dispose);
    installs.installed = [installedTafsir(downloadedId, bytes: 500)];
    installs.installed = [installedTafsir(downloadedId, bytes: 500)];
    expect(answers, hasLength(3));

    answers[2].complete(2000);
    await pumpEventQueue();
    answers[1].complete(9000);
    answers[0].complete(9000);
    await pumpEventQueue();
    expect(model.freeBytes, 2000);
  });

  test('says the catalogue is unreachable when none is kept', () async {
    catalogue.catalogue = null;
    final model = viewModel();
    await pumpEventQueue();
    expect(model.unreachable, isTrue);
    expect(model.sections, isEmpty);
  });

  test('serves the kept catalogue when the fetch fails', () async {
    final model = viewModel();
    await pumpEventQueue();
    expect(model.unreachable, isFalse);
    expect(model.sections, isNotEmpty);
  });

  test('notifies when a repository changes', () async {
    final model = viewModel();
    await pumpEventQueue();
    final heard = <String>[];
    model.addListener(() => heard.add('change'));
    installs.installed = [installedTafsir(downloadedId)];
    expect(heard, hasLength(1));
    failCheck(downloadedId);
    expect(heard, hasLength(2));
    catalogue.catalogue = catalogueWith(const []);
    expect(heard, hasLength(3));
  });
}
