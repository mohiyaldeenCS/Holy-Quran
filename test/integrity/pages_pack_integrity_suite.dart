import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/data/models/pack_manifest_json.dart';
import 'package:holyquran/data/repositories/local_pack_repository.dart';
import 'package:holyquran/data/repositories/mushaf_page_repository.dart';
import 'package:holyquran/data/services/hqpath/hqpath.dart';
import 'package:holyquran/data/services/manifest_signature.dart';
import 'package:holyquran/data/services/pack_file_service.dart';
import 'package:holyquran/data/services/pages_pack_database.dart';
import 'package:holyquran/domain/models/ayah_span.dart';
import 'package:holyquran/domain/models/installed_pack.dart';
import 'package:holyquran/domain/models/pack_failure.dart';
import 'package:holyquran/domain/models/pack_integrity.dart';
import 'package:holyquran/domain/models/pack_manifest.dart';
import 'package:holyquran/domain/models/page_drawing.dart';
import 'package:holyquran/domain/models/page_geometry.dart';
import 'package:holyquran/domain/models/page_operator.dart';
import 'package:holyquran/domain/models/pages_binding.dart';
import 'package:holyquran/domain/models/quran_address.dart';
import 'package:holyquran/domain/models/verified_pack.dart';
import 'package:holyquran/utils/result.dart';

import '../../testing/packs/raw_pack.dart';
import '../../testing/packs/synthetic_pack.dart'
    show manifestFileName, textFileName;
import 'pack_integrity_suite.dart'
    show expectNoProblems, requireSignatureDefined, verifyForSuite;

// The integrity suite for a pages pack (docs/CONTENT_PACKS.md, "Format
// version 5" and "Verification by the app"), run by tools/release/pages-pack.sh
// on the unsigned pack it has built:
//
//   flutter test test/integrity/pages_pack_integrity_suite.dart
//     --dart-define=HOLYQURAN_PAGES_PACK_DIR=<pages-kfgqpc-1441/version>
//     --dart-define=HOLYQURAN_PACK_DIR=<the base text pack's directory>
//
// The pages pack is read through the app's own code: the manifest parser, the
// part reader, the drawing decoder and the page repository. There is no
// second decoder, and nothing is adjusted: a mismatch is reported with where
// it is, and the suite fails. The pack holds geometry and outlines, no text.
// The text pack is read only for the number of ayat of each surah, through the
// test helper RawPack, not through the app's reader.

const _givenPagesPack = String.fromEnvironment('HOLYQURAN_PAGES_PACK_DIR');
const _givenTextPack = String.fromEnvironment('HOLYQURAN_PACK_DIR');

/// Pages 1 and 2 are drawn with 8 lines (docs/CONTENT_PACKS.md, "Manifest").
const _shortPages = 2;
const _shortPageLines = 8;

/// A real pack has 604 pages of outlines to decode, twice.
const _timeout = Timeout(Duration(minutes: 20));

/// A pages pack built by a tool, and the text pack it was checked against.
final class PagesPackUnderTest {
  PagesPackUnderTest._({
    required this.directory,
    required this.textDirectory,
    required this.verification,
    required this.expectedPages,
    required this.expectedParts,
    required this.manifestResult,
    required this.textManifestResult,
    required this.textAyat,
  });

  /// Loads the pack in [directory] and the text pack in [textDirectory].
  /// [pages] and [parts] are the format's page and part counts, which the
  /// manifest must have.
  static Future<PagesPackUnderTest> load(
    String directory,
    String textDirectory, {
    int pages = 604,
    int parts = 30,
    bool requireSignature = false,
  }) async {
    final verification = await verifyForSuite(
      directory,
      requireSignature: requireSignature,
    );
    final text = RawPack.open(File('$textDirectory/$textFileName'));
    final List<(int, int)> ayat;
    try {
      ayat = [
        for (final surah in text.surahs())
          for (var ayah = 1; ayah <= surah.ayahCount; ayah++)
            (surah.number, ayah),
      ];
    } finally {
      text.close();
    }
    return PagesPackUnderTest._(
      directory: directory,
      textDirectory: textDirectory,
      verification: verification,
      expectedPages: pages,
      expectedParts: parts,
      manifestResult: parsePackManifest(
        File('$directory/$manifestFileName').readAsBytesSync(),
        pack: directory,
      ),
      textManifestResult: parsePackManifest(
        File('$textDirectory/$manifestFileName').readAsBytesSync(),
        pack: textDirectory,
      ),
      textAyat: ayat,
    );
  }

