import 'dart:typed_data';
import 'dart:ui';

import 'package:holyquran/domain/models/page_drawing.dart';
import 'package:holyquran/domain/models/page_operator.dart';

/// A [PageDrawing] written operator by operator, in thousandths for path
/// operands, as the pack's decoder lays the arrays out (the table of
/// [PageDrawing]). Synthetic shapes only.
final class DrawingBuilder {
  final _operators = <int>[];
  final _coordinates = <int>[];
  final _digits = <int>[];
  final _places = <int>[];
  final _arguments = <int>[];
  final _images = <PageImage>[];
  final _fills = <int>[];

  /// A page's operators in points: path operands are given in points and
  /// stored in thousandths.
  DrawingBuilder path(PageOperator op, List<num> points) {
    _add(op);
    _coordinates.addAll([for (final p in points) (p * 1000).round()]);
    return this;
  }

  DrawingBuilder m(num x, num y) => path(PageOperator.m, [x, y]);
  DrawingBuilder l(num x, num y) => path(PageOperator.l, [x, y]);
  DrawingBuilder re(num x, num y, num w, num h) =>
      path(PageOperator.re, [x, y, w, h]);

  DrawingBuilder op(PageOperator op) {
    _add(op);
    return this;
  }

  DrawingBuilder h() => op(PageOperator.h);
  DrawingBuilder q() => op(PageOperator.q);
  DrawingBuilder restore() => op(PageOperator.qUpper);
  DrawingBuilder clip() => op(PageOperator.wUpper);
  DrawingBuilder n() => op(PageOperator.n);
  DrawingBuilder ex() => op(PageOperator.ex);

  DrawingBuilder fill(PageFill kind, {bool evenOdd = false}) {
    _add(evenOdd ? PageOperator.fStar : PageOperator.f, kind);
    return this;
  }

  /// `cm` with `a b c d e f` as whole numbers or fractions given as
  /// `(digits, places)` pairs.
  DrawingBuilder cm(List<num> matrix) => _decimals(PageOperator.cm, matrix);

  DrawingBuilder k(num c, num m, num y, num k) =>
      _decimals(PageOperator.k, [c, m, y, k]);

  /// `BX` with its `Matrix` and `BBox`.
  DrawingBuilder bx(List<num> matrix, List<num> bbox, {int name = 0}) {
    _add(PageOperator.bx);
    _arguments.add(name);
    for (final v in [...matrix, ...bbox]) {
      _decimal(v);
    }
    return this;
  }

  DrawingBuilder _decimals(PageOperator op, List<num> values) {
    _add(op);
    values.forEach(_decimal);
    return this;
  }

  void _decimal(num value) {
    // Two places keep a test's fractions exact.
    _digits.add((value * 100).round());
    _places.add(2);
  }

  /// `DI` of a one-bit mask; [rows] are strings of `0` and `1`, the first row
  /// the top, each padded to whole bytes.
  DrawingBuilder mask(
    List<String> rows, {
    List<num> decode = const [],
    required PageFill kind,
  }) {
    final width = rows.first.length;
    final stride = (width + 7) ~/ 8;
    final bytes = Uint8List(stride * rows.length);
    for (final (row, bits) in rows.indexed) {
      for (var column = 0; column < width; column++) {
        if (bits[column] == '1') {
          bytes[row * stride + (column >> 3)] |= 0x80 >> (column & 7);
        }
      }
    }
    _add(PageOperator.di, kind);
    _arguments.addAll([0, width, rows.length, 1, 1, decode.length]);
    decode.forEach(_decimal);
    _images.add(
      PageImage(
        width: width,
        height: rows.length,
        bitsPerComponent: 1,
        isMask: true,
        bytes: bytes,
      ),
    );
    return this;
  }

  void _add(PageOperator op, [PageFill fill = PageFill.none]) {
    _operators.add(op.code);
    _fills.add(fill.index);
  }

  PageDrawing build({int page = 1}) => PageDrawing(
    page: page,
    operators: Uint8List.fromList(_operators),
    coordinates: Int32List.fromList(_coordinates),
    decimalDigits: Int64List.fromList(_digits),
    decimalPlaces: Uint8List.fromList(_places),
    arguments: Int32List.fromList(_arguments),
    names: const [],
    images: List.unmodifiable(_images),
    fills: Uint8List.fromList(_fills),
  );
}

/// The colour of the pixel at ([x], [y]) in [image]'s straight RGBA bytes.
Color pixelAt(ByteData rgba, int width, int x, int y) {
  final offset = (y * width + x) * 4;
  return Color.fromARGB(
    rgba.getUint8(offset + 3),
    rgba.getUint8(offset),
    rgba.getUint8(offset + 1),
    rgba.getUint8(offset + 2),
  );
}
