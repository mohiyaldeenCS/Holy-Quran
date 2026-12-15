import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/data/models/catalogue_json.dart';
import 'package:holyquran/domain/models/catalogue.dart';
import 'package:holyquran/domain/models/pack_manifest.dart';
import 'package:holyquran/utils/result.dart';

import '../../../testing/fakes/fake_catalogue_repository.dart';

// Catalogue format 3 (docs/PACK_CATALOGUE.md): the `pages` pack kind, listed
// with its thirty parts as `files`. Formats 1 and 2 read as they did.

const _pages = 'pages-kfgqpc-1441';

List<Map<String, Object?>> _list(Map<String, Object?> json, String key) =>
    (json[key]! as List<Object?>).cast<Map<String, Object?>>();

String _hash(int n) => syntheticHash(n.toRadixString(16).padLeft(2, '0'));

Map<String, Object?> _part(int number) {
  final name = 'pages-${number.toString().padLeft(2, '0')}.sqlite';
  return {
    'name': name,
    'url': 'https://example.invalid/synthetic/$_pages/$name',
    'bytes': 1000 + number,
    'sha256': _hash(number),
  };
}

/// A catalogue of [formatVersion] with a pages pack added to the synthetic
/// packs.
Map<String, Object?> _withPages({int formatVersion = 3}) {
  final json = syntheticCatalogueJson()..['format_version'] = formatVersion;
  final packs = _list(json, 'packs');
  final pages = Map<String, Object?>.of(packs.last)
    ..['id'] = _pages
    ..['kind'] = 'pages'
    ..['files'] = [for (var n = 1; n <= 30; n++) _part(n)];
  json['packs'] = [...packs, pages];
  if (formatVersion >= 2) {
    for (final recitation in _list(json, 'recitations')) {
      recitation['timing_pack'] = null;
      recitation['word_timing'] = false;
    }
  }
  return json;
}

Result<Catalogue> _parse(Map<String, Object?> json) =>
    parseCatalogue(catalogueBytes(json));

void main() {
  test('format 3 accepts a pages pack, whose files are its parts', () {
    final catalogue = switch (_parse(_withPages())) {
      Ok(:final value) => value,
      Failure(:final error) => fail('$error'),
    };
    final pages = catalogue.pack(_pages)!;

    expect(pages.kind, PackKind.pages);
    expect(pages.files.keys.first, 'pages-01.sqlite');
    expect(pages.files, hasLength(30));
    expect(
      pages.bytes,
      [for (var n = 1; n <= 30; n++) 1000 + n].reduce((a, b) => a + b),
    );
    expect(catalogue.offeredPacks.map((p) => p.id), contains(_pages));
  });

  test('formats 1 and 2 refuse a pages pack', () {
    for (final version in [1, 2]) {
      expect(switch (_parse(_withPages(formatVersion: version))) {
        Failure(error: CatalogueRejected(:final reason)) => reason,
        final other => fail('not rejected: $other'),
      }, contains('kind is not a kind of format $version'));
    }
  });

  test('format 3 reads recitations as format 2 does', () {
    final json = _withPages();
    for (final recitation in _list(json, 'recitations')) {
      recitation.remove('timing_pack');
    }

    expect(switch (_parse(json)) {
      Failure(error: CatalogueRejected(:final reason)) => reason,
      final other => fail('not rejected: $other'),
    }, contains('timing_pack'));
  });

  test('a format after 3 is unsupported', () {
    expect(
      _parse(_withPages(formatVersion: 4)),
      isA<Failure<Catalogue>>().having(
        (f) => f.error,
        'error',
        isA<CatalogueUnsupported>(),
      ),
    );
  });

  group('bytesToFetch', () {
    PackManifest installed(Map<int, String> hashes, {String id = _pages}) =>
        PackManifest(
          formatVersion: 5,
          id: id,
          kind: PackKind.pages,
          version: 1,
          changelog: const [],
          riwaya: 'hafs',
          sources: const [],
          files: [
            for (final MapEntry(:key, :value) in hashes.entries)
              PackFile(
                name: 'pages-$key.sqlite',
                sha256: value,
                bytes: 1000 + key,
              ),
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
        );

    final entry = switch (_parse(_withPages())) {
      Ok(:final value) => value.pack(_pages)!,
      Failure(:final error) => fail('$error'),
    };

    test('counts every part when nothing is installed', () {
      expect(entry.bytesToFetch(const []), entry.bytes);
    });

    test('leaves out the parts an installed version has, by hash and size', () {
      final held = installed({1: _hash(1), 2: _hash(2)});

      expect(entry.bytesToFetch([held]), entry.bytes - 1001 - 1002);
    });

    test('does not count a hash with another size, or another pack', () {
      expect(
        entry.bytesToFetch([
          installed({1: _hash(1)}, id: 'other'),
        ]),
        entry.bytes,
      );
      expect(
        entry.bytesToFetch([
          installed({5: _hash(1)}),
        ]),
        entry.bytes,
      );
    });
  });
}
