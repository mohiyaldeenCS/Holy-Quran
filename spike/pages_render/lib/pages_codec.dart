// Spike S2c: a Dart decoder of candidate (d), a port of spike/pages_probe/codec.py
// (decode_record with split=True, decode_table). Pure Dart: no dart:ui, no Flutter.
import 'dart:typed_data';

import 'package:archive/archive.dart';

const int opBDC = 2;
const int opBMC = 3;
const int opCS = 4;
const int opEMC = 6;
const int opRI = 40;
const int opW = 18;
const int opWStar = 19;
const int opC = 22;
const int opCm = 23;
const int opCs = 24;
const int opF = 26;
const int opFStar = 27;
const int opG = 28;
const int opGs = 29;
const int opH = 30;
const int opK = 33;
const int opL = 34;
const int opM = 35;
const int opN = 36;
const int opQSave = 37;
const int opQRestore = 12;
const int opRe = 38;
const int opScn = 43;
const int opV = 44;
const int opY = 46;
const int opBX = 47;
const int opEX = 48;
const int opDI = 49;
const int opLY = 50;
const int opREF = 51;

const List<String> opNames = [
  'B', 'B*', 'BDC', 'BMC', 'CS', 'Do', 'EMC', 'F', 'G', 'J', 'K', 'M', 'Q', //
  'RG', 'S', 'SC', 'SCN', 'TL', 'W', 'W*', 'b', 'b*', 'c', 'cm', 'cs', 'd',
  'f', 'f*', 'g', 'gs', 'h', 'i', 'j', 'k', 'l', 'm', 'n', 'q', 're', 'rg',
  'ri', 's', 'sc', 'scn', 'v', 'w', 'y', 'BX', 'EX', 'DI', 'LY', 'REF',
];

/// Fixed operand counts of encode.ARITY; -1 means a count is stored.
final Int8List arity = _arity();

Int8List _arity() {
  final a = Int8List(opNames.length)..fillRange(0, opNames.length, -1);
  const fixed = {
    'm': 2, 'l': 2, 'c': 6, 'v': 4, 'y': 4, 'h': 0, 're': 4, 'f': 0, 'F': 0, //
    'f*': 0, 'B': 0, 'B*': 0, 'b': 0, 'b*': 0, 'S': 0, 's': 0, 'n': 0, 'W': 0,
    'W*': 0, 'q': 0, 'Q': 0, 'EMC': 0, 'cm': 6, 'gs': 1, 'Do': 1, 'BDC': 2,
    'BMC': 1, 'cs': 1, 'CS': 1, 'g': 1, 'G': 1, 'k': 4, 'K': 4, 'rg': 3,
    'RG': 3, 'w': 1, 'J': 1, 'j': 1, 'M': 1, 'd': 2, 'i': 1, 'ri': 1, 'TL': 1,
  };
  fixed.forEach((k, v) => a[opNames.indexOf(k)] = v);
  return a;
}

bool isNameOp(int op) =>
    op == opGs || op == opCs || op == opCS || op == opRI || op == opBMC;

class _Reader {
  _Reader(this.data, this.pos);
  final Uint8List data;
  int pos;

  int u() {
    var b = data[pos++];
    var n = b & 0x7F;
    var shift = 7;
    while (b & 0x80 != 0) {
      b = data[pos++];
      n |= (b & 0x7F) << shift;
      shift += 7;
    }
    return n;
  }

  int s() {
    final n = u();
    return (n & 1) == 0 ? n >> 1 : -((n + 1) >> 1);
  }
}

/// One shared subpath: operator codes and coordinates relative to its start.
class SharedTable {
  SharedTable(this.ops, this.rel);
  final List<Uint8List> ops;
  final List<Int32List> rel;
}

