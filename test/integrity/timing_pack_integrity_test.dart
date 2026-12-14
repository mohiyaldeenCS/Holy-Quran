import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/data/models/pack_manifest_json.dart';
import 'package:holyquran/data/repositories/local_pack_repository.dart';
import 'package:holyquran/data/repositories/word_timing_repository.dart';
import 'package:holyquran/data/services/manifest_signature.dart';
import 'package:holyquran/data/services/pack_file_service.dart';
import 'package:holyquran/domain/models/catalogue.dart';
import 'package:holyquran/domain/models/catalogue_entry.dart';
import 'package:holyquran/domain/models/install_job.dart';
import 'package:holyquran/domain/models/installed_pack.dart';
import 'package:holyquran/domain/models/pack_failure.dart';
import 'package:holyquran/domain/models/pack_integrity.dart';
import 'package:holyquran/domain/models/pack_manifest.dart';
import 'package:holyquran/domain/models/quran_address.dart';
import 'package:holyquran/domain/models/recitation.dart';
import 'package:holyquran/utils/result.dart';

import '../data/timing/timing_manifests.dart';
import '../data/timing/timing_pack_fixture.dart';

// The integrity checks on a timing pack (docs/CONTENT_PACKS.md, "Format
// version 4"), shown on synthetic packs: the valid one passes through the
// whole read path, and each fault is refused by the check written for it,
// never read around or repaired. Nothing here is Quran text.

final class _Verifier implements ManifestSignatureVerifier {
  const _Verifier(this.check);

  final SignatureCheck check;

  @override
  Future<SignatureCheck> verify({
    required Uint8List manifest,
    required Uint8List? signature,
  }) async => check;
}

RemoteFile _remote() => RemoteFile(
  url: Uri.parse('https://example.invalid/x'),
  sha256: 'a' * 64,
  bytes: 10,
);

CatalogueEntry _entry(String id, PackKind kind, {String? times}) =>
    CatalogueEntry(
      id: id,
      kind: kind,
      version: 1,
      title: 'Synthetic title',
      manifest: _remote(),
      signature: null,
      files: {'data.sqlite': _remote()},
      source: 'Synthetic source',
      changes: 'Synthetic changes',
      role: null,
      timesRecitationPack: times,
    );

