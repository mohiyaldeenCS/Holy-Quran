import 'package:holyquran/config/dependencies.dart';
import 'package:holyquran/config/signing_keys.dart';
import 'package:holyquran/data/repositories/local_pack_repository.dart';
import 'package:holyquran/data/repositories/mushaf_page_repository.dart';
import 'package:holyquran/data/repositories/pack_install_repository.dart';
import 'package:holyquran/data/repositories/pack_integrity_repository.dart';
import 'package:holyquran/data/services/manifest_signature.dart';
import 'package:holyquran/data/services/pack_file_service.dart';
import 'package:holyquran/domain/models/pack_manifest.dart';
import 'package:holyquran/domain/models/verified_pack.dart';

/// Provides the [MushafPageRepository] over the pages pack the installer
/// holds, bound to the base pack or an installed text pack, for page mode
/// (`RD-03`, D-260). It needs the installer and the integrity repository,
/// which a build with no verified base pack leaves out: then none is provided
/// and page mode is unavailable. A pages pack that is not installed, or not
/// bound to the text in use, is no failure: the repository says it is
/// unavailable (D-269).
Future<void> pagesProviders(Dependencies dependencies) async =>
    providePages(dependencies);

/// [pagesProviders] on the device's services.
void providePages(Dependencies dependencies) {
  final installs = dependencies.tryRead<PackInstallRepository>();
  final integrity = dependencies.tryRead<PackIntegrityRepository>();
  if (installs == null || integrity == null) return;
  dependencies.provideListenable<MushafPageRepository>(
    mushafPageRepository(
      installs: installs,
      integrity: integrity,
      basePack: dependencies.tryRead<VerifiedPack>(),
    ),
  );
}

/// The pages of the pack [installs] holds, drawn with the text packs in use:
/// [basePack] and the text packs installed. Each part is verified once per
/// session and reported to [integrity].
PackMushafPageRepository mushafPageRepository({
  required PackInstallRepository installs,
  required PackIntegrityRepository integrity,
  required VerifiedPack? basePack,
}) {
  final packs = LocalPackRepository(
    files: const PackFileService(),
    signatures: Ed25519ManifestVerifier(manifestPublicKeys),
  );
  return PackMushafPageRepository(
    installed: () => installs.installed,
    textPacks: () => [
      ?basePack?.manifest,
      for (final pack in installs.installed)
        if (pack.manifest.kind == PackKind.text) pack.manifest,
    ],
    changes: installs,
    verifySizes: packs.verifySizes,
    files: const PackFileService(),
    integrityOf: integrity.stateOf,
    report: (pack, state, version) =>
        integrity.report(pack, state, version: version),
  );
}
