import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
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
import 'package:holyquran/domain/models/verified_pack.dart';
import 'package:holyquran/domain/models/word_segment.dart';
import 'package:holyquran/utils/result.dart';

import 'timing_manifests.dart';
import 'timing_pack_fixture.dart';

// Word timing is used only when the installed text and recitation packs are
// the ones the timing manifest names (D-221 (3)); synthetic packs only.

const _recitationId = 'synthetic-recitation';

RemoteFile _remote(String name) => RemoteFile(
  url: Uri.parse('https://example.invalid/$name'),
  sha256: 'a' * 64,
  bytes: 10,
);

CatalogueEntry _entry(String id, PackKind kind, {String? times}) =>
    CatalogueEntry(
      id: id,
      kind: kind,
      version: 1,
      title: 'Synthetic title',
      manifest: _remote('manifest.json'),
      signature: null,
      files: {'data.sqlite': _remote('data.sqlite')},
      source: 'Synthetic source',
      changes: 'Synthetic changes',
      role: null,
      timesRecitationPack: times,
    );

Catalogue _catalogue({
  String? timingPack = timingPackId,
  bool rightsComplete = true,
}) => Catalogue(
  date: '2026-12-11',
  packs: [
    _entry(timingRecitationPackId, PackKind.recitation),
    if (timingPack != null)
      _entry(timingPack, PackKind.timing, times: timingRecitationPackId),
  ],
  recitations: [
    CatalogueRecitation(
      recitation: Recitation(
        id: _recitationId,
        reciter: 'Synthetic reciter',
        riwaya: 'hafs',
        style: 'Synthetic style',
        unit: RecitationUnit.ayah,
        hasWordTiming: timingPack != null,
        rightsComplete: rightsComplete,
      ),
      qualities: [64],
      packId: timingRecitationPackId,
      timingPackId: timingPack,
    ),
  ],
);

/// How many times this process holds the file at [path] open; Linux only.
int _openHandles(String path) {
  final target = File(path).resolveSymbolicLinksSync();
  var count = 0;
  for (final fd in Directory('/proc/self/fd').listSync(followLinks: false)) {
    try {
      if (Link(fd.path).targetSync() == target) count++;
    } on FileSystemException {
      // The descriptor of the listing itself is closed by now.
    }
  }
  return count;
}

const _countsOpenFiles = 'open files are counted through /proc, on Linux';

final class _Reports {
  final reports = <(String, PackIntegrity, int)>[];
  void call(String pack, PackIntegrity state, int version) =>
      reports.add((pack, state, version));
}

