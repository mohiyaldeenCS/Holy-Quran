import '../../../domain/models/page_operator.dart';
import 'byte_reader.dart';
import 'operator_buffer.dart';

/// Rebuilds the page's operator list from its five records
/// (docs/CONTENT_PACKS.md, "What is encoded"): walks the scaffold and, at
/// each `LY`, takes the next `count` operators of that layer's record. Every
/// operator of the four layer records is taken exactly once.
OperatorBuffer joinRecords(
  List<OperatorBuffer> records, {
  required String pack,
}) {
  Never fail(String reason) => refuse(pack, 'drawing: $reason');

  final ly = PageOperator.ly.code;
  final bdc = PageOperator.bdc.code;
  final emc = PageOperator.emc.code;

  for (final layer in records.skip(1)) {
    if (layer.codes.contains(ly)) fail('LY outside the scaffold');
  }
  final scaffold = records.first;
  final taken = List.filled(4, 0);
  final joined = OperatorBuffer();
  void append(OperatorBuffer source, int first, int end) {
    if (joined.length + end - first > maxOperators) {
      fail('more than $maxOperators operators in the joined list');
    }
    joined.appendRange(source, first, end);
  }

  var pending = 0;
  for (var i = 0; i < scaffold.length; i++) {
    final code = scaffold.codes[i];
    if (code == bdc || code == emc) fail('marked content outside a layer run');
    if (code != ly) continue;
    append(scaffold, pending, i);
    pending = i + 1;

    final at = scaffold.argumentStart(i);
    final layer = scaffold.arguments[at];
    final count = scaffold.arguments[at + 1];
    final run = records[layer + 1];
    final first = taken[layer];
    if (count < 2 || count > run.length - first) {
      fail('LY $layer $count does not fit its layer record');
    }
    final last = first + count - 1;
    if (run.codes[first] != bdc ||
        run.arguments[run.argumentStart(first) + 2] != layer) {
      fail('a run of layer $layer does not begin with its BDC');
    }
    if (run.codes[last] != emc) {
      fail('a run of layer $layer does not end in EMC');
    }
    for (var j = first + 1; j < last; j++) {
      if (run.codes[j] == bdc || run.codes[j] == emc) {
        fail('marked content nested in a run of layer $layer');
      }
    }
    append(run, first, last + 1);
    taken[layer] = last + 1;
  }
  append(scaffold, pending, scaffold.length);

  for (var layer = 0; layer < taken.length; layer++) {
    if (taken[layer] != records[layer + 1].length) {
      fail('operators of layer $layer are not in any run');
    }
  }
  return joined;
}
