import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/data/repositories/crash_record_repository.dart';
import 'package:holyquran/data/services/crash_record_store.dart';
import 'package:holyquran/domain/models/crash_environment.dart';
import 'package:holyquran/domain/models/crash_record.dart';
import 'package:holyquran/utils/result.dart';

import '../../../testing/fakes/fake_crash_record_store.dart';

void main() {
  late Directory support;
  late CrashRecordStore store;
  var clock = DateTime.utc(2030);

  /// A repository is one run of the app; a second one on the same store is
  /// the next start.
  CrashRecordRepository repository() => CrashRecordRepository(
    store: store,
    environment: const CrashEnvironment(osName: 'someos', osVersion: 'v1'),
    now: () => clock = clock.add(const Duration(minutes: 1)),
  );

  File file() => File('${support.path}/${CrashRecordStore.fileName}');

  Future<void> earlierRun(List<String> frames) async {
    final earlier = repository();
    for (final frame in frames) {
      await earlier.record(1, StackTrace.fromString(frame));
    }
  }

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

      final pending = await repository().pending();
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

      final pending = await repository().pending();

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

      expect((await repository().pending()).map((r) => r.frames.single), [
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

      expect(file().existsSync(), isFalse);
      await records.record(3, StackTrace.fromString('#0 c'));
      expect((await repository().pending()).map((r) => r.frames), [
        ['#0 c'],
        ['#0 a'],
      ]);
    });
  });

  group('a repeated error', () {
    test('of the same type and first frame is stored once in a run', () async {
      final records = repository();

      for (var i = 0; i < 50; i++) {
        expect(
          await records.record(StateError('$i'), StackTrace.fromString('#0 a')),
          isA<Ok<void>>(),
        );
      }

      expect(await repository().pending(), hasLength(1));
    });

    test('caught together queues one write, not one each', () async {
      var touched = 0;
      CrashRecordRepository counting() => CrashRecordRepository(
        store: CrashRecordStore(
          supportDirectory: () async {
            touched++;
            return support;
          },
        ),
      );
      await counting().record(StateError('x'), StackTrace.fromString('#0 a'));
      final forOne = touched;
      await support.delete(recursive: true);
      await support.create();
      touched = 0;

      final many = counting();
      await Future.wait([
        for (var i = 0; i < 50; i++)
          many.record(StateError('x'), StackTrace.fromString('#0 a')),
      ]);

      expect(touched, forOne);
    });

    test('of another type or first frame is stored', () async {
      final records = repository();

      await records.record(StateError('x'), StackTrace.fromString('#0 a'));
      await records.record(ArgumentError('x'), StackTrace.fromString('#0 a'));
      await records.record(StateError('x'), StackTrace.fromString('#0 b'));

      expect(await repository().pending(), hasLength(3));
    });

    test('is stored again in the next run', () async {
      await earlierRun(['#0 a']);
      final records = repository();

      await records.record(1, StackTrace.fromString('#0 a'));

      expect(await repository().pending(), hasLength(2));
    });

    test('a kind forgotten after the cap is stored again', () async {
      final records = repository();
      for (var i = 0; i < CrashRecordRepository.maxRememberedKinds + 5; i++) {
        await records.record(1, StackTrace.fromString('#0 f$i'));
      }

      await records.record(1, StackTrace.fromString('#0 f0'));
      await records.record(1, StackTrace.fromString('#0 f0'));

      final frames = (await repository().pending()).map((r) => r.frames.single);
      expect(frames.where((frame) => frame == '#0 f0'), hasLength(1));
      expect(frames.first, '#0 f0');
    });
  });

  group('many kinds', () {
    late FakeCrashRecordStore fake;

    CrashRecordRepository over(FakeCrashRecordStore store) =>
        CrashRecordRepository(store: store);

    Future<List<String>> storedFrames() async => [
      for (final record in await over(fake).pending()) record.frames.single,
    ];

    setUp(() => fake = FakeCrashRecordStore());

    test('after 25 kinds in a run the newest five are stored', () async {
      final records = over(fake);
      for (var i = 0; i < 25; i++) {
        await records.record(1, StackTrace.fromString('#0 f$i'));
      }

      expect(await storedFrames(), [
        '#0 f24',
        '#0 f23',
        '#0 f22',
        '#0 f21',
        '#0 f20',
      ]);
    });

    test('100 kinds thrown together are written at most twice, one at a '
        'time, and the newest five are stored', () async {
      final records = over(fake);

      await Future.wait([
        for (var i = 0; i < 100; i++)
          records.record(1, StackTrace.fromString('#0 f$i')),
      ]);

      expect(fake.writes, lessThanOrEqualTo(2));
      expect(fake.maxInFlight, 1);
      expect(await storedFrames(), [
        '#0 f99',
        '#0 f98',
        '#0 f97',
        '#0 f96',
        '#0 f95',
      ]);
    });

    test('those arriving during a write are folded into one more write of '
        'the newest state', () async {
      final records = over(fake);
      fake.writeGate = Completer<void>();
      final first = records.record(1, StackTrace.fromString('#0 first'));
      while (fake.writes == 0) {
        await Future<void>.delayed(Duration.zero);
      }

      final meanwhile = [
        for (var i = 0; i < 100; i++)
          records.record(1, StackTrace.fromString('#0 f$i')),
      ];
      fake.writeGate!.complete();
      await Future.wait([first, ...meanwhile]);

      expect(fake.writes, 2);
      expect(fake.maxInFlight, 1);
      expect(await storedFrames(), [
        '#0 f99',
        '#0 f98',
        '#0 f97',
        '#0 f96',
        '#0 f95',
      ]);
    });

    test(
      'the kind of a failed write is tried again by its next error',
      () async {
        final records = over(fake);
        fake.writeFails = true;

        expect(
          await records.record(1, StackTrace.fromString('#0 a')),
          isA<Failure<void>>(),
        );
        fake.writeFails = false;
        expect(
          await records.record(1, StackTrace.fromString('#0 a')),
          isA<Ok<void>>(),
        );

        expect(await storedFrames(), ['#0 a']);
        expect(fake.writes, 2);
      },
    );

    test('a kind is not stored twice while its write is in flight', () async {
      final records = over(fake);
      fake.writeGate = Completer<void>();
      final first = records.record(1, StackTrace.fromString('#0 a'));
      final second = records.record(1, StackTrace.fromString('#0 a'));
      fake.writeGate!.complete();
      await Future.wait([first, second]);

      expect(await storedFrames(), ['#0 a']);
    });

    test('a read that fails is not taken for an empty file: nothing is '
        'written over it', () async {
      await over(fake).record(1, StackTrace.fromString('#0 earlier'));
      final earlier = fake.text;
      fake.writes = 0;
      final records = over(fake);
      fake.readFailures = 1;

      expect(
        await records.record(1, StackTrace.fromString('#0 a')),
        isA<Failure<void>>(),
      );

      expect(fake.writes, 0);
      expect(fake.text, earlier);

      expect(
        await records.record(1, StackTrace.fromString('#0 a')),
        isA<Ok<void>>(),
      );
      expect(await storedFrames(), ['#0 a', '#0 earlier']);
    });

    test('a read that fails stops markOffered and deleteEarlier too', () async {
      await over(fake).record(1, StackTrace.fromString('#0 earlier'));
      final earlier = fake.text;
      fake.writes = 0;
      final records = over(fake);
      fake.readFailures = 3;

      expect(await records.pending(), isEmpty);
      expect(await records.markOffered(), isA<Failure<void>>());
      expect(await records.deleteEarlier(), isA<Failure<void>>());

      expect(fake.writes, 0);
      expect(fake.deletes, 0);
      expect(fake.text, earlier);
    });

    test('a delete that removed the main file but failed after it forgets the '
        'earlier records: a later record does not write them back', () async {
      await over(fake).record(1, StackTrace.fromString('#0 earlier'));
      final records = over(fake);
      fake.deleteFails = true;

      expect(await records.deleteEarlier(), isA<Failure<void>>());
      expect(fake.text, isNull);
      fake.deleteFails = false;
      await records.record(1, StackTrace.fromString('#0 a'));

      expect(await storedFrames(), ['#0 a']);
    });

    test(
      'a delete that fails with the file still there keeps the records',
      () async {
        await over(fake).record(1, StackTrace.fromString('#0 earlier'));
        final records = over(fake);
        fake.deleteFails = true;
        fake.keepsFileOnDeleteFailure = true;

        expect(await records.deleteEarlier(), isA<Failure<void>>());

        expect(await records.pending(), hasLength(1));
      },
    );
  });

  group('this run and earlier runs', () {
    test('an error of this run is not pending in this run', () async {
      final records = repository();

      await records.record(1, StackTrace.fromString('#0 a'));

      expect(await records.pending(), isEmpty);
      expect(await records.messageBody(' '), isNull);
    });

    test('only the earlier runs are offered, newest first', () async {
      await earlierRun(['#0 a', '#0 b']);
      final records = repository();
      await records.record(1, StackTrace.fromString('#0 now'));

      final pending = await records.pending();

      expect(pending.map((r) => r.frames.single), ['#0 b', '#0 a']);
      expect(await records.messageBody(' '), isNot(contains('#0 now')));
    });

    test('marking offered leaves the records of this run unoffered', () async {
      await earlierRun(['#0 a']);
      final records = repository();
      await records.record(1, StackTrace.fromString('#0 now'));

      await records.markOffered();

      expect(await records.pending(), isEmpty);
      final next = await repository().pending();
      expect(next.map((r) => r.frames.single), ['#0 now']);
    });

    test('deleting keeps the records of this run for the next start', () async {
      await earlierRun(['#0 a']);
      final records = repository();
      await records.record(1, StackTrace.fromString('#0 now'));

      expect(await records.deleteEarlier(), isA<Ok<void>>());

      final next = await repository().pending();
      expect(next.map((r) => r.frames.single), ['#0 now']);
    });

    test('the cap drops the oldest, earlier ones first', () async {
      await earlierRun(['#0 a', '#0 b', '#0 c', '#0 d']);
      final records = repository();
      await records.record(1, StackTrace.fromString('#0 x'));
      await records.record(1, StackTrace.fromString('#0 y'));

      expect((await records.pending()).map((r) => r.frames.single), [
        '#0 d',
        '#0 c',
        '#0 b',
      ]);
    });
  });

  group('pending, markOffered and deleteEarlier', () {
    test('there are none without a file', () async {
      expect(await repository().pending(), isEmpty);
      expect(await repository().messageBody(' '), isNull);
    });

    test('marking offered hides them but keeps them for the cap', () async {
      await earlierRun(['#0 a', '#0 b']);
      final records = repository();

      expect(await records.markOffered(), isA<Ok<void>>());

      expect(await records.pending(), isEmpty);
      expect(await repository().pending(), isEmpty);
      expect(file().readAsStringSync(), contains('"offered":true'));
      await records.record(3, StackTrace.fromString('#0 c'));
      expect((await repository().pending()).single.frames, ['#0 c']);
    });

    test('marking offered with nothing pending writes nothing', () async {
      expect(await repository().markOffered(), isA<Ok<void>>());

      expect(file().existsSync(), isFalse);
    });

    test('deleting removes the records and the file', () async {
      await earlierRun(['#0 a']);
      final records = repository();

      expect(await records.deleteEarlier(), isA<Ok<void>>());

      expect(await records.pending(), isEmpty);
      expect(file().existsSync(), isFalse);
      expect(await repository().pending(), isEmpty);
    });

    test('deleting with no file is fine', () async {
      expect(await repository().deleteEarlier(), isA<Ok<void>>());
    });

    test('a record after deleting starts a new file', () async {
      await earlierRun(['#0 a']);
      final records = repository();
      await records.deleteEarlier();

      await records.record(2, StackTrace.fromString('#0 b'));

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
        expect(await repository().pending(), hasLength(1));
      });
    }

    test('a valid file over the size limit is ignored and deleted', () async {
      await earlierRun(['#0 a']);
      final padding = ' ' * CrashRecordStore.maxBytes;
      file().writeAsStringSync('${file().readAsStringSync()}$padding');

      expect(await repository().pending(), isEmpty);

      expect(file().existsSync(), isFalse);
    });

    test('a file that is not UTF-8 is ignored and deleted', () async {
      await earlierRun(['#0 a']);
      file().writeAsBytesSync([...file().readAsBytesSync(), 0xff, 0xfe]);

      expect(await repository().pending(), isEmpty);

      expect(file().existsSync(), isFalse);
    });

    test('a frame over the line limit makes the file corrupt', () async {
      await earlierRun(['#0 a']);
      final long = 'x' * (CrashRecord.maxLineLength + 1);
      file().writeAsStringSync(
        file().readAsStringSync().replaceFirst('#0 a', long),
      );

      expect(await repository().pending(), isEmpty);

      expect(file().existsSync(), isFalse);
    });

    test(
      'an error type over the length limit makes the file corrupt',
      () async {
        await earlierRun(['#0 a']);
        final long = 'T' * (CrashRecord.maxTypeLength + 1);
        file().writeAsStringSync(
          file().readAsStringSync().replaceFirst('"int"', '"$long"'),
        );

        expect(await repository().pending(), isEmpty);

        expect(file().existsSync(), isFalse);
      },
    );

    test('a file the store cannot read is left alone', () async {
      await Directory(file().path).create();
      final records = repository();

      expect(await records.pending(), isEmpty);
      expect(FileSystemEntity.isDirectorySync(file().path), isTrue);
    });

    test('a file at the limits is read', () async {
      await earlierRun(['x' * CrashRecord.maxLineLength]);

      final pending = await repository().pending();

      expect(pending.single.frames.single, hasLength(300));
    });
  });

  group('messageBody', () {
    test(
      'is the pending records, newest first, as the model puts them',
      () async {
        await earlierRun(['#0 a']);
        final earlier = repository();
        await earlier.record(ArgumentError('y'), StackTrace.fromString('#0 b'));

        final body = await repository().messageBody(' / ');

        expect(
          body,
          '2030-01-01T00:02:00.000Z / someos / v1 / ArgumentError\r\n#0 b'
          '\r\n\r\n'
          '2030-01-01T00:01:00.000Z / someos / v1 / int\r\n#0 a',
        );
      },
    );

    test('leaves out the records already offered', () async {
      await earlierRun(['#0 a']);
      await repository().markOffered();
      await earlierRun(['#0 b']);
      final records = repository();

      expect(await records.messageBody(' '), isNot(contains('#0 a')));
      expect(await records.messageBody(' '), contains('#0 b'));
    });

    test('is null once they are deleted', () async {
      await earlierRun(['#0 a']);
      final records = repository();
      await records.deleteEarlier();

      expect(await records.messageBody(' '), isNull);
    });
  });
}
