import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/data/repositories/crash_record_repository.dart';
import 'package:holyquran/data/services/crash_record_store.dart';
import 'package:holyquran/domain/models/crash_environment.dart';
import 'package:holyquran/domain/models/crash_record.dart';
import 'package:holyquran/utils/result.dart';

void main() {
  late Directory support;
  late CrashRecordStore store;
  var clock = DateTime.utc(2030);

  CrashRecordRepository repository() => CrashRecordRepository(
    store: store,
    environment: const CrashEnvironment(osName: 'someos', osVersion: 'v1'),
    now: () => clock = clock.add(const Duration(minutes: 1)),
  );

  File file() => File('${support.path}/${CrashRecordStore.fileName}');

  setUp(() async {
    clock = DateTime.utc(2030);
    support = await Directory.systemTemp.createTemp('crash_repository_test');
    store = CrashRecordStore(supportDirectory: () async => support);
  });

  tearDown(() => support.delete(recursive: true));

  group('record', () {
    test('stores the error type with the environment and the time', () async {
      final records = repository();

      expect(
        await records.record(StateError('x'), StackTrace.fromString('#0 a')),
        isA<Ok<void>>(),
      );

      final pending = await records.pending();
      expect(pending, hasLength(1));
      expect(pending.single.errorType, 'StateError');
      expect(pending.single.frames, ['#0 a']);
      expect(pending.single.environment.osName, 'someos');
      expect(pending.single.time, DateTime.utc(2030, 1, 1, 0, 1));
    });

    test('keeps only the last five, the oldest going first', () async {
      final records = repository();
      for (var i = 0; i < 8; i++) {
        await records.record(i, StackTrace.fromString('#0 f$i'));
      }

      final pending = await records.pending();

      expect(pending, hasLength(CrashRecord.maxRecords));
      expect(pending.map((r) => r.frames.single), [
        '#0 f7',
        '#0 f6',
        '#0 f5',
        '#0 f4',
        '#0 f3',
      ]);
    });

    test('errors caught together are all kept, in order', () async {
      final records = repository();

      await Future.wait([
        for (var i = 0; i < 4; i++)
          records.record(i, StackTrace.fromString('#0 f$i')),
      ]);

      expect((await records.pending()).map((r) => r.frames.single), [
        '#0 f3',
        '#0 f2',
        '#0 f1',
        '#0 f0',
      ]);
    });

    test('survives a restart: a new repository reads the file', () async {
      await repository().record(1, StackTrace.fromString('#0 a'));

      final pending = await repository().pending();

      expect(pending.single.frames, ['#0 a']);
    });

    test('returns a failure, never throws, when it cannot write', () async {
      final broken = CrashRecordRepository(
        store: CrashRecordStore(
          supportDirectory: () async => Directory('${support.path}/none'),
        ),
      );

      expect(await broken.record(1, null), isA<Failure<void>>());
      expect(await broken.pending(), isEmpty);
    });

    test('a failed write keeps the records in memory as they were', () async {
      final records = repository();
      await records.record(1, StackTrace.fromString('#0 a'));
      await support.delete(recursive: true);

      expect(await records.record(2, null), isA<Failure<void>>());
      await support.create();

      expect(await records.pending(), hasLength(1));
    });
  });

  group('pending, markOffered and deleteAll', () {
    test('there are none without a file', () async {
      expect(await repository().pending(), isEmpty);
      expect(await repository().messageBody(' '), isNull);
    });

    test('marking offered hides them but keeps them for the cap', () async {
      final records = repository();
      await records.record(1, null);
      await records.record(2, null);

      expect(await records.markOffered(), isA<Ok<void>>());

      expect(await records.pending(), isEmpty);
      expect(await repository().pending(), isEmpty);
      await records.record(3, null);
      expect((await records.pending()).single.errorType, 'int');
      expect(file().readAsStringSync(), contains('"offered":true'));
    });

    test('marking offered with nothing pending writes nothing', () async {
      expect(await repository().markOffered(), isA<Ok<void>>());

      expect(file().existsSync(), isFalse);
    });

    test('deleting removes the records and the file', () async {
      final records = repository();
      await records.record(1, null);

      expect(await records.deleteAll(), isA<Ok<void>>());

      expect(await records.pending(), isEmpty);
      expect(file().existsSync(), isFalse);
      expect(await repository().pending(), isEmpty);
    });

    test('deleting with no file is fine', () async {
      expect(await repository().deleteAll(), isA<Ok<void>>());
    });

    test('a record after deleting starts a new file', () async {
      final records = repository();
      await records.record(1, null);
      await records.deleteAll();

      await records.record(2, null);

      expect(await records.pending(), hasLength(1));
      expect(await repository().pending(), hasLength(1));
    });
  });

  group('a corrupt file', () {
    for (final text in ['not json {', '', '{"format":"x"}', '[]']) {
      test('"$text" is ignored and deleted, and the start goes on', () async {
        file().writeAsStringSync(text);
        final records = repository();

        expect(await records.pending(), isEmpty);

        expect(file().existsSync(), isFalse);
        await records.record(1, null);
        expect(await records.pending(), hasLength(1));
      });
    }

    test('a file the store cannot read is left alone', () async {
      await Directory(file().path).create();
      final records = repository();

      expect(await records.pending(), isEmpty);
      expect(FileSystemEntity.isDirectorySync(file().path), isTrue);
    });
  });

  group('messageBody', () {
    test(
      'is the pending records, newest first, as the model puts them',
      () async {
        final records = repository();
        await records.record(StateError('x'), StackTrace.fromString('#0 a'));
        await records.record(ArgumentError('y'), StackTrace.fromString('#0 b'));

        final body = await records.messageBody(' / ');

        expect(
          body,
          '2030-01-01T00:02:00.000Z / someos / v1 / ArgumentError\r\n#0 b'
          '\r\n\r\n'
          '2030-01-01T00:01:00.000Z / someos / v1 / StateError\r\n#0 a',
        );
      },
    );

    test('leaves out the records already offered', () async {
      final records = repository();
      await records.record(1, StackTrace.fromString('#0 a'));
      await records.markOffered();
      await records.record(2, StackTrace.fromString('#0 b'));

      expect(await records.messageBody(' '), isNot(contains('#0 a')));
      expect(await records.messageBody(' '), contains('#0 b'));
    });

    test('is null once they are deleted', () async {
      final records = repository();
      await records.record(1, null);
      await records.deleteAll();

      expect(await records.messageBody(' '), isNull);
    });
  });
}
