import 'package:flutter_test/flutter_test.dart';

import 'dart_imports.dart';
import 'dart_source.dart';

/// A page's drawing is transformed in exactly two places: decoded by the
/// `hqpath` decoder and interpreted, scaled and recorded as a picture by the
/// painter (docs/CONTENT_PACKS.md, "How the app paints"; `RD-03`, `NF-02`).
/// Nothing else under `lib/` reaches into either, so no other code can
/// simplify, merge, re-order, recolour or cache a drawing of its own.
const _decoder = 'lib/data/services/hqpath/';
const _painter = 'lib/ui/core/pages/';

/// The one file outside the two folders that calls the decoder: the pages
/// repository reads a part of the pack and decodes its drawings on another
/// isolate (D-260). It is named, not matched by folder, so a second caller
/// fails. A listed file that no longer imports the decoder fails too.
const _decoderCallers = {'lib/data/repositories/mushaf_page_repository.dart'};

/// The model of a drawing, which the decoder fills and the painter reads.
const _models = {
  'lib/domain/models/page_drawing.dart',
  'lib/domain/models/page_operator.dart',
};

/// Painter files, which only the painter folder may import: the camera that
/// scales the page, the interpreter, and the recording of its picture. The
/// picture cache, the zoomable page and the ayah semantics are the painter
/// folder's public face and stay importable.
const _painterInternals = {
  'page_camera.dart',
  'page_commands.dart',
  'page_picture.dart',
  'page_painter.dart',
};

final _decoderNames = RegExp(
  r'\b(?:decodePageDrawing|dumpPage|pageDrawingSha256)\b',
);
final _painterNames = RegExp(
  r'\b(?:interpretPage|recordPage|PagePainter|PageCamera|PageCommand|'
  r'SaveCommand|RestoreCommand|ConcatCommand|ClipRectCommand|ClipPathCommand|'
  r'FillCommand|PageDrawingRefused)\b',
);
final _drawingFields = RegExp(
  r'\.(?:operators|coordinates|decimalDigits|decimalPlaces)\b',
);

bool _in(String path, String folder) => path.startsWith(folder);

bool _isDecoderImport(String uri) => uri.startsWith(_decoder);

bool _isPainterInternal(String uri) =>
    _in(uri, _painter) && _painterInternals.contains(uri.split('/').last);

/// Broken rules, as `path: what`.
List<String> _violations(Map<String, String> sources) => [
  for (final MapEntry(key: path, value: source) in sources.entries)
    ..._violationsIn(path, source),
  ..._staleCallers(sources),
];

Iterable<String> _violationsIn(String path, String source) sync* {
  final inDecoder = _in(path, _decoder);
  final inPainter = _in(path, _painter);
  final code = ScannedSource(source).code;
  for (final uri in importsOf(path, source)) {
    if (_isDecoderImport(uri) &&
        !inDecoder &&
        !inPainter &&
        !_decoderCallers.contains(path)) {
      yield '$path: imports the decoder, $uri';
    }
    if (_isPainterInternal(uri) && !inPainter) {
      yield '$path: imports the painter internals, $uri';
    }
  }
  if (!inDecoder && !inPainter) {
    if (!_decoderCallers.contains(path) && !_models.contains(path)) {
      for (final match in _decoderNames.allMatches(code)) {
        yield '$path:${_line(code, match.start)}: ${match[0]} outside the decoder';
      }
    }
    for (final match in _painterNames.allMatches(code)) {
      yield '$path:${_line(code, match.start)}: ${match[0]} outside the painter';
    }
    if (!_models.contains(path)) {
      for (final match in _drawingFields.allMatches(code)) {
        yield '$path:${_line(code, match.start)}: raw drawing field '
            '${match[0]}';
      }
    }
  }
}

Iterable<String> _staleCallers(Map<String, String> sources) sync* {
  for (final caller in _decoderCallers) {
    final source = sources[caller];
    if (source == null) {
      yield '$caller: listed as a decoder caller but missing';
    } else if (!importsOf(caller, source).any(_isDecoderImport)) {
      yield '$caller: listed as a decoder caller but does not import it';
    }
  }
}

