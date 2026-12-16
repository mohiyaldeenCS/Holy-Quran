import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/domain/models/crash_environment.dart';
import 'package:holyquran/domain/models/crash_record.dart';

final _time = DateTime.utc(2030, 1, 2, 3, 4, 5);

final class _Secret implements Exception {
  @override
  String toString() => 'SYNTHETIC-MESSAGE-MARKER';
}

void main() {
  group('capture', () {
    test('keeps the runtime type name and never the message', () {
      final record = CrashRecord.capture(
        error: _Secret(),
        stack: StackTrace.fromString('#0 a (x.dart:1:1)'),
        time: _time,
      );

      expect(record.errorType, '_Secret');
      expect(record.toString(), isNot(contains('SYNTHETIC-MESSAGE-MARKER')));
      expect(record.messageBody(' '), isNot(contains('SYNTHETIC-MESSAGE')));
    });

    test('caps the frames at the first thirty non-blank lines', () {
      final stack = StackTrace.fromString(
        [for (var i = 0; i < 100; i++) '#$i frame$i\n\n'].join(),
      );

      final record = CrashRecord.capture(error: 1, stack: stack, time: _time);

      expect(record.frames, hasLength(CrashRecord.maxFrames));
      expect(record.frames.first, '#0 frame0');
      expect(record.frames.last, '#29 frame29');
    });

    test('cuts a long line and a long type name', () {
      final record = CrashRecord.capture(
        error: 1,
        stack: StackTrace.fromString('x' * 1000),
        time: _time,
      );

      expect(record.frames.single, hasLength(CrashRecord.maxLineLength));
    });

    test('a missing stack has no frames', () {
      final record = CrashRecord.capture(error: 1, stack: null, time: _time);

      expect(record.frames, isEmpty);
    });

    test('the time is kept in UTC', () {
      final record = CrashRecord.capture(
        error: 1,
        stack: null,
        time: DateTime(2030, 1, 2, 3, 4, 5),
      );

      expect(record.time.isUtc, isTrue);
    });

    test('the frames cannot be changed afterwards', () {
      final record = CrashRecord.capture(
        error: 1,
        stack: StackTrace.fromString('#0 a'),
        time: _time,
      );

      expect(() => record.frames.add('b'), throwsUnsupportedError);
    });
  });

  group('messageBody', () {
    const environment = CrashEnvironment(
      appVersion: '9.8.7',
      appBuild: '65',
      osName: 'someos',
      osVersion: 'v1',
      deviceModel: 'model-x',
    );

    test('puts the line of facts, then the frames, one per line', () {
      final record = CrashRecord(
        time: _time,
        errorType: 'StateError',
        frames: const ['#0 a', '#1 b'],
        environment: environment,
      );

      expect(
        record.messageBody(' | '),
        '2030-01-02T03:04:05.000Z | 9.8.7+65 | someos | v1 | model-x | '
        'StateError\r\n#0 a\r\n#1 b',
      );
    });

    test('leaves out what the app could not read', () {
      final record = CrashRecord(
        time: _time,
        errorType: 'StateError',
        frames: const [],
        environment: const CrashEnvironment(osName: 'someos', appBuild: '3'),
      );

      expect(
        record.messageBody(' '),
        '2030-01-02T03:04:05.000Z 3 someos StateError',
      );
    });

    test('several records follow one another, a blank line between', () {
      final a = CrashRecord(
        time: _time,
        errorType: 'A',
        frames: const ['#0 a'],
      );
      final b = CrashRecord(time: _time, errorType: 'B', frames: const []);

      expect(
        CrashRecord.messageBodyOf([a, b], ' '),
        '${a.messageBody(' ')}\r\n\r\n${b.messageBody(' ')}',
      );
    });
  });

  test('asOffered changes only the flag', () {
    final record = CrashRecord(
      time: _time,
      errorType: 'A',
      frames: const ['#0'],
    );

    expect(record.asOffered().offered, isTrue);
    expect(
      CrashRecord(
        time: _time,
        errorType: 'A',
        frames: const ['#0'],
        offered: true,
      ),
      record.asOffered(),
    );
  });
}