  final String directory;
  final String textDirectory;
  final Result<VerifiedPack> verification;
  final int expectedPages;
  final int expectedParts;
  final Result<PackManifest> manifestResult;
  final Result<PackManifest> textManifestResult;

  /// Every ayah of the text pack, in mushaf order.
  final List<(int, int)> textAyat;

  final _databases = <int, PagesPackDatabase?>{};
  final _ayat = <int, List<PageAyah>>{};
  final _lines = <int, Map<int, PageBox>>{};
  final _openFailures = <int, PackFailure>{};
  final _closers = <void Function()>[];

  PackManifest get manifest => switch (manifestResult) {
    Ok(:final value) => value,
    Failure(:final error) => fail('The manifest was not parsed: $error'),
  };

  PackManifest get textManifest => switch (textManifestResult) {
    Ok(:final value) => value,
    Failure(:final error) => fail(
      'The text pack manifest was not parsed: $error',
    ),
  };

  PagesLayout get layout => manifest.pagesLayout;

  /// The lines a page is drawn with.
  int linesOf(int page) => page <= _shortPages ? _shortPageLines : layout.lines;

  /// Part [index] (from 0) opened by the production reader, or null when the
  /// reader refuses it; [openFailureOf] says why. Anything but the reader's
  /// refusal is a fault of the test and surfaces.
  PagesPackDatabase? database(int index) => _databases.putIfAbsent(index, () {
    try {
      final opened = PagesPackDatabase.open(
        '$directory/${layout.parts[index].file}',
        formatVersion: manifest.formatVersion,
      );
      _onClose(opened.close);
      return opened;
    } on PackFailure catch (failure) {
      _openFailures[index] = failure;
      return null;
    }
  });

  /// Why the reader refused part [index] (from 0); null when it opened.
  PackFailure? openFailureOf(int index) => _openFailures[index];

  /// The part the manifest puts [page] in, opened; null when there is none.
  PagesPackDatabase? databaseOf(int page) {
    final index = layout.parts.indexWhere((part) => part.holds(page));
    return index < 0 ? null : database(index);
  }

  /// The ayat of [page] with their marks, as its part holds them.
  List<PageAyah> ayatOn(int page) =>
      _ayat[page] ??= databaseOf(page)?.ayatOf(page) ?? const [];

  /// The line rows of [page].
  Map<int, PageBox> lineRowsOn(int page) =>
      _lines[page] ??= databaseOf(page)?.linesOf(page) ?? const {};

  void _onClose(void Function() close) => _closers.add(close);

  void close() {
    for (final close in _closers) {
      close();
    }
  }
}

typedef PagesPackCheck = Future<List<String>> Function(PagesPackUnderTest pack);

String _surahAyah((int, int) ayah) => '${ayah.$1}:${ayah.$2}';

/// Defines the tests of [pagesPackChecks] for the pages pack in the
/// directory [packDirectory] completes with, against the text pack in
/// [textPackDirectory].
void definePagesPackIntegritySuite(
  String description,
  Future<String> Function() packDirectory,
  Future<String> Function() textPackDirectory, {
  bool requireSignature = false,
}) {
  group(description, () {
    PagesPackUnderTest? loaded;
    PagesPackUnderTest pack() => loaded ?? fail('The pack was not loaded.');

    setUpAll(
      () async => loaded = await PagesPackUnderTest.load(
        await packDirectory(),
        await textPackDirectory(),
        requireSignature: requireSignature,
      ),
    );
    tearDownAll(() => loaded?.close());

    test('passes verification', () {
      final verification = pack().verification;
      expect(
        verification,
        isA<Ok<VerifiedPack>>(),
        reason: switch (verification) {
          Failure(:final error) => '$error',
          Ok() => null,
        },
      );
    });

    for (final MapEntry(key: name, value: check) in pagesPackChecks.entries) {
      test(
        name,
        timeout: _timeout,
        () async => expectNoProblems(await check(pack())),
      );
    }
  });
}

