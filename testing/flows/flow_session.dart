import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:holyquran/config/dependencies.dart';
import 'package:holyquran/config/providers/address_providers.dart';
import 'package:holyquran/config/providers/audio_providers.dart';
import 'package:holyquran/config/providers/catalogue_providers.dart';
import 'package:holyquran/config/providers/links_providers.dart';
import 'package:holyquran/config/providers/pack_install_providers.dart';
import 'package:holyquran/config/providers/quran_providers.dart';
import 'package:holyquran/config/providers/reading_providers.dart';
import 'package:holyquran/config/providers/search_providers.dart';
import 'package:holyquran/config/providers/settings_providers.dart';
import 'package:holyquran/config/providers/share_providers.dart';
import 'package:holyquran/config/providers/tafsir_providers.dart';
import 'package:holyquran/config/providers/user_data_providers.dart';
import 'package:holyquran/config/providers/user_database_providers.dart';
import 'package:holyquran/config/signing_keys.dart';
import 'package:holyquran/data/repositories/app_settings_repository.dart';
import 'package:holyquran/data/repositories/catalogue_repository.dart';
import 'package:holyquran/data/repositories/local_pack_repository.dart';
import 'package:holyquran/data/repositories/pack_install_repository.dart';
import 'package:holyquran/data/repositories/pack_integrity_repository.dart';
import 'package:holyquran/data/repositories/pack_quran_text_repository.dart';
import 'package:holyquran/data/repositories/player_repository.dart';
import 'package:holyquran/data/repositories/quran_text_repository.dart';
import 'package:holyquran/data/repositories/tafsir_repository.dart';
import 'package:holyquran/data/services/base_pack_service.dart';
import 'package:holyquran/data/services/catalogue_service.dart';
import 'package:holyquran/data/services/download_service.dart'
    show DownloadService, HttpUrlCheck, UrlPolicy;
import 'package:holyquran/data/services/free_space_service.dart';
import 'package:holyquran/data/services/installed_packs_store.dart';
import 'package:holyquran/data/services/manifest_signature.dart';
import 'package:holyquran/data/services/pack_file_service.dart';
import 'package:holyquran/data/services/user_database.dart';
import 'package:holyquran/data/services/wakelock_service.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/single_child_widget.dart';

import 'flow_audio.dart';
import 'flow_downloads.dart';
import 'flow_pack.dart';
import 'flow_server.dart';
import 'flow_test_copy.dart';

/// The screen wakelock plugin, doing nothing.
final class _NoWakelock extends WakelockService {
  const _NoWakelock();

  @override
  Future<void> enable() async {}

  @override
  Future<void> disable() async {}
}

/// Plain HTTP on the loopback address, which a test server speaks.
const _http = UrlPolicy(scheme: 'http');

/// What a run of the flows is served: the directory of the pack the app
/// bundles, and the server of the catalogue and the downloadable packs.
typedef FlowSources = ({Directory bundle, FlowServer server});

/// The app's objects as `main` sets them up, area by area, for one run of the
/// app over the application-support folder that `path_provider` answers
/// with: the user database (a file in that folder), settings, the reading
/// position, the verified base pack copied from [FlowSources.bundle], the
/// installer, the catalogue fetched from [FlowSources.server], the user's
/// data, the player, tafsir, search, sharing, addresses and links. Only the
/// plugins are replaced: the audio engine, the wakelock, the downloader, the
/// network and disk probes, and the drift executor, which a widget test's
/// clock cannot drive in a background isolate; with [start]'s `onDevice` the
/// database is opened as the app opens it.
/// Starting a second session over the same folder is a restart of the app.
///
/// What is not a plugin and differs from the app, and why: the URLs are plain
/// `http` (the server is on the loopback address); the catalogue repository is
/// built here, on that server, because `catalogueUrl` is the real Release address; the
/// catalogue and the installer are built with `acceptUnchecked: true` and the
/// served catalogue carries a null signature, so the flows never exercise
/// signature checking; and the player's file locator is a stand-in that finds
/// a file for every segment.
///
/// With [start]'s `testCopy` the base pack is the unapproved test copy's: read
/// through a `DevicePackBundle` from the folder the copy was built in, signed
/// for the copy's own key, with the sharing area as the test copy's `main`
/// sets it up.
final class FlowSession {
  FlowSession._(this.providers, this._dependencies, this.engine);