void main() {
  late Directory root;
  late _Reports reports;
  late Catalogue? catalogue;
  late List<PackManifest> textPacks;
  late PackIntegrity integrity;
  late PackWordTimingRepository repository;
  late Directory timingDirectory;
  var verifies = 0;

  Future<InstalledPack> installTiming({
    List<SegmentRow> rows = defaultSegmentRows,
    Map<String, Object?>? fields,
    String id = timingPackId,
    int version = 1,
    int userVersion = 4,
  }) async {
    timingDirectory = await buildTimingPack(
      root,
      id: id,
      version: version,
      rows: rows,
      fields: fields,
      userVersion: userVersion,
    );
    final verified = await const LocalPackRepository(
      files: PackFileService(),
      signatures: SignatureNotConfigured(),
    ).verify(timingDirectory.path);
    return InstalledPack(
      manifest: (verified as Ok<VerifiedPack>).value.manifest,
      directory: timingDirectory.path,
      previousVersion: null,
    );
  }

  late List<InstalledPack> installed;

  InstalledPack other(PackManifest manifest) => InstalledPack(
    manifest: manifest,
    directory: '${root.path}/none',
    previousVersion: null,
  );

  setUp(() async {
    root = await Directory.systemTemp.createTemp('word_timing_repository');
    reports = _Reports();
    catalogue = _catalogue();
    integrity = const IntegrityOk();
    verifies = 0;
    textPacks = [syntheticTextManifest(id: timingTextPackId)];
    installed = [
      other(syntheticRecitationManifest(id: timingRecitationPackId)),
      await installTiming(),
    ];
    repository = PackWordTimingRepository(
      catalogue: () => catalogue,
      installed: () => installed,
      textPacks: () => textPacks,
      changes: ValueNotifier(0),
      verify: (directory) {
        verifies++;
        return const LocalPackRepository(
          files: PackFileService(),
          signatures: SignatureNotConfigured(),
        ).verify(directory);
      },
      integrityOf: (_) => integrity,
      report: reports.call,
    );
    addTearDown(() async {
      await repository.close();
      await root.delete(recursive: true);
    });
  });

  QuranAddress at(int surah, int ayah) => QuranAddress('hafs', surah, ayah);

  Future<List<WordSegment>> segments(QuranAddress address) async =>
      ((await repository.segments(_recitationId, address)) as Ok).value
          as List<WordSegment>;

  group('when the packs bind', () {
    test('has word timing', () async {
      expect(await repository.hasWordTiming(_recitationId), isTrue);
    });

    test('returns the segments of an ayah in word order', () async {
      expect(await segments(at(1, 1)), [
        WordSegment(
          firstWord: 1,
          lastWord: 1,
          start: Duration.zero,
          end: const Duration(milliseconds: 500),
        ),
        WordSegment(
          firstWord: 2,
          lastWord: 3,
          start: const Duration(milliseconds: 500),
          end: const Duration(milliseconds: 1400),
        ),
      ]);
    });

    test('returns none for an ayah without rows', () async {
      expect(await segments(at(1, 3)), isEmpty);
      expect(await repository.hasWordTiming(_recitationId), isTrue);
    });

    test('checks and reports the pack once, as sound', () async {
      await segments(at(1, 1));
      await segments(at(1, 2));
      await repository.hasWordTiming(_recitationId);
      expect(verifies, 1);
      expect(reports.reports, hasLength(1));
      final (pack, state, version) = reports.reports.single;
      expect((pack, version), (timingPackId, 1));
      expect(state, isA<IntegrityOk>());
    });

    test('opens a pack afresh that left the installed packs and came '
        'back', () async {
      expect(await segments(at(1, 1)), isNotEmpty);
      final timing = installed.last;
      installed = [installed.first];
      expect(await segments(at(1, 1)), isEmpty);

      installed = [installed.first, timing];
      expect(await segments(at(1, 1)), isNotEmpty);
      expect(verifies, 2);
    });

    test('closes the file of a pack that left the installed packs', () async {
      final file = '${timingDirectory.path}/$timingFile';
      expect(await segments(at(1, 1)), isNotEmpty);
      expect(_openHandles(file), 1);

      installed = [installed.first];
      expect(await segments(at(1, 1)), isEmpty);
      await pumpEventQueue();

      expect(_openHandles(file), 0);
    }, skip: Platform.isLinux ? false : _countsOpenFiles);

    test('closes the file of a pack replaced by another version', () async {
      final file = '${timingDirectory.path}/$timingFile';
      expect(await segments(at(1, 1)), isNotEmpty);

      installed = [installed.first, await installTiming(version: 2)];
      expect(await segments(at(1, 1)), isNotEmpty);
      await pumpEventQueue();

      expect(_openHandles(file), 0);
      expect(_openHandles('${timingDirectory.path}/$timingFile'), 1);
    }, skip: Platform.isLinux ? false : _countsOpenFiles);

    test('refuses an address of another riwaya', () async {
      final result = await repository.segments(
        _recitationId,
        QuranAddress('warsh', 1, 1),
      );
      expect(
        (result as Failure).error,
        isA<AddressNotInPack>().having((f) => f.pack, 'pack', timingPackId),
      );
    });
  });

  group('reports no word timing', () {
    Future<void> expectNone() async {
      expect(await repository.hasWordTiming(_recitationId), isFalse);
      expect(await segments(at(1, 1)), isEmpty);
      expect(reports.reports, isEmpty);
      expect(verifies, 0);
    }

    test('for a recitation the catalogue does not list', () async {
      expect(await repository.hasWordTiming('unknown'), isFalse);
      expect(await segments(at(1, 1)), isNotNull);
    });

    test('with no catalogue', () async {
      catalogue = null;
      await expectNone();
    });

    test('when the catalogue names no timing pack', () async {
      catalogue = _catalogue(timingPack: null);
      await expectNone();
    });

    test('when the recitation is not listed', () async {
      catalogue = _catalogue(rightsComplete: false);
      await expectNone();
    });

    test('when the timing pack is not installed', () async {
      installed = [installed.first];
      await expectNone();
    });

    test('when the recitation pack is not installed', () async {
      installed = [installed.last];
      await expectNone();
    });

    test('when no text pack is in use', () async {
      textPacks = [];
      await expectNone();
    });

    test('when the text pack has another id', () async {
      textPacks = [syntheticTextManifest(id: 'other-text')];
      await expectNone();
    });

    test('when one digest of the text pack differs', () async {
      textPacks = [
        syntheticTextManifest(
          id: timingTextPackId,
          digests: {...syntheticDigests(), 57: '1' * 64},
        ),
      ];
      await expectNone();
    });

    test('when the recitation pack is of another version', () async {
      installed = [
        other(
          syntheticRecitationManifest(id: timingRecitationPackId, version: 2),
        ),
        installed.last,
      ];
      await expectNone();
    });

    test('when the timing pack names another recitation pack', () async {
      catalogue = _catalogue(timingPack: 'another-recitation-timing');
      installed = [
        installed.first,
        await installTiming(
          id: 'another-recitation-timing',
          fields: {
            ...timingManifestFields(),
            'recitation_pack': {'id': 'another-recitation', 'version': 1},
          },
        ),
      ];
      await expectNone();
    });

    test('when only a text pack of the right id is not a text pack', () async {
      textPacks = [syntheticRecitationManifest(id: timingTextPackId)];
      await expectNone();
    });
  });

  group('refuses a timing pack that is bound but unsound', () {
    Future<void> expectFailure(Matcher failure) async {
      final result = await repository.segments(_recitationId, at(1, 1));
      expect((result as Failure).error, failure);
      expect(await repository.hasWordTiming(_recitationId), isFalse);
      final (pack, state, _) = reports.reports.single;
      expect(pack, timingPackId);
      expect(state, isA<IntegrityFailed>());
    }

    test('whose file changed after its manifest', () async {
      await File('${timingDirectory.path}/$timingFile')
          .writeAsBytes([1, 2, 3], mode: FileMode.append);
      await expectFailure(isA<FileHashMismatch>());
    });

    test('whose file lacks a row its counts name', () async {
      installed = [
        installed.first,
        await installTiming(rows: defaultSegmentRows.sublist(1)),
      ];
      await expectFailure(isA<PackInconsistent>());
    });

    test('whose rows break the order', () async {
      installed = [
        installed.first,
        await installTiming(
          rows: [(1, 1, 1, 2, 0, 500), (1, 1, 2, 3, 600, 900)],
          fields: timingManifestFields(ayat: 1, segments: 2),
        ),
      ];
      await expectFailure(isA<PackInconsistent>());
    });

    test('whose file is not of user_version 4', () async {
      installed = [installed.first, await installTiming(userVersion: 3)];
      await expectFailure(isA<UnsupportedPackFormat>());
    });

    test('is checked afresh once installed again, which forgets its '
        'failure', () async {
      await File('${timingDirectory.path}/$timingFile')
          .writeAsBytes([1, 2, 3], mode: FileMode.append);
      expect(
        await repository.segments(_recitationId, at(1, 1)),
        isA<Failure<List<WordSegment>>>(),
      );

      installed = [installed.first, await installTiming()];
      integrity = const IntegrityMissing();

      expect(await segments(at(1, 1)), isNotEmpty);
      expect(verifies, 2);
    });

    test('that integrity has already failed', () async {
      integrity = const IntegrityFailed(PackDisabled(timingPackId));
      final result = await repository.segments(_recitationId, at(1, 1));
      expect((result as Failure).error, isA<PackDisabled>());
    });
  });

  test('tells its listeners of the changes it was given', () {
    final changes = ValueNotifier(0);
    final heard = <int>[];
    final listening = PackWordTimingRepository(
      catalogue: () => catalogue,
      installed: () => installed,
      textPacks: () => textPacks,
      changes: changes,
      verify: (_) => throw StateError('not called'),
      integrityOf: (_) => integrity,
      report: reports.call,
    );
    void listener() => heard.add(changes.value);
    listening.addListener(listener);
    changes.value = 1;
    listening.removeListener(listener);
    changes.value = 2;
    expect(heard, [1]);
  });
}