final pagesPackChecks = <String, PagesPackCheck>{
  'has a format 5 manifest the app parses, with its parts in order':
      manifestProblems,
  'has parts of the sizes and SHA-256 the manifest lists': partFileProblems,
  'is bound to the text pack, and not to one with an altered digest':
      bindingProblems,
  'opens every part with the production reader': partOpenProblems,
  'holds pages 1 to 604 once each, in order across the parts':
      pageCoverageProblems,
  'decodes every page to a drawing that paints, with the hash its part lists':
      drawingProblems,
  'gives every ayah of the text pack one page and one mark on its last line':
      ayahMarkProblems,
  'lays the ayat out in the order of the text pack, their lines and marks in '
          'reading order':
      ayahOrderProblems,
  'has lines within 1 to 15, marks on their lines, boxes inside the page':
      geometryProblems,
  'is read by the repository as the part rows say: pageOf and spans':
      repositoryProblems,
};

/// The part names, their order and their cover of the pages are refused by
/// the app's parser, so a manifest that breaks them is reported as refused,
/// and the checks after it see only a manifest that holds them.
Future<List<String>> manifestProblems(PagesPackUnderTest pack) async {
  final problems = <String>[];
  if (pack.manifestResult case Failure(:final error)) {
    return ['the app\'s parser refuses manifest.json: $error'];
  }
  final manifest = pack.manifest;
  if (manifest.formatVersion != 5) {
    problems.add('format_version is ${manifest.formatVersion}, not 5');
  }
  if (manifest.kind != PackKind.pages) {
    problems.add('kind is ${manifest.kind}, not pages');
  }
  final layout = manifest.pagesLayout;
  if (layout.pages != pack.expectedPages) {
    problems.add('edition.pages is ${layout.pages}, not ${pack.expectedPages}');
  }
  if (layout.parts.length != pack.expectedParts) {
    problems.add(
      'parts has ${layout.parts.length} entries, not ${pack.expectedParts}',
    );
  }
  final counts = manifest.kindCounts;
  if (counts is! PagesCounts) {
    return [...problems, 'counts are not those of a pages pack'];
  }
  if (counts.pages != pack.expectedPages) {
    problems.add('counts.pages is ${counts.pages}, not ${pack.expectedPages}');
  }
  for (final (name, count) in [
    ('counts.ayat', counts.ayat),
    ('counts.marks', counts.marks),
  ]) {
    if (count != pack.textAyat.length) {
      problems.add(
        '$name is $count; the text pack has ${pack.textAyat.length} ayat',
      );
    }
  }
  return problems;
}

Future<List<String>> partFileProblems(PagesPackUnderTest pack) async {
  final problems = <String>[];
  const files = PackFileService();
  for (final part in pack.layout.parts) {
    final path = '${pack.directory}/${part.file}';
    final size = await files.sizeOf(path);
    if (size == null) {
      problems.add('${part.file}: the file is missing');
      continue;
    }
    if (size != part.bytes) {
      problems.add('${part.file}: ${part.bytes} bytes listed, $size on disk');
    }
    final hash = await files.sha256Of(path);
    if (hash != part.sha256) {
      problems.add(
        '${part.file}: SHA-256 $hash, the manifest lists ${part.sha256}',
      );
    }
  }
  return problems;
}

/// The manifest at [directory] with [change] applied to its JSON, parsed by
/// the app; null when the app refuses it.
PackManifest? _alteredManifest(
  String directory,
  void Function(Map<String, Object?> json) change,
) {
  final json = jsonDecode(
    File('$directory/$manifestFileName').readAsStringSync(),
  ) as Map<String, Object?>;
  change(json);
  return switch (parsePackManifest(
    utf8.encode(jsonEncode(json)),
    pack: directory,
  )) {
    Ok(:final value) => value,
    Failure() => null,
  };
}

String _flipFirstDigit(String digest) =>
    '${digest.startsWith('0') ? '1' : '0'}${digest.substring(1)}';

