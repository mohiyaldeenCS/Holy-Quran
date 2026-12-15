import 'dart:typed_data';

import '../../domain/models/ayah_span.dart';
import '../../domain/models/pack_failure.dart';
import '../../domain/models/pack_manifest.dart';
import '../../domain/models/page_geometry.dart';
import 'pack_database.dart';

/// The row of a part file's `part` table.
typedef PagesPartRow = ({
  int number,
  int firstPage,
  int lastPage,
  Uint8List shared,
});

/// A page's stored drawing and the hash of its canonical dump.
typedef PageDrawingRow = ({Uint8List blob, String dumpSha256});

/// The rows of each table of a part, for the counts of the manifest.
typedef PagesRowCounts = ({int ayat, int lines, int marks});

/// The first and last ayah a part has, in mushaf order.
typedef PagesAyahRange = ({(int, int) first, (int, int) last});

/// One part file of a pages pack, `pages-NN.sqlite` (docs/CONTENT_PACKS.md,
/// "Format version 5"), opened read-only and immutable through
/// [PackSqliteFile]. It runs only queries and holds no text.
///
/// Failures are thrown as [PackFailure]s naming the file: those of
/// [PackSqliteFile.open], and [PackInconsistent] when [check] finds a row
/// that breaks the format.
final class PagesPackDatabase {
  PagesPackDatabase._(this._file);

  static PagesPackDatabase open(String path, {required int formatVersion}) =>
      PagesPackDatabase._(
        PackSqliteFile.open(
          path,
          formatVersion: formatVersion,
          schema:
              _schemas[formatVersion] ??
              (throw UnsupportedPackFormat(path, formatVersion)),
        ),
      );

  static const _box = [
    ('left', 'INTEGER', true, 0),
    ('right', 'INTEGER', true, 0),
    ('top', 'INTEGER', true, 0),
    ('bottom', 'INTEGER', true, 0),
  ];

  static const _schemas = {
    5: {
      'part': (
        false,
        [
          ('number', 'INTEGER', false, 1),
          ('first_page', 'INTEGER', true, 0),
          ('last_page', 'INTEGER', true, 0),
          ('shared', 'BLOB', true, 0),
        ],
      ),
      'page': (
        false,
        [
          ('number', 'INTEGER', false, 1),
          ('drawing', 'BLOB', true, 0),
          ('drawing_sha256', 'TEXT', true, 0),
        ],
      ),
      'line': (
        true,
        [('page', 'INTEGER', true, 1), ('line', 'INTEGER', true, 2), ..._box],
      ),
      'ayah_line': (
        true,
        [
          ('surah', 'INTEGER', true, 1),
          ('ayah', 'INTEGER', true, 2),
          ('page', 'INTEGER', true, 0),
          ('line_start', 'INTEGER', true, 0),
          ('line_end', 'INTEGER', true, 0),
        ],
      ),
      'ayah_mark': (
        true,
        [
          ('surah', 'INTEGER', true, 1),
          ('ayah', 'INTEGER', true, 2),
          ('page', 'INTEGER', true, 0),
          ('line', 'INTEGER', true, 0),
          ..._box,
        ],
      ),
    },
  };

  final PackSqliteFile _file;

  String get _path => _file.path;

  void close() => _file.close();

  PagesRowCounts rowCounts() => (
    ayat: _file.integer('SELECT count(*) FROM ayah_line'),
    lines: _file.integer('SELECT count(*) FROM line'),
    marks: _file.integer('SELECT count(*) FROM ayah_mark'),
  );

