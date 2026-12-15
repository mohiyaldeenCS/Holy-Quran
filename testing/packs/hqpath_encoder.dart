import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import 'hqpath_flat.dart';
import 'hqpath_varint.dart';
import 'hqpath_xz.dart';

export 'hqpath_flat.dart';
export 'hqpath_varint.dart';
export 'hqpath_xz.dart';

/// The codes of the operators `hqpath` 1 allows, from the table of
/// docs/CONTENT_PACKS.md, "Operator codes" (written here once more, so that
/// the tests do not borrow the decoder's).
const hqpathCodes = {
  'BDC': 2,
  'EMC': 6,
  'Q': 12,
  'TL': 17,
  'W': 18,
  'c': 22,
  'cm': 23,
  'cs': 24,
  'f': 26,
  'f*': 27,
  'g': 28,
  'gs': 29,
  'h': 30,
  'k': 33,
  'l': 34,
  'm': 35,
  'n': 36,
  'q': 37,
  're': 38,
  'scn': 43,
  'v': 44,
  'y': 46,
  'BX': 47,
  'EX': 48,
  'DI': 49,
  'LY': 50,
  'REF': 51,
};

const _pairsOfSubpathOp = {'l': 1, 'c': 3, 'v': 2, 'y': 2, 'h': 0};
const _int32Min = -(1 << 31);
const _int32Max = (1 << 31) - 1;

/// One record of the drawing, uncompressed (docs/CONTENT_PACKS.md, "A
/// record"): the operators as given, one for one. A `REF` is written as it
/// is, its base moved to the end of entry `ints[0]` of [table].
Uint8List encodeRecord(
  List<FlatOp> ops, {
  List<List<FlatOp>> table = const [],
}) {
  final names = {for (final op in ops) ...op.names}.toList()..sort();
  final nameIndex = {for (final (i, name) in names.indexed) name: i};
  final codes = BytesBuilder();
  final coords = BytesBuilder();
  final misc = BytesBuilder();
  var px = 0;
  var py = 0;

  void pair(int x, int y) {
    for (final value in [x, y]) {
      if (value < _int32Min || value > _int32Max) {
        throw ArgumentError.value(value, 'coordinate', 'outside 32 bits');
      }
    }
    coords
      ..add(svarint(x - px))
      ..add(svarint(y - py));
    px = x;
    py = y;
  }

  void decimals(Iterable<FlatDecimal> values) {
    for (final value in values) {
      if (value.places < 0 || value.places > 9) {
        throw ArgumentError.value(value.places, 'places');
      }
      misc
        ..add(uvarint(value.places))
        ..add(svarint(value.digits));
    }
  }

  for (final op in ops) {
    codes.addByte(hqpathCodes[op.op] ?? (throw ArgumentError.value(op.op)));
    final path = op.path;
    switch (op.op) {
      case 'm' || 'l':
        pair(path[0], path[1]);
      case 'c':
        for (var i = 0; i < 6; i += 2) {
          pair(path[i], path[i + 1]);
        }
      case 'v' || 'y':
        pair(path[0], path[1]);
        pair(path[2], path[3]);
      case 're':
        pair(path[0], path[1]);
        for (final size in path.sublist(2)) {
          if (size < _int32Min || size > _int32Max) {
            throw ArgumentError.value(size, 'size', 'outside 32 bits');
          }
          coords.add(svarint(size));
        }
      case 'EX':
        misc.add(uvarint(0));
      case 'cm' || 'k' || 'g' || 'TL':
        decimals(op.decimals);
      case 'scn':
        misc.add(uvarint(1));
        decimals(op.decimals);
      case 'gs' || 'cs':
        misc.add(uvarint(nameIndex[op.names.single]!));
      case 'BDC':
        misc
          ..add(uvarint(nameIndex[op.names[0]]!))
          ..add(uvarint(nameIndex[op.names[1]]!))
          ..add(uvarint(op.ints[0]));
      case 'BX':
        misc.add(uvarint(nameIndex[op.names.single]!));
        decimals(op.decimals);
      case 'DI':
        misc.add(uvarint(nameIndex[op.names.single]!));
        for (final value in op.ints) {
          misc.add(uvarint(value));
        }
        misc.add(uvarint(op.decimals.length));
        decimals(op.decimals);
        misc
          ..add(uvarint(op.bytes!.length))
          ..add(op.bytes!);
      case 'LY':
        misc
          ..add(uvarint(op.ints[0]))
          ..add(uvarint(op.ints[1]));
      case 'REF':
        pair(path[0], path[1]);
        final index = op.ints[0];
        misc.add(uvarint(index));
        if (index < table.length) {
          final (x0, y0) = (path[0], path[1]);
          for (final entry in table[index]) {
            if (entry.path.isEmpty) continue;
            px = x0 + entry.path[entry.path.length - 2];
            py = y0 + entry.path.last;
          }
        }
      default:
        break;
    }
  }

  return rawRecord(
    names: [for (final name in names) utf8.encode(name)],
    ops: codes.takeBytes(),
    coords: coords.takeBytes(),
    misc: misc.takeBytes(),
  );
}

