import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/data/models/pack_manifest_json.dart';
import 'package:holyquran/data/repositories/pack_font_repository.dart';
import 'package:holyquran/data/services/pack_font_service.dart';
import 'package:holyquran/domain/models/pack_failure.dart';
import 'package:holyquran/domain/models/pack_font_state.dart';
import 'package:holyquran/domain/models/pack_manifest.dart';
import 'package:holyquran/domain/models/verified_pack.dart';
import 'package:holyquran/utils/result.dart';

import '../../../testing/packs/synthetic_pack.dart';
import '../../../testing/packs/synthetic_pack_font.dart';

const _id = 'synthetic-text';
const _bundled = 'Bundled Family';

void main() {
  late Directory root;
  final registered = <(String, Uint8List)>[];
  var built = 0;

  setUp(() async {
    registered.clear();
    root = await Directory.systemTemp.createTemp('pack_font_repository');
  });
  tearDown(() => root.delete(recursive: true));

  LocalPackFontRepository repository({
    Future<void> Function(String, Uint8List)? register,
  }) => LocalPackFontRepository(
    service: PackFontService(
      register:
          register ?? (family, bytes) async => registered.add((family, bytes)),
    ),
    reservedFamilies: const {_bundled, 'Another Bundled'},
  );

  Future<VerifiedPack> verified({
    int formatVersion = 3,
    SyntheticFormat3Fault? fault,
    String? copyright = syntheticFontCopyright,
    String? family,
    String id = _id,
    int version = 1,
  }) async {
    final pack = await buildSyntheticPack(
      id: id,
      version: version,
      Directory('${root.path}/${built++}'),
      formatVersion: formatVersion,
      format3Fault: fault,
      fontCopyright: copyright,
      fontFamily: family,
    );
    final manifest = (parsePackManifest(
      pack.manifestFile.readAsBytesSync(),
      pack: id,
    ) as Ok<PackManifest>).value;
    return VerifiedPack(
      directory: pack.directory.path,
      manifest: manifest,
      signatureChecked: false,
    );
  }

  test('starts loading and notifies once the font is registered', () async {
    final fonts = repository();
    final states = <PackFontState>[];
    fonts.addListener(() => states.add(fonts.state));
    expect(fonts.state, isA<PackFontLoading>());

    final result = await fonts.load(await verified());

    expect(result, isA<Ok<PackFont>>());
    expect((result as Ok<PackFont>).value.family, syntheticPackFontFamily);
    expect(fonts.state, isA<PackFontLoaded>());
    expect((fonts.state as PackFontLoaded).family, syntheticPackFontFamily);
    expect(states, hasLength(1));
    expect(registered.map((r) => r.$1), [syntheticPackFontFamily]);
  });

  test('registers the bytes of the font file beside the pack', () async {
    final pack = await verified();
    await repository().load(pack);
    expect(
      registered.single.$2,
      File('${pack.directory}/$fontFileName').readAsBytesSync(),
    );
  });

  test('a second call returns the first result and registers once', () async {
    final fonts = repository();
    final pack = await verified();
    final first = await fonts.load(pack);
    final second = await fonts.load(pack);
    expect(identical(first, second), isTrue);
    expect(registered, hasLength(1));
  });

  test(
    'another pack, or another version, is loaded in its own right',
    () async {
      final fonts = repository();
      final first = await fonts.load(await verified());
      final other = await fonts.load(await verified(id: 'synthetic-other'));
      final newer = await fonts.load(await verified(version: 2));
      expect(identical(first, other), isFalse);
      expect(identical(first, newer), isFalse);
      expect(registered, hasLength(3));
      expect(fonts.state, isA<PackFontLoaded>());
    },
  );

  test(
    'a pack that failed does not stand for another that is asked for',
    () async {
      final fonts = repository();
      final failed = await fonts.load(
        await verified(fault: SyntheticFormat3Fault.missingFont),
      );
      final other = await fonts.load(await verified(id: 'synthetic-other'));
      expect(failed, isA<Failure<PackFont>>());
      expect(other, isA<Ok<PackFont>>());
      expect(fonts.state, isA<PackFontLoaded>());
    },
  );

  test(
    'a changed font file fails the pack, naming the pack and file',
    () async {
      final fonts = repository();
      final result = await fonts.load(
        await verified(fault: SyntheticFormat3Fault.changedFont),
      );

      expect(
        result,
        isA<Failure<PackFont>>().having(
          (f) => f.error,
          'error',
          isA<FileHashMismatch>()
              .having((f) => f.pack, 'pack', _id)
              .having((f) => f.file, 'file', fontFileName),
        ),
      );
      expect(fonts.state, isA<PackFontFailed>());
      expect(registered, isEmpty);
    },
  );

  for (final (name, family) in [
    ('empty', ''),
    ('blank', '  '),
    ('a bundled family', _bundled),
    ('a bundled family in another case', 'bUNDLED family'),
    ('a bundled family with spaces around it', ' Another Bundled '),
  ]) {
    test('a $name font family fails the pack before registering', () async {
      final fonts = repository();
      final result = await fonts.load(await verified(family: family));

      expect(
        result,
        isA<Failure<PackFont>>().having(
          (f) => f.error,
          'error',
          isA<ManifestUnreadable>().having((f) => f.pack, 'pack', _id),
        ),
      );
      expect(fonts.state, isA<PackFontFailed>());
      expect(registered, isEmpty);
    });
  }

  test('a missing font file fails the pack', () async {
    final fonts = repository();
    final result = await fonts.load(
      await verified(fault: SyntheticFormat3Fault.missingFont),
    );
    expect(result, isA<Failure<PackFont>>());
    expect(
      ((fonts.state as PackFontFailed).failure as FileHashMismatch).file,
      fontFileName,
    );
  });

  test('a font the engine refuses fails the pack as rejected', () async {
    final fonts = repository(
      register: (_, _) async => throw const FormatException('refused'),
    );
    final result = await fonts.load(await verified());
    expect(
      (result as Failure<PackFont>).error,
      isA<FontRejected>().having((f) => f.pack, 'pack', _id),
    );
    expect(fonts.state, isA<PackFontFailed>());
  });

  test('anything thrown by the registration fails the pack', () async {
    for (final thrown in <Object>[
      StateError('refused'),
      ArgumentError('refused'),
      'refused',
    ]) {
      final fonts = repository(
        // ignore: only_throw_errors
        register: (_, _) async => throw thrown,
      );
      final result = await fonts.load(await verified());
      expect(
        (result as Failure<PackFont>).error,
        isA<FontRejected>().having((f) => f.pack, 'pack', _id),
        reason: '$thrown',
      );
      expect(fonts.state, isA<PackFontFailed>());
    }
  });

  test('a pack of format 1 or 2 has no font file to load', () async {
    for (final version in [1, 2]) {
      final fonts = repository();
      final result = await fonts.load(await verified(formatVersion: version));
      expect(
        (result as Failure<PackFont>).error,
        isA<UnsupportedPackFormat>().having(
          (f) => f.formatVersion,
          'formatVersion',
          version,
        ),
      );
      expect(registered, isEmpty);
    }
  });

  test('gives the font with its copyright, or none', () async {
    final withCopyright = await repository().load(await verified());
    expect(
      (withCopyright as Ok<PackFont>).value.copyright,
      syntheticFontCopyright,
    );
    final without = await repository().load(await verified(copyright: null));
    expect((without as Ok<PackFont>).value.copyright, isNull);
  });
}
