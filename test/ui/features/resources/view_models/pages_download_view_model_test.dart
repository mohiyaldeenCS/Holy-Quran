import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/data/repositories/download_settings_repository.dart';
import 'package:holyquran/domain/models/reader_mode.dart';
import 'package:holyquran/domain/models/resource_state.dart';
import 'package:holyquran/ui/features/mushaf/view_models/reader_mode_view_model.dart';
import 'package:holyquran/ui/features/resources/view_models/pages_download_view_model.dart';
import 'package:holyquran/utils/result.dart';

import '../../../../../testing/fakes/fake_app_settings_repository.dart';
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

    test('follows a job, and the installer through the catalogue', () {
      final pages = model();
      var notified = 0;
      pages.addListener(() => notified++);

      installs.jobs = [jobOf(catalogue.catalogue!, pagesId, sixtyPercent)];

      expect(notified, 1);
      expect(pages.row!.state, isA<ResourceDownloading>());
      expect(pages.row!.progress, 0.6);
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
      expect(pages.row, isNull);
    });

    test('offers and says nothing when the fetched one lists no pack '
        'either', () async {
      catalogue.refreshes = () => Ok(catalogueWith());
      final pages = model();
      await Future<void>.delayed(Duration.zero);

      expect(catalogue.refreshCount, 1);
      expect(pages.unreachable, isFalse);
      expect(pages.row, isNull);
    });

    test('is not fetched again when it lists the pack', () async {
      catalogue = FakeCatalogueRepository(pagesCatalogue());
      model();
      await Future<void>.delayed(Duration.zero);

      expect(catalogue.refreshCount, 0);
    });
  });

  group('ReaderModeViewModel', () {
    test('opens in the mode last remembered, surah mode before any', () async {
      final settings = FakeAppSettingsRepository();
      final choice = ReaderModeViewModel(settings);
      expect(choice.opensIn, ReaderMode.surah);

      await choice.remember(ReaderMode.page);

      expect(settings.readerMode, ReaderMode.page);
      expect(choice.opensIn, ReaderMode.page);
    });

    test(
      'without settings it remembers nothing and opens in surah mode',
      () async {
        const choice = ReaderModeViewModel(null);

        await choice.remember(ReaderMode.page);

        expect(choice.opensIn, ReaderMode.surah);
      },
    );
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
