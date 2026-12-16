import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/data/models/crash_record_json.dart';
import 'package:holyquran/domain/models/crash_environment.dart';
import 'package:holyquran/domain/models/crash_record.dart';
import 'package:holyquran/utils/result.dart';

final _record = CrashRecord(
  time: DateTime.utc(2030, 1, 2, 3, 4, 5),
  errorType: 'StateError',
  frames: const ['#0 a', '#1 b'],
  environment: const CrashEnvironment(
    appVersion: '1.2.3',
    appBuild: '4',
    osName: 'someos',
    osVersion: 'v1',
    deviceModel: 'model-x',
  ),
  offered: true,
);

Map<String, Object?> _file(List<Object?> records) => {
  'format': 'holyquran-crash-records',
  'format_version': 1,
  'records': records,
};

List<CrashRecord>? _parsed(Object? json) =>
    switch (parseCrashRecords(json is String ? json : jsonEncode(json))) {
      Ok(:final value) => value,
      Failure() => null,
    };

void main() {
  test('a record survives the round trip', () {
    expect(_parsed(encodeCrashRecords([_record])), [_record]);
  });

  test('a part the app could not read is left out, not written empty', () {
    final bare = CrashRecord(
      time: DateTime.utc(2030),
      errorType: 'StateError',
      frames: const [],
    );

    final json = jsonDecode(encodeCrashRecords([bare])) as Map<String, Object?>;

    expect(
      ((json['records']! as List<Object?>).single as Map<String, Object?>).keys,
      unorderedEquals(['time', 'error_type', 'frames', 'offered']),
    );
    expect(_parsed(encodeCrashRecords([bare])), [bare]);
  });

  test('a record holds exactly the fields of D-243 (4)', () {
    final json =
        jsonDecode(encodeCrashRecords([_record])) as Map<String, Object?>;

    expect(
      ((json['records']! as List<Object?>).single as Map<String, Object?>).keys,
      unorderedEquals([
        'time',
        'app_version',
        'app_build',
        'os',
        'os_version',
        'device_model',
        'error_type',
        'frames',
        'offered',
      ]),
    );
  });

  test('a frame and a type at the limits are read', () {
    final atLimits = CrashRecord(
      time: _record.time,
      errorType: 'T' * CrashRecord.maxTypeLength,
      frames: ['f' * CrashRecord.maxLineLength],
    );

    expect(_parsed(encodeCrashRecords([atLimits])), [atLimits]);
  });

  group('is rejected as corrupt', () {
    final good =
        jsonDecode(encodeCrashRecords([_record])) as Map<String, Object?>;
    final entry =
        (good['records']! as List<Object?>).single as Map<String, Object?>;

    Map<String, Object?> without(String key) => {...entry}..remove(key);

    final cases = <String, Object?>{
      'text that is not JSON': 'not json {',
      'a list': <Object?>[],
      'an empty file': '',
      'a wrong format name': {..._file([]), 'format': 'other'},
      'a newer format version': {..._file([]), 'format_version': 2},
      'an unknown top-level field': {..._file([]), 'extra': 1},
      'records that are not a list': {
        ..._file([]),
        'records': <String, Object?>{},
      },
      'a record that is not an object': _file(['x']),
      'an unknown field in a record': _file([
        {...entry, 'message': 'x'},
      ]),
      'a missing time': _file([without('time')]),
      'an unreadable time': _file([
        {...entry, 'time': 'yesterday'},
      ]),
      'a missing error type': _file([without('error_type')]),
      'an error type that is not text': _file([
        {...entry, 'error_type': 3},
      ]),
      'frames that are not a list': _file([
        {...entry, 'frames': 'a'},
      ]),
      'a frame that is not text': _file([
        {
          ...entry,
          'frames': [1],
        },
      ]),
      'more frames than are kept': _file([
        {...entry, 'frames': List.filled(CrashRecord.maxFrames + 1, 'f')},
      ]),
      'a frame over the line limit': _file([
        {
          ...entry,
          'frames': ['f' * (CrashRecord.maxLineLength + 1)],
        },
      ]),
      'an error type over the length limit': _file([
        {...entry, 'error_type': 'T' * (CrashRecord.maxTypeLength + 1)},
      ]),
      'more records than are kept': _file(
        List.filled(CrashRecord.maxRecords + 1, entry),
      ),
      'an offered flag that is not a bool': _file([
        {...entry, 'offered': 'yes'},
      ]),
    };

    for (final MapEntry(:key, :value) in cases.entries) {
      test(key, () => expect(_parsed(value), isNull));
    }
  });
}
