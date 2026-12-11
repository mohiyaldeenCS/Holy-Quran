import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/config/dependencies.dart';
import 'package:holyquran/config/providers/quran_providers.dart';
import 'package:holyquran/data/repositories/pack_font_repository.dart';
import 'package:holyquran/data/repositories/pack_integrity_repository.dart';
import 'package:holyquran/data/repositories/pack_quran_text_repository.dart';
import 'package:holyquran/data/repositories/quran_text_repository.dart';
import 'package:holyquran/data/services/base_pack_service.dart';
import 'package:holyquran/data/services/bundled_font_service.dart';
import 'package:holyquran/data/services/manifest_signature.dart';
import 'package:holyquran/data/services/pack_font_service.dart';
import 'package:holyquran/domain/models/pack_failure.dart';
import 'package:holyquran/domain/models/pack_font_state.dart';
import 'package:holyquran/domain/models/pack_integrity.dart';
import 'package:holyquran/domain/models/quran_address.dart';
import 'package:holyquran/ui/core/theme/tokens.g.dart';
import 'package:holyquran/utils/result.dart';
import 'package:provider/provider.dart';

import '../../../testing/packs/synthetic_pack.dart';
import '../../../testing/packs/synthetic_pack_font.dart';

const _id = 'synthetic-text';

/// Serves the files of [directory] as the bundled pack synthetic-text/1.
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

final class _NoFontManifest extends CachingAssetBundle {
  _NoFontManifest();

  @override
  Future<ByteData> load(String key) async =>
      throw FlutterError('Unable to load asset: "$key".');
}

