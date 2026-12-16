import 'crash_environment.dart';

/// One unhandled error, kept on the device so that the user may send it
/// (NF-21, D-243 (4)): when, what ran it, the kind of error and the frames of
/// its stack. It never holds the error's message, nor anything the user wrote,
/// read or chose, nor Quran text; the privacy guard proves it.
final class CrashRecord {
  /// A record as stored. Prefer [CrashRecord.capture], which caps what it is
  /// given.
  CrashRecord({
    required this.time,
    required this.errorType,
    required List<String> frames,
    this.environment = const CrashEnvironment(),
    this.offered = false,
  }) : frames = List.unmodifiable(frames);

  /// The record of [error] caught at [time], with its stack [stack].
  /// Only the error's runtime type name is read, never its message. The
  /// frames are the stack's first [maxFrames] non-blank lines, each cut at
  /// [maxLineLength] characters.
  factory CrashRecord.capture({
    required Object error,
    required StackTrace? stack,
    required DateTime time,
    CrashEnvironment environment = const CrashEnvironment(),
  }) => CrashRecord(
    time: time.toUtc(),
    errorType: _cut(error.runtimeType.toString(), maxTypeLength),
    frames: [
      for (final line in (stack?.toString() ?? '').split('\n'))
        if (line.trim().isNotEmpty) _cut(line.trimRight(), maxLineLength),
    ].take(maxFrames).toList(),
    environment: environment,
  );

  /// How many records are kept; the oldest go first.
  static const maxRecords = 5;
  static const maxFrames = 30;
  static const maxLineLength = 300;
  static const maxTypeLength = 100;

  final DateTime time;

  /// The error's runtime type name only.
  final String errorType;

  /// Stack lines as the runtime printed them, at most [maxFrames].
  final List<String> frames;

  final CrashEnvironment environment;

  /// The user has been offered to send it (D-243 (4)).
  final bool offered;

  CrashRecord asOffered() => CrashRecord(
    time: time,
    errorType: errorType,
    frames: frames,
    environment: environment,
    offered: true,
  );

  /// The message's lines for the user's mail app: one line of the time,
  /// version, system, device and error type apart by [separator], then the
  /// frames, one per line. A part the app could not read is left out. It
  /// carries no label, as `ErrorReport.messageBody` does not.
  String messageBody(String separator) => [
    [
      time.toIso8601String(),
      ?_version,
      ?environment.osName,
      ?environment.osVersion,
      ?environment.deviceModel,
      errorType,
    ].join(separator),
    ...frames,
  ].join('\r\n');

  String? get _version =>
      switch ((environment.appVersion, environment.appBuild)) {
        (final version?, final build?) => '$version+$build',
        (final version?, null) => version,
        (null, final build?) => build,
        (null, null) => null,
      };

  /// The message for [records], newest first as given, one after another.
  static String messageBodyOf(List<CrashRecord> records, String separator) =>
      records.map((record) => record.messageBody(separator)).join('\r\n\r\n');

  static String _cut(String text, int length) =>
      text.length <= length ? text : text.substring(0, length);

  bool _sameFrames(List<String> others) {
    if (others.length != frames.length) return false;
    for (var i = 0; i < frames.length; i++) {
      if (others[i] != frames[i]) return false;
    }
    return true;
  }

  @override
  bool operator ==(Object other) =>
      other is CrashRecord &&
      other.time == time &&
      other.errorType == errorType &&
      _sameFrames(other.frames) &&
      other.environment == environment &&
      other.offered == offered;

  @override
  int get hashCode => Object.hash(
    time,
    errorType,
    Object.hashAll(frames),
    environment,
    offered,
  );
}
