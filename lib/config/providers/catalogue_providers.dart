import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:holyquran/config/catalogue_config.dart';
import 'package:holyquran/config/dependencies.dart';
import 'package:holyquran/config/providers/recitation_download_providers.dart';
import 'package:holyquran/config/signing_keys.dart';
import 'package:holyquran/data/repositories/catalogue_repository.dart';
import 'package:holyquran/data/repositories/chosen_recitation_repository.dart';
import 'package:holyquran/data/repositories/download_settings_repository.dart';
import 'package:holyquran/data/repositories/local_pack_repository.dart';
import 'package:holyquran/data/repositories/pack_install_repository.dart';
import 'package:holyquran/data/repositories/pack_integrity_repository.dart';
import 'package:holyquran/data/repositories/recitation_download_repository.dart';
import 'package:holyquran/data/repositories/recitation_repository.dart';
import 'package:holyquran/data/repositories/timing_pack_follower.dart';
import 'package:holyquran/data/repositories/word_timing_repository.dart';
import 'package:holyquran/data/services/catalogue_service.dart';
import 'package:holyquran/data/services/download_service.dart';
import 'package:holyquran/data/services/manifest_signature.dart';
import 'package:holyquran/data/services/pack_file_service.dart';
import 'package:holyquran/data/services/recitation_file_store.dart';
import 'package:holyquran/domain/models/pack_manifest.dart';
import 'package:holyquran/domain/models/verified_pack.dart';

/// Provides the [CatalogueRepository] over the catalogue address, and the
/// recitations it lists.
Future<void> catalogueProviders(Dependencies dependencies) async =>
    provideCatalogue(dependencies, catalogueRepository(catalogueUrl));

/// Provides [catalogue] and the recitations it lists, and fetches it without
/// waiting, so that a fresh install lists the recitations at start, before
/// any screen asks for the catalogue (D-224).
void provideCatalogue(
  Dependencies dependencies,
  RemoteCatalogueRepository catalogue,
) {
  dependencies.provideListenable<CatalogueRepository>(catalogue);
  provideRecitations(dependencies);
  unawaited(catalogue.refresh());
}

/// Provides the [RecitationRepository] over the catalogue, the installer and
/// the integrity repository earlier areas provided. Recitations are played
/// from verified packs, so without the catalogue or the integrity repository,
/// which needs a base pack, none is provided. The [WordTimingRepository] is
/// provided with them, and each recitation's timing pack follows its
/// recitation pack ([TimingPackFollower]) for as long as the app runs.
/// The recitation played with,
/// over the user's choice in the download settings, and the downloads of
/// their audio, over the downloader the installer uses, are provided with
/// them when the settings area provided those settings.
void provideRecitations(Dependencies dependencies) {
  final catalogue = dependencies.tryRead<CatalogueRepository>();
  final integrity = dependencies.tryRead<PackIntegrityRepository>();
  if (catalogue == null || integrity == null) return;
  final installs = dependencies.read<PackInstallRepository>();
  final recitations = recitationRepository(
    catalogue: catalogue,
    installs: installs,
    integrity: integrity,
  );
  dependencies.provideListenable<RecitationRepository>(recitations);
  dependencies.provideListenable<WordTimingRepository>(
    wordTimingRepository(
      catalogue: catalogue,
      installs: installs,
      integrity: integrity,
      basePack: dependencies.tryRead<VerifiedPack>(),
    ),
  );
  TimingPackFollower(catalogue: catalogue, installs: installs).start();
  final settings = dependencies.tryRead<DownloadSettingsRepository>();
  if (settings == null) return;
  dependencies.provideListenable<ChosenRecitationRepository>(
    LocalChosenRecitationRepository(
      recitations: recitations,
      catalogue: catalogue,
      installs: installs,
      settings: settings,
    ),
  );
  final downloads = dependencies.tryRead<DownloadService>();
  if (downloads == null) return;
  dependencies.provideListenable<RecitationDownloadRepository>(
    recitationDownloadRepository(
      recitations: recitations,
      downloads: downloads,
      settings: settings,
    ),
  );
}

/// The catalogue at [address] on the device's services: `https` only, its
/// last accepted copy under application support, and a catalogue whose
/// signature was not checked accepted outside release builds (D-108).
/// Nothing touches a plugin until [RemoteCatalogueRepository.refresh]. A test
/// gives its own [service], [keys] and [acceptUnchecked] to build it as a
/// release build does.
RemoteCatalogueRepository catalogueRepository(
  Uri address, {
  CatalogueService service = const CatalogueService(),
  List<List<int>> keys = manifestPublicKeys,
  bool acceptUnchecked = !kReleaseMode,
}) => RemoteCatalogueRepository(
  address: address,
  service: service,
  openStore: () async =>
      CatalogueStore('${await applicationSupportPath()}/catalogue'),
  verifier: Ed25519ManifestVerifier(keys),
  policy: UrlPolicy.httpsOnly,
  acceptUnchecked: acceptUnchecked,
);

/// The recitations [catalogue] lists, played from the recitation packs
/// [installs] holds, each verified once per session and reported to
/// [integrity]; downloaded audio under `recitations/` in application
/// support.
PackRecitationRepository recitationRepository({
  required CatalogueRepository catalogue,
  required PackInstallRepository installs,
  required PackIntegrityRepository integrity,
}) => PackRecitationRepository(
  catalogue: () => catalogue.catalogue,
  installed: () => installs.installed,
  changes: Listenable.merge([catalogue, installs]),
  verify: LocalPackRepository(
    files: const PackFileService(),
    signatures: Ed25519ManifestVerifier(manifestPublicKeys),
  ).verify,
  integrityOf: integrity.stateOf,
  report: (pack, state, version) =>
      integrity.report(pack, state, version: version),
  files: const PackFileService(),
  audioDirectory: () async =>
      '${await applicationSupportPath()}/${RecitationFileStore.directoryName}',
);

/// The word timing of the recitations [catalogue] lists, from the timing
/// packs [installs] holds, bound to [basePack] or an installed text pack,
/// each verified once per session and reported to [integrity].
PackWordTimingRepository wordTimingRepository({
  required CatalogueRepository catalogue,
  required PackInstallRepository installs,
  required PackIntegrityRepository integrity,
  required VerifiedPack? basePack,
}) => PackWordTimingRepository(
  catalogue: () => catalogue.catalogue,
  installed: () => installs.installed,
  textPacks: () => [
    ?basePack?.manifest,
    for (final pack in installs.installed)
      if (pack.manifest.kind == PackKind.text) pack.manifest,
  ],
  changes: Listenable.merge([catalogue, installs]),
  verify: LocalPackRepository(
    files: const PackFileService(),
    signatures: Ed25519ManifestVerifier(manifestPublicKeys),
  ).verify,
  integrityOf: integrity.stateOf,
  report: (pack, state, version) =>
      integrity.report(pack, state, version: version),
);
