import 'dart:io';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/config/crash_capture.dart';
import 'package:holyquran/config/dependencies.dart';
import 'package:holyquran/config/providers/crash_providers.dart';
import 'package:holyquran/data/repositories/crash_record_repository.dart';
import 'package:holyquran/data/services/crash_record_store.dart';

void main() {
  late Directory support;
  late CrashRecordRepository records;
  late FlutterExceptionHandler? savedFlutter;
  late ErrorCallback? savedPlatform;

  setUp(() async {
    savedFlutter = FlutterError.onError;
    savedPlatform = PlatformDispatcher.instance.onError;
    support = await Directory.systemTemp.createTemp('crash_capture_test');
    records = CrashRecordRepository(
      store: CrashRecordStore(supportDirectory: () async => support),
    );
  });

  tearDown(() async {
    FlutterError.onError = savedFlutter;
    PlatformDispatcher.instance.onError = savedPlatform;
    await support.delete(recursive: true);
  });

  test(
    'a Flutter error reaches the earlier handler, then is recorded',
    () async {
      final seen = <FlutterErrorDetails>[];
      FlutterError.onError = seen.add;
      installCrashCapture(records);

      final details = FlutterErrorDetails(
        exception: StateError('x'),
        stack: StackTrace.fromString('#0 a'),
      );
      FlutterError.onError!(details);

      expect(seen, [details]);
      final pending = await records.pending();
      expect(pending.single.errorType, 'StateError');
      expect(pending.single.frames, ['#0 a']);
    },
  );

  test('a platform error is recorded and the earlier answer stands', () async {
    PlatformDispatcher.instance.onError = (error, stack) => true;
    installCrashCapture(records);

    final handled = PlatformDispatcher.instance.onError!(
      ArgumentError('x'),
      StackTrace.fromString('#0 b'),
    );

    expect(handled, isTrue);
    expect((await records.pending()).single.errorType, 'ArgumentError');
  });

  test(
    'without an earlier platform handler the error stays unhandled',
    () async {
      PlatformDispatcher.instance.onError = null;
      installCrashCapture(records);

      final handled = PlatformDispatcher.instance.onError!(
        ArgumentError('x'),
        StackTrace.fromString('#0 b'),
      );

      expect(handled, isFalse);
      expect(await records.pending(), hasLength(1));
    },
  );

  test('a store that cannot write does not throw out of the handler', () async {
    final broken = CrashRecordRepository(
      store: CrashRecordStore(
        supportDirectory: () async => throw const FileSystemException('none'),
      ),
    );
    FlutterError.onError = (_) {};
    installCrashCapture(broken);

    FlutterError.onError!(FlutterErrorDetails(exception: StateError('x')));

    expect(await broken.pending(), isEmpty);
  });

  test('the environment holds what Dart reads and nothing it cannot', () {
    final environment = readCrashEnvironment();

    expect(environment.osName, Platform.operatingSystem);
    expect(environment.osVersion, Platform.operatingSystemVersion);
    expect(environment.appVersion, isNull);
    expect(environment.appBuild, isNull);
    expect(environment.deviceModel, isNull);
  });

  test('the version and build come from the defines; empty is absent', () {
    final given = readCrashEnvironment(version: '1.2.3', build: '45');
    final empty = readCrashEnvironment();

    expect(given.appVersion, '1.2.3');
    expect(given.appBuild, '45');
    expect(empty.appVersion, isNull);
    expect(empty.appBuild, isNull);
    expect(given.deviceModel, isNull);
  });

  test('the area provides the repository main made', () async {
    final providers = await buildDependencies(areas: [crashProviders(records)]);

    expect(providers, hasLength(1));
  });
}
