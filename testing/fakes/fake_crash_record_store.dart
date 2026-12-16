import 'dart:async';
import 'dart:io';

import 'package:holyquran/data/services/crash_record_store.dart';
import 'package:holyquran/utils/result.dart';

/// A [CrashRecordStore] that keeps the file's text in memory. It counts the
/// writes and how many were in flight together, fails the next [readFailures]
/// reads or every write while [writeFails] is set, fails a delete that has
/// removed the file while [deleteFails] is set (it leaves the file when
/// [keepsFileOnDeleteFailure] is also set), and holds a write until
/// [writeGate] completes, when one is set.
final class FakeCrashRecordStore implements CrashRecordStore {
  String? text;
  int readFailures = 0;
  bool writeFails = false;
  bool deleteFails = false;
  bool keepsFileOnDeleteFailure = false;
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
    if (!(deleteFails && keepsFileOnDeleteFailure)) text = null;
    return deleteFails
        ? const Failure(FileSystemException('delete failed'))
        : const Ok(null);
  }
}
