import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/data/models/pack_manifest_json.dart';
import 'package:holyquran/domain/models/pack_manifest.dart';
import 'package:holyquran/domain/models/pages_binding.dart';
import 'package:holyquran/utils/result.dart';

import '../../../testing/packs/synthetic_pages_manifest.dart';

PackManifest _manifest(Map<String, Object?> json) =>
    switch (parsePackManifest(utf8.encode(jsonEncode(json)), pack: 'p')) {
      Ok(:final value) => value,
      Failure(:final error) => fail('$error'),
    };

void main() {
  PackManifest text({String id = pagesTextPackId, String seed = 'text'}) =>
      syntheticBoundTextManifest(id: id, seed: seed);

  final pages = _manifest(syntheticPagesManifest());

  test('binds to the text pack with the same id and 114 digests', () {
    expect(pagesBind(pages: pages, text: text()), isTrue);
  });

  test('does not bind to a text pack of another id or other digests', () {
    expect(
      pagesBind(
        pages: pages,
        text: text(id: 'other-text'),
      ),
      isFalse,
    );
    expect(
      pagesBind(
        pages: pages,
        text: text(seed: 'other'),
      ),
      isFalse,
    );
  });

  test('does not bind packs of the wrong kinds', () {
    expect(pagesBind(pages: text(), text: text()), isFalse);
    expect(pagesBind(pages: pages, text: pages), isFalse);
  });
}