SharedTable decodeTable(Uint8List data) {
  final head = _Reader(data, 0);
  final nOps = head.u();
  final ops = _Reader(data, head.pos);
  final xy = _Reader(data, head.pos + nOps);
  final n = ops.u();
  final keyOps = <Uint8List>[];
  final keyRel = <Int32List>[];
  for (var i = 0; i < n; i++) {
    final len = ops.u();
    final codes = Uint8List(len);
    final coords = <int>[];
    var px = 0, py = 0;
    for (var j = 0; j < len; j++) {
      final op = ops.data[ops.pos++];
      codes[j] = op;
      final k = _pathArgs(op);
      for (var a = 0; a < k; a++) {
        if (a & 1 != 0) {
          py += xy.s();
          coords.add(py);
        } else {
          px += xy.s();
          coords.add(px);
        }
      }
    }
    keyOps.add(codes);
    keyRel.add(Int32List.fromList(coords));
  }
  return SharedTable(keyOps, keyRel);
}

int _pathArgs(int op) => switch (op) {
  opM || opL => 2,
  opC => 6,
  opV || opY || opRe => 4,
  _ => 0,
};

class _Buf8 {
  Uint8List a = Uint8List(1 << 14);
  int n = 0;
  void add(int v) {
    if (n == a.length) a = Uint8List(n * 2)..setRange(0, n, a);
    a[n++] = v;
  }
}

class _Buf32 {
  Int32List a = Int32List(1 << 16);
  int n = 0;
  void add(int v) {
    if (n == a.length) a = Int32List(n * 2)..setRange(0, n, a);
    a[n++] = v;
  }
}

class _Buf64 {
  Int64List a = Int64List(1 << 10);
  int n = 0;
  void add(int v) {
    if (n == a.length) a = Int64List(n * 2)..setRange(0, n, a);
    a[n++] = v;
  }
}

/// A decoded record as flat arrays. [coords] are absolute path operands in
/// 0.001 pt (for `re`: x, y absolute, then w, h as given). [misc] holds the
/// operands of every other operator, see [dumpRecord] for the layout.
class Record {
  Record(
    this.ops,
    this.opCount,
    this.coords,
    this.coordCount,
    this.misc,
    this.miscCount,
    this.names,
    this.blobs,
  );
  final Uint8List ops;
  final int opCount;
  final Int32List coords;
  final int coordCount;
  final Int64List misc;
  final int miscCount;
  final List<Uint8List> names;
  final List<Uint8List> blobs;
}

Record decodeRecord(Uint8List data, SharedTable? table) {
  final head = _Reader(data, 0);
  final names = <Uint8List>[];
  for (var i = names.length, n = head.u(); i < n; i++) {
    final len = head.u();
    names.add(Uint8List.sublistView(data, head.pos, head.pos + len));
    head.pos += len;
  }
  final count = head.u();
  final nOps = head.u();
  final nXy = head.u();
  final ops = _Reader(data, head.pos);
  final xy = _Reader(data, head.pos + nOps);
  final misc = _Reader(data, head.pos + nOps + nXy);

  final outOps = _Buf8(), outXy = _Buf32();
  final outMisc = _Buf64();
  final blobs = <Uint8List>[];
  var px = 0, py = 0;

  void decs(int n) {
    for (var i = 0; i < n; i++) {
      final places = misc.u();
      outMisc.add(misc.s());
      outMisc.add(places);
    }
  }

  for (var i = 0; i < count; i++) {
    final op = ops.data[ops.pos++];
    switch (op) {
      case opM || opL || opC || opV || opY:
        outOps.add(op);
        for (var k = _pathArgs(op); k > 0; k -= 2) {
          px += xy.s();
          py += xy.s();
          outXy.add(px);
          outXy.add(py);
        }
      case opRe:
        outOps.add(op);
        px += xy.s();
        py += xy.s();
        outXy.add(px);
        outXy.add(py);
        outXy.add(xy.s());
        outXy.add(xy.s());
      case opREF:
        final idx = misc.u();
        px += xy.s();
        py += xy.s();
        final x0 = px, y0 = py;
        outOps.add(opM);
        outXy.add(x0);
        outXy.add(y0);
        final codes = table!.ops[idx];
        final rel = table.rel[idx];
        var r = 0;
        for (var j = 0; j < codes.length; j++) {
          final c = codes[j];
          outOps.add(c);
          if (c == opH) outMisc.add(0);
          for (var k = _pathArgs(c); k > 0; k -= 2) {
            px = x0 + rel[r++];
            py = y0 + rel[r++];
            outXy.add(px);
            outXy.add(py);
          }
        }
      case opBX:
        outOps.add(op);
        outMisc.add(misc.u());
        decs(10);
      case opDI:
        outOps.add(op);
        outMisc.add(misc.u());
        for (var k = 0; k < 4; k++) {
          outMisc.add(misc.u());
        }
        final nDec = misc.u();
        outMisc.add(nDec);
        decs(nDec);
        final len = misc.u();
        blobs.add(Uint8List.sublistView(data, misc.pos, misc.pos + len));
        misc.pos += len;
        outMisc.add(blobs.length - 1);
      case opLY:
        outOps.add(op);
        outMisc.add(misc.u());
        outMisc.add(misc.u());
      case opBDC:
        outOps.add(op);
        outMisc.add(misc.u());
        outMisc.add(misc.u());
        outMisc.add(misc.u());
      default:
        outOps.add(op);
        final n = arity[op] >= 0 ? arity[op] : misc.u();
        outMisc.add(n);
        if (isNameOp(op)) {
          for (var k = 0; k < n; k++) {
            outMisc.add(misc.u());
          }
        } else {
          decs(n);
        }
    }
  }
  return Record(
    outOps.a,
    outOps.n,
    outXy.a,
    outXy.n,
    outMisc.a,
    outMisc.n,
    names,
    blobs,
  );
}

