import 'package:flutter_test/flutter_test.dart';

import 'dart_imports.dart';
import 'dart_source.dart';

/// The page drawing is the pack's, drawn in the reading theme's own colours
/// and in no other (D-263; `RD-03`): an ink fill in the `quran-ink` token, a
/// white fill in the `ground` token, and nothing about a shape changes. The
/// painter folder takes every colour from the generated tokens; the code that
/// asks it for a picture passes those two tokens as they are.
const _painter = 'lib/ui/core/pages/';

/// The painter folder takes colours from `AppColors` only: no literal, no
/// derived colour. (`no_literals_test.dart` scans all of `lib/`, this folder
/// included; this one names the rule for the folder and also refuses colours
/// computed from a token.)
final _literals = RegExp(
  r'\bColor\s*\.\s*from\w*|\bColor\s*\(|\b(?:Cupertino)?Colors\s*\.|'
  r'\b0[xX][0-9A-Fa-f]{8}|\bColor\s*\.\s*lerp\b|\.\s*with(?:Values|Opacity|'
  r'Alpha|Red|Green|Blue)\b',
);

/// What would recolour or blend a drawing: none of it belongs in the painter
/// folder, nor in a file that shows a page's picture.
final _recolouring = RegExp(
  r'\b(?:ColorFilter\w*|BlendMode|ShaderMask|ImageFilter\w*|BackdropFilter|'
  r'saveLayer|colorFilter|blendMode)\b',
);

/// The painter draws a page at full strength. The deck may fade whole pages
/// into one another for a reader who asks to reduce motion (D-097), which is
/// a transition between pages and not a colour of one, so only the painter
/// folder is held to this.
final _fading = RegExp(r'\bOpacity\b');

/// Files outside the folder that record or show a page's picture.
const _pictureImports = {
  'lib/ui/core/pages/page_pictures.dart',
  'lib/ui/core/pages/page_picture.dart',
  'lib/ui/core/pages/zoomable_page.dart',
};

/// The only two paints of a page: the ink fill, and the white fill that the
/// reading theme turns into its ground.
final _pagePaints = RegExp(
  r'PageFill\s*\.\s*(ink|white)\s*:\s*Paint\s*\(\s*\)\s*\.\.\s*color\s*=\s*'
  r'(\w+)\s*,',
);
final _paintCreation = RegExp(r'\bPaint\s*\(');
const _paintColour = {'ink': 'ink', 'white': 'ground'};

final _inkArgument = RegExp(r'(?<![\w.])ink\s*:\s*([^,)]*?)\s*[,)]');
final _groundArgument = RegExp(r'(?<![\w.])ground\s*:\s*([^,)]*?)\s*[,)]');
final _whitespace = RegExp(r'\s');

bool _scanned(String path) => !path.endsWith('.g.dart');

/// Broken rules, as `path:line: what`.
List<String> _violations(Map<String, String> sources) => [
  for (final MapEntry(key: path, value: source) in sources.entries)
    if (_scanned(path)) ..._violationsIn(path, source),
];

Iterable<String> _violationsIn(String path, String source) sync* {
  final scanned = ScannedSource(source);
  final code = scanned.code;
  final inPainter = path.startsWith(_painter);
  final showsPictures = importsOf(path, source).any(_pictureImports.contains);
  String at(Match match) =>
      '$path:${scanned.lineOf(match.start)}: '
      '${match[0]!.replaceAll(_whitespace, '')}';

  if (inPainter) {
    for (final match in _literals.allMatches(code)) {
      yield '${at(match)} (colour not from a token)';
    }
  }
  if (inPainter || showsPictures) {
    for (final match in _recolouring.allMatches(code)) {
      yield '${at(match)} (recolours a page)';
    }
  }
  if (inPainter) {
    for (final match in _fading.allMatches(code)) {
      yield '${at(match)} (fades a page)';
    }
    yield* _paintsIn(path, scanned);
  }
  if (inPainter || showsPictures) {
    yield* _arguments(path, scanned, _inkArgument, 'ink', 'colors.quranInk');
    yield* _arguments(
      path,
      scanned,
      _groundArgument,
      'ground',
      'colors.ground',
    );
  }
}

// Every `Paint(` of the folder is one of the two page paints, in the colour
// of its own fill kind.
Iterable<String> _paintsIn(String path, ScannedSource source) sync* {
  final code = source.code;
  final allowed = <int>{};
  for (final match in _pagePaints.allMatches(code)) {
    final kind = match[1]!;
    if (match[2] != _paintColour[kind]) {
      yield '$path:${source.lineOf(match.start)}: the $kind fill is painted '
          'in ${match[2]}, not ${_paintColour[kind]}';
    }
    allowed.add(code.indexOf('Paint', match.start));
  }
  for (final match in _paintCreation.allMatches(code)) {
    if (!allowed.contains(match.start)) {
      yield '$path:${source.lineOf(match.start)}: a paint that is not a page '
          'paint';
    }
  }
}

// `ink:` and `ground:` handed on to the painter: the token itself where the
// theme is read, the parameter where it is passed down the painter folder.
Iterable<String> _arguments(
  String path,
  ScannedSource source,
  RegExp argument,
  String name,
  String token,
) sync* {
  final inPainter = path.startsWith(_painter);
  for (final match in argument.allMatches(source.code)) {
    final value = match[1]!.replaceAll(_whitespace, '');
    if (value != token && !(inPainter && value == name)) {
      yield '$path:${source.lineOf(match.start)}: $name: $value, '
          'not $token';
    }
  }
}

