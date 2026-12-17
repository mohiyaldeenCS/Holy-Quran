import 'dart:async';
import 'dart:io';

import 'package:fake_async/fake_async.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/data/models/pack_manifest_json.dart';
import 'package:holyquran/data/repositories/local_pack_repository.dart';
import 'package:holyquran/data/repositories/mushaf_page_repository.dart';
import 'package:holyquran/data/repositories/pack_integrity_repository.dart'
    show PackCheck;
import 'package:holyquran/data/services/manifest_signature.dart';
import 'package:holyquran/data/services/pack_file_service.dart';
import 'package:holyquran/domain/models/ayah_span.dart';
import 'package:holyquran/domain/models/installed_pack.dart';
import 'package:holyquran/domain/models/pack_failure.dart';
import 'package:holyquran/domain/models/pack_integrity.dart';
import 'package:holyquran/domain/models/pack_manifest.dart';
import 'package:holyquran/domain/models/pages_failure.dart';
import 'package:holyquran/domain/models/quran_address.dart';
import 'package:holyquran/domain/models/verified_pack.dart';
import 'package:holyquran/utils/result.dart';
import 'package:sqlite3/sqlite3.dart';

import '../../../testing/fakes/fake_pack_integrity_repository.dart';
import '../../../testing/open_files.dart';
import '../../../testing/packs/hqpath_encoder.dart';
import '../../../testing/packs/synthetic_flat_page.dart';
import '../../../testing/packs/synthetic_pages_manifest.dart';
import '../../../testing/packs/synthetic_pages_pack.dart';

// MushafPageRepository over synthetic pages packs: no real page data.

Future<InstalledPack> _installed(SyntheticPagesPack pack) async {
  final manifest = switch (parsePackManifest(
    await pack.manifestFile.readAsBytes(),
    pack: pack.directory.path,
  )) {
    Ok(:final value) => value,
    Failure(:final error) => throw error,
  };
  return InstalledPack(
    manifest: manifest,
    directory: pack.directory.path,
    previousVersion: null,
  );
}

T _ok<T>(Result<T> result) => switch (result) {
  Ok(:final value) => value,
  Failure(:final error) => fail('$error'),
};

E _failure<E extends Exception>(Result<Object?> result) => switch (result) {
  Failure(:final error) when error is E => error,
  _ => fail('not a ${E.toString()}: $result'),
};

/// A [PackFileService] whose hash comes from [_hash], counting the asks.
final class _FakeFiles implements PackFileService {
  _FakeFiles(this._hash);

  final Future<String?> Function() _hash;
  var hashed = 0;

  @override
  Future<String?> sha256Of(String path) {
    hashed++;
    return _hash();
  }

  @override
  Future<Uint8List?> readIfExists(String path) => throw UnimplementedError();

  @override
  Future<int?> sizeOf(String path) => throw UnimplementedError();
}

/// The real hash, but it holds the file open until [release] completes, as
/// the real hash holds it while it streams.
final class _HoldingFiles implements PackFileService {
  final opened = Completer<void>();
  final release = Completer<void>();

  @override
  Future<String?> sha256Of(String path) async {
    final held = await File(path).open();
    try {
      opened.complete();
      await release.future;
      return await const PackFileService().sha256Of(path);
    } finally {
      await held.close();
    }
  }

  @override
  Future<Uint8List?> readIfExists(String path) => throw UnimplementedError();

  @override
  Future<int?> sizeOf(String path) => throw UnimplementedError();
}

const _realFiles = LocalPackRepository(
  files: PackFileService(),
  signatures: SignatureNotConfigured(),
);

