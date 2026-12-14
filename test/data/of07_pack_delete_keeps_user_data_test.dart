import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/data/repositories/bookmark_repository.dart';
import 'package:holyquran/data/repositories/local_pack_repository.dart';
import 'package:holyquran/data/repositories/note_repository.dart';
import 'package:holyquran/data/repositories/pack_install_repository.dart';
import 'package:holyquran/data/services/connectivity_service.dart';
import 'package:holyquran/data/services/daos/bookmark_dao.dart';
import 'package:holyquran/data/services/daos/note_dao.dart';
import 'package:holyquran/data/services/download_service.dart';
import 'package:holyquran/data/services/free_space_service.dart';
import 'package:holyquran/data/services/installed_packs_store.dart';
import 'package:holyquran/data/services/manifest_signature.dart';
import 'package:holyquran/data/services/pack_file_service.dart';
import 'package:holyquran/data/services/user_database.dart';
import 'package:holyquran/domain/models/bookmark.dart';
import 'package:holyquran/domain/models/note.dart';
import 'package:holyquran/domain/models/quran_address.dart';
import 'package:holyquran/utils/result.dart';

import '../../testing/packs/synthetic_pack.dart';
import '../../testing/packs/synthetic_recitation_pack.dart';
import '../../testing/packs/synthetic_tafsir_pack.dart';

// OF-07: deleting a pack does not touch the user data tied to it. A bookmark
// or a note sits on an address (`hafs:2:5`), not on a pack, and the user
// database is a file of its own, so a delete of a text, tafsir or recitation
// pack, the path every kind of pack takes, leaves both. The installer is the
// real one over a real store and the real user database; only the network, the
// downloader and the disk probe, which a delete never reaches, are stubs.

const _text = 'synthetic-text';
const _tafsir = 'synthetic-tafsir';
const _recitation = 'synthetic-recitation';

final class _Unused {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('a delete reached ${invocation.memberName}');
}

final class _Downloads extends _Unused implements DownloadService {
  @override
  Future<void> start() async {}
}

final class _Network extends _Unused implements ConnectivityService {
  @override
  Stream<NetworkKind> get changes => const Stream.empty();
}

final class _Space extends _Unused implements FreeSpaceService {}

final class _Urls extends _Unused implements UrlCheck {}

T _value<T>(Result<T> result) => switch (result) {
  Ok(:final value) => value,
  Failure(:final error) => throw error,
};

/// What the user holds, as the repositories answer it: the same in every
/// call, so that two snapshots compare equal when nothing changed.
Future<List<String>> _held(UserDatabase db) async {
  final bookmarks = LocalBookmarkRepository(BookmarkDao(db));
  final notes = LocalNoteRepository(NoteDao(db));
  return [
    for (final Bookmark b in _value(await bookmarks.list()))
      'bookmark ${b.id} ${b.address} ${b.categoryId}',
    for (final Note n in _value(await notes.list()))
      'note ${n.id} ${n.address} ${n.body}',
  ]..sort();
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late Directory temp;
  late Directory support;
  late LocalPackInstallRepository packs;
  late UserDatabase db;

  Future<void> installFrom(
    InstalledPacksStore store,
    Directory built,
    String id,
  ) async {
    final staging = Directory(await store.prepareStaging(id, 1));
    await for (final entity in built.list()) {
      if (entity is File) {
        await entity.copy('${staging.path}/${entity.uri.pathSegments.last}');
      }
    }
    _value(await store.activate(id, 1));
  }

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('of07');
    support = await Directory('${temp.path}/support').create();
    final built = Directory('${temp.path}/built');
    final store = InstalledPacksStore(support);
    await installFrom(
      store,
      (await buildSyntheticPack(built)).directory,
      _text,
    );
    await installFrom(
      store,
      (await buildSyntheticTafsirPack(built)).directory,
      _tafsir,
    );
    await installFrom(
      store,
      (await buildSyntheticRecitationPack(built)).directory,
      _recitation,
    );

    packs = LocalPackInstallRepository(
      openStore: () async => store,
      downloads: _Downloads(),
      urlCheck: _Urls(),
      connectivity: _Network(),
      freeSpace: _Space(),
      files: const PackFileService(),
      verifier: const LocalPackRepository(
        files: PackFileService(),
        signatures: SignatureNotConfigured(),
      ),
      policy: const UrlPolicy(scheme: 'https'),
      acceptUnchecked: true,
    );
    addTearDown(packs.dispose);
    _value(await packs.start());

    db = UserDatabase(NativeDatabase(File('${support.path}/user.sqlite')));
    final bookmarks = LocalBookmarkRepository(BookmarkDao(db));
    final notes = LocalNoteRepository(NoteDao(db));
    _value(await bookmarks.add(QuranAddress.parse('hafs:2:5'), 'category-a'));
    _value(await bookmarks.add(QuranAddress.parse('hafs:1:2'), 'category-b'));
    _value(await notes.add(QuranAddress.parse('hafs:2:5'), 'synthetic note a'));
    _value(await notes.add(QuranAddress.parse('hafs:1:2'), 'synthetic note b'));
  });

  tearDown(() async {
    await db.close();
    await temp.delete(recursive: true);
  });

  test('the packs are installed before the test deletes them', () {
    expect(
      {for (final pack in packs.installed) pack.id},
      {_text, _tafsir, _recitation},
    );
  });

  for (final id in [_text, _tafsir, _recitation]) {
    test('deleting the pack $id keeps every bookmark and note', () async {
      final before = await _held(db);
      expect(before, hasLength(4), reason: 'two bookmarks and two notes');

      expect(await packs.delete(id), isA<Ok<void>>());

      expect(
        {for (final pack in packs.installed) pack.id},
        isNot(contains(id)),
        reason: 'the pack itself is gone',
      );
      expect(Directory('${support.path}/packs/$id').existsSync(), isFalse);
      expect(await _held(db), before);
    });
  }

  test(
    'deleting all three packs keeps them after the database is reopened',
    () async {
      final before = await _held(db);

      for (final id in [_text, _tafsir, _recitation]) {
        expect(await packs.delete(id), isA<Ok<void>>());
      }
      expect(packs.installed, isEmpty);
      await db.close();
      db = UserDatabase(NativeDatabase(File('${support.path}/user.sqlite')));

      expect(await _held(db), before);
    },
  );
}
