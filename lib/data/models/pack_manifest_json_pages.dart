part of 'pack_manifest_json.dart';

/// The one id of a pages pack (docs/CONTENT_PACKS.md, "Format version 5").
const pagesPackId = 'pages-kfgqpc-1441';

/// The file name of part [number] (1 to [pagesPackParts]): `pages-01.sqlite`.
String pagesPartFileName(int number) =>
    'pages-${number.toString().padLeft(2, '0')}.sqlite';

/// The number of part files of a pages pack, as of its juz.
const pagesPackParts = 30;

const _pagesEditionId = 'kfgqpc-madinah-1441';
const _pagesCount = 604;
const _pagesLines = 15;
const _pageWidth = 382677;
const _pageHeight = 547086;
const _pagesRiwaya = 'hafs';

/// D-260: the zip the drawings are read from.
const _pagesSourceUrl =
    'https://qurancomplex.gov.sa/files/downloads/1441-mushaf-hafs-ai.zip';
const _pagesSourceSha256 =
    'c2fa8d93a7c4f689b58eb32756e1ae56cd1b7ce4826f63e09723be8b092224fb';
const _pagesSourceRow = 3;
const _pageLinesSourceRow = 2;

/// A manifest of a pages pack, or of another kind that claims format 5
/// (docs/CONTENT_PACKS.md, "Format version 5"): one kind, a `parts` list in
/// place of `files`, no font and no top-level `surah_sha256`.
PackManifest _pagesManifest(_Object json, int formatVersion, PackKind kind) {
  if (kind != PackKind.pages || formatVersion != pagesPackFormatVersion) {
    throw _Invalid(
      'kind ${kind.name} is not a kind of format version $formatVersion',
    );
  }
  json.expectKeys(const {
    'format',
    'format_version',
    'id',
    'kind',
    'version',
    'changelog',
    'riwaya',
    'text_pack',
    'edition',
    'page_size',
    'drawing',
    'sources',
    'parts',
    'counts',
    'reviews',
  });
  if (json.string('id') != pagesPackId) {
    throw const _Invalid('id of a pages pack is not $pagesPackId');
  }
  if (json.nullableString('riwaya') != _pagesRiwaya) {
    throw const _Invalid('riwaya of a pages pack is not $_pagesRiwaya');
  }
  _pagesFixed(json.object('edition'), {
    'id': _pagesEditionId,
    'pages': _pagesCount,
    'lines': _pagesLines,
  });
  _pagesFixed(json.object('page_size'), {
    'width': _pageWidth,
    'height': _pageHeight,
  });
  _pagesFixed(json.object('drawing'), {
    'encoding': 'hqpath',
    'version': 1,
    'scale': 1000,
  });
  final counts = _pagesCounts(json.object('counts'));
  final parts = _pagesParts(json.objects('parts'), counts.pages);
  return PackManifest(
    formatVersion: formatVersion,
    id: pagesPackId,
    kind: kind,
    version: json.positive('version'),
    changelog: [
      for (final change in json.objects('changelog')) _change(change),
    ],
    riwaya: _pagesRiwaya,
    sources: _pagesSources(json.objects('sources')),
    files: [
      for (final part in parts)
        PackFile(name: part.file, sha256: part.sha256, bytes: part.bytes),
    ],
    textPack: _timingText(json.object('text_pack')),
    pagesLayout: PagesLayout(
      edition: _pagesEditionId,
      pages: _pagesCount,
      lines: _pagesLines,
      pageWidth: _pageWidth,
      pageHeight: _pageHeight,
      parts: parts,
    ),
    counts: counts,
    reviews: [for (final review in json.objects('reviews')) _review(review)],
  );
}

/// Refuses an object that is not exactly [expected]: the format has one
/// edition, one page size and one drawing encoding.
void _pagesFixed(_Object json, Map<String, Object> expected) {
  json.expectKeys(expected.keys.toSet());
  for (final MapEntry(:key, :value) in expected.entries) {
    final matches = switch (value) {
      final String value => json.string(key) == value,
      final int value => json.integer(key) == value,
      _ => false,
    };
    if (!matches) throw _Invalid('${json.path}.$key is not $value');
  }
}

PagesCounts _pagesCounts(_Object json) {
  json.expectKeys(const {'pages', 'ayat', 'lines', 'marks'});
  if (json.integer('pages') != _pagesCount) {
    throw const _Invalid('counts.pages is not $_pagesCount');
  }
  final ayat = json.positive('ayat');
  final marks = json.positive('marks');
  if (ayat != marks) throw const _Invalid('counts.marks is not counts.ayat');
  return PagesCounts(
    pages: _pagesCount,
    ayat: ayat,
    lines: json.positive('lines'),
    marks: marks,
  );
}

/// The thirty parts in order, covering 1 to [pages] with no gap or overlap.
List<PagesPart> _pagesParts(List<_Object> entries, int pages) {
  if (entries.length != pagesPackParts) {
    throw const _Invalid('parts is not exactly $pagesPackParts entries');
  }
  var next = 1;
  final parts = <PagesPart>[];
  for (final (index, entry) in entries.indexed) {
    entry.expectKeys(const {
      'file',
      'first_page',
      'last_page',
      'bytes',
      'sha256',
    });
    final file = entry.string('file');
    if (file != pagesPartFileName(index + 1)) {
      throw _Invalid(
        '${entry.path}.file is not ${pagesPartFileName(index + 1)}',
      );
    }
    final first = entry.positive('first_page');
    final last = entry.positive('last_page');
    if (first != next) {
      throw _Invalid('${entry.path}.first_page is not the page after the last');
    }
    if (last < first || last > pages) {
      throw _Invalid('${entry.path}.last_page is outside $first..$pages');
    }
    next = last + 1;
    parts.add(
      PagesPart(
        file: file,
        firstPage: first,
        lastPage: last,
        bytes: entry.positive('bytes'),
        sha256: entry.hash('sha256'),
      ),
    );
  }
  if (next != pages + 1) {
    throw const _Invalid('parts do not end on the last page');
  }
  return parts;
}

/// The two sources, `pages` then `page_lines`, each as format 1 writes a
/// source; the first is D-260's zip and nothing else.
List<PackSource> _pagesSources(List<_Object> entries) {
  final sources = [for (final entry in entries) _source(entry)];
  if (sources.length != 2 ||
      sources[0].role != SourceRole.pages ||
      sources[1].role != SourceRole.pageLines) {
    throw const _Invalid('sources is not a pages source then a page_lines one');
  }
  final [pages, pageLines] = sources;
  if (pages.registryRow != _pagesSourceRow ||
      pages.url != _pagesSourceUrl ||
      pages.fileSha256 != _pagesSourceSha256 ||
      pages.trustGrade != TrustGrade.a ||
      pages.options != null ||
      pages.licence.allowsExport) {
    throw const _Invalid('the pages source is not the one of D-260');
  }
  if (pageLines.registryRow != _pageLinesSourceRow) {
    throw const _Invalid('the page_lines source is not registry row 2');
  }
  return sources;
}
