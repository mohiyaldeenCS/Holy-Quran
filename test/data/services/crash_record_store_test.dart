import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/data/services/crash_record_store.dart';
import 'package:holyquran/utils/result.dart';

void main() {
  late Directory support;
  late CrashRecordStore store;

  setUp(() async {
    support = await Directory.systemTemp.createTemp('crash_store_test');
    store = CrashRecordStore(supportDirectory: () async => support);
  });

  tearDown(() => support.delete(recursive: true));

  Future<String?> read() async => switch (await store.read()) {
    Ok(:final value) => value,
    Failure() => fail('read failed'),
  };

  test('reads null when there is no file', () async {
    expect(await read(), isNull);
  });

  test('writes the file in the support directory and reads it back', () async {
    expect(await store.write('synthetic'), isA<Ok<void>>());

    expect(await read(), 'synthetic');
    expect(
      File('${support.path}/${CrashRecordStore.fileName}').existsSync(),
      isTrue,
    );
  });

  test('replaces the file and leaves no temporary file', () async {
    await store.write('one');
    await store.write('two');

    expect(await read(), 'two');
    expect(support.listSync().map((e) => e.path.split('/').last), [
      CrashRecordStore.fileName,
    ]);
  });

  test('deletes the file, and deleting what is not there is fine', () async {
    await store.write('synthetic');

    expect(await store.delete(), isA<Ok<void>>());
    expect(await read(), isNull);
    expect(await store.delete(), isA<Ok<void>>());
  });

  group('a file that cannot be one the app wrote', () {
    File file() => File('${support.path}/${CrashRecordStore.fileName}');

    Future<void> failsAsCorrupt() async {
      final result = await store.read();
      expect(
        result,
        isA<Failure<String?>>().having(
          (failure) => failure.error,
          'error',
          isA<CrashRecordFileCorrupt>(),
        ),
      );
    }

    test('over the size limit is corrupt, though it is text', () async {
      file().writeAsStringSync(' ' * (CrashRecordStore.maxBytes + 1));

      await failsAsCorrupt();
    });

    test('of exactly the size limit is read', () async {
      file().writeAsStringSync(' ' * CrashRecordStore.maxBytes);

      expect(await read(), hasLength(CrashRecordStore.maxBytes));
    });

    test('that is not UTF-8 is corrupt', () async {
      file().writeAsBytesSync([0x7b, 0xff, 0xfe, 0x7d]);

      await failsAsCorrupt();
    });
  });

  test('a directory that cannot be found is a failure, not a throw', () async {
    final broken = CrashRecordStore(
      supportDirectory: () async => throw const FileSystemException('none'),
    );

    expect(await broken.read(), isA<Failure<String?>>());
    expect(await broken.write('x'), isA<Failure<void>>());
    expect(await broken.delete(), isA<Failure<void>>());
  });

  test('a directory that does not exist fails the write', () async {
    final missing = CrashRecordStore(
      supportDirectory: () async => Directory('${support.path}/none'),
    );

    expect(await missing.write('x'), isA<Failure<void>>());
  });
}