void main() {
  late Directory root;
  late SyntheticPagesPack pack;
  late FakePackIntegrityRepository integrity;
  late ChangeNotifier changes;
  var installed = <InstalledPack>[];
  var texts = <PackManifest>[];
  var repositories = <PackMushafPageRepository>[];
  var builds = 0;

  setUpAll(() async {
    root = await Directory.systemTemp.createTemp('mushaf_page_repository');
    pack = await buildSyntheticPagesPack(root);
  });
  tearDownAll(() => deleteExpectingNoOpenFiles(root));

  setUp(() async {
    integrity = FakePackIntegrityRepository();
    changes = ChangeNotifier();
    installed = [await _installed(pack)];
    texts = [syntheticBoundTextManifest()];
    repositories = [];
  });

  tearDown(() async {
    for (final repository in repositories) {
      await repository.close();
    }
    changes.dispose();
    integrity.dispose();
  });

  PackMushafPageRepository create({
    PackCheck? verifySizes,
    PackFileService files = const PackFileService(),
  }) {
    final repository = PackMushafPageRepository(
      installed: () => installed,
      textPacks: () => texts,
      changes: changes,
      verifySizes: verifySizes ?? _realFiles.verifySizes,
      files: files,
      integrityOf: integrity.stateOf,
      report: (id, state, version) =>
          integrity.report(id, state, version: version),
    );
    repositories.add(repository);
    return repository;
  }

  /// A pack built with [editPart], installed as the only one.
  Future<PackMushafPageRepository> withChanged({
    void Function(int number, Database db)? editPart,
    int userVersion = 5,
  }) async {
    final built = await buildSyntheticPagesPack(
      root,
      version: 50 + builds++,
      userVersion: userVersion,
      editPart: editPart == null ? null : (n, db) => editPart(n, db),
    );
    installed = [await _installed(built)];
    return create();
  }

  List<int> codesOf(int page) => [
    for (final op in syntheticFlatPage(page % 4)) hqpathCodes[op.op]!,
  ];

  group('layout', () {
    test('is the manifest\'s geometry and parts', () async {
      final layout = _ok(await create().layout());

      expect(layout.parts, hasLength(30));
      expect((layout.pageWidth, layout.pageHeight), (382677, 547086));
    });

    test('says no pages pack is installed', () async {
      installed = [];

      expect(
        _failure<PagesPackNotInstalled>(await create().layout()),
        isA<PagesPackNotInstalled>(),
      );
    });

    test('says a pack bound to other text is not offered', () async {
      texts = [syntheticBoundTextManifest(seed: 'other')];

      expect(
        _failure<PagesPackNotBound>(await create().layout()),
        isA<PagesPackNotBound>(),
      );
      expect(integrity.reports, isEmpty);
    });

    test('is not offered when no text pack is in use', () async {
      texts = [];

      expect(
        _failure<PagesPackNotBound>(await create().layout()),
        isA<PagesPackNotBound>(),
      );
    });

    test('passes on the listeners of the installed packs', () {
      var heard = 0;
      final repository = create()..addListener(() => heard++);
      changes.notifyListeners();
      repository.removeListener(() {});

      expect(heard, 1);
    });
  });

  group('drawing', () {
    test('decodes the pages of every part to what was encoded', () async {
      final repository = create();

      for (final page in [1, 21, 22, 41, 42, 300, 581, 582, 604]) {
        final drawing = _ok(await repository.drawing(page));

        expect(drawing.page, page, reason: '$page');
        expect(drawing.operators, codesOf(page), reason: '$page');
        expect(drawing.fills, hasLength(drawing.operators.length));
      }
    });

    test('reports the pack sound on its first read, once', () async {
      final repository = create();

      _ok(await repository.drawing(1));
      _ok(await repository.drawing(2));
      _ok(await repository.drawing(30));

      expect(
        [for (final r in integrity.reports) (r.pack, r.state.runtimeType)],
        [(pagesPackId, IntegrityOk)],
      );
      expect(integrity.reports.single.version, 1);
    });

    test('refuses a page outside 1 to 604', () async {
      final repository = create();

      expect(_failure<PageOutOfRange>(await repository.drawing(0)).page, 0);
      expect(_failure<PageOutOfRange>(await repository.drawing(605)).page, 605);
    });

    test('says no pages pack is installed', () async {
      installed = [];

      expect(
        await create().drawing(1),
        isA<Failure<Object?>>().having(
          (f) => f.error,
          'error',
          isA<PagesPackNotInstalled>(),
        ),
      );
    });

    test('reads again from the pack installed after a change', () async {
      final repository = create();
      _ok(await repository.drawing(1));
      final other = await buildSyntheticPagesPack(root, version: 40);
      installed = [await _installed(other)];

      final drawing = _ok(await repository.drawing(1));

      expect(drawing.operators, codesOf(1));
      expect(integrity.reports.length, 1);
      expect(installed.single.directory, isNot(pack.directory.path));
    });
  });

  group('a part whose file hash differs from the manifest', () {
    late File file;
    late Uint8List original;

    setUp(() async {
      file = pack.part(5);
      original = await file.readAsBytes();
      final flipped = Uint8List.fromList(original)..[original.length - 1] ^= 1;
      await file.writeAsBytes(flipped);
    });
    tearDown(() => file.writeAsBytes(original));

    test('draws no page, and the other parts still draw', () async {
      final repository = create();

      final failure = _failure<FileHashMismatch>(await repository.drawing(82));

      expect(failure.file, 'pages-05.sqlite');
      _ok(await repository.drawing(81));
      _ok(await repository.drawing(102));
      _failure<FileHashMismatch>(await repository.spans(101));
    });

    test('is reported failed, once, and does not stop the others', () async {
      final repository = create();

      _failure<FileHashMismatch>(await repository.drawing(82));
      _failure<FileHashMismatch>(await repository.drawing(90));
      _ok(await repository.drawing(1));

      expect(
        [for (final r in integrity.reports) r.state.runtimeType],
        [IntegrityFailed],
      );
      expect(integrity.stateOf(pagesPackId), isA<IntegrityFailed>());
    });
  });

  group('a part that fails its checks', () {
    test('of another user_version is refused', () async {
      final repository = await withChanged(userVersion: 4);

      expect(
        _failure<UnsupportedPackFormat>(await repository.drawing(1))
            .formatVersion,
        4,
      );
      expect(integrity.stateOf(pagesPackId), isA<IntegrityFailed>());
    });

    test('with rows that break the format draws nothing', () async {
      final repository = await withChanged(
        editPart: (n, db) {
          if (n == 3) db.execute('UPDATE ayah_mark SET line = line - 1');
        },
      );

      final failure = _failure<PackInconsistent>(await repository.drawing(42));

      expect(failure.reason, contains('mark'));
      _ok(await repository.drawing(1));
      _ok(await repository.drawing(62));
    });

    test('whose shared table is not an xz container is refused', () async {
      final repository = await withChanged(
        editPart: (n, db) {
          if (n == 1) db.execute("UPDATE part SET shared = x'00'");
        },
      );

      _failure<PackInconsistent>(await repository.drawing(1));
      _ok(await repository.drawing(22));
    });
  });

  group('a page that fails to decode', () {
    test('fails its whole part for the session, not the others', () async {
      final repository = await withChanged(
        editPart: (n, db) {
          if (n == 2) {
            db.execute("UPDATE page SET drawing = x'00' WHERE number = 30");
          }
        },
      );

      _ok(await repository.drawing(22));
      final failure = _failure<PackInconsistent>(await repository.drawing(30));
      expect(integrity.stateOf(pagesPackId), isA<IntegrityFailed>());

      expect(
        _failure<PackInconsistent>(await repository.drawing(22)).reason,
        failure.reason,
      );
      _failure<PackInconsistent>(await repository.spans(41));
      _ok(await repository.drawing(42));
      _ok(await repository.drawing(21));
    });
  });

  group('the pack directory', () {
    test('with a part of the wrong size is unusable', () async {
      final built = await buildSyntheticPagesPack(root, version: 30);
      await built.part(7).writeAsBytes([1, 2, 3]);
      installed = [await _installed(built)];
      final repository = create();

      _failure<FileHashMismatch>(await repository.layout());
      _failure<FileHashMismatch>(await repository.drawing(1));
      expect(
        [for (final r in integrity.reports) r.state.runtimeType],
        [IntegrityFailed],
      );
    });

    test('whose manifest sits in another place is unusable', () async {
      final built = await buildSyntheticPagesPack(root, version: 31);
      final moved = await Directory('${root.path}/elsewhere/9')
          .create(recursive: true);
      for (final file in built.directory.listSync().whereType<File>()) {
        await file.copy('${moved.path}/${file.uri.pathSegments.last}');
      }
      installed = [
        InstalledPack(
          manifest: (await _installed(built)).manifest,
          directory: moved.path,
          previousVersion: null,
        ),
      ];

      _failure<ManifestUnreadable>(await create().layout());
    });
  });

  group('spans', () {
    test('are the two ayat of a page as the rules draw them', () async {
      final spans = _ok(await create().spans(30));
      final shared = syntheticPagesSharedLine(30);

      expect(
        [for (final s in spans) s.address.toString()],
        ['hafs:3:19', 'hafs:3:20'],
      );
      final first = spans[0].boxes;
      expect(first, hasLength(shared));
      expect(first.last.left, syntheticPagesFirstMark.left);
      expect(first.last.right, syntheticPagesLineRight);
      expect(first.first.left, syntheticPagesLineLeft);
      final second = spans[1].boxes;
      expect(second, hasLength(15 - shared + 1));
      expect(second.first.right, syntheticPagesFirstMark.left);
      expect(second.first.left, syntheticPagesLineLeft);
      expect(second.last.left, syntheticPagesSecondMark.left);
      final (top, bottom) = syntheticPagesLineSpan(shared);
      expect((first.last.top, first.last.bottom), (top, bottom));
    });

    test('use the page\'s own line count on the first pages', () async {
      final spans = _ok(await create().spans(1));

      expect(spans[0].boxes, hasLength(syntheticPagesSharedLine(1)));
      expect(spans[1].boxes.last.bottom, syntheticPagesLineSpan(8).$2);
    });

    test('find the ayah at a point', () async {
      final spans = _ok(await create().spans(30));
      final (top, bottom) = syntheticPagesLineSpan(1);
      const x = (syntheticPagesLineLeft + syntheticPagesLineRight) ~/ 2;
      final y = (top + bottom) ~/ 2;

      expect(
        [
          for (final span in spans)
            if (span.contains(x, y)) span.address.ayah,
        ],
        [19],
      );
    });

    test('of a page outside the pack are refused', () async {
      _failure<PageOutOfRange>(await create().spans(605));
    });

    test('with a line that has no box fail the part', () async {
      final repository = await withChanged(
        editPart: (n, db) {
          if (n == 2) {
            db.execute('DELETE FROM line WHERE page = 30 AND line = 3');
          }
        },
      );

      final failure = _failure<PackInconsistent>(await repository.spans(30));

      expect(failure.reason, contains('no box for line 3'));
      _failure<PackInconsistent>(await repository.drawing(22));
      _ok(await repository.drawing(42));
    });
  });

  group('pageOf', () {
    test('finds the page of every ayah of the pack', () async {
      final repository = create();

      for (var page = 1; page <= 604; page++) {
        for (final ayah in syntheticPagesAyat(page)) {
          final address = QuranAddress('hafs', ayah.surah, ayah.ayah);
          expect(
            _ok(await repository.pageOf(address)),
            page,
            reason: '$address',
          );
        }
      }
    });

    test('ignores the word of an address', () async {
      final address = QuranAddress('hafs', 3, 19, 4);

      expect(_ok(await create().pageOf(address)), 30);
    });

    test('has none for an ayah the pack does not hold', () async {
      final repository = create();

      for (final address in [
        QuranAddress('hafs', 4, 21),
        QuranAddress('hafs', 99, 1),
        QuranAddress('hafs', 1, 999),
        QuranAddress('hafs', 61, 21),
      ]) {
        expect(
          _failure<AddressNotInPack>(await repository.pageOf(address)).address,
          address,
        );
      }
    });

    test('has none for another riwaya', () async {
      _failure<AddressNotInPack>(
        await create().pageOf(QuranAddress('warsh', 1, 1)),
      );
    });

    test('says why when no pack serves', () async {
      installed = [];

      _failure<PagesPackNotInstalled>(
        await create().pageOf(QuranAddress('hafs', 1, 1)),
      );
    });

    test('looks through the other parts when one is unsound', () async {
      final repository = await withChanged(
        editPart: (n, db) {
          if (n == 15) db.execute('UPDATE part SET number = 3');
        },
      );

      expect(_ok(await repository.pageOf(QuranAddress('hafs', 1, 1))), 1);
      expect(_ok(await repository.pageOf(QuranAddress('hafs', 29, 1))), 281);
      expect(_ok(await repository.pageOf(QuranAddress('hafs', 61, 7))), 604);
      _failure<PackInconsistent>(
        await repository.pageOf(QuranAddress('hafs', 29, 3)),
      );
    });

    test('fails for an ayah that only an unsound part could hold', () async {
      final repository = await withChanged(
        editPart: (n, db) {
          if (n == 15) db.execute('UPDATE part SET number = 3');
        },
      );

      _failure<PackInconsistent>(
        await repository.pageOf(QuranAddress('hafs', 99, 1)),
      );
    });
  });

  group('a pack installed again in the same directory', () {
    test('is checked afresh, as a part that failed is not kept', () async {
      final file = pack.part(8);
      final original = await file.readAsBytes();
      await file.writeAsBytes(Uint8List.fromList(original)..[200] ^= 1);
      final repository = create();
      _failure<FileHashMismatch>(await repository.drawing(142));

      await file.writeAsBytes(original);
      installed = [];
      changes.notifyListeners();
      installed = [await _installed(pack)];

      expect(_ok(await repository.drawing(142)).operators, codesOf(142));
    });
  });

  group('close', () {
    test('closes the parts, and the repository can be left', () async {
      final repository = create();
      _ok(await repository.drawing(1));

      await repository.close();
      await repository.close();
    });

    group('while a part is opening', () {
      // The reader still holds the pack it was handed before close(), so a
      // part asked for afterwards must not open a file nobody will close.
      late Result<VerifiedPack> sizes;
      late String hash;

      setUp(() async {
        sizes = await _realFiles.verifySizes(pack.directory.path);
        hash = installed.single.manifest.pagesLayout.parts.first.sha256;
      });

      PackMushafPageRepository repositoryWith(
        _FakeFiles files, {
        PackCheck? verifySizes,
      }) => create(
        verifySizes: verifySizes ?? (_) => Future.value(sizes),
        files: files,
      );

      void expectReportedNothing() => expect(integrity.reports, isEmpty);

      test('fails a read that asks for a part after close', () async {
        final gate = Completer<Result<VerifiedPack>>();
        final files = _FakeFiles(() async => hash);
        final repository = repositoryWith(
          files,
          verifySizes: (_) => gate.future,
        );
        final read = repository.drawing(1);

        await repository.close();
        gate.complete(sizes);

        _failure<PackInconsistent>(await read);
        expect(files.hashed, 0, reason: 'a closed pack hashes no file');
        expectReportedNothing();
        expectNoOpenFilesUnder(root);
      });

      test('opens nothing when close comes while it is hashed', () async {
        final hashing = Completer<String?>();
        final files = _FakeFiles(() => hashing.future);
        final repository = repositoryWith(files);
        final read = repository.drawing(1);
        await pumpEventQueue();
        expect(files.hashed, 1);

        final closing = repository.close();
        hashing.complete(hash);
        await closing;

        _failure<PackInconsistent>(await read);
        expectReportedNothing();
        expectNoOpenFilesUnder(root);
      });

      test(
        'waits for a part still being hashed to let go of its file',
        () async {
          final files = _HoldingFiles();
          final repository = create(
            verifySizes: (_) => Future.value(sizes),
            files: files,
          );
          final read = repository.drawing(1);
          await files.opened.future;
          if (Platform.isLinux) {
            expect(
              () => expectNoOpenFilesUnder(pack.directory),
              throwsA(isA<TestFailure>()),
              reason: 'the part is held open while it is hashed',
            );
          }

          final closing = repository.close();
          files.release.complete();
          await closing;

          expectNoOpenFilesUnder(pack.directory);
          _failure<PackInconsistent>(await read);
          expectReportedNothing();
        },
      );

      test('does not serve or report a part opened across close', () async {
        final hashing = Completer<String?>();
        final files = _FakeFiles(() => hashing.future);
        final repository = repositoryWith(files);
        final read = repository.drawing(1);
        await pumpEventQueue();

        // The open goes on into the isolate that decodes the shared table.
        hashing.complete(hash);
        await Future<void>.microtask(() {});
        if (Platform.isLinux) {
          expect(
            () => expectNoOpenFilesUnder(root),
            throwsA(isA<TestFailure>()),
            reason: 'the part is open while its table is decoded',
          );
        }
        await repository.close();

        _failure<PackInconsistent>(await read);
        expectReportedNothing();
        expectNoOpenFilesUnder(root);
      });

      // Isolate.run never answers inside fakeAsync, so these hold a part
      // exactly where the open is waiting for the isolate.
      test('closes a part waiting for its table to be decoded', () async {
        final files = _FakeFiles(() async => hash);
        final repository = repositoryWith(files);

        fakeAsync((async) {
          unawaited(repository.drawing(1));
          async.flushMicrotasks();
          expect(files.hashed, 1);

          unawaited(repository.close());
          async.flushMicrotasks();

          expectNoOpenFilesUnder(root);
        });
      });

      test('does not open a part whose hash returns after close', () async {
        fakeAsync((async) {
          // Made inside, so that completing it is a microtask of this zone.
          final hashing = Completer<String?>();
          final files = _FakeFiles(() => hashing.future);
          final repository = repositoryWith(files);
          unawaited(repository.drawing(1));
          async.flushMicrotasks();
          expect(files.hashed, 1);

          var closed = false;
          unawaited(repository.close().then((_) => closed = true));
          hashing.complete(hash);
          async.flushMicrotasks();

          expect(closed, isTrue, reason: 'close ends with the open');
          expectNoOpenFilesUnder(root);
        });
      });
    });
  });

  test('a PageBox of a span is inside the page', () async {
    final spans = _ok(await create().spans(100));
    final layout = _ok(await create().layout());

    for (final PageBox box in [for (final s in spans) ...s.boxes]) {
      expect(box.right, lessThanOrEqualTo(layout.pageWidth));
      expect(box.top, lessThanOrEqualTo(layout.pageHeight));
    }
  });
}
