import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/config/dependencies.dart';
import 'package:holyquran/config/providers/base_pack_guard.dart';
import 'package:holyquran/config/providers/search_providers.dart';
import 'package:holyquran/config/providers/tafsir_providers.dart';
import 'package:holyquran/data/models/pack_manifest_json.dart';
import 'package:holyquran/data/repositories/pack_install_repository.dart';
import 'package:holyquran/data/repositories/pack_integrity_repository.dart';
import 'package:holyquran/data/repositories/search_repository.dart';
import 'package:holyquran/data/repositories/tafsir_repository.dart';
import 'package:holyquran/data/repositories/tafsir_search_repository.dart';
import 'package:holyquran/data/services/daos/settings_dao.dart';
import 'package:holyquran/data/services/manifest_signature.dart';
import 'package:holyquran/data/services/user_database.dart';
import 'package:holyquran/domain/models/installed_pack.dart';
import 'package:holyquran/domain/models/pack_failure.dart';
import 'package:holyquran/domain/models/pack_integrity.dart';
import 'package:holyquran/domain/models/pack_manifest.dart';
import 'package:holyquran/domain/models/quran_structure.dart';
import 'package:holyquran/domain/models/search_hit.dart';
import 'package:holyquran/domain/models/verified_pack.dart';
import 'package:holyquran/utils/result.dart';

import '../../../testing/fakes/fake_pack_install_repository.dart';
import '../../../testing/fakes/fake_pack_integrity_repository.dart';
import '../../../testing/fakes/fake_quran_index_repository.dart';
import '../../../testing/packs/synthetic_pack.dart';
import '../../../testing/packs/synthetic_tafsir_pack.dart';

VerifiedPack _verified(Directory directory, String id) => VerifiedPack(
  directory: directory.path,
  manifest: (parsePackManifest(
    File('${directory.path}/$manifestFileName').readAsBytesSync(),
    pack: id,
  ) as Ok<PackManifest>).value,
  signatureChecked: false,
);