/// A record from its parts; each length defaults to the true one, and may be
/// overridden to make a defective record.
Uint8List rawRecord({
  List<List<int>> names = const [],
  List<int> ops = const [],
  List<int> coords = const [],
  List<int> misc = const [],
  int? opCount,
  int? opsLength,
  int? coordsLength,
}) => Uint8List.fromList([
  ...uvarint(names.length),
  for (final name in names) ...[...uvarint(name.length), ...name],
  ...uvarint(opCount ?? ops.length),
  ...uvarint(opsLength ?? ops.length),
  ...uvarint(coordsLength ?? coords.length),
  ...ops,
  ...coords,
  ...misc,
]);

/// A table, uncompressed: [entries] hold `l c v y h` with coordinates
/// relative to the `m`.
Uint8List encodeTable(List<List<FlatOp>> entries) {
  final ops = BytesBuilder()..add(uvarint(entries.length));
  final coords = BytesBuilder();
  for (final entry in entries) {
    ops.add(uvarint(entry.length));
    var x = 0;
    var y = 0;
    for (final op in entry) {
      ops.addByte(hqpathCodes[op.op]!);
      for (var i = 0; i < op.path.length; i += 2) {
        coords
          ..add(svarint(op.path[i] - x))
          ..add(svarint(op.path[i + 1] - y));
        x = op.path[i];
        y = op.path[i + 1];
      }
    }
  }
  final opBytes = ops.takeBytes();
  return Uint8List.fromList([
    ...uvarint(opBytes.length),
    ...opBytes,
    ...coords.takeBytes(),
  ]);
}

/// The five records of a flattened page: the scaffold with its `LY`
/// operators, then the layers 0 to 3 (docs/CONTENT_PACKS.md, "What is
/// encoded").
List<List<FlatOp>> cutRecords(List<FlatOp> flat) {
  final records = List.generate(5, (_) => <FlatOp>[]);
  var i = 0;
  while (i < flat.length) {
    if (flat[i].op != 'BDC') {
      records[0].add(flat[i++]);
      continue;
    }
    final layer = flat[i].ints[0];
    final start = i;
    do {
      if (i > start && flat[i].op == 'BDC') throw StateError('nested BDC');
      records[layer + 1].add(flat[i]);
    } while (flat[i++].op != 'EMC');
    records[0].add(FlatOp('LY', ints: [layer, i - start]));
  }
  return records;
}

/// The canonical dump of [ops] (docs/CONTENT_PACKS.md, "Canonical dump and
/// `drawing_sha256`"); `REF` is not supported, as it never appears in a dump.
String dumpFlat(List<FlatOp> ops) {
  String hex(List<int> bytes) =>
      '/${bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join()}';
  String name(String token) => hex(utf8.encode(token));
  final out = StringBuffer();
  for (final op in ops) {
    final operands = switch (op.op) {
      'm' || 'l' || 'c' || 'v' || 'y' || 're' => op.path.map((v) => '$v'),
      'cm' || 'k' || 'g' || 'TL' || 'scn' => op.decimals.map((d) => '$d'),
      'gs' || 'cs' => [name(op.names.single)],
      'BDC' => [name(op.names[0]), name(op.names[1]), '${op.ints[0]}'],
      'BX' => [name(op.names.single), ...op.decimals.map((d) => '$d')],
      'DI' => [
        name(op.names.single),
        ...op.ints.map((v) => '$v'),
        '[${op.decimals.join(',')}]',
        hex(op.bytes!),
      ],
      'LY' => op.ints.map((v) => '$v'),
      _ => const <String>[],
    };
    out.write('${op.op} ${operands.join(' ')}\n');
  }
  return out.toString();
}

/// The canonical dump of a page: its five records after `#record K`.
String dumpFlatPage(List<FlatOp> flat) {
  final out = StringBuffer();
  for (final (k, record) in cutRecords(flat).indexed) {
    out
      ..write('#record $k\n')
      ..write(dumpFlat(record));
  }
  return out.toString();
}

/// `drawing_sha256` of a page.
String flatPageSha256(List<FlatOp> flat) =>
    sha256.convert(ascii.encode(dumpFlatPage(flat))).toString();

