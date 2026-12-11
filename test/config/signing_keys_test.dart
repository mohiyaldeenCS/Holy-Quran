import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/config/signing_keys.dart';
import 'package:holyquran/data/services/manifest_signature.dart';

void main() {
  test('holds at most the key in use and a spare, each of 32 bytes', () {
    expect(manifestPublicKeys.length, lessThanOrEqualTo(2));
    expect(() => Ed25519ManifestVerifier(manifestPublicKeys), returnsNormally);
    expect(
      {for (final key in manifestPublicKeys) key.join(',')}.length,
      manifestPublicKeys.length,
    );
  });

  group('the key of Release text-hafs-kfgqpc-1', () {
    const folder = 'testing/packs/release_text_hafs_kfgqpc_1';
    final manifest = File('$folder/hafs-kfgqpc-1-manifest.json');
    final signature = File('$folder/hafs-kfgqpc-1-manifest.json.sig');

    test('is the published 32-byte key', () {
      expect(manifestPublicKeys, hasLength(1));
      expect(
        base64Encode(manifestPublicKeys.single),
        'Fui5AAbjAxO1m0BGnhpgmZdtyKmhyhvENeWvUEOlnpQ=',
      );
      expect(manifestPublicKeys.single, hasLength(32));
    });

    test('verifies the Release manifest and rejects a changed one', () async {
      final verifier = Ed25519ManifestVerifier(manifestPublicKeys);
      final bytes = manifest.readAsBytesSync();
      final sig = signature.readAsBytesSync();
      expect(
        await verifier.verify(manifest: bytes, signature: sig),
        SignatureCheck.valid,
      );
      final changed = Uint8List.fromList([...bytes, 0x20]);
      expect(
        await verifier.verify(manifest: changed, signature: sig),
        SignatureCheck.invalid,
      );
    });
  });
}
