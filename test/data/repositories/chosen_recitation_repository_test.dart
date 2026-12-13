import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/data/models/catalogue_json.dart';
import 'package:holyquran/data/repositories/chosen_recitation_repository.dart';
import 'package:holyquran/data/repositories/download_settings_repository.dart';
import 'package:holyquran/data/repositories/recitation_repository.dart';
import 'package:holyquran/domain/models/catalogue.dart';
import 'package:holyquran/domain/models/install_job.dart';
import 'package:holyquran/domain/models/installed_pack.dart';
import 'package:holyquran/domain/models/pack_manifest.dart';
import 'package:holyquran/utils/result.dart';

import '../../../testing/fakes/fake_catalogue_repository.dart';
import '../../../testing/fakes/fake_pack_install_repository.dart';
import '../../../testing/fakes/fake_recitation_repository.dart';

// The synthetic catalogue with both its recitations listed, in its order.
const _first = 'synthetic-listed';
const _firstPack = 'synthetic-recitation';
const _second = 'synthetic-rights-pending';
const _secondPack = 'synthetic-unlisted';

Catalogue _bothListed() {
  final json = syntheticCatalogueJson();
  for (final recitation in json['recitations']! as List<Object?>) {
    (recitation! as Map<String, Object?>)['rights_complete'] = true;
  }
  return switch (parseCatalogue(catalogueBytes(json))) {
    Ok(:final value) => value,
    Failure(:final error) => throw StateError('$error'),
  };
}

InstalledPack _installed(String id) => InstalledPack(
  manifest: PackManifest(
    formatVersion: 2,
    id: id,
    kind: PackKind.recitation,
    version: 1,
    changelog: const [],
    riwaya: 'hafs',
    sources: const [],
    files: const [],
    counts: const RecitationCounts(files: 1),
    reviews: const [],
  ),
  directory: '/synthetic/$id/1',
  previousVersion: null,
);

final class _UnwritableSettings extends DownloadSettingsRepository {
  @override
  bool get wifiOnly => true;

  @override
  String? get recitationId => null;

  @override
  int? qualityOf(String recitationId) => null;

  @override
  Future<Result<void>> setWifiOnly(bool wifiOnly) async =>
      Failure(Exception('synthetic'));

  @override
  Future<Result<void>> setQuality(String recitationId, int kbps) async =>
      Failure(Exception('synthetic'));

  @override
  Future<Result<void>> setRecitation(String recitationId) async =>
      Failure(Exception('synthetic'));
}