int _line(String code, int offset) =>
    '\n'.allMatches(code.substring(0, offset)).length + 1;

void main() {
  test('only the decoder and painter folders transform a page drawing', () {
    final sources = dartSources('lib');
    expect(
      sources.keys.where((path) => _in(path, _decoder)),
      isNotEmpty,
      reason: 'the decoder folder moved: update this guard',
    );
    expect(
      sources.keys.where((path) => _in(path, _painter)),
      isNotEmpty,
      reason: 'the painter folder moved: update this guard',
    );
    expect(_violations(sources), isEmpty);
  });

  group('the checker', () {
    const caller = 'lib/data/repositories/mushaf_page_repository.dart';
    const decoderImport =
        "import 'package:holyquran/data/services/hqpath/hqpath.dart';";
    final listed = {caller: decoderImport};

    test('lets the two folders, the models and the listed caller work', () {
      expect(
        _violations({
          ...listed,
          'lib/data/services/hqpath/hqpath.dart':
              'PageDrawing decodePageDrawing() {}',
          'lib/ui/core/pages/page_picture.dart':
              "import 'page_commands.dart';\nfinal p = interpretPage(d);",
          'lib/domain/models/page_drawing.dart':
              'final operators = x.operators;',
          'lib/ui/features/mushaf/views/page_slot.dart':
              "import 'package:holyquran/ui/core/pages/page_pictures.dart';\n"
              "import 'package:holyquran/ui/core/pages/zoomable_page.dart';",
        }),
        isEmpty,
      );
    });

    test('flags the decoder imported from anywhere else', () {
      const x = 'lib/ui/features/mushaf/view_models/x.dart';
      const other = 'lib/data/repositories/other_repository.dart';
      const y = 'lib/domain/models/y.dart';
      const hqpath = 'lib/data/services/hqpath/hqpath.dart';
      expect(
        _violations({
          ...listed,
          x: decoderImport,
          other:
              "import '../services/hqpath/hqpath.dart' show decodePageDrawing;",
          y: "export 'package:holyquran/data/services/hqpath/byte_reader.dart';",
        }),
        [
          '$x: imports the decoder, $hqpath',
          '$other: imports the decoder, $hqpath',
          '$other:1: decodePageDrawing outside the decoder',
          '$y: imports the decoder, ${hqpath.replaceAll('hqpath.dart', 'byte_reader.dart')}',
        ],
      );
    });

    test('flags the painter internals imported or used outside it', () {
      const w = 'lib/ui/features/mushaf/views/w.dart';
      const pages = 'lib/ui/core/pages';
      expect(
        _violations({
          ...listed,
          w: '''
import 'package:holyquran/ui/core/pages/page_commands.dart';
import 'package:holyquran/ui/core/pages/page_painter.dart';
final c = interpretPage(d);
final p = recordPage(c);
''',
        }),
        [
          '$w: imports the painter internals, $pages/page_commands.dart',
          '$w: imports the painter internals, $pages/page_painter.dart',
          '$w:3: interpretPage outside the painter',
          '$w:4: recordPage outside the painter',
        ],
      );
    });

    test('flags a raw drawing field read outside the folders', () {
      expect(
        _violations({
          ...listed,
          'lib/ui/features/mushaf/views/w.dart': 'final n = drawing.operators.length + drawing.coordinates.length;',
        }),
        [
          'lib/ui/features/mushaf/views/w.dart:1: raw drawing field .operators',
          'lib/ui/features/mushaf/views/w.dart:1: raw drawing field .coordinates',
        ],
      );
    });

    test('ignores comments and strings', () {
      expect(
        _violations({
          ...listed,
          'lib/ui/features/mushaf/views/w.dart': '''
// interpretPage and recordPage draw it; drawing.operators is raw
final s = 'PagePainter';
''',
        }),
        isEmpty,
      );
    });

    test('flags a listed caller that is gone or no longer imports it', () {
      expect(_violations({}), [
        '$caller: listed as a decoder caller but missing',
      ]);
      expect(_violations({caller: 'final a = 1;'}), [
        '$caller: listed as a decoder caller but does not import it',
      ]);
    });
  });
}
