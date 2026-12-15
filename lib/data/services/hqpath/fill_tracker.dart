import 'dart:typed_data';

import '../../../domain/models/page_drawing.dart';
import '../../../domain/models/page_operator.dart';
import 'byte_reader.dart';
import 'operator_buffer.dart';

enum _Paint { ink, white, unknown }

/// The fill of every operator of the joined list, from a graphics-state
/// machine (docs/CONTENT_PACKS.md, "Colours, images and graphics state"):
/// the state is ink at first (PDF's black), white, or unknown, `q`/`BX` save it
/// and `Q`/`EX` restore it. After a `cs`, `scn 1` is ink and `scn 0` white (a
/// Separation colorant at no tint paints nothing: D-263's ground colour). `f`, `f*` and `DI` take the state; painting with
/// an unknown one is refused.
Uint8List computeFills(OperatorBuffer operators, {required String pack}) {
  Never fail(String reason) => refuse(pack, 'drawing: $reason');

  final fills = Uint8List(operators.length);
  final saved = <_Paint>[];
  var state = _Paint.ink;
  for (var i = 0; i < operators.length; i++) {
    final at = operators.decimalStart(i);
    switch (PageOperator.byCode(operators.codes[i])) {
      case PageOperator.q || PageOperator.bx:
        saved.add(state);
      case PageOperator.qUpper || PageOperator.ex:
        if (saved.isEmpty) fail('a restore without a save');
        state = saved.removeLast();
      case PageOperator.k:
        final key = _Decimal(operators, at + 3);
        final noColour = [
          for (var j = 0; j < 3; j++) _Decimal(operators, at + j),
        ].every((decimal) => decimal.isZero);
        state = !noColour
            ? _Paint.unknown
            : key.isOne
            ? _Paint.ink
            : key.isZero
            ? _Paint.white
            : _Paint.unknown;
      case PageOperator.g:
        final gray = _Decimal(operators, at);
        state = gray.isZero
            ? _Paint.ink
            : gray.isOne
            ? _Paint.white
            : _Paint.unknown;
      case PageOperator.cs:
        state = _Paint.unknown;
      case PageOperator.scn:
        final tint = _Decimal(operators, at);
        state = tint.isOne
            ? _Paint.ink
            : tint.isZero
            ? _Paint.white
            : _Paint.unknown;
      case PageOperator.f || PageOperator.fStar || PageOperator.di:
        fills[i] = switch (state) {
          _Paint.ink => PageFill.ink.index,
          _Paint.white => PageFill.white.index,
          _Paint.unknown => fail('a painted fill outside the table'),
        };
      default:
        break;
    }
  }
  return fills;
}

final class _Decimal {
  _Decimal(OperatorBuffer operators, int index)
    : digits = operators.digits[index],
      places = operators.places[index];

  final int digits;
  final int places;

  bool get isZero => digits == 0;

  bool get isOne => digits == _powerOfTen[places];
}

const _powerOfTen = [
  1,
  10,
  100,
  1000,
  10000,
  100000,
  1000000,
  10000000,
  100000000,
  1000000000,
];
