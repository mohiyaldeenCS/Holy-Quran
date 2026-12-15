import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'package:holyquran/domain/models/page_drawing.dart';
import 'package:holyquran/domain/models/page_operator.dart';
import 'package:holyquran/ui/core/pages/page_units.dart';

/// One step of painting a page, in the drawing's own space (points, y up).
sealed class PageCommand {
  const PageCommand();
}

/// `q`, and the start of `BX`.
final class SaveCommand extends PageCommand {
  const SaveCommand();
}

/// `Q`, and `EX`.
final class RestoreCommand extends PageCommand {
  const RestoreCommand();
}

/// `cm`, and the `Matrix` of `BX`: column-major, as `Canvas.transform` reads.
final class ConcatCommand extends PageCommand {
  const ConcatCommand(this.matrix);

  final Float64List matrix;
}

/// The `BBox` of `BX`.
final class ClipRectCommand extends PageCommand {
  const ClipRectCommand(this.rect);

  final Rect rect;
}

/// `W` taking effect after the painting operator or `n` that follows it.
final class ClipPathCommand extends PageCommand {
  const ClipPathCommand(this.path);

  final Path path;
}

/// `f`, `f*` and `DI`: [path], with its fill rule, filled with [fill].
final class FillCommand extends PageCommand {
  const FillCommand(this.path, this.fill);

  final Path path;
  final PageFill fill;
}

/// A drawing the painter cannot draw as the format specifies. The page is
/// then not drawn at all, never in part.
final class PageDrawingRefused extends FormatException {
  const PageDrawingRefused(super.message);
}

/// Interprets [drawing] with PDF's model for the operators `hqpath` 1 allows
/// (docs/CONTENT_PACKS.md, "How the app paints"): `m l c v y h re` build the
/// current path in the current matrix, `f` and `f*` fill it nonzero and
/// even-odd, `W` makes it a clip that the next painting operator or `n`
/// applies, `q`/`Q` and `BX`/`EX` save and restore the matrix and the clip, `cm`
/// and `BX` concatenate, and `DI` paints its mask over the unit square. Every
/// shape is given as the drawing states it: nothing is simplified, merged,
/// split, re-ordered or dropped, and only the fill kind decides the colour.
///
/// An unmatched `Q` does nothing, as in every PDF viewer, and a form's
/// operators cannot restore what lies outside it. Throws
/// [PageDrawingRefused] for an operator outside the format, a painted
/// operator with no fill kind, or operands that do not add up.
List<PageCommand> interpretPage(PageDrawing drawing) =>
    _Interpreter(drawing).run();

final class _Interpreter {
  _Interpreter(this._drawing);

  final PageDrawing _drawing;
  final _commands = <PageCommand>[];

  Path _path = Path();
  PathFillType? _pendingClip;
  double _x = 0;
  double _y = 0;
  double _startX = 0;
  double _startY = 0;
  int _depth = 0;
  // The depth each open form started at: its `Q`s stay inside it.
  final _floors = <int>[];

  int _coordinate = 0;
  int _decimal = 0;
  int _argument = 0;
  int _image = 0;

  List<PageCommand> run() {
    final operators = _drawing.operators;
    try {
      for (var i = 0; i < operators.length; i++) {
        final operator = PageOperator.byCode(operators[i]);
        if (operator == null || !PageOperator.allowed.contains(operator)) {
          throw PageDrawingRefused('operator ${operators[i]} is not drawn');
        }
        _step(i, operator);
      }
    } on RangeError {
      throw const PageDrawingRefused('operands are missing');
    }
    if (_coordinate != _drawing.coordinates.length ||
        _decimal != _drawing.decimalDigits.length ||
        _argument != _drawing.arguments.length ||
        _image != _drawing.images.length) {
      throw const PageDrawingRefused('operands left over');
    }
    return _commands;
  }

  double _next() => _drawing.coordinates[_coordinate++] / pageUnitsPerPoint;

  double _decimalValue() {
    final digits = _drawing.decimalDigits[_decimal];
    final places = _drawing.decimalPlaces[_decimal++];
    return digits / math.pow(10, places);
  }

  void _step(int i, PageOperator operator) {
    switch (operator) {
      case PageOperator.m:
        _moveTo(_next(), _next());
      case PageOperator.l:
        _lineTo(_next(), _next());
      case PageOperator.c:
        final (x1, y1, x2, y2) = (_next(), _next(), _next(), _next());
        _cubicTo(x1, y1, x2, y2, _next(), _next());
      case PageOperator.v:
        final (x2, y2) = (_next(), _next());
        _cubicTo(_x, _y, x2, y2, _next(), _next());
      case PageOperator.y:
        final (x1, y1, x3, y3) = (_next(), _next(), _next(), _next());
        _cubicTo(x1, y1, x3, y3, x3, y3);
      case PageOperator.h:
        _path.close();
        _x = _startX;
        _y = _startY;
      case PageOperator.re:
        _rectangle(_next(), _next(), _next(), _next());
      case PageOperator.f:
        _fill(i, PathFillType.nonZero);
      case PageOperator.fStar:
        _fill(i, PathFillType.evenOdd);
      case PageOperator.wUpper:
        _pendingClip = PathFillType.nonZero;
      case PageOperator.n:
        _endPath();
      case PageOperator.q:
        _save();
      case PageOperator.qUpper:
        if (_depth > (_floors.lastOrNull ?? 0)) _restore();
      case PageOperator.cm:
        _commands.add(ConcatCommand(_matrix()));
      case PageOperator.bx:
        _argument++;
        _save();
        _floors.add(_depth);
        _commands.add(ConcatCommand(_matrix()));
        final (left, bottom, right, top) = (
          _decimalValue(),
          _decimalValue(),
          _decimalValue(),
          _decimalValue(),
        );
        _commands.add(ClipRectCommand(Rect.fromLTRB(left, bottom, right, top)));
      case PageOperator.ex:
        if (_floors.isEmpty) throw const PageDrawingRefused('EX has no BX');
        while (_depth > _floors.last) {
          _restore();
        }
        _restore();
        _floors.removeLast();
      case PageOperator.k:
        _decimal += 4;
      case PageOperator.g || PageOperator.tl || PageOperator.scn:
        _decimal += 1;
      case PageOperator.gs || PageOperator.cs:
        _argument += 1;
      case PageOperator.bdc:
        _argument += 3;
      case PageOperator.emc:
        break;
      case PageOperator.di:
        _paintMask(i);
      default:
        throw PageDrawingRefused('operator ${operator.token} is not drawn');
    }
  }

