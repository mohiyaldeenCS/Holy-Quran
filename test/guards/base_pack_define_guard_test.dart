import 'package:flutter_test/flutter_test.dart';

import 'dart_source.dart';

// D-206: the base pack a build bundles is named by one define, read in one
// place, so that no other code decides which pack is the base pack.

const _basePack = 'lib/config/base_pack.dart';
const _defineName = 'HOLYQURAN_BASE_PACK';

/// The files that name the define in a string, as `path:line`, other than
/// `lib/config/base_pack.dart`.
List<String> _defineReaders(Map<String, String> sources) => [
  for (final MapEntry(key: path, value: source) in sources.entries)
    if (path != _basePack)
      for (final literal in ScannedSource(source).strings)
        if (literal.value.contains(_defineName)) '$path:${literal.line}',
];

void main() {
  test('the define is named only in lib/config/base_pack.dart', () {
    final lib = dartSources('lib');
    expect(lib, contains(_basePack));
    expect(_defineReaders(lib), isEmpty);
    final names = ScannedSource(lib[_basePack]!).strings.map((l) => l.value);
    expect(names, contains(_defineName));
  });

  test('the check flags a define named in another file, not in a comment', () {
    expect(
      _defineReaders({
        _basePack: "const a = String.fromEnvironment('$_defineName');",
        'lib/main.dart':
            '''
// $_defineName is read elsewhere.
const a = String.fromEnvironment('$_defineName');
''',
        'lib/data/clean.dart': "const k = 'HOLYQURAN_OTHER';",
      }),
      ['lib/main.dart:2'],
    );
  });
}
