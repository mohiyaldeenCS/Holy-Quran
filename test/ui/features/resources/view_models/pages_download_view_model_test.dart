import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/data/repositories/download_settings_repository.dart';
import 'package:holyquran/domain/models/download_progress.dart';
import 'package:holyquran/domain/models/install_job.dart';
import 'package:holyquran/domain/models/resource_state.dart';
import 'package:holyquran/ui/features/resources/view_models/pages_download_view_model.dart';
import 'package:holyquran/utils/result.dart';

import '../../../../../testing/fakes/fake_catalogue_repository.dart';
import '../../../../../testing/fakes/fake_pack_install_repository.dart';
import '../pages_fixtures.dart';
import '../resources_fixtures.dart';

void main() {
  late FakeCatalogueRepository catalogue;
  late FakePackInstallRepository installs;

  PagesDownloadViewModel model() {
    final model = PagesDownloadViewModel(
      catalogue: catalogue,
      installs: installs,
    );
    addTearDown(model.dispose);
    return model;
  }

  setUp(() {
    catalogue = FakeCatalogueRepository(pagesCatalogue());
    installs = FakePackInstallRepository();
  });

  group('PagesDownloadViewModel', () {
    test('offers the pages pack at the sum of its parts', () {
      final row = model().row!;

      expect(row.entry.id, pagesId);
      expect(row.state, isA<ResourceAvailable>());
      expect(row.bytes, 6000000);
    });

    test('offers nothing once the pack is installed, or when the catalogue '
        'has no pages pack', () {
      installs.installed = [installedPages()];
      expect(model().row, isNull);

      catalogue.catalogue = catalogueWith();
      expect(model().row, isNull);
    });

    test('offers the update of an installed pack the catalogue has a newer '
        'version of', () {
      catalogue.catalogue = pagesCatalogue(version: 2);
      installs.installed = [installedPages()];
      final pages = model();

      expect(pages.row!.state, isA<ResourceUpdateAvailable>());
      expect(pages.unavailable, isFalse);
    });

    test('an installed pack that is up to date leaves nothing to offer, and '
        'page mode unavailable', () {
      installs.installed = [installedPages()];
      final pages = model();

      expect(pages.row, isNull);
      expect(pages.unavailable, isTrue);
      expect(pages.unreachable, isFalse);
    });

    test('deletes the installed pack, which the row offers beside its '
        'update', () {
      catalogue.catalogue = pagesCatalogue(version: 2);
      installs.installed = [installedPages()];
      model().delete();

      expect(installs.calls, [('delete', pagesId)]);
    });

    test('is not unavailable while the pack is offered', () {
      expect(model().unavailable, isFalse);
    });

    test('requests the pack once: a second tap before the first request has '
        'ended calls the installer no more', () async {
      final pages = model();

      final first = pages.download();
      final second = pages.download();
      await Future.wait([first, second]);

      expect(installs.calls, [('install', pagesId)]);
      await pages.download();
      expect(installs.calls, [('install', pagesId), ('install', pagesId)]);
    });

    test('follows a job, and the installer through the catalogue', () {
      final pages = model();
      var notified = 0;
      pages.addListener(() => notified++);

      installs.jobs = [jobOf(catalogue.catalogue!, pagesId, sixtyPercent)];

      expect(notified, 1);
      expect(pages.row!.state, isA<ResourceDownloading>());
      expect(pages.row!.progress, 0.6);
    });

    test('keeps the last percentage while the job waits for a network', () {
      final pages = model();
      final cat = catalogue.catalogue!;

      installs.jobs = [jobOf(cat, pagesId, sixtyPercent)];
      expect(pages.row!.progress, 0.6);

      installs.jobs = [
        jobOf(
          cat,
          pagesId,
          const InstallWaitingForNetwork(
            wifiOnly: false,
            progress: DownloadProgress(receivedBytes: 600, totalBytes: 1000),
          ),
        ),
      ];
      expect(pages.row!.progress, 0.6);
      expect(pages.row!.waiting?.wifiOnly, isFalse);

      installs.jobs = [
        jobOf(
          cat,
          pagesId,
          const InstallWaitingForNetwork(
            wifiOnly: true,
            progress: DownloadProgress(receivedBytes: 600, totalBytes: 1000),
          ),
        ),
      ];
      expect(pages.row!.waiting?.wifiOnly, isTrue);
      expect(pages.row!.progress, 0.6);

      installs.jobs = [jobOf(cat, pagesId, sixtyPercent)];
      expect(pages.row!.progress, 0.6);
      expect(pages.row!.waiting, isNull);
    });

    test('a job that waits before anything arrived draws zero', () {
      final pages = model();
      installs.jobs = [
        jobOf(
          catalogue.catalogue!,
          pagesId,
          const InstallWaitingForNetwork(wifiOnly: false),
        ),
      ];
      expect(pages.row!.progress, 0);
    });

    test('downloads with the Wi-Fi choice of the settings', () async {
      final wifi = <bool>[];
      installs.installs = (request) {
        wifi.add(request.wifiOnly);
        return Failure(_Never(request.packId));
      };
      final pages = PagesDownloadViewModel(
        catalogue: catalogue,
        installs: installs,
        settings: _WifiChoice(false),
      );
      addTearDown(pages.dispose);

      await pages.download();

      expect(installs.calls, [('install', pagesId)]);
      expect(wifi, [false]);
    });

    test('stop and resume go to the installer', () {
      final pages = model()
        ..stop()
        ..resume();

      expect(installs.calls, [('pause', pagesId), ('resume', pagesId)]);
      expect(pages.unreachable, isFalse);
    });

    test('says the catalogue is unreachable when none is kept', () async {
      catalogue = FakeCatalogueRepository();
      final pages = model();
      await Future<void>.delayed(Duration.zero);

      expect(pages.unreachable, isTrue);
      expect(pages.unavailable, isFalse);
      expect(pages.row, isNull);
    });
  });

  group('a catalogue kept from before the pages pack was listed', () {
    setUp(() => catalogue = FakeCatalogueRepository(catalogueWith()));

    test('is fetched again, and the pack offered once it lists it', () async {
      catalogue.refreshes = () => Ok(pagesCatalogue());
      final pages = model();
      await Future<void>.delayed(Duration.zero);

      expect(catalogue.refreshCount, 1);
      expect(pages.row!.entry.id, pagesId);
      expect(pages.unreachable, isFalse);
    });

    test('says the connection failed when it cannot be fetched', () async {
      final pages = model();
      await Future<void>.delayed(Duration.zero);

      expect(catalogue.refreshCount, 1);
      expect(pages.unreachable, isTrue);
      expect(pages.unavailable, isFalse);
      expect(pages.row, isNull);
    });

    test('is unavailable, not unreachable, when the fetched one lists no pack '
        'either, and only once it has been fetched (D-278)', () async {
      catalogue.refreshes = () => Ok(catalogueWith());
      final pages = model();
      expect(pages.unavailable, isFalse);
      await Future<void>.delayed(Duration.zero);

      expect(catalogue.refreshCount, 1);
      expect(pages.unreachable, isFalse);
      expect(pages.unavailable, isTrue);
      expect(pages.row, isNull);
    });

    test('is not fetched again when it lists the pack', () async {
      catalogue = FakeCatalogueRepository(pagesCatalogue());
      model();
      await Future<void>.delayed(Duration.zero);

      expect(catalogue.refreshCount, 0);
    });
  });
}

final class _Never implements Exception {
  _Never(this.id);

  final String id;
}

final class _WifiChoice implements DownloadSettingsRepository {
  _WifiChoice(this._wifiOnly);

  final bool _wifiOnly;

  @override
  bool get wifiOnly => _wifiOnly;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
