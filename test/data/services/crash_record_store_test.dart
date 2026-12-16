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
