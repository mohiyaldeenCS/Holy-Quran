import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/data/repositories/catalogue_repository.dart';
import 'package:holyquran/data/repositories/chosen_recitation_repository.dart';
import 'package:holyquran/data/repositories/download_settings_repository.dart';
import 'package:holyquran/data/repositories/local_pack_repository.dart';
import 'package:holyquran/data/repositories/pack_install_repository.dart';
import 'package:holyquran/data/repositories/player_repository.dart';
import 'package:holyquran/data/repositories/recitation_download_repository.dart';
import 'package:holyquran/data/repositories/recitation_locator.dart';
import 'package:holyquran/data/repositories/recitation_repository.dart';
import 'package:holyquran/data/services/catalogue_service.dart';
import 'package:holyquran/data/services/download_service.dart';
import 'package:holyquran/data/services/installed_packs_store.dart';
import 'package:holyquran/data/services/manifest_signature.dart';
import 'package:holyquran/data/services/pack_file_service.dart';
import 'package:holyquran/data/services/recitation_file_store.dart';
import 'package:holyquran/domain/models/catalogue.dart';
import 'package:holyquran/domain/models/edition_map.dart';
import 'package:holyquran/domain/models/playback_plan.dart';
import 'package:holyquran/domain/models/playback_plan_builder.dart';
import 'package:holyquran/domain/models/playback_range.dart';
import 'package:holyquran/domain/models/playback_segment.dart';
import 'package:holyquran/domain/models/quran_address.dart';
import 'package:holyquran/domain/models/quran_range.dart';
import 'package:holyquran/domain/models/recitation_download.dart';
import 'package:holyquran/domain/models/recitation_target.dart';
import 'package:holyquran/utils/result.dart';

import '../../testing/fakes/fake_catalogue_repository.dart';
import '../../testing/fakes/fake_pack_integrity_repository.dart';
import '../../testing/flows/flow_audio.dart';
import '../../testing/flows/flow_downloads.dart';
import '../../testing/packs/synthetic_recitation_pack.dart';

// The path of a recitation, from the catalogue to the ear, over loopback: the
// catalogue and the signed pack are fetched and installed, the pack's index
// resolves each ayah to its address, the files are streamed or downloaded and
// checked, and the player's plan runs against an engine that plays nothing.
// The host of the audio is the pack's own `https` address, whose requests the
// test reroutes to the loopback server; every file is synthetic bytes.

const _pack = 'synthetic-recitation';
const _listed = 'synthetic-listed';
const _ayahCounts = [3, 5, 2];
const _packHost = 'example.invalid';

QuranAddress _a(int surah, int ayah) => QuranAddress('hafs', surah, ayah);

/// The loopback host: files by path, a redirect for some, and the faults a
/// test turns on.
final class _Host {
  _Host._(this._server) {
    _server.listen((request) => unawaited(_handle(request)));
  }

  static Future<_Host> start() async =>
      _Host._(await HttpServer.bind(InternetAddress.loopbackIPv4, 0));

  final HttpServer _server;
  final files = <String, Uint8List>{};
  final redirects = <String, String>{};

  /// Paths served with one byte inverted.
  final corrupt = <String>{};

  /// Paths served with their last byte left out, under the shorter length.
  final cutShort = <String>{};
  final requests = <String>[];

  int get port => _server.port;

  Uri uri(String path) =>
      Uri(scheme: 'http', host: '127.0.0.1', port: port, path: path);

  int gets(String path) => requests.where((r) => r == 'GET $path').length;

  Future<void> close() => _server.close(force: true);

  Future<void> _handle(HttpRequest request) async {
    final path = request.uri.path;
    requests.add('${request.method} $path');
    final response = request.response;
    if (redirects[path] case final location?) {
      response
        ..statusCode = HttpStatus.found
        ..headers.set(HttpHeaders.locationHeader, location);
      return response.close();
    }
    final stored = files[path];
    if (stored == null) {
      response.statusCode = HttpStatus.notFound;
      return response.close();
    }
    var body = Uint8List.fromList(stored);
    if (corrupt.contains(path)) body[body.length ~/ 2] ^= 0xFF;
    if (cutShort.contains(path)) body = body.sublist(0, body.length - 1);
    response.contentLength = body.length;
    if (request.method == 'GET') response.add(body);
    return response.close();
  }
}