InstalledPack _installed(Directory directory, String id) => InstalledPack(
  manifest: _verified(directory, id).manifest,
  directory: directory.path,
  previousVersion: null,
);

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late Directory root;

  setUp(() => root = Directory.systemTemp.createTempSync('search_providers'));
  tearDown(() => root.deleteSync(recursive: true));

  /// The [T] provided after the structure area and [area].
  Future<T> provided<T extends Object>(AreaSetup area) async {
    late T value;
    await buildDependencies(
      areas: [
        (d) async =>
            d.provide<QuranStructure>(FakeQuranIndexRepository.synthetic()),
        area,
        (d) async => value = d.read<T>(),
      ],
    );
    return value;
  }

  group('the area', () {
    Future<Dependencies> over({
      required Directory pack,
      required BasePackGuard? guard,
      bool structure = true,
    }) async {
      late Dependencies provided;
      await buildDependencies(
        areas: [
          (d) async {
            d.provide<VerifiedPack>(_verified(pack, 'synthetic-text'));
            if (guard != null) d.provide<BasePackGuard>(guard);
            if (structure) {
              d.provide<QuranStructure>(FakeQuranIndexRepository.synthetic());
            }
          },
          searchProviders,
          (d) async => provided = d,
        ],
      );
      return provided;
    }

    test('provides nothing without a base pack', () async {
      expect(await buildDependencies(areas: [searchProviders]), isEmpty);
    });

    test('provides nothing while the text and index did not open', () async {
      final pack = await buildSyntheticPack(root, formatVersion: 2);

      final dependencies = await over(
        pack: pack.directory,
        guard: BasePackGuard(serving: () => true, failed: (_) {}),
        structure: false,
      );

      expect(dependencies.tryRead<SearchRepository>(), isNull);
    });

    test(
      'fails the start when a verified pack came without its guard',
      () async {
        final pack = await buildSyntheticPack(root, formatVersion: 2);

        await expectLater(
          over(pack: pack.directory, guard: null),
          throwsStateError,
        );
      },
    );

    test('follows the guard: serving, and failing the pack', () async {
      final pack = await buildSyntheticPack(
        root,
        formatVersion: 2,
        searchFormFault: SyntheticSearchFormFault.missing,
      );
      var serving = true;
      final failures = <Exception>[];
      final dependencies = await over(
        pack: pack.directory,
        guard: BasePackGuard(serving: () => serving, failed: failures.add),
      );
      final repository = dependencies.read<SearchRepository>();

      expect(await repository.formKinds(), isA<Failure<List<String>>>());
      expect(failures.single, isA<PackInconsistent>());

      serving = false;
      expect(
        await repository.formKinds(),
        isA<Failure<List<String>>>().having(
          (f) => f.error,
          'error',
          isA<PackDisabled>(),
        ),
      );
    });
  });

  test('provides the search of the base pack', () async {
    final pack = await buildSyntheticPack(root, formatVersion: 2);
    var serving = true;
    final failures = <Exception>[];
    final repository = await provided<SearchRepository>(
      (d) async => provideSearch(
        d,
        pack: _verified(pack.directory, 'synthetic-text'),
        serving: () => serving,
        failed: failures.add,
      ),
    );
    expect(
      (await repository.formKinds() as Ok<List<String>>).value,
      defaultSyntheticSearchFormKinds,
    );
    serving = false;
    expect(
      await repository.formKinds(),
      isA<Failure<List<String>>>().having(
        (f) => f.error,
        'error',
        isA<PackDisabled>(),
      ),
    );
    expect(failures, isEmpty);
  });

  test('passes a failed index build on', () async {
    final pack = await buildSyntheticPack(
      root,
      formatVersion: 2,
      searchFormFault: SyntheticSearchFormFault.missing,
    );
    final failures = <Exception>[];
    final repository = await provided<SearchRepository>(
      (d) async => provideSearch(
        d,
        pack: _verified(pack.directory, 'synthetic-text'),
        serving: () => true,
        failed: failures.add,
      ),
    );
    expect(await repository.formKinds(), isA<Failure<List<String>>>());
    expect(failures.single, isA<PackInconsistent>());
  });

  test('provides the search of installed tafsir books', () async {
    final book = await buildSyntheticTafsirPack(root);
    final repository = await provided<TafsirSearchRepository>(
      (d) async => provideTafsirSearch(
        d,
        installed: () async => [_verified(book.directory, 'synthetic-tafsir')],
        failed: (_) {},
      ),
    );
    final hits = (await repository.search('Synthetic', [
      'synthetic-tafsir',
    ]) as Ok<List<TafsirHit>>).value;
    expect([for (final hit in hits) hit.passage!.number], [3, 4]);
  });

  group('the tafsir search through the tafsir area (TF-07)', () {
    late UserDatabase db;
    late FakePackInstallRepository installs;
    late FakePackIntegrityRepository integrity;
    late LocalTafsirRepository tafsirs;

    setUp(() {
      db = UserDatabase(NativeDatabase.memory());
      installs = FakePackInstallRepository();
      integrity = FakePackIntegrityRepository();
    });

    tearDown(() async {
      tafsirs.dispose();
      integrity.dispose();
      installs.dispose();
      await db.close();
    });

    Future<TafsirSearchRepository> searchOver() async {
      late TafsirSearchRepository search;
      await buildDependencies(
        areas: [
          (d) async => d
            ..provideListenable<PackInstallRepository>(installs)
            ..provideListenable<PackIntegrityRepository>(integrity)
            ..provide<QuranStructure>(FakeQuranIndexRepository.synthetic()),
          (d) => provideTafsir(
            d,
            settings: SettingsDao(db),
            signatures: const SignatureNotConfigured(),
          ),
          searchProviders,
          (d) async {
            tafsirs = d.read<TafsirRepository>() as LocalTafsirRepository;
            search = d.read<TafsirSearchRepository>();
          },
        ],
      );
      return search;
    }

    test('finds matches in an installed book', () async {
      final book = await buildSyntheticTafsirPack(root);
      installs.installed = [_installed(book.directory, 'synthetic-tafsir')];
      final search = await searchOver();

      final hits = (await search.search('Synthetic', [
        'synthetic-tafsir',
      ]) as Ok<List<TafsirHit>>).value;

      expect([for (final hit in hits) hit.passage!.number], [3, 4]);
      expect(integrity.stateOf('synthetic-tafsir'), isA<IntegrityOk>());
    });

    test(
      'finds nothing, and does not fail, with no tafsir installed',
      () async {
        final search = await searchOver();

        final result = await search.search('Synthetic', ['synthetic-tafsir']);

        expect(result, isA<Ok<List<TafsirHit>>>());
        expect((result as Ok<List<TafsirHit>>).value, isEmpty);
      },
    );

    test('leaves out a book that fails its checks, and reports it', () async {
      final book = await buildSyntheticTafsirPack(
        root,
        fault: SyntheticTafsirFault.wrongPassageCount,
      );
      installs.installed = [_installed(book.directory, 'synthetic-tafsir')];
      final search = await searchOver();

      final result = await search.search('Synthetic', ['synthetic-tafsir']);

      expect((result as Ok<List<TafsirHit>>).value, isEmpty);
      expect(integrity.stateOf('synthetic-tafsir'), isA<IntegrityFailed>());
    });
  });
}