  /// Refuses a file that is not [entry] (position [number] in the manifest's
  /// parts): its one `part` row, its pages `first_page`..`last_page` with no
  /// other, rows of `line`, `ayah_line` and `ayah_mark` only on those pages,
  /// one mark per ayah on its last line, boxes inside [layout]'s page, and a
  /// `drawing_sha256` of 64 lowercase hex digits for every page.
  void check(PagesPart entry, int number, PagesLayout layout) {
    final part = this.part();
    if (part.number != number ||
        part.firstPage != entry.firstPage ||
        part.lastPage != entry.lastPage) {
      throw PackInconsistent(
        _path,
        'part is not entry $number of the manifest',
      );
    }
    final pages = _file
        .select('SELECT count(*), min(number), max(number) FROM page')
        .single;
    if (pages.integer(0) != entry.lastPage - entry.firstPage + 1 ||
        pages.nullableInteger(1) != entry.firstPage ||
        pages.nullableInteger(2) != entry.lastPage) {
      throw PackInconsistent(_path, 'page is not the part\'s pages');
    }
    _expectNone(
      'SELECT count(*) FROM page WHERE length(drawing_sha256) != 64 '
          "OR drawing_sha256 GLOB '*[^0-9a-f]*'",
      [],
      'pages have a drawing_sha256 that is not lowercase hex SHA-256',
    );
    for (final table in const ['line', 'ayah_line', 'ayah_mark']) {
      _expectNone('SELECT count(*) FROM $table WHERE page < ? OR page > ?', [
        entry.firstPage,
        entry.lastPage,
      ], 'rows of $table lie outside the part');
    }
    _expectNone(
      'SELECT count(*) FROM ayah_line WHERE surah < 1 OR ayah < 1 '
          'OR line_start < 1 OR line_end < line_start OR line_end > ?',
      [layout.lines],
      'ayat have lines outside 1..${layout.lines}',
    );
    _expectNone('SELECT count(*) FROM line WHERE line < 1 OR line > ?', [
      layout.lines,
    ], 'lines are outside 1..${layout.lines}');
    for (final table in const ['line', 'ayah_mark']) {
      _expectNone(
        'SELECT count(*) FROM $table WHERE right <= left OR top <= bottom '
            'OR left < 0 OR bottom < 0 OR right > ? OR top > ?',
        [layout.pageWidth, layout.pageHeight],
        'boxes of $table are empty or outside the page',
      );
    }
    _expectNone(
      'SELECT count(*) FROM ayah_line a LEFT JOIN ayah_mark m '
          'ON m.surah = a.surah AND m.ayah = a.ayah '
          'WHERE m.surah IS NULL OR m.page != a.page OR m.line != a.line_end',
      [],
      'ayat have no mark on their last line',
    );
    final rows = rowCounts();
    if (rows.marks != rows.ayat) {
      throw PackInconsistent(_path, 'ayah_mark has rows no ayah owns');
    }
  }

  void _expectNone(String sql, List<Object?> parameters, String what) {
    final count = _file.integer(sql, parameters);
    if (count != 0) throw PackInconsistent(_path, '$count $what');
  }

  PagesPartRow part() {
    final rows = _file.select(
      'SELECT number, first_page, last_page, shared FROM part',
    );
    if (rows case [final row]) {
      return (
        number: row.integer(0),
        firstPage: row.integer(1),
        lastPage: row.integer(2),
        shared: row.nullableBytes(3)!,
      );
    }
    throw PackInconsistent(_path, 'part has ${rows.length} rows, not 1');
  }

  /// The drawing of [page]; null when the part has no such page.
  PageDrawingRow? drawingOf(int page) {
    final rows = _file.select(
      'SELECT drawing, drawing_sha256 FROM page WHERE number = ?',
      [page],
    );
    if (rows.isEmpty) return null;
    final row = rows.single;
    return (blob: row.nullableBytes(0)!, dumpSha256: row.string(1));
  }

  /// The ayat that lie on [page] with their marks, in mushaf order.
  List<PageAyah> ayatOf(int page) => [
    for (final row in _file.select(
      'SELECT a.surah, a.ayah, a.line_start, a.line_end, m.line, '
      'm.left, m.right, m.top, m.bottom FROM ayah_line a '
      'JOIN ayah_mark m ON m.surah = a.surah AND m.ayah = a.ayah '
      'WHERE a.page = ? ORDER BY a.surah, a.ayah',
      [page],
    ))
      PageAyah(
        surah: row.integer(0),
        ayah: row.integer(1),
        lineStart: row.integer(2),
        lineEnd: row.integer(3),
        markLine: row.integer(4),
        mark: _boxAt(row, 5),
      ),
  ];

  /// The box of each line of [page] that an ayah covers, by line number.
  Map<int, PageBox> linesOf(int page) => {
    for (final row in _file.select(
      'SELECT line, left, right, top, bottom FROM line WHERE page = ? '
      'ORDER BY line',
      [page],
    ))
      row.integer(0): _boxAt(row, 1),
  };

  /// The page of ayah [ayah] of [surah]; null when the part has none for it.
  int? pageOfAyah(int surah, int ayah) {
    final rows = _file.select(
      'SELECT page FROM ayah_line WHERE surah = ? AND ayah = ?',
      [surah, ayah],
    );
    return rows.isEmpty ? null : rows.single.integer(0);
  }

  /// The first and last ayah of the part in mushaf order; null when it has
  /// none.
  PagesAyahRange? ayahRange() {
    final first = _file.select(
      'SELECT surah, ayah FROM ayah_line ORDER BY surah, ayah LIMIT 1',
    );
    final last = _file.select(
      'SELECT surah, ayah FROM ayah_line ORDER BY surah DESC, ayah DESC LIMIT 1',
    );
    if (first.isEmpty) return null;
    return (
      first: (first.single.integer(0), first.single.integer(1)),
      last: (last.single.integer(0), last.single.integer(1)),
    );
  }

  static PageBox _boxAt(PackRow row, int column) => PageBox(
    left: row.integer(column),
    right: row.integer(column + 1),
    top: row.integer(column + 2),
    bottom: row.integer(column + 3),
  );
}