/// The pack's `https` audio address, moved to the loopback server, with the
/// path kept.
Uri Function(Uri) _toLoopback(_Host host) =>
    (url) => url.host == _packHost ? host.uri(url.path) : url;

/// The plugin downloader, replaced by `dart:io` over loopback, for the
/// pack's audio addresses too.
final class _RoutedDownloads implements DownloadService {
  _RoutedDownloads(this._inner, this._route);

  final DownloadService _inner;
  final Uri Function(Uri) _route;

  @override
  Future<void> start() => _inner.start();

  @override
  Future<FileDownloadOutcome> download(
    FileOrder order,
    void Function(FileTaskUpdate update) onUpdate,
  ) => _inner.download(
    FileOrder(
      url: _route(order.url),
      path: order.path,
      wifiOnly: order.wifiOnly,
      attempt: order.attempt,
      separateAttempts: order.separateAttempts,
    ),
    onUpdate,
  );

  @override
  Future<bool> pause(FileOrder order) => _inner.pause(order);

  @override
  Future<void> resume(FileOrder order) => _inner.resume(order);

  @override
  Future<void> cancel(FileOrder order) => _inner.cancel(order);
}

/// The real redirect check, at the rerouted address.
final class _RoutedUrlCheck implements UrlCheck {
  const _RoutedUrlCheck(this._route);

  final Uri Function(Uri) _route;

  @override
  Future<Result<Uri>> checkRedirects(Uri url, UrlPolicy policy) {
    if (!policy.allows(url)) return Future.value(Failure(UrlRefused(url)));
    return const HttpUrlCheck().checkRedirects(
      _route(url),
      const UrlPolicy(scheme: 'http'),
    );
  }
}

/// The bytes a player would stream from [url], redirects followed.
Future<Uint8List> _fetch(Uri url) async {
  final client = HttpClient();
  try {
    final response = await (await client.getUrl(url)).close();
    expect(response.statusCode, HttpStatus.ok);
    return Uint8List.fromList([
      for (final chunk in await response.toList()) ...chunk,
    ]);
  } finally {
    client.close(force: true);
  }
}

final _edition = PlaybackPlanBuilder(
  edition: EditionMap(
    edition: 'synthetic',
    starts: {
      Division.page: [_a(1, 1), _a(1, 3), _a(2, 3), _a(3, 1)],
      Division.juz: [_a(1, 1)],
      Division.hizb: [_a(1, 1), _a(2, 3)],
    },
    sajdas: const {},
  ),
  ayahCounts: _ayahCounts,
  basmalaSurahs: const {},
);

