import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/data/repositories/local_pack_repository.dart';
import 'package:holyquran/data/repositories/pack_integrity_repository.dart';
import 'package:holyquran/data/services/base_pack_service.dart';
import 'package:holyquran/data/services/manifest_signature.dart';
import 'package:holyquran/data/services/pack_file_service.dart';
import 'package:holyquran/domain/models/pack_integrity.dart';

import '../../../testing/packs/synthetic_pack.dart';

const _id = 'synthetic-text';

final class _DirectoryBundle extends CachingAssetBundle {
  _DirectoryBundle(this.directory);

  final Directory directory;

  @override
  Future<ByteData> load(String key) async {
    const prefix = 'assets/packs/$_id/1/';
    final file = File('${directory.path}/${key.substring(prefix.length)}');
    if (!key.startsWith(prefix) || !file.existsSync()) {
      throw FlutterError('Unable to load asset: "$key".');
    }
    return ByteData.sublistView(await file.readAsBytes());
  }
}

void main() {
  late Directory root;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('integrity_format3');
  });
  tearDown(() => root.delete(recursive: true));

  Future<(LocalPackIntegrityRepository, BasePackService)> repository({
    required int formatVersion,
  }) async {
    final pack = await buildSyntheticPack(
      Directory('${root.path}/bundle'),
      formatVersion: formatVersion,
    );
    final basePack = BasePackService(
      id: _id,
      version: 1,
      bundle: _DirectoryBundle(pack.directory),
      supportDirectory: () async =>
          Directory('${root.path}/support').create(recursive: true),
    );
    const packs = LocalPackRepository(
      files: PackFileService(),
      signatures: SignatureNotConfigured(),
    );
    final integrity = LocalPackIntegrityRepository(
      basePack: basePack,
      verify: packs.verify,
      verifySizes: packs.verifySizes,
    );
    addTearDown(integrity.dispose);
    return (integrity, basePack);
  }

  test(
    'a format 3 base pack is copied with its font, which is no file of it',
    () async {
      final (integrity, basePack) = await repository(formatVersion: 3);

      final verified = await integrity.verifyBasePack();

      expect(verified, isNotNull);
      expect(integrity.stateOf(_id), isA<IntegrityOk>());
      final directory = await basePack.directory();
      expect(File('$directory/$fontFileName').existsSync(), isTrue);
      expect(
        File('$directory/$fontFileName').readAsBytesSync(),
        File(amiriQuranFontPath).readAsBytesSync(),
      );
      expect(
        [for (final f in verified!.manifest.files) f.name],
        [textFileName],
      );
    },
  );

  test(
    'a format 3 base pack whose font is not bundled still verifies its files',
    () async {
      final (integrity, basePack) = await repository(formatVersion: 3);
      File('${root.path}/bundle/$_id/1/$fontFileName').deleteSync();

      final verified = await integrity.verifyBasePack();

      // The font is the font service's to check; the files are intact.
      expect(verified, isNotNull);
      expect(
        File('${await basePack.directory()}/$fontFileName').existsSync(),
        isFalse,
      );
    },
  );

  for (final formatVersion in [1, 2]) {
    test(
      'a format $formatVersion base pack is copied without a font',
      () async {
        final (integrity, basePack) = await repository(
          formatVersion: formatVersion,
        );

        expect(await integrity.verifyBasePack(), isNotNull);
        expect(
          Directory(await basePack.directory())
              .listSync()
              .map((e) => e.uri.pathSegments.last)
              .toSet(),
          {textFileName, manifestFileName},
        );
      },
    );
  }
}
