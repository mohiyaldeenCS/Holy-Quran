import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/config/dependencies.dart';
import 'package:holyquran/config/providers/catalogue_providers.dart';
import 'package:holyquran/data/repositories/catalogue_repository.dart';
import 'package:holyquran/data/repositories/chosen_recitation_repository.dart';
import 'package:holyquran/data/repositories/download_settings_repository.dart';
import 'package:holyquran/data/repositories/pack_install_repository.dart';
import 'package:holyquran/data/repositories/pack_integrity_repository.dart';
import 'package:holyquran/data/repositories/recitation_download_repository.dart';
import 'package:holyquran/data/repositories/recitation_repository.dart';
import 'package:holyquran/data/repositories/word_timing_repository.dart';
import 'package:holyquran/data/services/download_service.dart';
import 'package:holyquran/domain/models/catalogue.dart';
import 'package:holyquran/domain/models/installed_pack.dart';
import 'package:holyquran/domain/models/recitation_target.dart';
import 'package:holyquran/utils/result.dart';

import '../../../testing/fakes/fake_catalogue_repository.dart';
import '../../../testing/fakes/fake_pack_install_repository.dart';
import '../../../testing/fakes/fake_pack_integrity_repository.dart';
import '../../data/timing/timing_manifests.dart';
import '../../ui/features/resources/recitation_downloads_fixtures.dart';

final class _NoDownloads implements DownloadService {
  int starts = 0;

  @override
  Future<void> start() async => starts++;

  @override
  Future<FileDownloadOutcome> download(
    FileOrder order,
    void Function(FileTaskUpdate update) onUpdate,
  ) => throw UnimplementedError();

  @override
  Future<bool> pause(FileOrder order) async => false;

  @override
  Future<void> resume(FileOrder order) async {}

  @override
  Future<void> cancel(FileOrder order) async {}
}

