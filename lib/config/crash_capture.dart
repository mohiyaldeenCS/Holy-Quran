import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'package:holyquran/data/repositories/crash_record_repository.dart';
import 'package:holyquran/domain/models/crash_environment.dart';

const _version = String.fromEnvironment('HOLYQURAN_APP_VERSION');
const _build = String.fromEnvironment('HOLYQURAN_APP_BUILD');

/// What the running app can tell about itself without a package: the
/// operating system's name and the version string Dart reads, and the app's
/// version and build when the release build passed them as defines
/// (`tools/release/apk.sh`, D-286); an empty define is absent. The device
/// model has no source in the app and stays absent.
///
/// [version] and [build] are the defines, a parameter so that a test can give
/// them.
CrashEnvironment readCrashEnvironment({
  String version = _version,
  String build = _build,
}) => CrashEnvironment(
  appVersion: version.isEmpty ? null : version,
  appBuild: build.isEmpty ? null : build,
  osName: Platform.operatingSystem,
  osVersion: Platform.operatingSystemVersion,
);

/// Records unhandled errors in [records] (NF-21, D-243 (4)), after the
/// handlers that were set before: `FlutterError.onError` is called first and
/// `PlatformDispatcher.onError` keeps its answer, so that nothing else
/// changes, in debug included. A silent Flutter error did not stop the app
/// and is not recorded. [dispatcher] is the platform dispatcher whose
/// `onError` is chained, as [PlatformDispatcher.instance] in the app.
void installCrashCapture(
  CrashRecordRepository records, {
  PlatformDispatcher? dispatcher,
}) {
  final platform = dispatcher ?? PlatformDispatcher.instance;
  final previousFlutter = FlutterError.onError;
  FlutterError.onError = (details) {
    previousFlutter?.call(details);
    if (!details.silent) {
      unawaited(records.record(details.exception, details.stack));
    }
  };
  final previousPlatform = platform.onError;
  platform.onError = (error, stack) {
    unawaited(records.record(error, stack));
    return previousPlatform?.call(error, stack) ?? false;
  };
}
