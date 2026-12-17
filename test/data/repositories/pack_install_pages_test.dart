import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/data/models/pack_manifest_json.dart';
import 'package:holyquran/data/repositories/local_pack_repository.dart';
import 'package:holyquran/data/repositories/pack_install_repository.dart';
import 'package:holyquran/data/services/connectivity_service.dart';
import 'package:holyquran/data/services/download_service.dart';
import 'package:holyquran/data/services/free_space_service.dart';
import 'package:holyquran/data/services/installed_packs_store.dart';
import 'package:holyquran/data/services/manifest_signature.dart';
import 'package:holyquran/data/services/pack_file_service.dart';
import 'package:holyquran/domain/models/catalogue_entry.dart';
import 'package:holyquran/domain/models/install_job.dart';
import 'package:holyquran/domain/models/installed_pack.dart';
import 'package:holyquran/domain/models/pack_manifest.dart';
import 'package:holyquran/utils/result.dart';

import '../../../testing/open_files.dart';
import '../../../testing/packs/synthetic_pages_manifest.dart';
import '../../../testing/packs/synthetic_pages_pack.dart';

// The installer on synthetic pages packs (docs/CONTENT_PACKS.md, "Install,
// update and rollback"): thirty parts fetched in order, whole parts kept
// across an interruption, a failing part fetched again alone, an update that
// reuses parts by hash, the Wi-Fi setting, atomic activation and the rollback
// copy. The downloader is a fake that copies from a served directory.

const _id = pagesPackId;

/// Serves `served/id/version/name` for `http://host/id/version/name` and
/// records every fetch, in order.
final class _Downloads implements DownloadService {
  _Downloads(this.served, this.root);

  final String served;
  final String root;
  final List<String> fetched = [];
  final Map<String, List<FileDownloadOutcome>> outcomes = {};
  final Map<String, int> corrupt = {};
  final Map<String, Completer<void>> gates = {};
  final StreamController<String> reached = StreamController.broadcast(
    sync: true,
  );
  final List<FileOrder> orders = [];

  /// The names fetched, without the manifest.
  List<String> get parts => [
    for (final name in fetched)
      if (name != 'manifest.json') name,
  ];

  @override
  Future<void> start() async {}

  @override
  Future<FileDownloadOutcome> download(
    FileOrder order,
    void Function(FileTaskUpdate update) onUpdate,
  ) async {
    final name = order.path.split('/').last;
    fetched.add(name);
    orders.add(order);
    onUpdate((status: FileTaskStatus.running, progress: null));
    if (outcomes[name] case [final outcome, ...]) {
      outcomes[name]!.removeAt(0);
      return outcome;
    }
    if (gates[name] case final gate?) {
      reached.add(name);
      await gate.future;
    }
    final bytes = await File('$served${order.url.path}').readAsBytes();
    if ((corrupt[name] ?? 0) > 0) {
      corrupt[name] = corrupt[name]! - 1;
      bytes[bytes.length ~/ 2] ^= 0xFF;
    }
    final target = File('$root/${order.path}');
    await target.parent.create(recursive: true);
    await target.writeAsBytes(bytes);
    return const FileDownloaded();
  }

  @override
  Future<bool> pause(FileOrder order) async => false;

  @override
  Future<void> resume(FileOrder order) async {}

  @override
  Future<void> cancel(FileOrder order) async {}
}

final class _Network implements ConnectivityService {
  NetworkKind kind = NetworkKind.unmetered;
  final StreamController<NetworkKind> _changes = StreamController.broadcast();

  void set(NetworkKind value) => _changes.add(kind = value);

  @override
  Future<NetworkKind> current() async => kind;

  @override
  Stream<NetworkKind> get changes => _changes.stream;
}

final class _Space implements FreeSpaceService {
  const _Space();

  @override
  Future<int?> freeBytesAt(String directory) async => null;
}

final class _AnyUrl implements UrlCheck {
  const _AnyUrl();

  @override
  Future<Result<Uri>> checkRedirects(Uri url, UrlPolicy policy) async =>
      Ok(url);
}

String _partName(int number) => pagesPartFile(number);