Future<List<String>> bindingProblems(PagesPackUnderTest pack) async {
  final problems = <String>[];
  final (pages, text) = (pack.manifest, pack.textManifest);
  if (pages.textPack.id != text.id) {
    problems.add(
      'text_pack names ${pages.textPack.id}; the text pack is ${text.id}',
    );
  }
  final named = pages.textPack.surahSha256.length;
  if (named != 114) problems.add('text_pack has $named digests, not 114');
  for (final MapEntry(:key, :value) in pages.textPack.surahSha256.entries) {
    if (text.surahSha256[key] != value) {
      problems.add('text_pack digest of surah $key differs from the text pack');
    }
  }
  if (!pagesBind(pages: pages, text: text)) {
    problems.add('the app does not bind the pack to the text pack');
  }

  final alteredText = _alteredManifest(
    pack.textDirectory,
    (json) => (json['surah_sha256']! as Map<String, Object?>).update(
      '57',
      (digest) => _flipFirstDigit(digest! as String),
    ),
  );
  if (alteredText == null) {
    problems.add('the text manifest with an altered digest was not parsed');
  } else if (pagesBind(pages: pages, text: alteredText)) {
    problems.add('the pack binds to a text pack whose digest was altered');
  }
  final alteredPages = _alteredManifest(
    pack.directory,
    (json) =>
        ((json['text_pack']! as Map<String, Object?>)['surah_sha256']!
                as Map<String, Object?>)
            .update('1', (digest) => _flipFirstDigit(digest! as String)),
  );
  if (alteredPages == null) {
    problems.add('the pages manifest with an altered digest was not parsed');
  } else if (pagesBind(pages: alteredPages, text: text)) {
    problems.add('a pages pack that names an altered digest binds to the text');
  }
  return problems;
}

Future<List<String>> partOpenProblems(PagesPackUnderTest pack) async {
  final problems = <String>[];
  final layout = pack.layout;
  var (ayat, lines, marks) = (0, 0, 0);
  for (final (index, entry) in layout.parts.indexed) {
    final database = pack.database(index);
    if (database == null) {
      problems.add(
        '${entry.file}: the production reader cannot open it: '
        '${pack.openFailureOf(index)}',
      );
      continue;
    }
    try {
      final rows = database.rowCounts();
      ayat += rows.ayat;
      lines += rows.lines;
      marks += rows.marks;
      database.check(entry, index + 1, layout);
    } on PackFailure catch (failure) {
      problems.add('${entry.file}: $failure');
    }
  }
  final counts = pack.manifest.kindCounts;
  if (counts is PagesCounts) {
    for (final (name, listed, held) in [
      ('ayat', counts.ayat, ayat),
      ('lines', counts.lines, lines),
      ('marks', counts.marks, marks),
    ]) {
      if (listed != held) {
        problems.add('counts.$name is $listed; the parts hold $held rows');
      }
    }
  }
  return problems;
}

Future<List<String>> pageCoverageProblems(PagesPackUnderTest pack) async {
  final problems = <String>[];
  final holders = <int, List<int>>{};
  for (var index = 0; index < pack.layout.parts.length; index++) {
    final database = pack.database(index);
    if (database == null) continue;
    for (var page = 1; page <= pack.expectedPages; page++) {
      if (database.drawingOf(page) != null) {
        holders.putIfAbsent(page, () => []).add(index + 1);
      }
    }
  }
  for (var page = 1; page <= pack.expectedPages; page++) {
    final inParts = holders[page] ?? const <int>[];
    final entry = pack.layout.partOf(page);
    if (entry == null) {
      problems.add('page $page: the manifest puts it in no part');
      continue;
    }
    final should = pack.layout.parts.indexOf(entry) + 1;
    if (inParts.length != 1) {
      problems.add(
        'page $page is in ${inParts.length} parts $inParts, not exactly one',
      );
    } else if (inParts.single != should) {
      problems.add(
        'page $page is in part ${inParts.single}; the manifest puts it in '
        'part $should',
      );
    }
  }
  return problems;
}

/// The operators that paint.
final _painting = {
  PageOperator.f.code,
  PageOperator.fStar.code,
  PageOperator.di.code,
};

Future<List<String>> drawingProblems(PagesPackUnderTest pack) async {
  final problems = <String>[];
  for (final (index, entry) in pack.layout.parts.indexed) {
    final database = pack.database(index);
    if (database == null) continue;
    final path = '${pack.directory}/${entry.file}';
    final SharedTable table;
    try {
      table = decodeSharedTable(database.part().shared, pack: path);
    } on Object catch (error) {
      problems.add('${entry.file}: the shared table is not decoded: $error');
      continue;
    }
    for (var page = entry.firstPage; page <= entry.lastPage; page++) {
      final row = database.drawingOf(page);
      if (row == null) continue;
      try {
        final drawing = decodePageDrawing(
          row.blob,
          table,
          page: page,
          pack: path,
        );
        problems.addAll(_drawingProblems(drawing));
        final hash = pageDrawingSha256(row.blob, table, pack: path);
        if (hash != row.dumpSha256) {
          problems.add(
            'page $page: the dump hashes to $hash; drawing_sha256 is '
            '${row.dumpSha256}',
          );
        }
      } on Object catch (error) {
        problems.add('page $page: not decoded: $error');
      }
    }
  }
  return problems;
}