/// What the builder writes for the pages of one part.
final class EncodedPart {
  const EncodedPart({
    required this.shared,
    required this.table,
    required this.drawings,
    required this.drawingSha256,
  });

  /// `part.shared`.
  final Uint8List shared;
  final List<List<FlatOp>> table;

  /// One `page.drawing` per page.
  final List<Uint8List> drawings;

  /// One hash per page, from the dump of the source operators.
  final List<String> drawingSha256;
}

/// Encodes [pages] as one part: the table of shared subpaths (docs/
/// CONTENT_PACKS.md, "Shared subpaths"), and each page's five records with
/// every occurrence of an entry written as `REF`.
EncodedPart encodePart(List<List<FlatOp>> pages) {
  final records = [for (final page in pages) cutRecords(page)];
  final table = sharedSubpaths([for (final page in records) ...page]);
  final drawings = <Uint8List>[];
  for (final page in records) {
    final out = BytesBuilder();
    for (final record in page) {
      final container = xzContainer(
        encodeRecord(replaceShared(record, table), table: table),
      );
      out
        ..add(uvarint(container.length))
        ..add(container);
    }
    drawings.add(out.takeBytes());
  }
  return EncodedPart(
    shared: xzContainer(encodeTable(table)),
    table: table,
    drawings: drawings,
    drawingSha256: [for (final page in pages) flatPageSha256(page)],
  );
}

typedef _Subpath = ({int start, int end, String key, int numbers});

List<_Subpath> _subpaths(List<FlatOp> record) {
  final found = <_Subpath>[];
  var i = 0;
  while (i < record.length) {
    if (record[i].op != 'm') {
      i++;
      continue;
    }
    var end = i + 1;
    while (end < record.length &&
        _pairsOfSubpathOp.containsKey(record[end].op)) {
      end++;
    }
    final (x0, y0) = (record[i].path[0], record[i].path[1]);
    final run = record.sublist(i + 1, end);
    if (run.isNotEmpty) {
      found.add((
        start: i,
        end: end,
        key: run
            .map(
              (op) =>
                  '${op.op}:${[for (final (j, v) in op.path.indexed) v - (j.isEven ? x0 : y0)].join(',')}',
            )
            .join(';'),
        numbers: run.fold(0, (sum, op) => sum + op.path.length),
      ));
    }
    i = end;
  }
  return found;
}

/// The part's table from all records of all its pages, in order: keys of at
/// least 8 numbers that occur at least twice, by count then first occurrence.
List<List<FlatOp>> sharedSubpaths(List<List<FlatOp>> records) {
  final counts = <String, int>{};
  final first = <String, List<FlatOp>>{};
  for (final record in records) {
    for (final subpath in _subpaths(record)) {
      if (subpath.numbers < 8) continue;
      counts.update(subpath.key, (n) => n + 1, ifAbsent: () => 1);
      first.putIfAbsent(subpath.key, () {
        final (x0, y0) = (
          record[subpath.start].path[0],
          record[subpath.start].path[1],
        );
        return [
          for (final op in record.sublist(subpath.start + 1, subpath.end))
            FlatOp(
              op.op,
              path: [
                for (final (j, v) in op.path.indexed) v - (j.isEven ? x0 : y0),
              ],
            ),
        ];
      });
    }
  }
  final keys = counts.keys.where((key) => counts[key]! >= 2).toList();
  final order = {for (final (i, key) in first.keys.indexed) key: i};
  keys.sort((a, b) {
    final byCount = counts[b]!.compareTo(counts[a]!);
    return byCount != 0 ? byCount : order[a]!.compareTo(order[b]!);
  });
  return [for (final key in keys) first[key]!];
}

/// [record] with every subpath that [table] holds written as one `REF`.
List<FlatOp> replaceShared(List<FlatOp> record, List<List<FlatOp>> table) {
  final keyed = {for (final (i, entry) in table.indexed) _entryKey(entry): i};
  final out = <FlatOp>[];
  var at = 0;
  for (final subpath in _subpaths(record)) {
    out.addAll(record.sublist(at, subpath.start));
    final index = keyed[subpath.key];
    if (index == null) {
      out.addAll(record.sublist(subpath.start, subpath.end));
    } else {
      out.add(FlatOp('REF', path: record[subpath.start].path, ints: [index]));
    }
    at = subpath.end;
  }
  return out..addAll(record.sublist(at));
}

String _entryKey(List<FlatOp> entry) =>
    entry.map((op) => '${op.op}:${op.path.join(',')}').join(';');