  void _moveTo(double x, double y) {
    _path.moveTo(x, y);
    _x = _startX = x;
    _y = _startY = y;
  }

  void _lineTo(double x, double y) {
    _path.lineTo(x, y);
    _x = x;
    _y = y;
  }

  void _cubicTo(
    double x1,
    double y1,
    double x2,
    double y2,
    double x3,
    double y3,
  ) {
    _path.cubicTo(x1, y1, x2, y2, x3, y3);
    _x = x3;
    _y = y3;
  }

  // As PDF builds it, from (x, y) first along the width, so that a segment
  // that follows continues from the corner it names.
  void _rectangle(double x, double y, double width, double height) {
    _path
      ..moveTo(x, y)
      ..lineTo(x + width, y)
      ..lineTo(x + width, y + height)
      ..lineTo(x, y + height)
      ..close();
    _x = _startX = x;
    _y = _startY = y;
  }

  void _fill(int i, PathFillType rule) {
    final fill = PageFill.fromByte(_drawing.fills[i]);
    if (fill == PageFill.none) {
      throw const PageDrawingRefused('a painted operator has no fill kind');
    }
    _path.fillType = rule;
    _commands.add(FillCommand(_path, fill));
    // The clip needs the same outline under its own rule.
    final clip = _pendingClip;
    if (clip != null) {
      _commands.add(ClipPathCommand(Path.from(_path)..fillType = clip));
      _pendingClip = null;
    }
    _path = Path();
  }

  void _endPath() {
    final clip = _pendingClip;
    if (clip != null) {
      _commands.add(ClipPathCommand(_path..fillType = clip));
      _pendingClip = null;
    }
    _path = Path();
  }

  void _save() {
    _depth++;
    _commands.add(const SaveCommand());
  }

  void _restore() {
    _depth--;
    _commands.add(const RestoreCommand());
  }

  // `a b c d e f` as PDF orders them: x' = ax + cy + e, y' = bx + dy + f.
  Float64List _matrix() {
    final a = _decimalValue();
    final b = _decimalValue();
    final c = _decimalValue();
    final d = _decimalValue();
    final e = _decimalValue();
    final f = _decimalValue();
    return Float64List.fromList([
      a,
      b,
      0,
      0,
      c,
      d,
      0,
      0,
      0,
      0,
      1,
      0,
      e,
      f,
      0,
      1,
    ]);
  }

  // An image mask is painted over the unit square, its first row at the top
  // (y = 1), where the sample read through `Decode` is 0.
  void _paintMask(int i) {
    final fill = PageFill.fromByte(_drawing.fills[i]);
    if (fill == PageFill.none) {
      throw const PageDrawingRefused('a painted operator has no fill kind');
    }
    _argument++;
    final width = _drawing.arguments[_argument++];
    final height = _drawing.arguments[_argument++];
    final bits = _drawing.arguments[_argument++];
    final mask = _drawing.arguments[_argument++] != 0;
    final decodeCount = _drawing.arguments[_argument++];
    final decode = [for (var k = 0; k < decodeCount; k++) _decimalValue()];
    final image = _drawing.images[_image++];
    if (!mask || bits != 1 || width < 1 || height < 1) {
      throw const PageDrawingRefused('an image is not a one-bit mask');
    }
    final stride = (width + 7) ~/ 8;
    if (image.bytes.length != stride * height ||
        (decodeCount != 0 && decodeCount != 2)) {
      throw const PageDrawingRefused('an image mask is not what it says');
    }
    // `Decode` [a b] reads sample s as a + s(b - a); absent, [0 1].
    final first = decode.isEmpty ? 0.0 : decode.first;
    final last = decode.length < 2 ? 1.0 : decode.last;
    final painted = [
      for (var sample = 0; sample < 2; sample++)
        first + sample * (last - first) == 0,
    ];
    final path = Path();
    for (var row = 0; row < height; row++) {
      var column = 0;
      while (column < width) {
        if (!painted[_sample(image.bytes, row * stride, column)]) {
          column++;
          continue;
        }
        final start = column;
        while (column < width &&
            painted[_sample(image.bytes, row * stride, column)]) {
          column++;
        }
        path.addRect(
          Rect.fromLTRB(
            start / width,
            1 - (row + 1) / height,
            column / width,
            1 - row / height,
          ),
        );
      }
    }
    _commands.add(FillCommand(path, fill));
  }

  static int _sample(Uint8List bytes, int rowStart, int column) =>
      (bytes[rowStart + (column >> 3)] >> (7 - (column & 7))) & 1;
}
