import 'dart:async';

import '../../domain/models/crash_environment.dart';
import '../../domain/models/crash_record.dart';
import '../../utils/result.dart';
import '../models/crash_record_json.dart';
import '../services/crash_record_store.dart';

/// An error that is not an [Exception] stopped a change to the records.
final class CrashRecordFailed implements Exception {
  const CrashRecordFailed();
}

/// The last few unhandled errors, kept on the device (NF-21, D-243 (4)):
/// [record] stores one, [pending] lists those the user has not been offered,
/// [markOffered] and [deleteAll] settle them. Nothing is sent from here; the
/// user's mail app sends [messageBody] through the report repository.
///
/// The file is read once and kept; every change goes through one queue, so
/// that errors caught together do not overwrite each other. A file that is
/// not exactly what [encodeCrashRecords] writes is ignored and deleted; one
/// that cannot be read is treated as empty and left alone.
final class CrashRecordRepository {
  CrashRecordRepository({
    required this._store,
    this._environment = const CrashEnvironment(),
    this._now = DateTime.now,
  });

  final CrashRecordStore _store;
  final CrashEnvironment _environment;
  final DateTime Function() _now;

  Future<void> _queue = Future<void>.value();
  List<CrashRecord>? _records;

  /// Stores [error] with its [stack], keeping the newest
  /// [CrashRecord.maxRecords]. Only the error's runtime type is read, never
  /// its message. It never throws: it runs inside the handlers of errors.
  Future<Result<void>> record(Object error, StackTrace? stack) =>
      _enqueue(() async {
        final record = CrashRecord.capture(
          error: error,
          stack: stack,
          time: _now(),
          environment: _environment,
        );
        final records = [...await _load(), record];
        return _save(
          records.length > CrashRecord.maxRecords
              ? records.sublist(records.length - CrashRecord.maxRecords)
              : records,
        );
      });

  /// The records the user has not been offered, newest first.
  Future<List<CrashRecord>> pending() async {
    final result = await _enqueue(
      () async => Ok([
        for (final record in (await _load()).reversed)
          if (!record.offered) record,
      ]),
    );
    return switch (result) {
      Ok(:final value) => value,
      Failure() => const [],
    };
  }

  /// Marks every record as offered, so that none is offered again.
  Future<Result<void>> markOffered() => _enqueue(() async {
    final records = await _load();
    if (records.every((record) => record.offered)) return const Ok(null);
    return _save([for (final record in records) record.asOffered()]);
  });

  /// Deletes every record and the file.
  Future<Result<void>> deleteAll() => _enqueue(() async {
    final result = await _store.delete();
    if (result is Ok) _records = const [];
    return result;
  });

  /// The prepared message of the pending records for the user's mail app,
  /// each as [CrashRecord.messageBody] puts it; null when there are none.
  Future<String?> messageBody(String separator) async {
    final records = await pending();
    return records.isEmpty
        ? null
        : CrashRecord.messageBodyOf(records, separator);
  }

  Future<List<CrashRecord>> _load() async {
    final cached = _records;
    if (cached != null) return cached;
    final read = await _store.read();
    final List<CrashRecord> records;
    switch (read) {
      case Failure():
        // Not cached: the file may be readable next time.
        return const [];
      case Ok(value: null):
        records = const [];
      case Ok(:final value?):
        switch (parseCrashRecords(value)) {
          case Ok(value: final parsed):
            records = parsed;
          case Failure():
            await _store.delete();
            records = const [];
        }
    }
    return _records = records;
  }

  Future<Result<void>> _save(List<CrashRecord> records) async {
    final result = await _store.write(encodeCrashRecords(records));
    if (result is Ok) _records = records;
    return result;
  }

  Future<Result<T>> _enqueue<T>(Future<Result<T>> Function() action) {
    final done = _queue.then((_) async {
      try {
        return await action();
      } on Object catch (error) {
        return Failure<T>(
          error is Exception ? error : const CrashRecordFailed(),
        );
      }
    });
    _queue = done.then((_) {});
    return done;
  }
}
