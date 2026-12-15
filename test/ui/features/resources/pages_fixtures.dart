import 'package:holyquran/data/models/catalogue_json.dart';
import 'package:holyquran/domain/models/catalogue.dart';
import 'package:holyquran/domain/models/installed_pack.dart';
import 'package:holyquran/domain/models/pack_manifest.dart';
import 'package:holyquran/utils/result.dart';

import '../../../../testing/fakes/fake_catalogue_repository.dart';

const pagesId = 'synthetic-pages';

/// The bytes of part [number] of the synthetic pages pack.
int partBytes(int number) => 1000000 * number;

String _hash(int number) =>
    syntheticHash(number.toRadixString(16).padLeft(2, '0'));

String _partName(int number) =>
    'pages-${number.toString().padLeft(2, '0')}.sqlite';

/// A format-3 catalogue holding the synthetic packs and a pages pack of three
/// parts at [version], weighing [partBytes] 1 to 3.
Catalogue pagesCatalogue({int version = 1}) {
  final json = syntheticCatalogueJson()..['format_version'] = 3;
  final packs = (json['packs']! as List<Object?>).cast<Map<String, Object?>>();
  final pages = Map<String, Object?>.of(packs.last)
    ..['id'] = pagesId
    ..['kind'] = 'pages'
    ..['version'] = version
    ..['title'] = 'Synthetic pages title'
    ..['files'] = [
      for (var n = 1; n <= 3; n++)
        {
          'name': _partName(n),
          'url': 'https://example.invalid/synthetic/$pagesId/${_partName(n)}',
          'bytes': partBytes(n),
          'sha256': _hash(n),
        },
    ];
  json['packs'] = [...packs, pages];
  for (final recitation
      in (json['recitations']! as List<Object?>).cast<Map<String, Object?>>()) {
    recitation['timing_pack'] = null;
    recitation['word_timing'] = false;
  }
  return switch (parseCatalogue(catalogueBytes(json))) {
    Ok(:final value) => value,
    Failure(:final error) => throw StateError('$error'),
  };
}

/// The synthetic pages pack as installed at [version], holding the parts
/// numbered [parts] of [pagesCatalogue] and [keptBytes] of a kept copy.
InstalledPack installedPages({
  int version = 1,
  List<int> parts = const [1, 2, 3],
  int keptBytes = 0,
}) => InstalledPack(
  manifest: PackManifest(
    formatVersion: 5,
    id: pagesId,
    kind: PackKind.pages,
    version: version,
    changelog: const [],
    riwaya: 'hafs',
    sources: const [],
    files: [
      for (final n in parts)
        PackFile(name: _partName(n), sha256: _hash(n), bytes: partBytes(n)),
    ],
    textPack: TextPackRef(id: 't', surahSha256: const {}),
    pagesLayout: PagesLayout(
      edition: 'e',
      pages: 604,
      lines: 15,
      pageWidth: 1,
      pageHeight: 1,
      parts: const [],
    ),
    counts: const PagesCounts(pages: 604, ayat: 1, lines: 1, marks: 1),
    reviews: const [],
  ),
  directory: '/synthetic/packs/$pagesId/$version',
  previousVersion: keptBytes > 0 ? 0 : null,
  keptBytes: keptBytes,
);
