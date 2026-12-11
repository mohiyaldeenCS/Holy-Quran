import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:holyquran/config/base_pack.dart';
import 'package:holyquran/config/dependencies.dart';
import 'package:holyquran/config/providers/base_pack_guard.dart';
import 'package:holyquran/config/signing_keys.dart';
import 'package:holyquran/config/test_copy.dart';
import 'package:holyquran/data/repositories/local_pack_repository.dart';
import 'package:holyquran/data/repositories/pack_font_repository.dart';
import 'package:holyquran/data/repositories/pack_integrity_repository.dart';
import 'package:holyquran/data/repositories/pack_quran_text_repository.dart';
import 'package:holyquran/data/repositories/quran_index_repository.dart';
import 'package:holyquran/data/repositories/quran_text_repository.dart';
import 'package:holyquran/data/services/base_pack_service.dart';
import 'package:holyquran/data/services/device_pack_bundle.dart';
import 'package:holyquran/data/services/manifest_signature.dart';
import 'package:holyquran/data/services/pack_file_service.dart';
import 'package:holyquran/data/services/pack_font_service.dart';
import 'package:holyquran/domain/models/edition_map.dart';
import 'package:holyquran/domain/models/pack_failure.dart';
import 'package:holyquran/domain/models/pack_integrity.dart';
import 'package:holyquran/domain/models/playback_plan_builder.dart';
import 'package:holyquran/domain/models/quran_structure.dart';
import 'package:holyquran/domain/models/surah_info.dart';
import 'package:holyquran/domain/models/verified_pack.dart';
import 'package:holyquran/utils/result.dart';

/// The families `pubspec.yaml` declares, as the build lists them in its font
/// manifest: the ones a pack's font may not take.
Future<Set<String>> _declaredFontFamilies() async {
  final manifest = jsonDecode(await rootBundle.loadString('FontManifest.json'));
  return {
    for (final entry in manifest as List<Object?>)
      (entry! as Map<String, Object?>)['family']! as String,
  };
}

Future<void> quranProviders(Dependencies dependencies) async {
  // Read first: a build given the defines of a test copy and of a base pack
  // throws here, and the start fails.
  final bundled = bundledBasePack;
  if (testCopy case final copy?) {
    await provideTestCopy(dependencies, copy);
    return;
  }
  // A build without the define bundles no base pack: nothing is read, and the
  // app shows the missing-pack alert (D-180).
  if (bundled != null) {
    await provideQuran(
      dependencies,
      basePack: BasePackService(id: bundled.id, version: bundled.version),
      signatures: bundledBasePackSignatures(release: kReleaseMode),
    );
  }
}

/// How the signature of a bundled base pack is judged (D-108): in a release
/// build only a signature that is valid for one of [keys] passes, so that a
/// pack with none, or with no key to check it, is refused as a failed pack;
/// debug and profile builds accept a pack whose signature was not checked.
ManifestSignatureVerifier bundledBasePackSignatures({
  required bool release,
  List<List<int>> keys = manifestPublicKeys,
}) {
  final verifier = Ed25519ManifestVerifier(keys);
  return release ? SignatureRequired(verifier) : verifier;
}

/// [provideQuran] over the unapproved test copy's pack, read from the phone's
/// files at [root] through a [DevicePackBundle] and accepted only with a
/// signature that is valid for the copy's own throwaway key (D-163). The
/// bundled and the production keys play no part.
Future<void> provideTestCopy(
  Dependencies dependencies,
  TestCopy copy, {
  Future<Directory?> Function() root = DevicePackBundle.testCopyRoot,
  Future<Directory> Function()? supportDirectory,
}) => provideQuran(
  dependencies,
  basePack: BasePackService(
    id: copy.pack.id,
    version: copy.pack.version,
    bundle: DevicePackBundle(root),
    supportDirectory: supportDirectory,
  ),
  signatures: SignatureRequired(Ed25519ManifestVerifier([copy.publicKey])),
);

