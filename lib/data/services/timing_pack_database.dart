import '../../domain/models/pack_failure.dart';
import '../../domain/models/word_segment.dart';
import 'pack_database.dart';

/// A timing pack's `timing.sqlite` (docs/CONTENT_PACKS.md, "Format version
/// 4"), opened read-only and immutable through [PackSqliteFile]. It runs only
/// queries and holds no text.
///
/// Failures are thrown as [PackFailure]s naming the file: those of
/// [PackSqliteFile.open], and [PackInconsistent] when [check] finds a row
/// that breaks the format.
final class TimingPackDatabase {
  TimingPackDatabase._(this._file);

  static TimingPackDatabase open(String path, {required int formatVersion}) =>
      TimingPackDatabase._(
        PackSqliteFile.open(
          path,
          formatVersion: formatVersion,
          schema:
              _schemas[formatVersion] ??
              (throw UnsupportedPackFormat(path, formatVersion)),
        ),
      );

  static const _schemas = {
    4: {
      'segment': (
        true,
        [
          ('surah', 'INTEGER', true, 1),
          ('ayah', 'INTEGER', true, 2),
          ('first_word', 'INTEGER', true, 3),
          ('last_word', 'INTEGER', true, 0),
          ('start_ms', 'INTEGER', true, 0),
          ('end_ms', 'INTEGER', true, 0),
        ],
      ),
    },
  };

  final PackSqliteFile _file;

  String get _path => _file.path;

  void close() => _file.close();

  /// The ayat that have a segment.
  int ayahCount() => _file.integer(
    'SELECT count(*) FROM (SELECT DISTINCT surah, ayah FROM segment)',
  );

  int segmentCount() => _file.integer('SELECT count(*) FROM segment');

  /// Refuses a file whose rows break the order rules: `first_word` from 1,
  /// `last_word` at least it, `0 <= start_ms < end_ms`, and per ayah in word
  /// order each segment after the last word of the one before it and
  /// starting at or after its end.
  void check() {
    final single = _file.integer(
      'SELECT count(*) FROM segment WHERE surah < 1 OR ayah < 1 '
      'OR first_word < 1 OR last_word < first_word '
      'OR start_ms < 0 OR end_ms <= start_ms',
    );
    if (single != 0) {
      throw PackInconsistent(_path, '$single segments break the row rules');
    }
    final ordered = _file.integer(
      'SELECT count(*) FROM (SELECT first_word, start_ms, '
      'lag(last_word) OVER w AS before_word, lag(end_ms) OVER w AS before_end '
      'FROM segment WINDOW w AS (PARTITION BY surah, ayah ORDER BY first_word)'
      ') WHERE before_word IS NOT NULL '
      'AND (first_word <= before_word OR start_ms < before_end)',
    );
    if (ordered != 0) {
      throw PackInconsistent(
        _path,
        '$ordered segments do not follow the one before them',
      );
    }
  }

  /// The segments of ayah [ayah] of [surah] in word order; empty when the
  /// pack has none for it.
  List<WordSegment> segmentsOf(int surah, int ayah) => [
    for (final row in _file.select(
      'SELECT first_word, last_word, start_ms, end_ms FROM segment '
      'WHERE surah = ? AND ayah = ? ORDER BY first_word',
      [surah, ayah],
    ))
      WordSegment(
        firstWord: row.integer(0),
        lastWord: row.integer(1),
        start: Duration(milliseconds: row.integer(2)),
        end: Duration(milliseconds: row.integer(3)),
      ),
  ];
}