void main() {
  late Directory temp;
  late Directory served;
  late Directory support;
  late _Downloads downloads;
  late _Network network;
  var supports = 0;

  setUpAll(() async {
    temp = await Directory.systemTemp.createTemp('pack_install_pages');
    served = Directory('${temp.path}/served');
    await buildSyntheticPagesPack(served);
    await buildSyntheticPagesPack(served, version: 2, changed: {3, 9});
    await buildSyntheticPagesPack(served, version: 3, changed: {9});
  });

  tearDownAll(() => deleteExpectingNoOpenFiles(temp));

  setUp(() async {
    support = await Directory('${temp.path}/support-${supports++}').create();
    downloads = _Downloads(served.path, support.path);
    network = _Network();
  });

  Future<LocalPackInstallRepository> started() async {
    final repository = LocalPackInstallRepository(
      openStore: () async => InstalledPacksStore(support),
      downloads: downloads,
      urlCheck: const _AnyUrl(),
      connectivity: network,
      freeSpace: const _Space(),
      files: const PackFileService(),
      verifier: const LocalPackRepository(
        files: PackFileService(),
        signatures: SignatureNotConfigured(),
      ),
      policy: const UrlPolicy(scheme: 'http'),
      acceptUnchecked: true,
    );
    addTearDown(repository.dispose);
    expect(await repository.start(), isA<Ok<void>>());
    return repository;
  }

  Future<InstallRequest> requestFor(
    int version, {
    bool wifiOnly = false,
    Map<String, Uri>? files,
  }) async {
    final base = '/$_id/$version';
    final manifest = await File('${served.path}$base/manifest.json')
        .readAsBytes();
    Uri url(String name) => Uri.parse('http://127.0.0.1:1$base/$name');
    return InstallRequest(
      packId: _id,
      version: version,
      manifest: RemoteFile(
        url: url('manifest.json'),
        sha256: sha256.convert(manifest).toString(),
        bytes: manifest.length,
      ),
      signature: null,
      files:
          files ??
          {for (var n = 1; n <= 30; n++) _partName(n): url(_partName(n))},
      wifiOnly: wifiOnly,
    );
  }

  Future<Result<InstalledPack>> install(
    LocalPackInstallRepository repository,
    int version, {
    bool wifiOnly = false,
  }) async => repository.install(await requestFor(version, wifiOnly: wifiOnly));

  Matcher installedAs(int version, {int? previous}) =>
      isA<Ok<InstalledPack>>().having(
        (r) => (r.value.version, r.value.previousVersion),
        'pack',
        (version, previous),
      );

  Matcher failedWith(Matcher failure) =>
      isA<Failure<Object?>>().having((f) => f.error, 'error', failure);

  bool exists(String path) =>
      FileSystemEntity.typeSync('${support.path}/$path') !=
      FileSystemEntityType.notFound;

  Future<void> expectActive(int version) async {
    for (var n = 1; n <= 30; n++) {
      expect(
        await File('${support.path}/packs/$_id/$version/${_partName(n)}')
            .readAsBytes(),
        await File('${served.path}/$_id/$version/${_partName(n)}')
            .readAsBytes(),
        reason: _partName(n),
      );
    }
  }

  InstallState? stateOf(PackInstallRepository repository) =>
      repository.jobs.firstOrNull?.state;

  Future<void> until(PackInstallRepository repository, bool Function() test) {
    final done = Completer<void>();
    void check() {
      if (test() && !done.isCompleted) done.complete();
    }

    repository.addListener(check);
    check();
    return done.future
        .timeout(
          const Duration(seconds: 20),
          onTimeout: () => throw TestFailure(
            'until: not reached; the jobs are '
            '${repository.jobs.map((j) => j.state)}.',
          ),
        )
        .whenComplete(() => repository.removeListener(check));
  }

  group('install', () {
    test('fetches the thirty parts in order, then activates', () async {
      final repository = await started();

      final result = await install(repository, 1);

      expect(result, installedAs(1));
      expect(downloads.fetched, [
        'manifest.json',
        for (var n = 1; n <= 30; n++) _partName(n),
      ]);
      await expectActive(1);
      expect(repository.installed.single.manifest.kind, PackKind.pages);
      expect(repository.installed.single.keptBytes, 0);
      expect(exists('pack-staging/$_id/1'), isFalse);
    });

    test('reports progress over what is fetched', () async {
      final repository = await started();
      final totals = <int?>{};
      repository.addListener(() {
        if (stateOf(repository) case InstallDownloading(:final progress)) {
          totals.add(progress.totalBytes);
        }
      });
      final request = await requestFor(1);

      await repository.install(request);

      final manifest = repository.installed.single.manifest;
      expect(
        totals.nonNulls,
        everyElement(
          manifest.files.fold<int>(0, (sum, file) => sum + file.bytes),
        ),
      );
    });

    test('refuses a request with no URL for a part', () async {
      final repository = await started();
      final request = await requestFor(
        1,
        files: {
          for (var n = 1; n <= 29; n++)
            _partName(n): Uri.parse(
              'http://127.0.0.1:1/$_id/1/${_partName(n)}',
            ),
        },
      );

      expect(
        await repository.install(request),
        failedWith(
          isA<FileUrlMissing>().having((f) => f.file, 'file', _partName(30)),
        ),
      );
    });
  });

  group('an interrupted install', () {
    test('keeps whole parts and fetches only the rest', () async {
      final repository = await started();
      downloads.outcomes[_partName(10)] = [
        const FileDownloadFailed('synthetic', statusCode: 503),
      ];

      expect(
        await install(repository, 1),
        failedWith(
          isA<DownloadFailed>()
              .having((f) => f.file, 'file', _partName(10))
              .having((f) => f.statusCode, 'statusCode', 503),
        ),
      );
      for (var n = 1; n <= 9; n++) {
        expect(exists('pack-staging/$_id/1/${_partName(n)}'), isTrue);
      }
      expect(exists('pack-staging/$_id/1/${_partName(10)}'), isFalse);

      downloads.fetched.clear();
      expect(await install(repository, 1), installedAs(1));

      expect(downloads.parts, [for (var n = 10; n <= 30; n++) _partName(n)]);
      await expectActive(1);
    });

    test('keeps whole parts across a restart of the app', () async {
      downloads.outcomes[_partName(5)] = [
        const FileDownloadFailed('synthetic'),
      ];
      await install(await started(), 1);
      downloads.fetched.clear();

      final repository = await started();

      expect(await install(repository, 1), installedAs(1));
      expect(downloads.parts, [for (var n = 5; n <= 30; n++) _partName(n)]);
    });

    test('fetches a part cut off mid-file again from its start', () async {
      final repository = await started();
      final staging = await Directory('${support.path}/pack-staging/$_id/1')
          .create(recursive: true);
      final whole = await File('${served.path}/$_id/1/${_partName(3)}')
          .readAsBytes();
      await File('${staging.path}/${_partName(3)}')
          .writeAsBytes(whole.sublist(0, whole.length ~/ 2));
      await File('${served.path}/$_id/1/${_partName(1)}')
          .copy('${staging.path}/${_partName(1)}');

      expect(await install(repository, 1), installedAs(1));

      expect(downloads.parts, [for (var n = 2; n <= 30; n++) _partName(n)]);
      await expectActive(1);
    });
  });

  group('a part that fails its hash', () {
    test('is fetched again, alone', () async {
      final repository = await started();
      downloads.corrupt[_partName(7)] = 1;

      expect(await install(repository, 1), installedAs(1));

      expect(downloads.parts.where((n) => n == _partName(7)), hasLength(2));
      expect(downloads.parts.where((n) => n != _partName(7)), hasLength(29));
      await expectActive(1);
    });

    test('rejects the install when it fails again', () async {
      final repository = await started();
      downloads.corrupt[_partName(7)] = 2;

      expect(
        await install(repository, 1),
        failedWith(
          isA<FileRejected>().having((f) => f.file, 'file', _partName(7)),
        ),
      );

      expect(repository.installed, isEmpty);
      expect(exists('packs/$_id'), isFalse);
      expect(exists('pack-staging/$_id/1'), isFalse);
    });
  });

  group('an update', () {
    test('fetches only the parts that changed and copies the rest', () async {
      final repository = await started();
      await install(repository, 1);
      downloads.fetched.clear();

      final result = await install(repository, 2);

      expect(result, installedAs(2, previous: 1));
      expect(downloads.parts, [_partName(3), _partName(9)]);
      await expectActive(2);
      await expectActive(1);
    });

    test('counts the rollback copy in the storage it reports', () async {
      final repository = await started();
      await install(repository, 1);
      final before = repository.installed.single;
      final result = await install(repository, 2);

      final pack = repository.installed.single;

      expect(before.keptBytes, 0);
      var kept = 0;
      for (final file in Directory(
        '${support.path}/packs/$_id/1',
      ).listSync().whereType<File>()) {
        kept += file.lengthSync();
      }
      expect(pack.keptBytes, kept);
      expect(pack.keptBytes, greaterThan(0));
      expect((result as Ok<InstalledPack>).value.keptBytes, kept);
    });

    test('reuses a part from the version kept for a rollback', () async {
      final repository = await started();
      await install(repository, 1);
      await install(repository, 2);
      downloads.fetched.clear();

      expect(await install(repository, 3), installedAs(3, previous: 2));

      expect(downloads.parts, isEmpty);
      await expectActive(3);
    });

    Future<PackManifest> manifestAt(String directory) async {
      final bytes = await File('$directory/manifest.json').readAsBytes();
      return (parsePackManifest(bytes, pack: _id) as Ok<PackManifest>).value;
    }

    Future<CatalogueEntry> entryOf(int version) async {
      final manifest = await manifestAt('${served.path}/$_id/$version');
      final request = await requestFor(version);
      return CatalogueEntry(
        id: _id,
        kind: PackKind.pages,
        version: version,
        title: 'synthetic',
        manifest: request.manifest,
        signature: null,
        files: {
          for (final file in manifest.files)
            file.name: RemoteFile(
              url: request.files[file.name]!,
              sha256: file.sha256,
              bytes: file.bytes,
            ),
        },
        source: 'synthetic',
        changes: 'synthetic',
        role: null,
      );
    }

    int fetchedBytes(int version) => [
      for (final name in downloads.parts)
        File('${served.path}/$_id/$version/$name').lengthSync(),
    ].fold(0, (sum, bytes) => sum + bytes);

    test('shows what the installer fetches, rollback copy included', () async {
      final repository = await started();
      await install(repository, 1);
      await install(repository, 2);
      final active = await manifestAt('${support.path}/packs/$_id/2');
      final kept = await manifestAt('${support.path}/packs/$_id/1');
      final entry = await entryOf(3);

      final shown = entry.bytesToFetch([active, kept]);
      final withoutKept = entry.bytesToFetch([active]);
      downloads.fetched.clear();
      await install(repository, 3);

      expect(shown, 0);
      expect(withoutKept, greaterThan(0));
      expect(fetchedBytes(3), shown);
    });

    test('shows what the installer fetches, active version only', () async {
      final repository = await started();
      await install(repository, 1);
      final active = await manifestAt('${support.path}/packs/$_id/1');
      final shown = (await entryOf(2)).bytesToFetch([active]);
      downloads.fetched.clear();

      await install(repository, 2);

      expect(shown, greaterThan(0));
      expect(fetchedBytes(2), shown);
    });

    test('fetches a part whose installed copy no longer matches', () async {
      final repository = await started();
      await install(repository, 1);
      final damaged = File('${support.path}/packs/$_id/1/${_partName(4)}');
      final bytes = await damaged.readAsBytes();
      await damaged.writeAsBytes([...bytes]..[0] ^= 1);
      downloads.fetched.clear();

      expect(await install(repository, 2), installedAs(2, previous: 1));

      expect(downloads.parts, [_partName(3), _partName(4), _partName(9)]);
      await expectActive(2);
    });

    test('stays on the version before until the last part verifies', () async {
      final repository = await started();
      await install(repository, 1);
      downloads.gates[_partName(9)] = Completer();
      final waiting = downloads.reached.stream.firstWhere(
        (name) => name == _partName(9),
      );

      final updating = install(repository, 2);
      await waiting;

      expect(repository.installed.single.version, 1);
      expect(exists('packs/$_id/2'), isFalse);
      downloads.gates[_partName(9)]!.complete();
      expect(await updating, installedAs(2, previous: 1));
      expect(repository.installed.single.version, 2);
    });

    test('rolls back to the version before', () async {
      final repository = await started();
      await install(repository, 1);
      await install(repository, 2);

      expect(await repository.rollback(_id), installedAs(1, previous: 2));

      expect(repository.installed.single.keptBytes, greaterThan(0));
      await expectActive(1);
    });
  });

  group('the network', () {
    test('a Wi-Fi-only install waits for Wi-Fi, then goes on', () async {
      network.kind = NetworkKind.other;
      final repository = await started();
      final installing = install(repository, 1, wifiOnly: true);
      await until(
        repository,
        () => stateOf(repository) is InstallWaitingForNetwork,
      );

      expect(
        (stateOf(repository)! as InstallWaitingForNetwork).wifiOnly,
        isTrue,
      );
      expect(downloads.fetched, isEmpty);

      network.set(NetworkKind.unmetered);

      expect(await installing, installedAs(1));
      expect(downloads.orders.map((o) => o.wifiOnly), everyElement(isTrue));
      expect(downloads.parts, hasLength(30));
    });

    test('an install without the setting goes on over any network', () async {
      network.kind = NetworkKind.other;
      final repository = await started();

      expect(await install(repository, 1), installedAs(1));
      expect(downloads.orders.map((o) => o.wifiOnly), everyElement(isFalse));
    });
  });
}