/// The xz container of a record or table, decoded by package:archive.
final XZDecoder _xz = XZDecoder();
Uint8List unxz(Uint8List data, {bool verify = true}) =>
    _xz.decodeBytes(data, verify: verify);

String _hex(Uint8List b) {
  final s = StringBuffer('/');
  for (final v in b) {
    s.write(v.toRadixString(16).padLeft(2, '0'));
  }
  return s.toString();
}

/// The canonical dump of export.py: one line per operator, `op args\n`.
Uint8List dumpRecord(Record r) {
  final out = StringBuffer();
  var c = 0, m = 0;
  String dec(int d, int p) => '${d}e$p';
  String decsStr(int n) {
    final parts = <String>[];
    for (var i = 0; i < n; i++) {
      parts.add(dec(r.misc[m], r.misc[m + 1]));
      m += 2;
    }
    return parts.join(' ');
  }

  for (var i = 0; i < r.opCount; i++) {
    final op = r.ops[i];
    out.write(opNames[op]);
    out.write(' ');
    switch (op) {
      case opM || opL || opC || opV || opY || opRe:
        final n = _pathArgs(op);
        out.write([for (var k = 0; k < n; k++) r.coords[c + k]].join(' '));
        c += n;
      case opBX:
        out.write(_hex(r.names[r.misc[m++]]));
        out.write(' ');
        out.write(decsStr(10));
      case opDI:
        final name = _hex(r.names[r.misc[m++]]);
        final ints = [for (var k = 0; k < 4; k++) r.misc[m++]];
        final nDec = r.misc[m++];
        final arr = <String>[];
        for (var k = 0; k < nDec; k++) {
          arr.add(dec(r.misc[m], r.misc[m + 1]));
          m += 2;
        }
        out.write(
          '$name ${ints.join(' ')} [${arr.join(',')}] ${_hex(r.blobs[r.misc[m++]])}',
        );
      case opLY:
        out.write('${r.misc[m]} ${r.misc[m + 1]}');
        m += 2;
      case opBDC:
        out.write(
          '${_hex(r.names[r.misc[m]])} ${_hex(r.names[r.misc[m + 1]])} ${r.misc[m + 2]}',
        );
        m += 3;
      default:
        final n = r.misc[m++];
        if (isNameOp(op)) {
          out.write(
            [for (var k = 0; k < n; k++) _hex(r.names[r.misc[m + k]])]
                .join(' '),
          );
          m += n;
        } else {
          out.write(decsStr(n));
        }
    }
    out.write('\n');
  }
  return Uint8List.fromList(out.toString().codeUnits);
}
