import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/data/models/catalogue_json.dart';
import 'package:holyquran/domain/models/catalogue.dart';
import 'package:holyquran/domain/models/pack_manifest.dart';
import 'package:holyquran/utils/result.dart';

import '../../../testing/fakes/fake_catalogue_repository.dart';

// Catalogue format 2 (docs/PACK_CATALOGUE.md): the `timing` pack kind and the
// `timing_pack` of a recitation. Format 1 reads as it did.

const _timing = 'synthetic-recitation-timing';

List<Map<String, Object?>> _list(Map<String, Object?> json, String key) =>
    (json[key]! as List<Object?>).cast<Map<String, Object?>>();

/// A format 2 catalogue: the synthetic one, a timing pack for its listed
/// recitation, and `timing_pack` on both recitations.
Map<String, Object?> _format2({String? timingPack = _timing}) {
  final json = syntheticCatalogueJson()..['format_version'] = 2;
  final packs = _list(json, 'packs');
  final timing = Map<String, Object?>.of(packs.last)
    ..['id'] = _timing
    ..['kind'] = 'timing'
    ..['files'] = [
      {
        'name': 'timing.sqlite',
        'url': 'https://example.invalid/synthetic/$_timing/timing.sqlite',
        'bytes': 500,
        'sha256': syntheticHash(),
      },
    ];
  json['packs'] = [...packs, timing];
  final [listed, pending] = _list(json, 'recitations');
  listed
    ..['timing_pack'] = timingPack
    ..['word_timing'] = timingPack != null;
  pending['timing_pack'] = null;
  return json;
}

Catalogue _read(Map<String, Object?> json) =>
    switch (parseCatalogue(catalogueBytes(json))) {
      Ok(:final value) => value,
      Failure(:final error) => fail('$error'),
    };

String _rejected(Map<String, Object?> json) =>
    switch (parseCatalogue(catalogueBytes(json))) {
      Failure(error: CatalogueRejected(:final reason)) => reason,
      final other => fail('not rejected: $other'),
    };

void main() {
  group('accepts', () {
    test('a timing pack and the recitation that names it', () {
      final catalogue = _read(_format2());
      final timing = catalogue.pack(_timing)!;
      expect(timing.kind, PackKind.timing);
      expect(timing.timesRecitationPack, 'synthetic-recitation');
      final [listed, pending] = catalogue.recitations;
      expect(listed.timingPackId, _timing);
      expect(listed.recitation.hasWordTiming, isTrue);
      expect(pending.timingPackId, isNull);
      expect(pending.recitation.hasWordTiming, isFalse);
    });

    test('recitations with no timing pack', () {
      final json = _format2(timingPack: null);
      json['packs'] = [..._list(json, 'packs')]..removeLast();
      final catalogue = _read(json);
      expect(catalogue.recitations.map((r) => r.timingPackId), [null, null]);
      expect(catalogue.recitations.map((r) => r.recitation.hasWordTiming), [
        false,
        false,
      ]);
    });

    test('an install request that names the recitation pack it times', () {
      final request = _read(_format2())
          .pack(_timing)!
          .installRequest(wifiOnly: false);
      expect(request.recitationPack, 'synthetic-recitation');
      expect(request.files.keys, ['timing.sqlite']);
    });

    test('offers the timing pack of a listed recitation only', () {
      expect(
        _read(_format2()).offeredPacks.map((p) => p.id),
        contains(_timing),
      );
      final json = _format2();
      _list(json, 'recitations').first['rights_complete'] = false;
      expect(
        _read(json).offeredPacks.map((p) => p.id),
        isNot(contains(_timing)),
      );
    });

    test('a catalogue of format 1 as before', () {
      final catalogue = _read(syntheticCatalogueJson());
      expect(catalogue.recitations.map((r) => r.timingPackId), [null, null]);
      expect(
        catalogue.packs.map((p) => p.timesRecitationPack),
        everyElement(isNull),
      );
    });

    test('word timing true in format 1 without a timing pack', () {
      final json = syntheticCatalogueJson();
      _list(json, 'recitations').first['word_timing'] = true;
      expect(_read(json).recitations.first.recitation.hasWordTiming, isTrue);
    });
  });

  group('refuses', () {
    test('timing_pack in format 1', () {
      final json = syntheticCatalogueJson();
      _list(json, 'recitations').first['timing_pack'] = null;
      expect(_rejected(json), contains('unknown field timing_pack'));
    });

    test('a timing pack in format 1', () {
      final json = syntheticCatalogueJson();
      _list(json, 'packs').first['kind'] = 'timing';
      expect(_rejected(json), contains('not a kind of format 1'));
    });

    test('a recitation of format 2 without timing_pack', () {
      final json = _format2();
      _list(json, 'recitations').first.remove('timing_pack');
      expect(_rejected(json), contains('lacks field timing_pack'));
    });

    test('word_timing true with no timing_pack', () {
      final json = _format2();
      _list(json, 'recitations').last['word_timing'] = true;
      expect(_rejected(json), contains('word_timing'));
    });

    test('word_timing false with a timing_pack', () {
      final json = _format2();
      _list(json, 'recitations').first['word_timing'] = false;
      expect(_rejected(json), contains('word_timing'));
    });

    test('a timing_pack that is no string', () {
      final json = _format2();
      _list(json, 'recitations').first['timing_pack'] = 1;
      expect(_rejected(json), contains('timing_pack is not a string or null'));
    });

    test('a timing_pack that is not in packs', () {
      expect(
        _rejected(_format2(timingPack: 'synthetic-missing')),
        contains('no recitation names'),
      );
    });

    test('a timing_pack that names a pack of another kind', () {
      expect(
        _rejected(_format2(timingPack: 'synthetic-tafsir')),
        contains('is not a timing pack'),
      );
    });

    test('a timing pack that no recitation names', () {
      final json = _format2();
      _list(json, 'recitations').first
        ..['timing_pack'] = null
        ..['word_timing'] = false;
      expect(_rejected(json), contains('no recitation names'));
    });

    test('a timing pack that two recitations name', () {
      final json = _format2();
      _list(json, 'recitations').last
        ..['timing_pack'] = _timing
        ..['word_timing'] = true;
      expect(_rejected(json), contains('timing_pack'));
    });

    test('a format version 3', () {
      expect(
        parseCatalogue(catalogueBytes(_format2()..['format_version'] = 3)),
        isA<Failure<Catalogue>>().having(
          (f) => f.error,
          'error',
          isA<CatalogueUnsupported>(),
        ),
      );
    });
  });
}
