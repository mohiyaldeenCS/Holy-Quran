import 'dart:io';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/config/crash_capture.dart';
import 'package:holyquran/config/dependencies.dart';
import 'package:holyquran/config/providers/crash_providers.dart';
import 'package:holyquran/data/repositories/crash_record_repository.dart';
import 'package:holyquran/data/services/crash_record_store.dart';
import 'package:holyquran/domain/models/crash_record.dart';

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

  /// What the next start would be offered: the errors of this run are not.
  /// The handlers do not wait for their writes; asking [records] queues
  /// behind them.
  Future<List<CrashRecord>> later() async {
    await records.pending();
    return CrashRecordRepository(
      store: CrashRecordStore(supportDirectory: () async => support),
    ).pending();
  }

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
      final pending = await later();
      expect(pending.single.errorType, 'StateError');
      expect(pending.single.frames, ['#0 a']);
    },
  );

  group('an error that did not stop the app', () {
    test('a silent Flutter error is passed on and not recorded', () async {
      final seen = <FlutterErrorDetails>[];
      FlutterError.onError = seen.add;
      installCrashCapture(records);

      final details = FlutterErrorDetails(
        exception: StateError('x'),
        stack: StackTrace.fromString('#0 a'),
        silent: true,
      );
      FlutterError.onError!(details);

      expect(seen, [details]);
      expect(await later(), isEmpty);
    });

    test('a loud one is recorded', () async {
      FlutterError.onError = (_) {};
      installCrashCapture(records);

      FlutterError.onError!(
        FlutterErrorDetails(
          exception: StateError('x'),
          stack: StackTrace.fromString('#0 a'),
        ),
      );

      expect(await later(), hasLength(1));
    });
  });

  group('an error that repeats every frame', () {
    test('is recorded once, from either handler', () async {
      FlutterError.onError = (_) {};
      installCrashCapture(records);

      for (var i = 0; i < 100; i++) {
        FlutterError.onError!(
          FlutterErrorDetails(
            exception: StateError('$i'),
            stack: StackTrace.fromString('#0 a'),
          ),
        );
        PlatformDispatcher.instance.onError!(
          StateError('$i'),
          StackTrace.fromString('#0 a'),
        );
      }

      expect(await later(), hasLength(1));
    });
  });

  test('a platform error is recorded and the earlier answer stands', () async {
    PlatformDispatcher.instance.onError = (error, stack) => true;
    installCrashCapture(records);

    final handled = PlatformDispatcher.instance.onError!(
      ArgumentError('x'),
      StackTrace.fromString('#0 b'),
    );

    expect(handled, isTrue);
    expect((await later()).single.errorType, 'ArgumentError');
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
      expect(await later(), hasLength(1));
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
