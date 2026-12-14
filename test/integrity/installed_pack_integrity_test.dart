import 'package:flutter_test/flutter_test.dart';

import 'installed_packs.dart';
import 'pack_integrity_suite.dart';
import 'recitation_pack_integrity_suite.dart';
import 'tafsir_pack_integrity_suite.dart';
import 'timing_pack_integrity_suite.dart';

// The integrity suites on real packs (D-067): those under assets/packs/, and
// the one stream B hands over with
// `flutter test test/integrity --dart-define=HOLYQURAN_PACK_DIR=<pack-id/version>`.
// A tafsir, recitation or timing pack is checked against the text pack given
// with `--dart-define=HOLYQURAN_TEXT_PACK_DIR=<pack-id/version>`, when there is
// one.
// With `--dart-define=HOLYQURAN_REQUIRE_SIGNATURE=true` each of these real packs
// must also have a manifest signature that is valid for `manifestPublicKeys`
// (D-206); the synthetic packs of the other tests never need one.

const _givenPack = String.fromEnvironment('HOLYQURAN_PACK_DIR');
const _givenTextPack = String.fromEnvironment('HOLYQURAN_TEXT_PACK_DIR');

/// The suite of the kind the manifest names; the text suite when it names
/// none it can read, whose verification then fails.
void _defineSuite(String description, String directory) {
  final kind = packManifestKind(directory);
  Future<String?> textPack() async =>
      _givenTextPack.isEmpty ? null : _givenTextPack;
  switch (kind) {
    case 'tafsir':
      defineTafsirPackIntegritySuite(
        description,
        () async => directory,
        textPackDirectory: textPack,
        requireSignature: requireSignatureDefined,
      );
    case 'recitation':
      defineRecitationPackIntegritySuite(
        description,
        () async => directory,
        textPackDirectory: textPack,
        requireSignature: requireSignatureDefined,
      );
    case 'timing':
      defineTimingPackIntegritySuite(
        description,
        () async => directory,
        textPackDirectory: textPack,
        requireSignature: requireSignatureDefined,
      );
    default:
      definePackIntegritySuite(
        description,
        () async => directory,
        requireSignature: requireSignatureDefined,
      );
  }
}

void main() {
  final installed = installedPackDirectories();
  if (installed.isEmpty) {
    test(
      'the packs under $installedPacksRoot/',
      () {},
      skip:
          '$installedPacksRoot/ holds no pack yet; the base pack comes from B0.2',
    );
  }
  for (final directory in installed) {
    _defineSuite('the pack $directory', directory);
  }

  if (_givenPack.isEmpty) {
    test(
      'the pack given with HOLYQURAN_PACK_DIR',
      () {},
      skip: 'no --dart-define=HOLYQURAN_PACK_DIR=<pack-id/version> was given',
    );
  } else {
    _defineSuite('the pack HOLYQURAN_PACK_DIR=$_givenPack', _givenPack);
  }
}
