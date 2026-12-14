import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/data/services/timing_pack_database.dart';
import 'package:holyquran/domain/models/pack_failure.dart';
import 'package:holyquran/domain/models/word_segment.dart';

import 'timing_pack_fixture.dart';

void main() {
  late Directory root;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('timing_pack_database_test');
  });
  tearDown(() => root.delete(recursive: true));

  Future<TimingPackDatabase> open(
    List<SegmentRow> rows, {
    int userVersion = 4,
    int applicationId = 1213288523,
    List<String> schema = const [segmentTable],
  }) async {
    final directory = await buildTimingPack(
      root,
      rows: rows,
      userVersion: userVersion,
      applicationId: applicationId,
      schema: schema,
    );
    final database = TimingPackDatabase.open(
      '${directory.path}/$timingFile',
      formatVersion: 4,
    );
    addTearDown(database.close);
    return database;
  }

  group('reads', () {
    test('the segments of an ayah in word order', () async {
      final database = await open([
        (1, 1, 2, 3, 500, 1400),
        (1, 1, 1, 1, 0, 500),
        (1, 2, 1, 1, 0, 100),
      ]);
      expect(database.segmentsOf(1, 1), [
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

    test('none for an ayah without rows', () async {
      final database = await open(defaultSegmentRows);
      expect(database.segmentsOf(1, 3), isEmpty);
      expect(database.segmentsOf(3, 1), isEmpty);
    });

    test('counts its ayat and segments', () async {
      final database = await open(defaultSegmentRows);
      expect(database.ayahCount(), 3);
      expect(database.segmentCount(), 5);
    });

    test(
      'accepts a segment that starts at the end of the one before',
      () async {
        final database =
            await open([(1, 1, 1, 1, 0, 500), (1, 1, 2, 2, 500, 600)])
              ..check();
        expect(database.segmentsOf(1, 1), hasLength(2));
      },
    );
  });

  group('refuses the file', () {
    Matcher unsupported(int version) => isA<UnsupportedPackFormat>().having(
      (f) => f.formatVersion,
      'v',
      version,
    );

    test('whose user_version is not 4', () {
      expect(
        () => open(defaultSegmentRows, userVersion: 3),
        throwsA(unsupported(3)),
      );
    });

    test('whose application_id is not HQPK', () {
      expect(
        () => open(defaultSegmentRows, applicationId: 0),
        throwsA(isA<UnsupportedPackFormat>()),
      );
    });

    test('that is missing', () {
      expect(
        () => TimingPackDatabase.open(
          '${root.path}/none.sqlite',
          formatVersion: 4,
        ),
        throwsA(isA<FileHashMismatch>()),
      );
    });

    test('for a format that has no timing schema', () async {
      final directory = await buildTimingPack(root);
      expect(
        () => TimingPackDatabase.open(
          '${directory.path}/$timingFile',
          formatVersion: 3,
        ),
        throwsA(isA<UnsupportedPackFormat>()),
      );
    });

    final badSchemas = {
      'not STRICT': segmentTable.replaceFirst('STRICT, ', ''),
      'with a rowid': segmentTable.replaceFirst(', WITHOUT ROWID', ''),
      'with another primary key': segmentTable.replaceFirst(
        'PRIMARY KEY (surah, ayah, first_word)',
        'PRIMARY KEY (surah, ayah, last_word)',
      ),
      'with a nullable column': segmentTable.replaceFirst(
        'end_ms INTEGER NOT NULL',
        'end_ms INTEGER',
      ),
      'with an extra column': segmentTable.replaceFirst(
        'end_ms INTEGER NOT NULL',
        'end_ms INTEGER NOT NULL, note TEXT',
      ),
      'with a missing column': segmentTable.replaceFirst(
        ' start_ms INTEGER NOT NULL,',
        '',
      ),
    };
    for (final MapEntry(key: name, value: table) in badSchemas.entries) {
      test('whose segment table is $name', () {
        expect(
          () => open(const [], schema: [table]),
          throwsA(isA<UnsupportedPackFormat>()),
        );
      });
    }

    test('with another table beside segment', () {
      expect(
        () => open(
          const [],
          schema: [segmentTable, 'CREATE TABLE extra (a INTEGER) STRICT'],
        ),
        throwsA(isA<UnsupportedPackFormat>()),
      );
    });
  });

  group('check refuses rows', () {
    final broken = <String, List<SegmentRow>>{
      'with first_word below 1': [(1, 1, 0, 1, 0, 100)],
      'with last_word below first_word': [(1, 1, 3, 2, 0, 100)],
      'with a negative start': [(1, 1, 1, 1, -1, 100)],
      'with an end that is not after the start': [(1, 1, 1, 1, 100, 100)],
      'with a surah below 1': [(0, 1, 1, 1, 0, 100)],
      'whose segment starts before the last word of the one before': [
        (1, 1, 1, 3, 0, 100),
        (1, 1, 3, 4, 100, 200),
      ],
      'whose segment starts before the end of the one before': [
        (1, 1, 1, 1, 0, 100),
        (1, 1, 2, 2, 99, 200),
      ],
    };
    for (final MapEntry(key: name, value: rows) in broken.entries) {
      test(name, () async {
        final database = await open(rows);
        expect(database.check, throwsA(isA<PackInconsistent>()));
      });
    }

    test('but not rows of other ayat that overlap in time', () async {
      final database = await open([(1, 1, 1, 1, 0, 100), (1, 2, 1, 1, 0, 100)]);
      expect(database.check, returnsNormally);
    });
  });
}
