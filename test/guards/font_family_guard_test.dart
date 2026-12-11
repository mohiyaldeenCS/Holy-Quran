import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/ui/core/theme/tokens.g.dart';

import 'dart_source.dart';

/// Every font family the app names is one it declares in `pubspec.yaml`
/// (`AppFonts`), with one exception: the family a format 3 text pack carries,
/// registered at run time by `PackFontService` from the pack's own font file
/// (docs/CONTENT_PACKS.md, "The font file"). That family has no entry in
/// `pubspec.yaml`, and it is not an `AppFonts` name: it is the `family` of the
/// pack's font, read from its state, and the value of `fontFamily:` only,
/// never of `fontFamilyFallback:` and never written out as a string.

const _appFamilies = {
  'quran': AppFonts.quran,
  'kufi': AppFonts.kufi,
  'sans': AppFonts.sans,
};

/// The one file that registers a font with the engine: the pack's.
const _loader = 'lib/data/services/pack_font_service.dart';

final _fontFamily = RegExp(r'\bfontFamily\s*:\s*([^,)\n]+)');
final _fontFamilyFallback = RegExp(
  r'\bfontFamilyFallback\s*:\s*(\[[^\]]*\]|[^,)\n]+)',
);
final _appFont = RegExp(r'^AppFonts\s*\.\s*(\w+)$');
final _readBack = RegExp(r'^[\w?!]+(?:\s*[?!]?\s*\.\s*\w+)*\s*\.fontFamily$');
final _readBackFallback = RegExp(
  r'^[\w?!]+(?:\s*[?!]?\s*\.\s*\w+)*\s*\.fontFamilyFallback$',
);
final _packFamily = RegExp(r'^\w+(?:\s*[?!]?\s*\.\s*\w+)*\s*\.family$');
const _packScope = 'lib/ui/core/widgets/quran_font.dart';
final _fontLoader = RegExp(r'\bFontLoader\s*\(');

/// The families `pubspec.yaml` declares under `flutter: fonts:`.
Set<String> _declaredFamilies(String pubspec) => {
  for (final match in RegExp(
    r'^\s+- family:\s*(.+?)\s*$',
    multiLine: true,
  ).allMatches(pubspec))
    match[1]!,
};

/// Broken rules, as `path:line: what`.
List<String> _violations(Map<String, String> sources) => [
  for (final MapEntry(key: path, value: source) in sources.entries)
    if (!path.endsWith('.g.dart'))
      ..._violationsIn(path, ScannedSource(source)),
];

Iterable<String> _violationsIn(String path, ScannedSource source) sync* {
  for (final match in _fontFamily.allMatches(source.code)) {
    final value = match[1]!.trim();
    final isApp = switch (_appFont.firstMatch(value)?[1]) {
      final name? => _appFamilies.containsKey(name),
      null => false,
    };
    if (!isApp &&
        !_readBack.hasMatch(value) &&
        !_packFamily.hasMatch(value) &&
        !(value == 'family' && path.endsWith(_packScope))) {
      yield '$path:${source.lineOf(match.start)}: fontFamily: $value is '
          'neither an AppFonts family nor the pack font family';
    }
  }
  for (final match in _fontFamilyFallback.allMatches(source.code)) {
    final value = match[1]!.trim();
    final inside = value.startsWith('[')
        ? value.substring(1, value.length - 1)
        : value;
    // A string literal is blanked in the scanned code, so a list that holds
    // only blanks holds a string.
    if (inside.isNotEmpty && inside.trim().isEmpty) {
      yield '$path:${source.lineOf(match.start)}: fontFamilyFallback holds a '
          'string';
    }
    final items = inside.split(',');
    for (final item in [for (final i in items) i.trim()]) {
      if (item.isEmpty) continue;
      final isApp = switch (_appFont.firstMatch(item)?[1]) {
        final name? => _appFamilies.containsKey(name),
        null => false,
      };
      if (!isApp && !_readBackFallback.hasMatch(item)) {
        yield '$path:${source.lineOf(match.start)}: fontFamilyFallback holds '
            '$item, which is not an AppFonts family';
      }
    }
  }
  if (path != _loader && _fontLoader.hasMatch(source.code)) {
    yield '$path:${source.lineOf(_fontLoader.firstMatch(source.code)!.start)}: '
        'FontLoader outside $_loader';
  }
}

void main() {
  test('pubspec.yaml declares exactly the AppFonts families', () {
    final declared = _declaredFamilies(File('pubspec.yaml').readAsStringSync());
    expect(declared, _appFamilies.values.toSet());
  });

  test('lib/ names only AppFonts families, and the pack font family', () {
    final sources = dartSources('lib');
    expect(sources, isNotEmpty);
    expect(_violations(sources), isEmpty);
  });

  test('the pack font service registers the family it is given', () {
    final service = File(_loader).readAsStringSync();
    expect(RegExp(r'FontLoader\(\s*family\s*\)').hasMatch(service), isTrue);
    final repository = File('lib/data/repositories/pack_font_repository.dart')
        .readAsStringSync();
    expect(repository, contains('family: font.family'));
    expect(ScannedSource(repository).code, isNot(contains('AppFonts')));
  });

  group('the checker', () {
    const file = 'lib/ui/core/widgets/w.dart';

    List<String> violations(String code) => _violations({file: code});

    test('accepts the AppFonts families and a style read back', () {
      expect(
        violations('''
const a = TextStyle(fontFamily: AppFonts.quran);
const b = TextStyle(fontFamily: AppFonts.kufi, fontFamilyFallback: [AppFonts.sans]);
final c = TextStyle(fontFamily: style?.fontFamily);
final d = TextStyle(fontFamilyFallback: style.fontFamilyFallback);
'''),
        isEmpty,
      );
    });

    test('accepts the pack font family as a fontFamily', () {
      expect(
        violations('''
final a = TextStyle(fontFamily: state.family);
final b = TextStyle(fontFamily: loaded.family, height: 2);
'''),
        isEmpty,
      );
    });

    test('flags any other family: a string, an unknown name, a variable', () {
      expect(
        violations('''
const a = TextStyle(fontFamily: 'Some Font');
const b = TextStyle(fontFamily: AppFonts.other);
final c = TextStyle(fontFamily: family);
final d = TextStyle(fontFamily: pack.familyName);
'''),
        hasLength(4),
      );
    });

    test('keeps the pack family out of the fallback', () {
      expect(
        violations('final a = TextStyle(fontFamilyFallback: [state.family]);'),
        hasLength(1),
      );
      expect(
        violations("const b = TextStyle(fontFamilyFallback: ['Some Font']);"),
        hasLength(1),
      );
    });

    test('flags a FontLoader anywhere but the pack font service', () {
      expect(violations('final l = FontLoader(family);'), hasLength(1));
      expect(_violations({_loader: 'final l = FontLoader(family);'}), isEmpty);
    });

    test('ignores comments and the generated tokens', () {
      expect(violations('// fontFamily: Some Font\n'), isEmpty);
      expect(
        _violations({'lib/ui/core/theme/tokens.g.dart': "fontFamily: 'X'"}),
        isEmpty,
      );
    });

    test('reads the families of a pubspec', () {
      expect(
        _declaredFamilies('''
  fonts:
    - family: First Family
      fonts:
        - asset: a.ttf
    - family: Second
'''),
        {'First Family', 'Second'},
      );
    });
  });
}