  /// Starts a session. Run it in `WidgetTester.runAsync`: it reads files, the
  /// database and the catalogue.
  static Future<FlowSession> start(
    FlowSources sources, {
    bool onDevice = false,
    TestCopyPack? testCopy,
  }) async {
    final engine = RecordingEngine();
    late Dependencies dependencies;
    final providers = await buildDependencies(
      areas: [
        (d) async => dependencies = d,
        (d) => provideUserDatabase(
          d,
          locate: _userFile,
          open: onDevice
              ? UserDatabase.openFile
              : (file) => UserDatabase(NativeDatabase(file)),
        ),
        settingsProviders,
        // A user who has been through the first-run setup (LV-01), so that
        // the flows start on the screen they exercise.
        (d) => d.read<AppSettingsRepository>().setLevelChosen(true),
        readingProviders,
        (d) => testCopy == null
            ? provideQuran(
                d,
                basePack: BasePackService(
                  id: flowPackId,
                  version: flowPackVersion,
                  bundle: DirectoryBundle(sources.bundle),
                ),
                signatures: Ed25519ManifestVerifier(manifestPublicKeys),
              )
            : provideTestCopy(
                d,
                testCopy.copy,
                root: () async => testCopy.root,
              ),
        (d) => providePackInstall(
          d,
          create: _installer,
          downloads: LoopbackDownloads(
            () async => (await getApplicationSupportDirectory()).path,
          ),
          basePack:
              testCopy?.copy.pack ?? (id: flowPackId, version: flowPackVersion),
        ),
        // The area provides the device's disk probe, a plugin.
        (d) async => d.replace<FreeSpaceService>(const RoomyDisk()),
        (d) async {
          d.provideListenable<CatalogueRepository>(
            RemoteCatalogueRepository(
              address: sources.server.uri('/catalogue.json'),
              service: const CatalogueService(),
              openStore: () async => CatalogueStore(
                '${(await getApplicationSupportDirectory()).path}/catalogue',
              ),
              verifier: Ed25519ManifestVerifier(manifestPublicKeys),
              policy: _http,
              acceptUnchecked: true,
            ),
          );
          provideRecitations(d);
        },
        // The wakelock plugin is the one thing userDataProviders makes.
        (d) => provideUserData(
          d,
          database: d.read<UserDatabase>(),
          settings: d.read<AppSettingsRepository>(),
          wakelock: const _NoWakelock(),
          integrityEvents: d.tryRead<PackIntegrityRepository>()?.events,
        ),
        (d) => provideAudio(d, createEngine: () => engine, locate: flowLocator),
        tafsirProviders,
        searchProviders,
        (d) => provideShare(d, unapprovedCopy: testCopy != null),
        addressProviders,
        linksProviders,
      ],
    );
    return FlowSession._(providers, dependencies, engine);
  }

  /// What the app provides, for `MultiProvider` as `AppStart` takes it.
  final List<SingleChildWidget> providers;

  /// The player's engine; a flow ends its tracks.
  final RecordingEngine engine;

  final Dependencies _dependencies;

  /// What the app provides as [T]; throws a [StateError] if it provides none.
  T read<T extends Object>() => _dependencies.read<T>();

  /// Closes what holds a file open, which Windows will not delete. Run it in
  /// `WidgetTester.runAsync`, after the app is gone from the tree.
  Future<void> close() async {
    for (final object in [
      _dependencies.tryRead<PlayerRepository>(),
      _dependencies.tryRead<TafsirRepository>(),
      _dependencies.tryRead<PackInstallRepository>(),
    ]) {
      if (object case final ChangeNotifier notifier) notifier.dispose();
    }
    await engine.dispose();
    if (_dependencies.tryRead<QuranTextRepository>()
        case final PackQuranTextRepository text) {
      text.close();
    }
    await _dependencies.tryRead<UserDatabase>()?.close();
  }

  static Future<File?> _userFile() async => File(
    '${(await getApplicationSupportDirectory()).path}/${UserDatabase.fileName}',
  );

  static LocalPackInstallRepository _installer({
    required DownloadService downloads,
    void Function(String packId)? onPackChanged,
    Set<String> reservedPackIds = const {},
  }) => LocalPackInstallRepository(
    openStore: InstalledPacksStore.openInApplicationSupport,
    downloads: downloads,
    urlCheck: const HttpUrlCheck(),
    connectivity: const UnmeteredNetwork(),
    freeSpace: const RoomyDisk(),
    files: const PackFileService(),
    verifier: LocalPackRepository(
      files: const PackFileService(),
      signatures: Ed25519ManifestVerifier(manifestPublicKeys),
    ),
    policy: _http,
    acceptUnchecked: true,
    onPackChanged: onPackChanged,
    reservedPackIds: reservedPackIds,
  );
}