void main() {
  late Directory root;
  final algorithm = Ed25519();

  setUp(() => root = Directory.systemTemp.createTempSync('quran_f3_providers'));
  tearDown(() => root.deleteSync(recursive: true));

  Future<void> sign(Directory pack, SimpleKeyPair key) async {
    final manifest = await File('${pack.path}/manifest.json').readAsBytes();
    final signature = await algorithm.sign(manifest, keyPair: key);
    await File('${pack.path}/manifest.json.sig').writeAsBytes(signature.bytes);
  }

  /// Sets the Quran area up over the bundled format 3 pack built with
  /// [format3Fault], reading the font through [registered] instead of the
  /// engine, and returns a context below its providers.
  Future<BuildContext> setUpArea(
    WidgetTester tester, {
    SyntheticFormat3Fault? format3Fault,
    ManifestSignatureVerifier signatures = const SignatureNotConfigured(),
    SimpleKeyPair? signWith,
    String? fontFamily,
    BundledFontService bundledFonts = const BundledFontService(),
    required List<(String, Uint8List)> registered,
  }) async {
    final basePack = await tester.runAsync(() async {
      final pack = await buildSyntheticPack(
        Directory('${root.path}/bundle'),
        surahs: presentedSyntheticSurahs,
        formatVersion: 3,
        format3Fault: format3Fault,
        fontFamily: fontFamily,
      );
      if (signWith != null) await sign(pack.directory, signWith);
      return BasePackService(
        id: _id,
        version: 1,
        bundle: _DirectoryBundle(pack.directory),
        supportDirectory: () async =>
            Directory('${root.path}/support').create(),
      );
    });
    final providers = await tester.runAsync(
      () => buildDependencies(
        areas: [
          (dependencies) => provideQuran(
            dependencies,
            basePack: basePack!,
            signatures: signatures,
            bundledFonts: bundledFonts,
            fontService: PackFontService(
              register: (family, bytes) async =>
                  registered.add((family, bytes)),
            ),
          ),
        ],
      ),
    );
    late BuildContext context;
    await tester.pumpWidget(
      MultiProvider(
        providers: providers!,
        child: Builder(
          builder: (inside) {
            context = inside;
            return const SizedBox();
          },
        ),
      ),
    );
    return context;
  }

  void closeTextAfterTest(BuildContext context) => addTearDown(
    (context.read<QuranTextRepository>() as PackQuranTextRepository).close,
  );

  group('a bundled format 3 base pack', () {
    testWidgets('loads its font before it provides its text', (tester) async {
      final registered = <(String, Uint8List)>[];
      final context = await setUpArea(tester, registered: registered);
      closeTextAfterTest(context);

      expect(
        context.read<PackIntegrityRepository>().stateOf(_id),
        isA<IntegrityOk>(),
      );
      final font = context.read<PackFontRepository>();
      expect(font.state, isA<PackFontLoaded>());
      expect((font.state as PackFontLoaded).family, syntheticPackFontFamily);
      expect(registered.map((r) => r.$1), [syntheticPackFontFamily]);
      final fontBytes = File('${root.path}/support/packs/$_id/1/$fontFileName')
          .readAsBytesSync();
      expect(registered.single.$2, fontBytes);

      final text = context.read<QuranTextRepository>();
      expect(text.font.file, fontFileName);
      final shown = await tester.runAsync(
        () => text.ayahText(QuranAddress('hafs', 1, 1)),
      );
      expect(shown, isA<Ok<Object>>());
    });

    testWidgets('is a failed pack when its font file has changed', (
      tester,
    ) async {
      final registered = <(String, Uint8List)>[];
      final context = await setUpArea(
        tester,
        format3Fault: SyntheticFormat3Fault.changedFont,
        registered: registered,
      );
      final state = context.read<PackIntegrityRepository>().stateOf(_id);
      expect(state, isA<IntegrityFailed>());
      expect(
        (state as IntegrityFailed).reason,
        isA<FileHashMismatch>()
            .having((f) => f.pack, 'pack', _id)
            .having((f) => f.file, 'file', fontFileName),
      );
      expect(registered, isEmpty);
      expect(context.read<PackFontRepository>().state, isA<PackFontFailed>());
      expect(
        () => context.read<QuranTextRepository>(),
        throwsA(isA<ProviderNotFoundException>()),
      );
    });

    testWidgets('is a failed pack when its font takes a family the app '
        'bundles', (tester) async {
      final registered = <(String, Uint8List)>[];
      final context = await setUpArea(
        tester,
        fontFamily: AppFonts.quran,
        registered: registered,
      );
      expect(
        context.read<PackIntegrityRepository>().stateOf(_id),
        isA<IntegrityFailed>(),
      );
      expect(registered, isEmpty);
      expect(context.read<PackFontRepository>().state, isA<PackFontFailed>());
      expect(
        () => context.read<QuranTextRepository>(),
        throwsA(isA<ProviderNotFoundException>()),
      );
    });

    testWidgets('is a failed pack when its font family differs from a bundled '
        'one only in case', (tester) async {
      final registered = <(String, Uint8List)>[];
      final context = await setUpArea(
        tester,
        fontFamily: AppFonts.quran.toLowerCase(),
        registered: registered,
      );
      expect(
        context.read<PackIntegrityRepository>().stateOf(_id),
        isA<IntegrityFailed>(),
      );
      expect(registered, isEmpty);
      expect(
        () => context.read<QuranTextRepository>(),
        throwsA(isA<ProviderNotFoundException>()),
      );
    });

    testWidgets('is a failed pack, not a crash, when the font manifest of the '
        'app is unreadable', (tester) async {
      final registered = <(String, Uint8List)>[];
      final context = await setUpArea(
        tester,
        bundledFonts: BundledFontService(bundle: _NoFontManifest()),
        registered: registered,
      );
      final state = context.read<PackIntegrityRepository>().stateOf(_id);
      expect(
        (state as IntegrityFailed).reason,
        isA<ManifestUnreadable>().having((f) => f.pack, 'pack', _id),
      );
      expect(registered, isEmpty);
      expect(
        () => context.read<QuranTextRepository>(),
        throwsA(isA<ProviderNotFoundException>()),
      );
    });

    testWidgets('is a failed pack when its font file is missing', (
      tester,
    ) async {
      final registered = <(String, Uint8List)>[];
      final context = await setUpArea(
        tester,
        format3Fault: SyntheticFormat3Fault.missingFont,
        registered: registered,
      );
      final state = context.read<PackIntegrityRepository>().stateOf(_id);
      expect(
        (state as IntegrityFailed).reason,
        isA<FileHashMismatch>().having((f) => f.file, 'file', fontFileName),
      );
      expect(registered, isEmpty);
    });
  });

  group('the signature of a bundled base pack', () {
    late SimpleKeyPair key;
    late List<int> publicKey;

    setUp(() async {
      key = await algorithm.newKeyPair();
      publicKey = (await key.extractPublicKey()).bytes;
    });

    Future<PackIntegrity> stateWith(
      WidgetTester tester, {
      required bool release,
      required List<List<int>> keys,
      SimpleKeyPair? signWith,
    }) async {
      final context = await setUpArea(
        tester,
        signatures: bundledBasePackSignatures(release: release, keys: keys),
        signWith: signWith,
        registered: [],
      );
      final state = context.read<PackIntegrityRepository>().stateOf(_id);
      if (state is IntegrityOk) closeTextAfterTest(context);
      return state;
    }

    testWidgets('is accepted in a release build when it is valid', (
      tester,
    ) async {
      expect(
        await stateWith(
          tester,
          release: true,
          keys: [publicKey],
          signWith: key,
        ),
        isA<IntegrityOk>(),
      );
    });

    testWidgets('a release build refuses a pack with no signature file', (
      tester,
    ) async {
      final state = await stateWith(tester, release: true, keys: [publicKey]);
      expect((state as IntegrityFailed).reason, isA<SignatureRejected>());
    });

    testWidgets('a release build refuses a signature of another key', (
      tester,
    ) async {
      final other = await algorithm.newKeyPair();
      final state = await stateWith(
        tester,
        release: true,
        keys: [publicKey],
        signWith: other,
      );
      expect((state as IntegrityFailed).reason, isA<SignatureRejected>());
    });

    testWidgets('a release build with no key refuses even a signed pack', (
      tester,
    ) async {
      final state = await stateWith(
        tester,
        release: true,
        keys: const [],
        signWith: key,
      );
      expect((state as IntegrityFailed).reason, isA<SignatureRejected>());
    });

    testWidgets('debug and profile builds accept a pack not checked', (
      tester,
    ) async {
      expect(
        await stateWith(tester, release: false, keys: const []),
        isA<IntegrityOk>(),
      );
    });

    testWidgets('debug and profile builds still refuse an invalid signature', (
      tester,
    ) async {
      final other = await algorithm.newKeyPair();
      final state = await stateWith(
        tester,
        release: false,
        keys: [publicKey],
        signWith: other,
      );
      expect((state as IntegrityFailed).reason, isA<SignatureRejected>());
    });
  });
}
