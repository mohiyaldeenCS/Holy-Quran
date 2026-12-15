import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/domain/models/held_parts.dart';
import 'package:holyquran/domain/models/pack_manifest.dart';

void main() {
  PackManifest manifestWith(Map<String, (String, int)> files) => PackManifest(
    formatVersion: 5,
    id: 'pages-synthetic',
    kind: PackKind.pages,
    version: 1,
    changelog: const [],
    riwaya: 'hafs',
    sources: const [],
    files: [
      for (final MapEntry(:key, :value) in files.entries)
        PackFile(name: key, sha256: value.$1, bytes: value.$2),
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

  group('HeldParts', () {
    test(
      'finds a part by SHA-256 and size, under the name it was added as',
      () {
        final held = HeldParts()..add('a', manifestWith({'p1': ('h1', 10)}));

        final found = held.find('h1', 10)!;

        expect((found.origin, found.file.name), ('a', 'p1'));
      },
    );

    test('finds nothing for another hash or another size', () {
      final held = HeldParts()..add('a', manifestWith({'p1': ('h1', 10)}));

      expect(held.find('h2', 10), isNull);
      expect(held.find('h1', 11), isNull);
    });

    test(
      'keeps the first to hold a part: the active version, not the copy',
      () {
        final held = HeldParts()
          ..add('active', manifestWith({'p1': ('h1', 10)}))
          ..add('kept', manifestWith({'p9': ('h1', 10), 'p2': ('h2', 20)}));

        expect(held.find('h1', 10)!.origin, 'active');
        expect(held.find('h2', 20)!.origin, 'kept');
      },
    );

    test('is empty before anything is added', () {
      expect(HeldParts().find('h1', 10), isNull);
    });
  });
}