void main() {
  test('the painter folder uses colours from the tokens only', () {
    final sources = dartSources('lib');
    final folder = sources.keys.where((path) => path.startsWith(_painter));
    expect(folder, isNotEmpty, reason: 'the painter folder moved');
    expect(_violations(sources), isEmpty);
  });

  test('page ink is painted in quran-ink and nothing else', () {
    final sources = dartSources('lib');
    final callers = [
      for (final MapEntry(:key, :value) in sources.entries)
        if (!key.startsWith(_painter) &&
            importsOf(key, value).any(_pictureImports.contains) &&
            _inkArgument.hasMatch(ScannedSource(value).code))
          key,
    ];
    expect(
      callers,
      isNotEmpty,
      reason: 'no caller found: the guard looks at nothing',
    );
    expect(_violations(sources), isEmpty);
  });

  group('the checker', () {
    const painter = 'lib/ui/core/pages/page_picture.dart';
    const feature = 'lib/ui/features/mushaf/views/page_deck.dart';
    const pictures =
        "import 'package:holyquran/ui/core/pages/page_pictures.dart';\n";
    const goodPaints = '''
final paints = {
  PageFill.ink: Paint()..color = ink,
  PageFill.white: Paint()..color = ground,
};
''';

    test('accepts the page paints and the tokens as passed', () {
      expect(
        _violations({
          painter: goodPaints,
          'lib/ui/core/pages/page_pictures.dart':
              'recordPage(c, pageSize: s, ink: ink, ground: ground);',
          feature:
              '$pictures'
              'p.of(d, pageSize: s, ink: colors.quranInk, ground: colors.ground);',
        }),
        isEmpty,
      );
    });

    test('flags a literal or derived colour in the painter folder', () {
      expect(
        _violations({
          'lib/ui/core/pages/a.dart': '''
const a = Color(0xFF112233);
final b = Colors.black;
final c = colors.quranInk.withValues(alpha: 0.5);
final d = Color.lerp(x, y, 0.5);
const e = 0x80FFFFFF;
''',
        }),
        [
          'lib/ui/core/pages/a.dart:1: Color( (colour not from a token)',
          'lib/ui/core/pages/a.dart:1: 0xFF112233 (colour not from a token)',
          'lib/ui/core/pages/a.dart:2: Colors. (colour not from a token)',
          'lib/ui/core/pages/a.dart:3: .withValues (colour not from a token)',
          'lib/ui/core/pages/a.dart:4: Color.lerp (colour not from a token)',
          'lib/ui/core/pages/a.dart:5: 0x80FFFFFF (colour not from a token)',
        ],
      );
    });

    test('does not scan other folders for literals', () {
      expect(
        _violations({'lib/ui/core/widgets/a.dart': 'const a = Color(0xFF1);'}),
        isEmpty,
      );
    });

    test('flags a page painted in a colour that is not its own', () {
      expect(
        _violations({
          painter: '''
final paints = {
  PageFill.ink: Paint()..color = ground,
  PageFill.white: Paint()..color = ink,
};
''',
        }),
        [
          '$painter:2: the ink fill is painted in ground, not ink',
          '$painter:3: the white fill is painted in ink, not ground',
        ],
      );
    });

    test('flags a paint that is not a page paint', () {
      expect(
        _violations({painter: '$goodPaints final extra = Paint()..color = x;'}),
        ['$painter:5: a paint that is not a page paint'],
      );
    });

    test('flags ink or ground that is not the token', () {
      expect(
        _violations({
          feature:
              '$pictures'
              'p.of(d, ink: colors.ink, ground: colors.surface);\n'
              'p.isReady(d, ink: colors.quranInk,\n'
              '  ground: other);',
        }),
        [
          '$feature:2: ink: colors.ink, not colors.quranInk',
          '$feature:2: ground: colors.surface, not colors.ground',
          '$feature:4: ground: other, not colors.ground',
        ],
      );
    });

    test('flags a parameter passed on outside the painter folder', () {
      expect(
        _violations({feature: '${pictures}p.of(d, ink: ink, ground: ground);'}),
        [
          '$feature:2: ink: ink, not colors.quranInk',
          '$feature:2: ground: ground, not colors.ground',
        ],
      );
    });

    test('flags a filter or blend over a page', () {
      expect(
        _violations({
          painter: goodPaints,
          'lib/ui/core/pages/z.dart': 'canvas.saveLayer(r, paint);',
          'lib/ui/core/pages/o.dart':
              'final w = Opacity(opacity: 1, child: c);',
          feature:
              '${pictures}final w = ColorFiltered(colorFilter: f, child: c);\n'
              'final b = BlendMode.srcIn;',
        }),
        [
          'lib/ui/core/pages/z.dart:1: saveLayer (recolours a page)',
          'lib/ui/core/pages/o.dart:1: Opacity (fades a page)',
          '$feature:2: ColorFiltered (recolours a page)',
          '$feature:2: colorFilter (recolours a page)',
          '$feature:3: BlendMode (recolours a page)',
        ],
      );
    });

    test('lets a feature fade whole pages for reduced motion', () {
      expect(
        _violations({
          feature: '${pictures}final w = Opacity(opacity: 0.5, child: c);',
        }),
        isEmpty,
      );
    });

    test('ignores comments and strings', () {
      expect(
        _violations({
          'lib/ui/core/pages/a.dart': '''
// Color(0xFF112233), ink: red, Paint() and ColorFilter are not here
final s = 'Colors.red ink: x';
''',
        }),
        isEmpty,
      );
    });
  });
}
