import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:holyquran/data/models/pack_manifest_json.dart' show pagesPackId;
import 'package:sqlite3/sqlite3.dart';

import 'hqpath_encoder.dart';
import 'synthetic_files.dart';
import 'synthetic_flat_page.dart';
import 'synthetic_pages_manifest.dart';

// A synthetic pages pack (docs/CONTENT_PACKS.md, "Format version 5"): 604
// pages of made-up shapes, two ayat on each, in thirty parts. The ayah
// numbers, lines and boxes are invented and follow the format's rules; no
// Quran text and no page data is in it.

/// The ayat of page [page]: two, numbered so that they rise over the pages
/// and so over the mushaf.
List<({int surah, int ayah})> syntheticPagesAyat(int page) {
  final surah = (page - 1) ~/ 10 + 1;
  final first = (page - 1) % 10 * 2 + 1;
  return [(surah: surah, ayah: first), (surah: surah, ayah: first + 1)];
}

/// The lines of [page]: 8 on the first two pages and 15 on the others.
int syntheticPagesLineCount(int page) => page <= 2 ? 8 : pagesLines;

/// The line the first ayah of [page] ends on, and the second begins on.
int syntheticPagesSharedLine(int page) =>
    syntheticPagesLineCount(page) ~/ 2 + 1;

/// The `top` and `bottom` of line [line]: lines of 30,000 that touch.
(int top, int bottom) syntheticPagesLineSpan(int line) {
  final top = 540000 - (line - 1) * 30000;
  return (top, top - 30000);
}

const syntheticPagesLineLeft = 20000;
const syntheticPagesLineRight = 362000;

/// The `left` and `right` of the mark of the first ayah, on the shared line.
const syntheticPagesFirstMark = (left: 220000, right: 235000);

/// The `left` and `right` of the mark of the second ayah, on its last line.
const syntheticPagesSecondMark = (left: 30000, right: 45000);

/// The pages of the synthetic pack: four different drawings in turn.
List<List<FlatOp>> syntheticPagesFlat(int first, int last, {int shift = 0}) => [
  for (var page = first; page <= last; page++)
    syntheticFlatPage((page + shift) % 4),
];

const _schema = [
  '''
CREATE TABLE part (
  number     INTEGER PRIMARY KEY,
  first_page INTEGER NOT NULL,
  last_page  INTEGER NOT NULL,
  shared     BLOB NOT NULL
) STRICT''',
  '''
CREATE TABLE page (
  number         INTEGER PRIMARY KEY,
  drawing        BLOB NOT NULL,
  drawing_sha256 TEXT NOT NULL
) STRICT''',
  '''
CREATE TABLE line (
  page   INTEGER NOT NULL REFERENCES page(number),
  line   INTEGER NOT NULL,
  left   INTEGER NOT NULL,
  right  INTEGER NOT NULL,
  top    INTEGER NOT NULL,
  bottom INTEGER NOT NULL,
  PRIMARY KEY (page, line)
) STRICT, WITHOUT ROWID''',
  '''
CREATE TABLE ayah_line (
  surah      INTEGER NOT NULL,
  ayah       INTEGER NOT NULL,
  page       INTEGER NOT NULL REFERENCES page(number),
  line_start INTEGER NOT NULL,
  line_end   INTEGER NOT NULL,
  PRIMARY KEY (surah, ayah)
) STRICT, WITHOUT ROWID''',
  '''
CREATE TABLE ayah_mark (
  surah  INTEGER NOT NULL,
  ayah   INTEGER NOT NULL,
  page   INTEGER NOT NULL REFERENCES page(number),
  line   INTEGER NOT NULL,
  left   INTEGER NOT NULL,
  right  INTEGER NOT NULL,
  top    INTEGER NOT NULL,
  bottom INTEGER NOT NULL,
  PRIMARY KEY (surah, ayah),
  FOREIGN KEY (surah, ayah) REFERENCES ayah_line(surah, ayah)
) STRICT, WITHOUT ROWID''',
];

final class SyntheticPagesPack {
  SyntheticPagesPack({
    required this.directory,
    required this.manifest,
    required this.manifestFile,
  });

  /// `<root>/pages-kfgqpc-1441/<version>`.
  final Directory directory;
  final Map<String, Object?> manifest;
  final File manifestFile;

  File part(int number) => File('${directory.path}/${pagesPartFile(number)}');

  /// The `parts` entry of [number], as written to the manifest.
  Map<String, Object?> partEntry(int number) =>
      (manifest['parts']! as List<Object?>)[number - 1]!
          as Map<String, Object?>;
}

