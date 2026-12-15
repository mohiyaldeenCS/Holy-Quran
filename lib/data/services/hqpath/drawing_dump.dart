import 'dart:typed_data';

import '../../../domain/models/page_operator.dart';
import 'name_pool.dart';
import 'operator_buffer.dart';

/// The canonical dump of one record (docs/CONTENT_PACKS.md, "Canonical dump
/// and `drawing_sha256`"): a line per operator, `REF` already expanded.
String dumpOperators(OperatorBuffer operators, NamePool pool) {
  final out = StringBuffer();
  for (var i = 0; i < operators.length; i++) {
    final operator = PageOperator.byCode(operators.codes[i])!;
    final operands = _operands(operators, pool, i, operator);
    out
      ..write(operator.token)
      ..write(' ')
      ..write(operands.join(' '))
      ..write('\n');
  }
  return out.toString();
}

List<String> _operands(
  OperatorBuffer ops,
  NamePool pool,
  int i,
  PageOperator operator,
) {
  final coordinates = ops.coordinates
      .sublist(ops.coordinateStart(i), ops.coordinateStart(i + 1))
      .map((value) => '$value');
  final decimals = [
    for (var j = ops.decimalStart(i); j < ops.decimalStart(i + 1); j++)
      '${ops.digits[j]}e${ops.places[j]}',
  ];
  final arguments = ops.arguments.sublist(
    ops.argumentStart(i),
    ops.argumentStart(i + 1),
  );
  String name(int id) => _hex(pool.names[id]);
  return switch (operator) {
    PageOperator.cm ||
    PageOperator.k ||
    PageOperator.g ||
    PageOperator.tl ||
    PageOperator.scn => decimals,
    PageOperator.gs || PageOperator.cs => [name(arguments[0])],
    PageOperator.bdc => [
      name(arguments[0]),
      name(arguments[1]),
      '${arguments[2]}',
    ],
    PageOperator.bx => [name(arguments[0]), ...decimals],
    PageOperator.di => [
      name(arguments[0]),
      for (final value in arguments.sublist(1, 5)) '$value',
      '[${decimals.join(',')}]',
      _hex(ops.images[ops.imageStart(i)].bytes),
    ],
    PageOperator.ly => [for (final value in arguments) '$value'],
    _ => [...coordinates],
  };
}

String _hex(Uint8List bytes) {
  final out = StringBuffer('/');
  for (final byte in bytes) {
    out.write(byte.toRadixString(16).padLeft(2, '0'));
  }
  return out.toString();
}