void main() {
  late Directory root;
  var built = 0;

  setUpAll(() async {
    root = await Directory.systemTemp.createTemp('timing_pack_integrity');
  });
  tearDownAll(() => root.delete(recursive: true));

  /// What refuses the pack, or null when it is read: the failure of its
  /// manifest, of its check, or of the read of the ayah of its first row.
  Future<Object?> refusal(
    Directory pack, {
    SignatureCheck signature = SignatureCheck.notChecked,
  }) async {
    final manifest = switch (parsePackManifest(
      File('${pack.path}/manifest.json').readAsBytesSync(),
      pack: pack.path,
    )) {
      Ok(:final value) => value,
      Failure(:final error) => error,
    };
    if (manifest is! PackManifest) return manifest;
    final catalogue = Catalogue(
      date: '2026-12-11',
      packs: [
        _entry(timingRecitationPackId, PackKind.recitation),
        _entry(manifest.id, PackKind.timing, times: timingRecitationPackId),
      ],
      recitations: [
        CatalogueRecitation(
          recitation: Recitation(
            id: 'synthetic-recitation',
            reciter: 'Synthetic reciter',
            riwaya: 'hafs',
            style: 'Synthetic style',
            unit: RecitationUnit.ayah,
            hasWordTiming: true,
            rightsComplete: true,
          ),
          qualities: [64],
          packId: timingRecitationPackId,
          timingPackId: manifest.id,
        ),
      ],
    );
    final packs = LocalPackRepository(
      files: const PackFileService(),
      signatures: _Verifier(signature),
    );
    final reports = <PackIntegrity>[];
    final repository = PackWordTimingRepository(
      catalogue: () => catalogue,
      installed: () => [
        InstalledPack(
          manifest: syntheticRecitationManifest(id: timingRecitationPackId),
          directory: '${root.path}/none',
          previousVersion: null,
        ),
        InstalledPack(
          manifest: manifest,
          directory: pack.path,
          previousVersion: null,
        ),
      ],
      textPacks: () => [syntheticTextManifest(id: timingTextPackId)],
      changes: ValueNotifier(0),
      verify: packs.verify,
      integrityOf: (_) => const IntegrityOk(),
      report: (_, state, _) => reports.add(state),
    );
    addTearDown(repository.close);
    final result = await repository.segments(
      'synthetic-recitation',
      QuranAddress('hafs', 1, 1),
    );
    if (result case Failure(:final error)) {
      expect(
        reports.single,
        isA<IntegrityFailed>(),
        reason: 'a refused pack is reported',
      );
      return error;
    }
    expect(reports.single, isA<IntegrityOk>());
    return null;
  }

  Future<Directory> pack({
    List<SegmentRow> rows = defaultSegmentRows,
    int userVersion = 4,
    int applicationId = 1213288523,
    List<String> schema = const [segmentTable],
    bool wal = false,
    Map<String, Object?>? fields,
    void Function(Map<String, Object?> manifest)? edit,
  }) => buildTimingPack(
    Directory('${root.path}/${built++}')..createSync(),
    rows: rows,
    userVersion: userVersion,
    applicationId: applicationId,
    schema: schema,
    wal: wal,
    fields: fields,
    edit: edit,
  );

  Map<String, Object?> counts(int ayat, int segments) =>
      timingManifestFields(ayat: ayat, segments: segments);

  test('the valid pack is read', () async {
    expect(await refusal(await pack()), isNull);
  });

  group('refuses a pack whose', () {
    Matcher manifestUnreadable([String? reason]) => isA<ManifestUnreadable>()
        .having((f) => f.reason, 'reason', contains(reason ?? ''));

    final manifestFaults =
        <String, (void Function(Map<String, Object?>), String)>{
          'format_version is 3': (
            (m) => m['format_version'] = 3,
            'not a kind of format version 3',
          ),
          'kind is another kind of format 4': (
            (m) => m['kind'] = 'recitation',
            'not a kind of format version 4',
          ),
          'riwaya is not hafs': ((m) => m['riwaya'] = 'warsh', 'riwaya'),
          'manifest has a font': ((m) => m['font'] = {}, 'unknown field font'),
          'manifest has an edition': (
            (m) => m['edition'] = 'x',
            'unknown field edition',
          ),
          'manifest has a top-level surah_sha256': (
            (m) => m['surah_sha256'] = {},
            'unknown field surah_sha256',
          ),
          'text_pack has 113 digests': (
            (m) =>
                ((m['text_pack']! as Map)['surah_sha256']! as Map).remove('1'),
            'lacks field 1',
          ),
          'files are not exactly timing.sqlite': (
            (m) => (m['files']! as List).add({
              'name': 'other.sqlite',
              'sha256': '0' * 64,
              'bytes': 1,
            }),
            'exactly',
          ),
          'counts.ayat is 0': (
            (m) => (m['counts']! as Map)['ayat'] = 0,
            'not positive',
          ),
          'counts.segments is 0': (
            (m) => (m['counts']! as Map)['segments'] = 0,
            'not positive',
          ),
          'id is not the recitation pack id and -timing': (
            (m) => m['id'] = 'other-timing',
            '-timing',
          ),
        };
    for (final MapEntry(key: name, value: (edit, reason))
        in manifestFaults.entries) {
      test(name, () async {
        expect(
          await refusal(await pack(edit: edit)),
          manifestUnreadable(reason),
        );
      });
    }

    test('source has another role', () async {
      final directory = await pack(
        edit: (m) => ((m['sources']! as List).single as Map)['role'] = 'text',
      );
      expect(await refusal(directory), manifestUnreadable('role text'));
    });

    test('directory is not the one its id and version name', () async {
      final directory = await pack(edit: (m) => m['version'] = 2);
      expect(await refusal(directory), manifestUnreadable('sits in'));
    });

    test('file changed after the manifest', () async {
      final directory = await pack();
      final file = File('${directory.path}/$timingFile');
      final bytes = file.readAsBytesSync();
      bytes[bytes.length - 1] ^= 1;
      file.writeAsBytesSync(bytes);
      expect(await refusal(directory), isA<FileHashMismatch>());
    });

    test('file is shorter than the manifest says', () async {
      final directory = await pack();
      final file = File('${directory.path}/$timingFile');
      file.writeAsBytesSync(file.readAsBytesSync().sublist(0, 4096));
      expect(await refusal(directory), isA<FileHashMismatch>());
    });

    test('file is missing', () async {
      final directory = await pack();
      File('${directory.path}/$timingFile').deleteSync();
      expect(await refusal(directory), isA<FileHashMismatch>());
    });

    test('manifest hash of the file is wrong', () async {
      final directory = await pack(
        edit: (m) => ((m['files']! as List).single as Map)['sha256'] = '1' * 64,
      );
      expect(await refusal(directory), isA<FileHashMismatch>());
    });

    test('signature is invalid', () async {
      final directory = await pack();
      expect(
        await refusal(directory, signature: SignatureCheck.invalid),
        isA<SignatureRejected>(),
      );
    });

    for (final version in [0, 3, 5]) {
      test('user_version is $version', () async {
        expect(
          await refusal(await pack(userVersion: version)),
          isA<UnsupportedPackFormat>(),
        );
      });
    }

    test('application_id is not HQPK', () async {
      expect(
        await refusal(await pack(applicationId: 1)),
        isA<UnsupportedPackFormat>(),
      );
    });

    test('journal mode is WAL', () async {
      expect(
        await refusal(await pack(wal: true)),
        isA<UnsupportedPackFormat>(),
      );
    });

    final schemas = {
      'segment is not STRICT': [segmentTable.replaceFirst('STRICT, ', '')],
      'segment has a rowid': [segmentTable.replaceFirst(', WITHOUT ROWID', '')],
      'segment lacks a column': [
        segmentTable.replaceFirst(' end_ms INTEGER NOT NULL,', ''),
      ],
      'segment allows NULL': [
        segmentTable.replaceFirst('end_ms INTEGER NOT NULL', 'end_ms INTEGER'),
      ],
      'segment is not the only table': [
        segmentTable,
        'CREATE TABLE note (a INTEGER) STRICT',
      ],
    };
    for (final MapEntry(key: name, value: schema) in schemas.entries) {
      test(name, () async {
        expect(
          await refusal(await pack(rows: const [], schema: schema)),
          isA<UnsupportedPackFormat>(),
        );
      });
    }

    final countFaults = {
      'counts.ayat is one more than stored': counts(4, 5),
      'counts.ayat is one less than stored': counts(2, 5),
      'counts.segments is one more than stored': counts(3, 6),
      'counts.segments is one less than stored': counts(3, 4),
    };
    for (final MapEntry(key: name, value: fields) in countFaults.entries) {
      test(name, () async {
        expect(
          await refusal(await pack(fields: fields)),
          isA<PackInconsistent>(),
        );
      });
    }

    final rowFaults = <String, List<SegmentRow>>{
      'first_word is 0': [(1, 1, 0, 1, 0, 100)],
      'last_word is before first_word': [(1, 1, 2, 1, 0, 100)],
      'start_ms is negative': [(1, 1, 1, 1, -5, 100)],
      'end_ms is not after start_ms': [(1, 1, 1, 1, 100, 100)],
      'a segment starts inside the words of the one before': [
        (1, 1, 1, 2, 0, 100),
        (1, 1, 2, 3, 100, 200),
      ],
      'a segment starts before the one before ends': [
        (1, 1, 1, 1, 0, 100),
        (1, 1, 2, 2, 50, 200),
      ],
    };
    for (final MapEntry(key: name, value: rows) in rowFaults.entries) {
      test(name, () async {
        final directory = await pack(
          rows: rows,
          fields: counts(1, rows.length),
        );
        expect(await refusal(directory), isA<PackInconsistent>());
      });
    }
  });
}