/// Provides the [PackIntegrityRepository], then checks the base pack and,
/// once it is verified, provides it as the [VerifiedPack], whose manifest
/// names the sources the app credits, the [BasePackGuard] that readers of it
/// use, then its [QuranTextRepository] and its
/// [QuranIndexRepository], also as the [QuranStructure], and the
/// [PlaybackPlanBuilder] over the same edition, and, for a pack that carries
/// its font (format 3), the [PackFontRepository] whose font is loaded first.
/// A base pack that is missing or failed provides only its integrity.
Future<void> provideQuran(
  Dependencies dependencies, {
  required BasePackService basePack,
  required ManifestSignatureVerifier signatures,
  PackFontService fontService = const PackFontService(),
  Set<String>? bundledFontFamilies,
}) async {
  final packs = LocalPackRepository(
    files: const PackFileService(),
    signatures: signatures,
  );
  final integrity = LocalPackIntegrityRepository(
    basePack: basePack,
    verify: packs.verify,
    verifySizes: packs.verifySizes,
  );
  dependencies.provideListenable<PackIntegrityRepository>(integrity);

  final verified = await integrity.verifyBasePack();
  if (verified == null) return;
  dependencies.provide<VerifiedPack>(verified);
  bool serving() => integrity.stateOf(basePack.id) is IntegrityOk;
  void failed(Exception error) {
    if (!serving()) return;
    integrity.report(
      basePack.id,
      IntegrityFailed(
        error is PackFailure
            ? error
            : ManifestUnreadable(basePack.id, '$error'),
      ),
      version: basePack.version,
    );
    unawaited(integrity.forgetBasePackCheck());
  }

  dependencies.provide<BasePackGuard>(
    BasePackGuard(serving: serving, failed: failed),
  );

  final PackQuranTextRepository text;
  switch (PackQuranTextRepository.open(
    verified,
    onDisabled: failed,
    serving: serving,
  )) {
    case Ok(:final value):
      text = value;
    case Failure(:final error):
      failed(error);
      return;
  }
  if (text.font.file != null) {
    // The text is drawn only in the font it is paired with (PRD 9.1): a pack
    // whose font is missing or differs from the manifest is a failed pack.
    final fonts = LocalPackFontRepository(
      service: fontService,
      reservedFamilies: bundledFontFamilies ?? await _declaredFontFamilies(),
    );
    dependencies.provideListenable<PackFontRepository>(fonts);
    if (await fonts.load(verified) case Failure(:final error)) {
      failed(error);
      text.close();
      return;
    }
  }
  final built = switch ((
    await text.surahs(),
    await text.editionMap(),
    await text.basmalaSurahs(),
  )) {
    (Ok(value: final surahs), Ok(value: final map), Ok(value: final basmala)) =>
      _indexAndPlanBuilder(
        basePack.id,
        riwaya: text.riwaya,
        surahs: surahs,
        map: map,
        basmalaSurahs: basmala,
        serving: serving,
      ),
    (Failure(:final error), _, _) ||
    (_, Failure(:final error), _) ||
    (_, _, Failure(:final error)) => Failure<_IndexAndBuilder>(error),
  };
  switch (built) {
    case Ok(value: (final index, final builder)):
      dependencies
        ..provide<QuranTextRepository>(text)
        ..provide<QuranIndexRepository>(index)
        ..provide<QuranStructure>(index)
        ..provide<PlaybackPlanBuilder>(builder);
    case Failure(:final error):
      failed(error);
      text.close();
  }
}

typedef _IndexAndBuilder = (PackQuranIndexRepository, PlaybackPlanBuilder);

/// The index and the plan builder over the same pack. The builder rejects a
/// pack it cannot plan over, and that is the pack's failure, not a crash.
Result<_IndexAndBuilder> _indexAndPlanBuilder(
  String packId, {
  required String riwaya,
  required List<SurahInfo> surahs,
  required EditionMap map,
  required Set<int> basmalaSurahs,
  required bool Function() serving,
}) {
  final index = PackQuranIndexRepository.build(
    riwaya: riwaya,
    surahs: surahs,
    map: map,
    serving: serving,
  );
  switch (index) {
    case Failure(:final error):
      return Failure(error);
    case Ok(:final value):
      try {
        final builder = PlaybackPlanBuilder(
          edition: map,
          ayahCounts: [for (final surah in surahs) surah.ayahCount],
          basmalaSurahs: basmalaSurahs,
        );
        return Ok((value, builder));
      } on ArgumentError catch (error) {
        return Failure(PackInconsistent(packId, 'no plans: $error'));
      }
  }
}