List<String> _drawingProblems(PageDrawing drawing) {
  final page = drawing.page;
  if (drawing.operators.isEmpty) return ['page $page: the drawing is empty'];
  if (!drawing.operators.any(_painting.contains)) {
    return ['page $page: nothing is painted'];
  }
  return const [];
}

Future<List<String>> ayahMarkProblems(PagesPackUnderTest pack) async {
  final problems = <String>[];
  final placed = <(int, int), List<(int, PageAyah)>>{};
  for (var page = 1; page <= pack.expectedPages; page++) {
    for (final ayah in pack.ayatOn(page)) {
      placed.putIfAbsent((ayah.surah, ayah.ayah), () => []).add((page, ayah));
    }
  }
  final text = pack.textAyat.toSet();
  for (final ayah in pack.textAyat) {
    final where = placed[ayah];
    if (where == null) {
      problems.add('${_surahAyah(ayah)}: no page and no end-of-ayah mark');
    } else if (where.length != 1) {
      problems.add(
        '${_surahAyah(ayah)}: placed ${where.length} times, on pages '
        '${[for (final (page, _) in where) page]}',
      );
    }
  }
  for (final ayah in placed.keys) {
    if (!text.contains(ayah)) {
      problems.add('${_surahAyah(ayah)}: placed, but not in the text pack');
    }
  }
  for (final MapEntry(:key, :value) in placed.entries) {
    for (final (page, ayah) in value) {
      if (ayah.markLine != ayah.lineEnd) {
        problems.add(
          '${_surahAyah(key)}: its mark is on line ${ayah.markLine}, its last '
          'line is ${ayah.lineEnd} (page $page)',
        );
      }
    }
  }
  for (final (index, entry) in pack.layout.parts.indexed) {
    final database = pack.database(index);
    if (database == null) continue;
    final rows = database.rowCounts();
    final joined = [
      for (var page = entry.firstPage; page <= entry.lastPage; page++)
        ...pack.ayatOn(page),
    ].length;
    if (joined != rows.ayat || rows.marks != rows.ayat) {
      problems.add(
        '${entry.file}: ${rows.ayat} ayat, ${rows.marks} marks, $joined '
        'ayat with a mark',
      );
    }
  }
  return problems;
}

/// The ayat placed on pages 1 to 604, in page order and, within a page, as
/// the rows give them, are the ayat of the text pack in its order; the lines
/// of the ayat of a page run on in order, and the marks of one line run right
/// to left.
Future<List<String>> ayahOrderProblems(PagesPackUnderTest pack) async => [
  ..._mushafOrderProblems(pack),
  ..._pageOrderProblems(pack),
];

List<String> _mushafOrderProblems(PagesPackUnderTest pack) {
  final placed = [
    for (var page = 1; page <= pack.expectedPages; page++)
      for (final ayah in pack.ayatOn(page)) (page, (ayah.surah, ayah.ayah)),
  ];
  final text = pack.textAyat;
  for (var i = 0; i < placed.length && i < text.length; i++) {
    final (page, ayah) = placed[i];
    if (ayah != text[i]) {
      final found =
          '${_surahAyah(ayah)}; the text pack has '
          '${_surahAyah(text[i])}';
      return ['page $page: ayah ${i + 1} of the pages is $found'];
    }
  }
  if (placed.length > text.length) {
    final (page, ayah) = placed[text.length];
    return [
      'page $page: ${_surahAyah(ayah)} follows the last ayah of the text pack',
    ];
  }
  if (placed.length < text.length) {
    final page = placed.isEmpty ? 1 : placed.last.$1;
    final next = _surahAyah(text[placed.length]);
    final message =
        'after page $page: the pages end at ayah ${placed.length}; the text '
        'pack goes on with $next';
    return [message];
  }
  return const [];
}