void main() {
  final httpOverrides = HttpOverrides.current;
  late Directory root;
  late Directory support;
  late _Host host;
  late SyntheticRecitationPack served;
  late SimpleKeyPair key;
  late List<int> publicKey;
  late FakePackIntegrityRepository integrity;
  late RemoteCatalogueRepository catalogue;
  late LocalPackInstallRepository installer;
  late PackRecitationRepository recitations;
  late LocalRecitationDownloadRepository downloads;
  late InMemoryDownloadSettingsRepository settings;

  setUpAll(() => HttpOverrides.global = null);
  tearDownAll(() => HttpOverrides.global = httpOverrides);

  Future<Uint8List> sign(List<int> bytes) async =>
      Uint8List.fromList((await Ed25519().sign(bytes, keyPair: key)).bytes);

  String audioPath(String path) => '/synthetic/$path';

  setUp(() async {
    root = await Directory.systemTemp.createTemp('recitation_e2e');
    support = await Directory('${root.path}/support').create();
    host = await _Host.start();
    key = await Ed25519().newKeyPair();
    publicKey = (await key.extractPublicKey()).bytes;
    integrity = FakePackIntegrityRepository();
    settings = InMemoryDownloadSettingsRepository();

    served = await buildSyntheticRecitationPack(
      Directory('${root.path}/served'),
      ayahCounts: _ayahCounts,
    );
    final manifest = await File('${served.directory.path}/manifest.json')
        .readAsBytes();
    final index = await served.file.readAsBytes();
    const packPath = '/$_pack/1';
    host.files
      ..['$packPath/manifest.json'] = manifest
      ..['$packPath/manifest.json.sig'] = await sign(manifest)
      ..['$packPath/recitation.sqlite'] = index;
    // The release host redirects to its storage; so does the first hop of
    // the index, and of every audio file.
    host.redirects['$packPath/recitation.sqlite'] =
        '/storage$packPath/recitation.sqlite';
    host.files['/storage$packPath/recitation.sqlite'] = index;
    for (final file in served.files) {
      host.redirects[audioPath(file.path)] = '/cdn${audioPath(file.path)}';
      host.files['/cdn${audioPath(file.path)}'] = file.audio;
    }

    final json = syntheticCatalogueJson(base: host.uri('/').toString());
    final packs = (json['packs']! as List<Object?>)
        .cast<Map<String, Object?>>();
    packs.removeWhere((pack) => pack['kind'] != 'recitation');
    packs.firstWhere((pack) => pack['id'] == _pack)
      ..['manifest'] = {
        'url': host.uri('$packPath/manifest.json').toString(),
        'bytes': manifest.length,
        'sha256': sha256.convert(manifest).toString(),
      }
      ..['signature'] = host.uri('$packPath/manifest.json.sig').toString()
      ..['files'] = [
        {
          'name': 'recitation.sqlite',
          'url': host.uri('$packPath/recitation.sqlite').toString(),
          'bytes': index.length,
          'sha256': sha256.convert(index).toString(),
        },
      ];
    final catalogueBytes = utf8.encode(jsonEncode(json));
    host.files['/catalogue.json'] = Uint8List.fromList(catalogueBytes);
    host.files['/catalogue.json.sig'] = await sign(catalogueBytes);

    final verifier = Ed25519ManifestVerifier([publicKey]);
    const http = UrlPolicy(scheme: 'http');
    catalogue = RemoteCatalogueRepository(
      address: host.uri('/catalogue.json'),
      service: const CatalogueService(),
      openStore: () async => CatalogueStore('${support.path}/catalogue'),
      verifier: verifier,
      policy: http,
      acceptUnchecked: false,
    );
    final route = _toLoopback(host);
    final transport = _RoutedDownloads(
      LoopbackDownloads(() async => support.path),
      route,
    );
    installer = LocalPackInstallRepository(
      openStore: () async => InstalledPacksStore(support),
      downloads: transport,
      urlCheck: const HttpUrlCheck(),
      connectivity: const UnmeteredNetwork(),
      freeSpace: const RoomyDisk(),
      files: const PackFileService(),
      verifier: LocalPackRepository(
        files: const PackFileService(),
        signatures: verifier,
      ),
      policy: http,
      acceptUnchecked: false,
    );
    final audio = '${support.path}/${RecitationFileStore.directoryName}';
    recitations = PackRecitationRepository(
      catalogue: () => catalogue.catalogue,
      installed: () => installer.installed,
      changes: catalogue,
      verify: LocalPackRepository(
        files: const PackFileService(),
        signatures: verifier,
      ).verify,
      integrityOf: integrity.stateOf,
      report: (pack, state, version) =>
          integrity.report(pack, state, version: version),
      files: const PackFileService(),
      audioDirectory: () async => audio,
    );
    downloads = LocalRecitationDownloadRepository(
      contents: recitations.contents,
      downloads: transport,
      urlCheck: _RoutedUrlCheck(route),
      connectivity: const UnmeteredNetwork(),
      freeSpace: const RoomyDisk(),
      store: RecitationFileStore(audioDirectory: () async => audio),
      policy: UrlPolicy.httpsOnly,
      wifiOnly: false,
    );
  });

  tearDown(() async {
    downloads.dispose();
    installer.dispose();
    catalogue.dispose();
    integrity.dispose();
    await host.close();
    await root.delete(recursive: true);
  });

  T ok<T>(Result<T> result) => switch (result) {
    Ok(:final value) => value,
    Failure(:final error) => fail('$error'),
  };

  /// Fetches the catalogue and installs the recitation's pack.
  Future<void> installPack() async {
    ok(await catalogue.refresh());
    ok(await installer.start());
    final entry = catalogue.catalogue!.pack(_pack)!;
    ok(await installer.install(entry.installRequest(wifiOnly: false)));
  }

  Future<RecitationTarget> wholeAt(int quality) async => RecitationTarget(
    ok(await recitations.contents(_listed)),
    quality,
    const WholeRecitation(),
  );

  group('the catalogue', () {
    test('is accepted and lists only the recitation with its rights', () async {
      final accepted = ok(await catalogue.refresh());
      expect([for (final r in accepted.listedRecitations) r.id], [_listed]);
      expect(accepted.listedRecitations.single.qualities, [64, 128]);
      expect(
        accepted.recitations.map((r) => r.id),
        contains('synthetic-rights-pending'),
      );
      expect(
        accepted.offeredPacks.map((p) => p.id),
        [_pack],
        reason: 'the pack of a recitation with no complete rights is withheld',
      );
    });

    test('is refused when its signature is not the key\'s', () async {
      host.files['/catalogue.json.sig'] = Uint8List(64);
      expect(
        await catalogue.refresh(),
        isA<Failure<Object?>>().having(
          (f) => f.error,
          'error',
          isA<CatalogueSignatureRejected>(),
        ),
      );
    });
  });

  group('the pack', () {
    test('is fetched through a redirect, verified and installed', () async {
      await installPack();
      final installed = installer.installed.single;
      expect(installed.id, _pack);
      expect(
        await LocalPackRepository(
          files: const PackFileService(),
          signatures: Ed25519ManifestVerifier([publicKey]),
        ).verify(installed.directory),
        isA<Ok<Object?>>(),
      );
      expect(host.gets('/$_pack/1/recitation.sqlite'), 1);
      expect(host.gets('/storage/$_pack/1/recitation.sqlite'), 1);
      expect(host.requests, contains('HEAD /$_pack/1/recitation.sqlite'));
      expect(
        host.requests,
        contains('HEAD /storage/$_pack/1/recitation.sqlite'),
      );
    });

    test('is refused when its manifest signature is wrong', () async {
      host.files['/$_pack/1/manifest.json.sig'] = Uint8List(64);
      ok(await catalogue.refresh());
      ok(await installer.start());
      final entry = catalogue.catalogue!.pack(_pack)!;
      expect(
        await installer.install(entry.installRequest(wifiOnly: false)),
        isA<Failure<Object?>>(),
      );
      expect(installer.installed, isEmpty);
    });

    test('is served only when installed', () async {
      ok(await catalogue.refresh());
      expect(
        await recitations.ayahFile(_listed, _a(1, 1), qualityKbps: 128),
        isA<Failure<Object?>>().having(
          (f) => f.error,
          'error',
          isA<RecitationPackNotInstalled>(),
        ),
      );
    });
  });

  group('the locator', () {
    test('resolves every ayah to base URL and path, with size and hash, at '
        'the quality chosen from the catalogue\'s qualities', () async {
      await installPack();
      final locate = recitationLocator(
        recitations: recitations,
        settings: settings,
      );
      final recitation = recitations.recitations.single.recitation;
      for (final (index, count) in _ayahCounts.indexed) {
        for (var ayah = 1; ayah <= count; ayah++) {
          final address = _a(index + 1, ayah);
          for (final quality in [64, 128]) {
            final audio = ok(
              await recitations.ayahFile(
                _listed,
                address,
                qualityKbps: quality,
              ),
            );
            final row = served.files.singleWhere(
              (f) =>
                  f.qualityKbps == quality &&
                  f.surah == address.surah &&
                  f.ayah == address.ayah &&
                  f.part == 'ayah',
            );
            expect(audio.local, isFalse);
            expect(audio.uri, Uri.parse('${served.baseUrl}${row.path}'));
            expect(audio.file.bytes, row.bytes);
            expect(audio.file.sha256, row.sha256);
            if (quality == 128 && address == _a(2, 1)) {
              // A check of the fixture: the served bytes are the pack's.
              final served128 = await _fetch(_toLoopback(host)(audio.uri));
              expect(served128.length, row.bytes);
              expect(sha256.convert(served128).toString(), row.sha256);
            }
          }
          final chosenSettings = InMemoryDownloadSettingsRepository(
            qualities: {_listed: 64},
          );
          final chosen = await recitationLocator(
            recitations: recitations,
            settings: chosenSettings,
          )(recitation, AyahFile(address));
          expect(chosen!.streamed, isTrue);
          expect(chosen.uri.path, endsWith('64/ayah-${index + 1}-$ayah.mp3'));
          // The default is the highest quality offered.
          final highest = await locate(recitation, AyahFile(address));
          expect(highest!.uri.path, contains('/128/'));
        }
      }
    });

    test(
      'takes the highest quality when the chosen one is not offered',
      () async {
        await installPack();
        settings = InMemoryDownloadSettingsRepository(
          qualities: {_listed: 192},
        );
        final found = await recitationLocator(
          recitations: recitations,
          settings: settings,
        )(recitations.recitations.single.recitation, AyahFile(_a(1, 1)));
        expect(found!.uri.path, contains('/128/'));
      },
    );

    test('finds no file for an address the pack lacks', () async {
      await installPack();
      expect(
        await recitations.ayahFile(_listed, _a(4, 1), qualityKbps: 128),
        isA<Failure<Object?>>().having(
          (f) => f.error,
          'error',
          isA<RecitationFileNotInPack>(),
        ),
      );
    });
  });

  group('a fresh install', () {
    test('plays an ayah: the pack is installed as the ayah is first located, '
        'and the ayah is streamed from the pack\'s https address', () async {
      // What the app's start does: the catalogue is fetched and the
      // installer started, neither waited for; nothing else is done.
      unawaited(catalogue.refresh());
      unawaited(installer.start());
      await pumpEventQueue();
      final chosen = LocalChosenRecitationRepository(
        recitations: recitations,
        catalogue: catalogue,
        installs: installer,
        settings: settings,
      );
      if (chosen.current == null) {
        final listed = Completer<void>();
        void check() {
          if (chosen.current != null && !listed.isCompleted) listed.complete();
        }

        chosen.addListener(check);
        try {
          await listed.future.timeout(
            const Duration(seconds: 5),
            onTimeout: () => fail('the chosen recitation was never listed'),
          );
        } finally {
          chosen.removeListener(check);
        }
      }
      expect(installer.installed, isEmpty);

      final found = await recitationLocator(
        recitations: recitations,
        settings: settings,
        prepare: chosen.prepare,
      )(chosen.current!.recitation, AyahFile(_a(2, 1)));

      final row = served.files.singleWhere(
        (f) =>
            f.qualityKbps == 128 &&
            f.surah == 2 &&
            f.ayah == 1 &&
            f.part == 'ayah',
      );
      expect(installer.installed.single.id, _pack);
      expect(found?.streamed, isTrue);
      expect(found?.uri.scheme, 'https');
      expect(found?.uri, Uri.parse('${served.baseUrl}${row.path}'));
    });
  });

  group('the download', () {
    test('writes every file with its size and SHA-256, after a redirect, '
        'and the locator then serves it from the device', () async {
      await installPack();
      final target = await wholeAt(128);
      ok(await downloads.download(target));
      final root = '${support.path}/${RecitationFileStore.directoryName}';
      for (final file in target.files) {
        final bytes = await File(
          RecitationFileStore.finalPath(root, _pack, file),
        ).readAsBytes();
        expect(bytes.length, file.bytes);
        expect(sha256.convert(bytes).toString(), file.sha256);
      }
      expect(target.files, isNotEmpty);
      expect(
        host.requests.where((r) => r.startsWith('GET /cdn/')).length,
        target.files.length,
      );
      // The host is asked once per job, through the redirect hop.
      final heads = host.requests.where((r) => r.startsWith('HEAD ')).toList();
      expect(heads.where((r) => r.startsWith('HEAD /synthetic/')).length, 1);
      expect(
        heads.where((r) => r.startsWith('HEAD /cdn/synthetic/')).length,
        1,
      );
      final audio = ok(
        await recitations.ayahFile(_listed, _a(2, 3), qualityKbps: 128),
      );
      expect(audio.local, isTrue);
      expect(audio.uri.scheme, 'file');
      expect(
        await Directory('$root/$_pack/staging').exists()
            ? await Directory('$root/$_pack/staging').list().isEmpty
            : true,
        isTrue,
        reason: 'nothing is left in staging',
      );
    });

    test('refuses a file whose bytes differ, reports it and never serves '
        'it', () async {
      await installPack();
      final target = await wholeAt(128);
      final bad = target.files.firstWhere((f) => f.surah == 2 && f.ayah == 2);
      host.corrupt.add('/cdn${audioPath(bad.path)}');
      final result = await downloads.download(target);
      expect(
        result,
        isA<Failure<Object?>>().having(
          (f) => f.error,
          'error',
          isA<RecitationFileRejected>().having((e) => e.path, 'path', bad.path),
        ),
      );
      final root = '${support.path}/${RecitationFileStore.directoryName}';
      expect(
        await File(RecitationFileStore.finalPath(root, _pack, bad)).exists(),
        isFalse,
      );
      final audio = ok(
        await recitations.ayahFile(_listed, _a(2, 2), qualityKbps: 128),
      );
      expect(audio.local, isFalse, reason: 'it is streamed, not local');
    });

    test('refuses a file that arrives short', () async {
      await installPack();
      final target = await wholeAt(64);
      final bad = target.files.first;
      host.cutShort.add('/cdn${audioPath(bad.path)}');
      expect(
        await downloads.download(target),
        isA<Failure<Object?>>().having(
          (f) => f.error,
          'error',
          isA<RecitationFileRejected>().having((e) => e.path, 'path', bad.path),
        ),
      );
      final root = '${support.path}/${RecitationFileStore.directoryName}';
      expect(
        await File(RecitationFileStore.finalPath(root, _pack, bad)).exists(),
        isFalse,
      );
    });

    test(
      'refuses a redirect to another scheme, and walks an allowed one',
      () async {
        host.files['/ok'] = Uint8List(1);
        host.redirects['/hop'] = '/ok';
        host.redirects['/away'] = 'https://$_packHost/ayah.mp3';
        const policy = UrlPolicy(scheme: 'http');
        expect(
          await const HttpUrlCheck().checkRedirects(host.uri('/hop'), policy),
          isA<Ok<Uri>>().having((r) => r.value.path, 'path', '/ok'),
        );
        expect(
          await const HttpUrlCheck().checkRedirects(host.uri('/away'), policy),
          isA<Failure<Uri>>().having(
            (f) => f.error,
            'error',
            isA<UrlRefused>().having((e) => e.url.scheme, 'scheme', 'https'),
          ),
        );
        expect(
          host.requests,
          containsAll(['HEAD /hop', 'HEAD /ok', 'HEAD /away']),
        );
      },
    );

    test('goes on from what is whole: a second run fetches only what is '
        'missing', () async {
      await installPack();
      final target = await wholeAt(128);
      final bad = target.files.firstWhere((f) => f.surah == 3 && f.ayah == 1);
      host.corrupt.add('/cdn${audioPath(bad.path)}');
      expect(await downloads.download(target), isA<Failure<Object?>>());
      host.corrupt.clear();
      final wholeBefore = await downloads.present(target.contents, 128);
      expect(wholeBefore, isNot(contains(bad.path)));
      final before = host.requests.length;
      ok(await downloads.download(target));
      final fetched = host.requests
          .skip(before)
          .where((r) => r.startsWith('GET /cdn/'))
          .toSet();
      expect(fetched, {
        for (final file in target.files)
          if (!wholeBefore.contains(file.path))
            'GET /cdn${audioPath(file.path)}',
      });
      expect(fetched, contains('GET /cdn${audioPath(bad.path)}'));
      expect(
        fetched.length,
        lessThan(target.files.length),
        reason: 'what was whole is not fetched again',
      );
      final present = await downloads.present(target.contents, 128);
      expect(present, {for (final f in target.files) f.path});
    });
  });

  group('the engine', () {
    Future<(EnginePlayerRepository, RecordingEngine, List<QuranAddress>)>
    player() async {
      final engine = RecordingEngine();
      final repository = EnginePlayerRepository(
        engine: engine,
        locate: recitationLocator(recitations: recitations, settings: settings),
        surahName: (surah) async => null,
      );
      final ayat = <QuranAddress>[];
      repository.addListener(() {
        final ayah = repository.state.ayah;
        if (ayah != null && (ayat.isEmpty || ayat.last != ayah)) {
          ayat.add(ayah);
        }
      });
      addTearDown(() async {
        repository.dispose();
        await engine.dispose();
      });
      return (repository, engine, ayat);
    }

    PlaybackPlan planOver(QuranAddress from, QuranAddress to) {
      final recitation = recitations.recitations.single.recitation;
      return switch (_edition.build(
        recitation,
        AyahSpan(QuranRange(from, to)),
      )) {
        PlanReady(:final plan) => plan,
        PlanRefused(:final reason) => fail('refused: $reason'),
      };
    }

    /// Ends each track once the player has set the one after it, and returns
    /// when the last ayah is shown. The player looks files up on the disk, so
    /// no count of event turns says when it is ready: each step waits for
    /// what it needs.
    Future<void> playThrough(
      RecordingEngine engine,
      List<QuranAddress> ayat,
      int tracks,
    ) async {
      Future<void> until(bool Function() done) async {
        final clock = Stopwatch()..start();
        while (!done()) {
          if (clock.elapsed > const Duration(seconds: 5)) {
            fail('player never set the next track');
          }
          await Future<void>.delayed(Duration.zero);
        }
      }

      for (var i = 1; i < tracks; i++) {
        await until(() => engine.hasNext);
        engine.finish();
      }
      await until(() => ayat.length == tracks);
    }

    test('plays the downloaded files, by their hashes, and emits the same '
        'ayat', () async {
      await installPack();
      ok(await downloads.download(await wholeAt(128)));
      final (repository, engine, ayat) = await player();
      final plan = [_a(2, 4), _a(2, 5), _a(3, 1), _a(3, 2)];
      await repository.play(planOver(plan.first, plan.last));
      await playThrough(engine, ayat, plan.length);
      expect(ayat, plan);
      expect(engine.heard, [
        for (final address in plan)
          '${ok(await recitations.ayahFile(_listed, address, qualityKbps: 128)).file.sha256}.mp3',
      ]);
    });

    test('emits the ayat of the plan in order, streamed from the pack\'s '
        'address', () async {
      await installPack();
      final (repository, engine, ayat) = await player();
      await repository.play(planOver(_a(1, 2), _a(2, 2)));
      await playThrough(engine, ayat, 4);
      expect(ayat, [_a(1, 2), _a(1, 3), _a(2, 1), _a(2, 2)]);
      expect(engine.heard, [
        'ayah-1-2.mp3',
        'ayah-1-3.mp3',
        'ayah-2-1.mp3',
        'ayah-2-2.mp3',
      ]);
    });
  });
}