void main() {
  late Catalogue catalogue;
  late FakeCatalogueRepository catalogues;
  late FakeRecitationRepository recitations;
  late FakePackInstallRepository installs;
  late DownloadSettingsRepository settings;
  late List<InstallRequest> requests;

  setUp(() {
    catalogue = _bothListed();
    catalogues = FakeCatalogueRepository(catalogue);
    recitations = FakeRecitationRepository(catalogue.listedRecitations);
    installs = FakePackInstallRepository();
    settings = InMemoryDownloadSettingsRepository();
    requests = [];
    addTearDown(catalogues.dispose);
    addTearDown(recitations.dispose);
    addTearDown(installs.dispose);
  });

  LocalChosenRecitationRepository chosen() => LocalChosenRecitationRepository(
    recitations: recitations,
    catalogue: catalogues,
    installs: installs,
    settings: settings,
  );

  /// The installer installs every request at once.
  void installsAtOnce() => installs.installs = (request) {
    requests.add(request);
    final pack = _installed(request.packId);
    installs.installed = [...installs.installed, pack];
    return Ok(pack);
  };

  group('current', () {
    test('is the first listed recitation when none was chosen', () {
      final repository = chosen();

      expect(repository.recitations.map((r) => r.id), [_first, _second]);
      expect(repository.current?.id, _first);
    });

    test('is the stored choice while it is listed', () {
      settings = InMemoryDownloadSettingsRepository(recitationId: _second);

      expect(chosen().current?.id, _second);
    });

    test('falls back to the first listed when the choice is no longer '
        'listed', () {
      settings = InMemoryDownloadSettingsRepository(recitationId: _second);
      final repository = chosen();

      recitations.recitations = [catalogue.listedRecitations.first];

      expect(repository.current?.id, _first);
    });

    test('is null while no recitation is listed', () {
      recitations.recitations = const [];

      expect(chosen().current, isNull);
    });
  });

  group('choose', () {
    test('stores the choice and starts installing its pack', () async {
      installsAtOnce();
      final repository = chosen();

      expect(await repository.choose(_second), isA<Ok<void>>());

      expect(settings.recitationId, _second);
      expect(repository.current?.id, _second);
      await pumpEventQueue();
      expect(installs.calls, [('install', _secondPack)]);
      expect(requests.single.wifiOnly, isFalse);
    });

    test('refuses a recitation that is not listed, storing nothing', () async {
      final result = await chosen().choose('synthetic-absent');

      expect(
        result,
        isA<Failure<void>>().having(
          (f) => f.error,
          'error',
          isA<RecitationNotListed>(),
        ),
      );
      expect(settings.recitationId, isNull);
      await pumpEventQueue();
      expect(installs.calls, isEmpty);
    });

    test(
      'reports a choice that cannot be stored and installs nothing',
      () async {
        settings = _UnwritableSettings();
        addTearDown(settings.dispose);

        expect(await chosen().choose(_second), isA<Failure<void>>());
        await pumpEventQueue();
        expect(installs.calls, isEmpty);
      },
    );
  });

  group('prepare', () {
    test('is Ok at once when the pack is installed', () async {
      installs.installed = [_installed(_firstPack)];

      expect(await chosen().prepare(_first), isA<Ok<void>>());
      expect(installs.calls, isEmpty);
    });

    test('installs a missing pack from the catalogue, not waiting for '
        'Wi-Fi', () async {
      installsAtOnce();

      expect(await chosen().prepare(_first), isA<Ok<void>>());

      expect(installs.calls, [('install', _firstPack)]);
      final request = requests.single;
      expect(request.wifiOnly, isFalse);
      expect(request.version, catalogue.pack(_firstPack)!.version);
      expect(request.manifest.url, catalogue.pack(_firstPack)!.manifest.url);
    });

    test('shares one install between calls for the same pack', () async {
      installsAtOnce();
      final repository = chosen();

      final first = repository.prepare(_first);
      final second = repository.prepare(_first);

      expect(identical(first, second), isTrue);
      expect(await first, isA<Ok<void>>());
      expect(installs.calls, [('install', _firstPack)]);
    });

    test(
      'waits for a job already queued until the pack is installed',
      () async {
        final request = catalogue
            .pack(_firstPack)!
            .installRequest(wifiOnly: true);
        installs.jobs = [InstallJob(request, const InstallQueued())];
        Result<void>? result;
        unawaited(chosen().prepare(_first).then((r) => result = r));

        await pumpEventQueue();
        expect(result, isNull);
        installs.jobs = [InstallJob(request, const InstallVerifying())];
        await pumpEventQueue();
        expect(result, isNull);

        installs.installed = [_installed(_firstPack)];
        installs.jobs = const [];
        await pumpEventQueue();
        expect(result, isA<Ok<void>>());
        expect(installs.listenerCount, 0);
      },
    );

    test('fails with the failure of a queued job that fails', () async {
      final request = catalogue
          .pack(_firstPack)!
          .installRequest(wifiOnly: true);
      installs.jobs = [InstallJob(request, const InstallQueued())];
      final result = chosen().prepare(_first);
      await pumpEventQueue();

      installs.jobs = [
        InstallJob(
          request,
          const InstallFailed(DownloadFailed(_firstPack, 'recitation.sqlite')),
        ),
      ];

      expect(
        await result,
        isA<Failure<void>>().having(
          (f) => f.error,
          'error',
          isA<DownloadFailed>(),
        ),
      );
      expect(installs.listenerCount, 0);
    });

    test('fails when the queued job is gone without installing', () async {
      final request = catalogue
          .pack(_firstPack)!
          .installRequest(wifiOnly: true);
      installs.jobs = [InstallJob(request, const InstallQueued())];
      final result = chosen().prepare(_first);
      await pumpEventQueue();

      installs.jobs = const [];

      expect(await result, isA<Failure<void>>());
    });

    test('fails when the install fails', () async {
      installs.installs = (request) =>
          Failure(DownloadFailed(request.packId, 'recitation.sqlite'));

      expect(
        await chosen().prepare(_first),
        isA<Failure<void>>().having(
          (f) => f.error,
          'error',
          isA<DownloadFailed>(),
        ),
      );
    });

    test('fails for a recitation that is not listed', () async {
      expect(
        await chosen().prepare('synthetic-absent'),
        isA<Failure<void>>().having(
          (f) => f.error,
          'error',
          isA<RecitationNotListed>(),
        ),
      );
      expect(installs.calls, isEmpty);
    });
  });

  test('refresh fetches the catalogue again, and a failure is not '
      'thrown', () async {
    await chosen().refresh();

    expect(catalogues.refreshCount, 1);
  });

  test('listeners hear when the recitations or the choice change', () async {
    final repository = chosen();
    var notified = 0;
    void listener() => notified++;
    repository.addListener(listener);

    recitations.recitations = [catalogue.listedRecitations.last];
    expect(notified, 1);
    await settings.setRecitation(_first);
    expect(notified, 2);

    repository.removeListener(listener);
    await settings.setRecitation(_second);
    expect(notified, 2);
  });
}