/// Writes `<root>/pages-kfgqpc-1441/<version>/` with its manifest and thirty
/// parts, and returns it. [changed] gives the parts whose drawings differ from
/// the same part of another build, so that an update reuses the rest.
/// With [only], the other parts are left unwritten and listed with a made-up
/// size and hash, for tests that read one part. [foreignKeys] false lets
/// [editPart] write rows that break a reference. [editPart] changes a part's rows inside its transaction, before the file
/// is hashed; [edit] changes the manifest after the entries are filled in.
/// [drawingOf] gives the operators a page is drawn with instead of the
/// synthetic ones; null keeps them.
Future<SyntheticPagesPack> buildSyntheticPagesPack(
  Directory root, {
  int version = 1,
  int userVersion = 5,
  Set<int> changed = const {},
  Set<int>? only,
  bool foreignKeys = true,
  Map<String, String>? digests,
  void Function(int number, Database db)? editPart,
  void Function(Map<String, Object?> manifest)? edit,
  List<FlatOp>? Function(int page)? drawingOf,
}) async {
  final directory = Directory('${root.path}/$pagesPackId/$version');
  if (directory.existsSync()) directory.deleteSync(recursive: true);
  directory.createSync(recursive: true);
  final entries = <Map<String, Object?>>[];
  var lines = 0;
  for (var number = 1; number <= pagesPartFirstPages.length; number++) {
    final first = pagesPartFirstPage(number);
    final last = pagesPartLastPage(number);
    if (only != null && !only.contains(number)) {
      entries.add({
        'file': pagesPartFile(number),
        'first_page': first,
        'last_page': last,
        'bytes': 1,
        'sha256': '0' * 64,
      });
      continue;
    }
    final flat = syntheticPagesFlat(
      first,
      last,
      shift: changed.contains(number) ? 1 : 0,
    );
    final encoded = encodePart([
      for (var page = first; page <= last; page++)
        drawingOf?.call(page) ?? flat[page - first],
    ]);
    final file = File('${directory.path}/${pagesPartFile(number)}');
    writePackFile(
      file,
      userVersion: userVersion,
      foreignKeys: foreignKeys,
      schema: _schema,
      fill: (db) {
        _fill(db, number, first, last, encoded);
        editPart?.call(number, db);
      },
    );
    lines += [
      for (var page = first; page <= last; page++)
        syntheticPagesLineCount(page),
    ].fold(0, (sum, count) => sum + count);
    final bytes = await file.readAsBytes();
    entries.add({
      'file': pagesPartFile(number),
      'first_page': first,
      'last_page': last,
      'bytes': bytes.length,
      'sha256': sha256.convert(bytes).toString(),
    });
  }
  final manifest = syntheticPagesManifest(
    version: version,
    digests: digests,
    parts: entries,
    counts: {
      'pages': pagesPageCount,
      'ayat': 2 * pagesPageCount,
      'lines': lines,
      'marks': 2 * pagesPageCount,
    },
  );
  edit?.call(manifest);
  await writeManifest(directory, manifest);
  return SyntheticPagesPack(
    directory: directory,
    manifest: manifest,
    manifestFile: File('${directory.path}/$manifestFileName'),
  );
}

void _fill(Database db, int number, int first, int last, EncodedPart encoded) {
  db.execute('INSERT INTO part VALUES (?, ?, ?, ?)', [
    number,
    first,
    last,
    encoded.shared,
  ]);
  final page = db.prepare('INSERT INTO page VALUES (?, ?, ?)');
  final line = db.prepare('INSERT INTO line VALUES (?, ?, ?, ?, ?, ?)');
  final ayahLine = db.prepare('INSERT INTO ayah_line VALUES (?, ?, ?, ?, ?)');
  final mark = db.prepare(
    'INSERT INTO ayah_mark VALUES (?, ?, ?, ?, ?, ?, ?, ?)',
  );
  for (var p = first; p <= last; p++) {
    final index = p - first;
    page.execute([p, encoded.drawings[index], encoded.drawingSha256[index]]);
    final count = syntheticPagesLineCount(p);
    final shared = syntheticPagesSharedLine(p);
    for (var l = 1; l <= count; l++) {
      final (top, bottom) = syntheticPagesLineSpan(l);
      line.execute([
        p,
        l,
        syntheticPagesLineLeft,
        syntheticPagesLineRight,
        top,
        bottom,
      ]);
    }
    final [one, two] = syntheticPagesAyat(p);
    ayahLine
      ..execute([one.surah, one.ayah, p, 1, shared])
      ..execute([two.surah, two.ayah, p, shared, count]);
    for (final (ayah, markLine, box) in [
      (one, shared, syntheticPagesFirstMark),
      (two, count, syntheticPagesSecondMark),
    ]) {
      final (top, bottom) = syntheticPagesLineSpan(markLine);
      mark.execute([
        ayah.surah,
        ayah.ayah,
        p,
        markLine,
        box.left,
        box.right,
        top - 5000,
        bottom + 5000,
      ]);
    }
  }
  for (final statement in [page, line, ayahLine, mark]) {
    statement.close();
  }
}

/// The manifest of [pack] with its `parts` entry of [number] fitted to the
/// file as it is now, so that the file passes its size and hash.
Future<void> refitPart(SyntheticPagesPack pack, int number) async {
  final bytes = await pack.part(number).readAsBytes();
  pack.partEntry(number)
    ..['bytes'] = bytes.length
    ..['sha256'] = sha256.convert(bytes).toString();
  await writeManifest(pack.directory, pack.manifest);
}
