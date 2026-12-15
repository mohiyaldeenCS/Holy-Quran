import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:holyquran/data/models/pack_manifest_json.dart' show pagesPackId;
import 'package:holyquran/domain/models/pack_manifest.dart';

import 'synthetic_files.dart';

// A synthetic pages pack manifest (docs/CONTENT_PACKS.md, "Format version
// 5"): every number is made up, no page data and no text is in it. The one
// real value is what the format fixes: D-260's source and the page geometry.

const pagesTextPackId = 'synthetic-text';

/// The first page of each of the thirty parts, as S2b cut the 1441H pages.
const pagesPartFirstPages = [
  1, 22, 42, 62, 82, 102, 121, 142, 162, 182, //
  202, 222, 242, 262, 282, 302, 322, 342, 362, 382,
  402, 422, 442, 462, 482, 502, 522, 542, 562, 582,
];

const pagesPageCount = 604;
const pagesPageWidth = 382677;
const pagesPageHeight = 547086;
const pagesLines = 15;

String pagesPartFile(int number) =>
    'pages-${number.toString().padLeft(2, '0')}.sqlite';

int pagesPartFirstPage(int number) => pagesPartFirstPages[number - 1];

int pagesPartLastPage(int number) => number == pagesPartFirstPages.length
    ? pagesPageCount
    : pagesPartFirstPages[number] - 1;

/// 114 digests of made-up bytes, as a text pack's manifest holds them.
Map<String, String> pagesTextDigests([String seed = 'text']) => {
  for (var n = 1; n <= 114; n++)
    '$n': sha256.convert(utf8.encode('$seed surah $n')).toString(),
};

Map<String, Object?> _pagesSource() => {
  ...syntheticSource('pages', 3, null),
  'url': 'https://qurancomplex.gov.sa/files/downloads/1441-mushaf-hafs-ai.zip',
  'file_sha256':
      'c2fa8d93a7c4f689b58eb32756e1ae56cd1b7ce4826f63e09723be8b092224fb',
  'licence': {
    'text': 'Synthetic licence',
    'permission_ref': 'Synthetic permission 3',
    'notice': 'Synthetic notice',
    'allows_export': false,
  },
};

/// The entries of `parts` for made-up files: the hash of each is of its
/// number, unless [hashes] gives one.
List<Map<String, Object?>> syntheticPagesParts({
  Map<int, String> hashes = const {},
  Map<int, int> sizes = const {},
}) => [
  for (var n = 1; n <= pagesPartFirstPages.length; n++)
    {
      'file': pagesPartFile(n),
      'first_page': pagesPartFirstPage(n),
      'last_page': pagesPartLastPage(n),
      'bytes': sizes[n] ?? 1000 + n,
      'sha256': hashes[n] ?? sha256.convert(utf8.encode('part $n')).toString(),
    },
];

/// The manifest of a valid pages pack. [parts] and [counts] replace the
/// defaults; [digests] are the text pack's `surah_sha256` it names.
Map<String, Object?> syntheticPagesManifest({
  int version = 1,
  int formatVersion = 5,
  Map<String, String>? digests,
  List<Map<String, Object?>>? parts,
  Map<String, Object?>? counts,
}) => syntheticManifest(
  formatVersion: formatVersion,
  id: pagesPackId,
  kind: 'pages',
  version: version,
  fields: {
    'text_pack': {
      'id': pagesTextPackId,
      'surah_sha256': digests ?? pagesTextDigests(),
    },
    'edition': {
      'id': 'kfgqpc-madinah-1441',
      'pages': pagesPageCount,
      'lines': pagesLines,
    },
    'page_size': {'width': pagesPageWidth, 'height': pagesPageHeight},
    'drawing': {'encoding': 'hqpath', 'version': 1, 'scale': 1000},
    'sources': [
      _pagesSource(),
      {...syntheticSource('page_lines', 2, null), 'trust_grade': 'A'},
    ],
    'parts': parts ?? syntheticPagesParts(),
    'counts':
        counts ??
        {'pages': pagesPageCount, 'ayat': 1208, 'lines': 9060, 'marks': 1208},
  },
);

/// The manifest of a text pack with 114 made-up digests, as a pages pack
/// names it in `text_pack`; no text is in it.
PackManifest syntheticBoundTextManifest({
  String id = pagesTextPackId,
  String seed = 'text',
}) => PackManifest(
  formatVersion: 3,
  id: id,
  kind: PackKind.text,
  version: 1,
  changelog: const [],
  riwaya: 'hafs',
  edition: 'synthetic-edition',
  font: const PackFont(
    family: 'Synthetic',
    version: '1',
    sha256: '0000000000000000000000000000000000000000000000000000000000000000',
  ),
  sources: const [],
  files: const [],
  surahSha256: {
    for (final entry in pagesTextDigests(seed).entries)
      int.parse(entry.key): entry.value,
  },
  counts: PackCounts(
    surahs: 114,
    ayat: 1,
    words: 1,
    marks: 0,
    divisions: const {},
    sajdas: 0,
  ),
  reviews: const [],
);