List<String> _pageOrderProblems(PagesPackUnderTest pack) {
  final problems = <String>[];
  for (var page = 1; page <= pack.expectedPages; page++) {
    PageAyah? previous;
    for (final ayah in pack.ayatOn(page)) {
      final name = '${ayah.surah}:${ayah.ayah}';
      if (previous != null) {
        if (ayah.lineEnd < previous.lineEnd ||
            ayah.lineStart < previous.lineStart) {
          problems.add(
            '$name (page $page): its lines run before those of the ayah '
            'before',
          );
        } else if (ayah.markLine == previous.markLine &&
            ayah.mark.left + ayah.mark.right >=
                previous.mark.left + previous.mark.right) {
          problems.add(
            '$name (page $page): its mark is not to the left of the mark '
            'before it, on line ${ayah.markLine}',
          );
        }
      }
      previous = ayah;
    }
  }
  return problems;
}

Future<List<String>> geometryProblems(PagesPackUnderTest pack) async {
  final problems = <String>[];
  final layout = pack.layout;
  bool inside(PageBox box) =>
      !box.isEmpty &&
      box.left >= 0 &&
      box.bottom >= 0 &&
      box.right <= layout.pageWidth &&
      box.top <= layout.pageHeight;
  for (var page = 1; page <= pack.expectedPages; page++) {
    final rows = pack.lineRowsOn(page);
    final most = pack.linesOf(page);
    PageBox? above;
    int? aboveLine;
    for (final line in rows.keys.toList()..sort()) {
      final box = rows[line]!;
      if (line < 1 || line > most) {
        problems.add('page $page: line $line is outside 1 to $most');
      }
      if (!inside(box)) {
        problems.add('page $page line $line: $box is empty or off the page');
      }
      if (above != null && box.top > above.bottom) {
        problems.add(
          'page $page line $line: overlaps line $aboveLine above it',
        );
      }
      (above, aboveLine) = (box, line);
    }
    for (final ayah in pack.ayatOn(page)) {
      final name = '${ayah.surah}:${ayah.ayah}';
      if (ayah.lineStart < 1 || ayah.lineEnd > most) {
        problems.add(
          '$name (page $page): lines ${ayah.lineStart} to ${ayah.lineEnd} '
          'are outside 1 to $most',
        );
      }
      if (!inside(ayah.mark)) {
        problems.add('$name (page $page): its mark is empty or off the page');
      }
      final row = rows[ayah.markLine];
      if (row == null) {
        problems.add('$name (page $page): no row for line ${ayah.markLine}');
      } else {
        final middle = (ayah.mark.top + ayah.mark.bottom) ~/ 2;
        if (middle < row.bottom || middle >= row.top) {
          problems.add(
            '$name (page $page): its mark is not on line ${ayah.markLine}',
          );
        }
      }
    }
  }
  return problems;
}

Future<List<String>> repositoryProblems(PagesPackUnderTest pack) async {
  final problems = <String>[];
  final failures = <String>[];
  final changes = ChangeNotifier();
  final repository = PackMushafPageRepository(
    installed: () => [
      InstalledPack(
        manifest: pack.manifest,
        directory: pack.directory,
        previousVersion: null,
      ),
    ],
    textPacks: () => [pack.textManifest],
    changes: changes,
    verifySizes: const LocalPackRepository(
      files: PackFileService(),
      signatures: SignatureNotConfigured(),
    ).verifySizes,
    files: const PackFileService(),
    integrityOf: (_) => const IntegrityMissing(),
    report: (id, state, version) {
      if (state is IntegrityFailed) failures.add('${state.reason}');
    },
  );
  try {
    final refused = <int>{};
    for (var page = 1; page <= pack.expectedPages; page++) {
      switch (await repository.spans(page)) {
        case Failure(:final error):
          refused.add(page);
          problems.add('page $page: spans are refused: $error');
        case Ok(:final value):
          problems.addAll(_spanProblems(pack, page, value));
      }
    }
    final pagesOf = <(int, int), List<int>>{};
    for (var page = 1; page <= pack.expectedPages; page++) {
      for (final a in pack.ayatOn(page)) {
        pagesOf.putIfAbsent((a.surah, a.ayah), () => []).add(page);
      }
    }
    for (final ayah in pack.textAyat) {
      final address = QuranAddress('hafs', ayah.$1, ayah.$2);
      final wanted = pagesOf[ayah] ?? const <int>[];
      if (wanted.any(refused.contains)) continue;
      switch (await repository.pageOf(address)) {
        case Failure(:final error):
          problems.add('${_surahAyah(ayah)}: pageOf is refused: $error');
        case Ok(:final value) when !wanted.contains(value):
          problems.add(
            '${_surahAyah(ayah)}: pageOf gives $value; the parts say $wanted',
          );
        case Ok():
      }
    }
    final outside = await repository.pageOf(QuranAddress('hafs', 115, 1));
    if (outside is! Failure<int>) {
      problems.add('pageOf gives a page for 115:1, which no text pack has');
    }
  } finally {
    await repository.close();
    changes.dispose();
  }
  return [...problems, ...failures.map((f) => 'integrity report: $f')];
}

