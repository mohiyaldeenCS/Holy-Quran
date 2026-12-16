import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'package:holyquran/data/repositories/crash_record_repository.dart';
import 'package:holyquran/domain/models/crash_environment.dart';

/// What the running app can tell about itself without a package: the
/// operating system's name and the version string Dart reads. The app's own
/// version and build, and the device model, have no source in the app yet and
/// stay absent (D-243 (4) forbids a new package; the lead decides).
CrashEnvironment readCrashEnvironment() => CrashEnvironment(
  osName: Platform.operatingSystem,
  osVersion: Platform.operatingSystemVersion,
);

/// Records unhandled errors in [records] (NF-21, D-243 (4)), after the
/// handlers that were set before: `FlutterError.onError` is called first and
/// `PlatformDispatcher.onError` keeps its answer, so that nothing else
/// changes, in debug included. [dispatcher] is the platform dispatcher whose
/// `onError` is chained, as [PlatformDispatcher.instance] in the app.
void installCrashCapture(
  CrashRecordRepository records, {
  PlatformDispatcher? dispatcher,
}) {
  final platform = dispatcher ?? PlatformDispatcher.instance;
  final previousFlutter = FlutterError.onError;
  FlutterError.onError = (details) {
    previousFlutter?.call(details);
    unawaited(records.record(details.exception, details.stack));
  };
  final previousPlatform = platform.onError;
  platform.onError = (error, stack) {
    unawaited(records.record(error, stack));
    return previousPlatform?.call(error, stack) ?? false;
  };
}
