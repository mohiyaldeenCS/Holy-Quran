import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/data/services/bundled_font_service.dart';
import 'package:holyquran/utils/result.dart';

final class _StringBundle extends CachingAssetBundle {
  _StringBundle(this.manifest);

  final String? manifest;

  @override
  Future<ByteData> load(String key) async {
    final text = manifest;
    if (key != 'FontManifest.json' || text == null) {
      throw FlutterError('Unable to load asset: "$key".');
    }
    return ByteData.sublistView(utf8.encode(text));
  }
}

void main() {
  Future<Result<Set<String>>> families(String? manifest) =>
      BundledFontService(bundle: _StringBundle(manifest)).families();

  test('lists the family of every entry', () async {
    final result = await families(
      '[{"family":"One","fonts":[]},{"family":"Two","fonts":[]}]',
    );
    expect((result as Ok<Set<String>>).value, {'One', 'Two'});
  });

  test('an empty manifest declares no family', () async {
    expect(((await families('[]')) as Ok<Set<String>>).value, isEmpty);
  });

  for (final (name, manifest) in [
    ('missing', null),
    ('not JSON', 'not json'),
    ('not a list', '{"family":"One"}'),
    ('an entry that is not a map', '[1]'),
    ('an entry with no family', '[{"fonts":[]}]'),
    ('a family that is not a string', '[{"family":3}]'),
  ]) {
    test('a manifest that is $name is a failure', () async {
      expect(await families(manifest), isA<Failure<Set<String>>>());
    });
  }

  test('reads the bundle of the app by default', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final result = await const BundledFontService().families();
    expect(result, isA<Ok<Set<String>>>());
  });
}
