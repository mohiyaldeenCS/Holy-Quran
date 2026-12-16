import 'dart:async';
import 'dart:math';

import '../../domain/models/crash_environment.dart';
import '../../domain/models/crash_record.dart';
import '../../utils/result.dart';
import '../models/crash_record_json.dart';
import '../services/crash_record_store.dart';

/// An error that is not an [Exception] stopped a change to the records.
final class CrashRecordFailed implements Exception {
  const CrashRecordFailed();
}

/// The last few unhandled errors, kept on the device (NF-21, D-243 (4),
/// D-286): [record] stores one, [pending] lists those of earlier runs that the
/// user has not been offered, [markOffered] and [deleteEarlier] settle them.
/// An error of this run is kept for the next start and never offered now.
/// Nothing is sent from here; the user's mail app sends [messageBody] through
/// the report repository.
///
/// The file is read once and kept; every change goes through one queue, so
/// that errors caught together do not overwrite each other. An error with the
/// type and first frame of one already recorded in this run is dropped, and
/// so is every error after [maxDistinctErrors] kinds, so that one that
/// repeats every frame does not rewrite the file every frame. A file that is
/// not exactly what [encodeCrashRecords] writes, or is too large or not UTF-8,
/// is ignored and deleted; one that cannot be read is treated as empty and
/// left alone.
final class CrashRecordRepository {
  CrashRecordRepository({
    required this._store,
    this._environment = const CrashEnvironment(),
    this._now = DateTime.now,
  });

  /// How many kinds of error one run records.
  static const maxDistinctErrors = 20;

  final CrashRecordStore _store;
  final CrashEnvironment _environment;
  final DateTime Function() _now;

  Future<void> _queue = Future<void>.value();
  List<CrashRecord>? _records;
  final _seen = <(String, String?)>{};

  /// How many of the newest records this run made; the rest are earlier.
  int _currentRun = 0;

  /// Stores [error] with its [stack], keeping the newest
  /// [CrashRecord.maxRecords]. Only the error's runtime type is read, never
  /// its message. It never throws: it runs inside the handlers of errors.
  /// A repeat of an error of this run is not stored and answers [Ok].
  Future<Result<void>> record(Object error, StackTrace? stack) {
    final CrashRecord record;
    try {
      record = CrashRecord.capture(
        error: error,
        stack: stack,
        time: _now(),
        environment: _environment,
      );
    } on Object {
      return Future.value(const Failure(CrashRecordFailed()));
    }
    final kind = (record.errorType, record.frames.firstOrNull);
    if (_seen.contains(kind) || _seen.length >= maxDistinctErrors) {
      return Future.value(const Ok(null));
    }
    _seen.add(kind);
    return _enqueue(() async {
      final records = [...await _load(), record];
      final kept = records.length > CrashRecord.maxRecords
          ? records.sublist(records.length - CrashRecord.maxRecords)
          : records;
      final saved = await _save(kept);
      if (saved is Ok) _currentRun = min(_currentRun + 1, kept.length);
      return saved;
    });
  }

  /// The records of earlier runs the user has not been offered, newest first.
  Future<List<CrashRecord>> pending() async {
    final result = await _enqueue(
      () async => Ok([
        for (final record in _earlier(await _load()).reversed)
          if (!record.offered) record,
      ]),
    );
    return switch (result) {
      Ok(:final value) => value,
      Failure() => const [],
    };
  }

  /// Marks every record of earlier runs as offered, so that none is offered
  /// again.
  Future<Result<void>> markOffered() => _enqueue(() async {
    final records = await _load();
    final earlier = _earlier(records);
    if (earlier.every((record) => record.offered)) return const Ok(null);
    return _save([
      for (final record in earlier) record.asOffered(),
      ...records.sublist(earlier.length),
    ]);
  });

  /// Deletes the records of earlier runs; those of this run stay for the next
  /// start. With none left the file is deleted too.
  Future<Result<void>> deleteEarlier() => _enqueue(() async {
    final records = await _load();
    final earlier = _earlier(records).length;
    if (earlier == records.length) {
      final result = await _store.delete();
      if (result is Ok) _records = const [];
      return result;
    }
    if (earlier == 0) return const Ok(null);
    return _save(records.sublist(earlier));
  });

  /// The prepared message of the pending records for the user's mail app,
  /// each as [CrashRecord.messageBody] puts it; null when there are none.
  Future<String?> messageBody(String separator) async {
    final records = await pending();
    return records.isEmpty
        ? null
        : CrashRecord.messageBodyOf(records, separator);
  }

  List<CrashRecord> _earlier(List<CrashRecord> records) =>
      records.sublist(0, records.length - min(_currentRun, records.length));

  Future<List<CrashRecord>> _load() async {
    final cached = _records;
    if (cached != null) return cached;
    final read = await _store.read();
    final List<CrashRecord> records;
    switch (read) {
      case Failure(error: CrashRecordFileCorrupt()):
        await _store.delete();
        records = const [];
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
