import 'dart:convert';

import '../../domain/models/crash_environment.dart';
import '../../domain/models/crash_record.dart';
import '../../utils/result.dart';

const _format = 'holyquran-crash-records';
const _formatVersion = 1;

const _fileKeys = {'format', 'format_version', 'records'};
const _recordKeys = {
  'time',
  'app_version',
  'app_build',
  'os',
  'os_version',
  'device_model',
  'error_type',
  'frames',
  'offered',
};

/// The JSON text of [records]: the only fields a record has, nothing else.
/// A part the app could not read is left out.
String encodeCrashRecords(List<CrashRecord> records) => jsonEncode({
  'format': _format,
  'format_version': _formatVersion,
  'records': [
    for (final record in records)
      {
        'time': record.time.toUtc().toIso8601String(),
        'app_version': ?record.environment.appVersion,
        'app_build': ?record.environment.appBuild,
        'os': ?record.environment.osName,
        'os_version': ?record.environment.osVersion,
        'device_model': ?record.environment.deviceModel,
        'error_type': record.errorType,
        'frames': record.frames,
        'offered': record.offered,
      },
  ],
});

/// The records [text] holds, or a [FormatException] when the file is not
/// exactly what [encodeCrashRecords] writes: not JSON, an unknown field, a
/// wrong type, more records or frames than are kept, or a frame or error type
/// longer than the record caps them.
Result<List<CrashRecord>> parseCrashRecords(String text) {
  try {
    final json = jsonDecode(text);
    if (json is! Map<String, Object?> ||
        !_fileKeys.containsAll(json.keys) ||
        json['format'] != _format ||
        json['format_version'] != _formatVersion ||
        json['records'] is! List<Object?>) {
      return const Failure(FormatException('not a crash record file'));
    }
    final records = [
      for (final entry in json['records']! as List<Object?>) _record(entry),
    ];
    if (records.length > CrashRecord.maxRecords) {
      return const Failure(FormatException('too many records'));
    }
    return Ok(records);
  } on FormatException catch (error) {
    return Failure(error);
  }
}

CrashRecord _record(Object? entry) {
  if (entry is! Map<String, Object?> || !_recordKeys.containsAll(entry.keys)) {
    throw const FormatException('not a record');
  }
  final frames = entry['frames'];
  if (frames is! List<Object?> ||
      frames.length > CrashRecord.maxFrames ||
      frames.any(
        (frame) => frame is! String || frame.length > CrashRecord.maxLineLength,
      )) {
    throw const FormatException('bad frames');
  }
  final offered = entry['offered'];
  if (offered is! bool) throw const FormatException('bad offered');
  final errorType = _required(entry, 'error_type');
  if (errorType.length > CrashRecord.maxTypeLength) {
    throw const FormatException('error type too long');
  }
  return CrashRecord(
    time: DateTime.parse(_required(entry, 'time')).toUtc(),
    errorType: errorType,
    frames: frames.cast<String>(),
    environment: CrashEnvironment(
      appVersion: _string(entry, 'app_version'),
      appBuild: _string(entry, 'app_build'),
      osName: _string(entry, 'os'),
      osVersion: _string(entry, 'os_version'),
      deviceModel: _string(entry, 'device_model'),
    ),
    offered: offered,
  );
}

String? _string(Map<String, Object?> entry, String key) => switch (entry[key]) {
  final String value => value,
  null => null,
  _ => throw FormatException('$key is not text'),
};

String _required(Map<String, Object?> entry, String key) =>
    _string(entry, key) ?? (throw FormatException('$key is missing'));
