import 'dart:async';
import 'dart:io';

import 'package:holyquran/data/services/crash_record_store.dart';
import 'package:holyquran/utils/result.dart';

/// A [CrashRecordStore] that keeps the file's text in memory. It counts the
/// writes and how many were in flight together, fails the next [readFailures]
/// reads or every write while [writeFails] is set, and holds a write until
/// [writeGate] completes, when one is set.
final class FakeCrashRecordStore implements CrashRecordStore {
  String? text;
  int readFailures = 0;
  bool writeFails = false;
  Completer<void>? writeGate;
  int writes = 0;
  int deletes = 0;
  int maxInFlight = 0;
  int _inFlight = 0;

  @override
  Future<Result<String?>> read() async {
    if (readFailures > 0) {
      readFailures--;
      return const Failure(FileSystemException('read failed'));
    }
    return Ok(text);
  }

  @override
  Future<Result<void>> write(String value) async {
    writes++;
    _inFlight++;
    if (_inFlight > maxInFlight) maxInFlight = _inFlight;
    try {
      await writeGate?.future;
      if (writeFails) return const Failure(FileSystemException('write failed'));
      text = value;
      return const Ok(null);
    } finally {
      _inFlight--;
    }
  }

  @override
  Future<Result<void>> delete() async {
    deletes++;
    text = null;
    return const Ok(null);
  }
}