void main() {
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final messages = <String>[];

  setUp(() {
    messages.clear();
    messenger.allMessagesHandler = (channel, handler, message) {
      messages.add(channel);
      return null;
    };
  });

  tearDown(() => messenger.allMessagesHandler = null);

  test('the area provides the catalogue over the configured address and '
      'fetches it at start (D-224)', () async {
    final providers = await buildDependencies(areas: [catalogueProviders]);
    expect(providers, hasLength(1));

    // The refresh first reads the copy kept in application support; here
    // that fails without a plugin, and the fetch fails in the test client.
    await pumpEventQueue();
    expect(messages, contains('plugins.flutter.io/path_provider'));
  });

  test('the catalogue builds without touching a plugin', () async {
    final repository = catalogueRepository(
      Uri.parse('https://example.invalid/catalogue.json'),
    );
    addTearDown(repository.dispose);
    await pumpEventQueue();
    expect(messages, isEmpty);
    expect(repository.catalogue, isNull);
  });

  test('the catalogue is fetched over https only', () async {
    final repository = catalogueRepository(
      Uri.parse('http://example.invalid/catalogue.json'),
    );
    addTearDown(repository.dispose);
    expect(
      await repository.refresh(),
      isA<Failure<Catalogue>>().having(
        (f) => f.error,
        'error',
        isA<CatalogueRejected>(),
      ),
    );
  });

  test('the recitations follow the catalogue and the installer', () async {
    final catalogue = FakeCatalogueRepository(syntheticCatalogue());
    final installs = FakePackInstallRepository();
    final integrity = FakePackIntegrityRepository();
    addTearDown(catalogue.dispose);
    addTearDown(installs.dispose);
    addTearDown(integrity.dispose);
    final recitations = recitationRepository(
      catalogue: catalogue,
      installs: installs,
      integrity: integrity,
    );
    var notified = 0;
    recitations.addListener(() => notified++);
    expect(
      [for (final r in recitations.recitations) r.id],
      ['synthetic-listed'],
    );

    installs.installed = [];
    catalogue.catalogue = null;
    expect(notified, 2);
    expect(recitations.recitations, isEmpty);
    await pumpEventQueue();
    expect(messages, isEmpty);
  });

  group('provideRecitations', () {
    Future<Dependencies> over({
      bool catalogue = true,
      bool installs = true,
      bool integrity = true,
      DownloadService? downloads,
      bool settings = false,
      bool timing = false,
      FakePackInstallRepository? installer,
    }) async {
      late Dependencies provided;
      await buildDependencies(
        areas: [
          (dependencies) async {
            if (catalogue) {
              final fake = FakeCatalogueRepository(
                syntheticCatalogue(timing: timing),
              );
              addTearDown(fake.dispose);
              dependencies.provideListenable<CatalogueRepository>(fake);
            }
            if (installs) {
              final fake = installer ?? FakePackInstallRepository();
              addTearDown(fake.dispose);
              dependencies.provideListenable<PackInstallRepository>(fake);
            }
            if (integrity) {
              final fake = FakePackIntegrityRepository();
              addTearDown(fake.dispose);
              dependencies.provideListenable<PackIntegrityRepository>(fake);
            }
            if (downloads != null) {
              dependencies.provide<DownloadService>(downloads);
            }
            if (settings) {
              final fake = InMemoryDownloadSettingsRepository();
              addTearDown(fake.dispose);
              dependencies.provideListenable<DownloadSettingsRepository>(fake);
            }
          },
          (dependencies) async => provideRecitations(dependencies),
          (dependencies) async => provided = dependencies,
        ],
      );
      return provided;
    }

    test('provides the recitations the catalogue lists', () async {
      final recitations = (await over()).read<RecitationRepository>();

      expect(
        [for (final r in recitations.recitations) r.id],
        ['synthetic-listed'],
      );
      expect(messages, isEmpty);
    });

    test('provides the recitation played with over the download settings, '
        'and none without them', () async {
      final chosen = (await over(settings: true))
          .read<ChosenRecitationRepository>();

      expect(chosen, isA<LocalChosenRecitationRepository>());
      expect(chosen.current?.id, 'synthetic-listed');
      expect((await over()).tryRead<ChosenRecitationRepository>(), isNull);
      expect(messages, isEmpty);
    });

    test(
      'provides nothing while the catalogue or the integrity is missing',
      () async {
        for (final dependencies in [
          await over(catalogue: false, settings: true),
          await over(integrity: false, settings: true),
        ]) {
          expect(dependencies.tryRead<RecitationRepository>(), isNull);
          expect(dependencies.tryRead<ChosenRecitationRepository>(), isNull);
        }
      },
    );

    test('provides the downloads of the audio over the downloader and the '
        'download choices', () async {
      final provided = await over(downloads: _NoDownloads(), settings: true);

      final downloads = provided.read<RecitationDownloadRepository>();
      expect(downloads, isA<LocalRecitationDownloadRepository>());
      expect(downloads.jobs, isEmpty);
      expect(
        await downloads.contents('synthetic-listed'),
        isA<Failure<RecitationContents>>(),
      );
      expect(messages, isEmpty);
    });

    test('starts the downloader it was given, which the installer uses too, '
        'for a recitation download', () async {
      final shared = _NoDownloads();
      final provided = await over(downloads: shared, settings: true);

      final result = await provided
          .read<RecitationDownloadRepository>()
          .download(
            RecitationTarget(syntheticContents(), 64, const RecitationSurah(1)),
          );

      // The store cannot open without a plugin here; the job got past the
      // start of the downloader it was given.
      expect(result, isA<Failure<void>>());
      expect(shared.starts, 1);
    });

    test(
      'provides no downloads without the downloader or the choices',
      () async {
        for (final dependencies in [
          await over(settings: true),
          await over(downloads: _NoDownloads()),
          await over(),
        ]) {
          expect(dependencies.tryRead<RecitationDownloadRepository>(), isNull);
        }
      },
    );

    test('provides the word timing of the recitations, and installs a '
        'timing pack with its recitation pack (SY-02)', () async {
      final installer = FakePackInstallRepository(
        installed: [
          InstalledPack(
            manifest: syntheticRecitationManifest(id: 'synthetic-recitation'),
            directory: '/synthetic/packs/synthetic-recitation/1',
            previousVersion: null,
          ),
        ],
      );
      final provided = await over(timing: true, installer: installer);
      await pumpEventQueue();

      expect(
        provided.read<WordTimingRepository>(),
        isA<PackWordTimingRepository>(),
      );
      expect(installer.calls, [('install', syntheticTimingPackId)]);
      expect(messages, isEmpty);
    });

    test('fails the start when the installer is missing', () async {
      await expectLater(over(installs: false), throwsStateError);
    });
  });
}