/// The spans of [page] against the part rows, by the rule of D-262: one
/// rectangle per line from the ayah's first to its last, with the line's
/// `top` and `bottom`; its right edge is the left of the mark before it when
/// that mark is on the ayah's first line, else the line's right; its left
/// edge is the left of its own mark on its last line, else the line's left.
List<String> _spanProblems(
  PagesPackUnderTest pack,
  int page,
  List<AyahSpan> spans,
) {
  final ayat = pack.ayatOn(page);
  final rows = pack.lineRowsOn(page);
  if (spans.length != ayat.length) {
    return ['page $page: ${spans.length} spans for ${ayat.length} ayat'];
  }
  final problems = <String>[];
  for (final (i, ayah) in ayat.indexed) {
    final name = '${ayah.surah}:${ayah.ayah}';
    final span = spans[i];
    if (span.address.surah != ayah.surah || span.address.ayah != ayah.ayah) {
      problems.add('page $page: span $i is of ${span.address}, not $name');
      continue;
    }
    final lines = [
      for (var line = ayah.lineStart; line <= ayah.lineEnd; line++) line,
    ];
    if (span.boxes.length != lines.length) {
      problems.add(
        '$name: ${span.boxes.length} rectangles for ${lines.length} lines',
      );
      continue;
    }
    final previous = i == 0 ? null : ayat[i - 1];
    for (final (b, line) in lines.indexed) {
      final row = rows[line];
      if (row == null) continue;
      final right = line == ayah.lineStart && previous?.markLine == line
          ? previous!.mark.left
          : row.right;
      final left = line == ayah.lineEnd ? ayah.mark.left : row.left;
      final expected = PageBox(
        left: left,
        right: right,
        top: row.top,
        bottom: row.bottom,
      );
      if (span.boxes[b] != expected) {
        problems.add(
          '$name line $line: the span is ${span.boxes[b]}; the rows say '
          '$expected',
        );
      }
    }
  }
  return problems;
}

/// The defines of the suite that are not given.
List<String> missingDefines({
  required String pagesPack,
  required String textPack,
}) => [
  if (pagesPack.isEmpty) 'HOLYQURAN_PAGES_PACK_DIR',
  if (textPack.isEmpty) 'HOLYQURAN_PACK_DIR',
];

void main() {
  final missing = missingDefines(
    pagesPack: _givenPagesPack,
    textPack: _givenTextPack,
  );
  if (missing.length == 2) {
    test(
      'the pages pack given with HOLYQURAN_PAGES_PACK_DIR',
      () {},
      skip:
          'give both --dart-define=HOLYQURAN_PAGES_PACK_DIR=<pages-kfgqpc-1441/'
          'version> and --dart-define=HOLYQURAN_PACK_DIR=<the text pack '
          'directory>',
    );
  } else if (missing.isNotEmpty) {
    test(
      'the pages pack and the text pack are both given',
      () => fail(
        '--dart-define=${missing.single} is not given; the suite needs both '
        'HOLYQURAN_PAGES_PACK_DIR and HOLYQURAN_PACK_DIR',
      ),
    );
  } else {
    definePagesPackIntegritySuite(
      'the pages pack HOLYQURAN_PAGES_PACK_DIR=$_givenPagesPack',
      () async => _givenPagesPack,
      () async => _givenTextPack,
      requireSignature: requireSignatureDefined,
    );
  }
}
