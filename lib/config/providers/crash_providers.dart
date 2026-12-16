import 'package:holyquran/config/dependencies.dart';
import 'package:holyquran/data/repositories/crash_record_repository.dart';

/// Provides the crash record repository that `main` made before the first
/// frame, so that the handlers that record unhandled errors and the offer
/// the user sees on the next start share one (NF-21).
AreaSetup crashProviders(CrashRecordRepository records) =>
    (dependencies) async =>
        dependencies.provide<CrashRecordRepository>(records);
