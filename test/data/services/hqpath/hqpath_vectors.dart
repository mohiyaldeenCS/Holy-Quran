import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:holyquran/data/services/hqpath/drawing_dump.dart';
import 'package:holyquran/data/services/hqpath/hqpath.dart';

/// The shared test vectors of docs/CONTENT_PACKS.md, "Test vectors". They are
/// synthetic and carry no page data.
Uint8List hex(String text) => Uint8List.fromList([
  for (var i = 0; i < text.length; i += 2)
    int.parse(text.substring(i, i + 2), radix: 16),
]);

const pack = 'test-pages';

final tableT = hex('05010322161ea01f0000a01f9f1f00009f1f');

final r1 = hex(
  '02042f4d4330032f4f43080811022133331b261a06d00fa01fa09c010087a4018727a01fb8'
  '1701000300000000000000020000',
);

final r1NoTable = hex(
  '02042f4d4330032f4f430e0e2902212322161e2322161e1b261a06d00fa01fa01f0000a01f'
  '9f1f00009f1fa09c0100a01f0000a01f9f1f00009f1f87a4018727a01fb817010003000000'
  '0000000002',
);

final r2 = hex(
  '04042f435330042f466d30042f475330042f496d300e0e0425172f1d182b23221224313032'
  '0c0000010e0002000000000002010a0231010002000000000002000000000000000000c801'
  '006402000100020308010101020002000001a500030e',
);

final r3 = hex('0004040c26221e1ad00fa01fef2ec03ee807c801');

/// Each line ends with a line feed; a line of an operator with no operand
/// ends in a space before it.
String dumpText(List<String> lines) => '${lines.join('\n')}\n';

final r1Dump = dumpText([
  'BDC /2f4f43 /2f4d4330 3',
  'k 0e0 0e0 0e0 1e0',
  'm 1000 2000',
  'l 3000 2000',
  'c 3000 4000 1000 4000 1000 2000',
  'h ',
  'm 11000 2000',
  'l 13000 2000',
  'c 13000 4000 11000 4000 11000 2000',
  'h ',
  'f* ',
  're 500 -500 2000 1500',
  'f ',
  'EMC ',
]);

final r2Dump = dumpText([
  'q ',
  'cm 1e0 0e0 0e0 1e0 5e1 -25e2',
  'BX /2f466d30 1e0 0e0 0e0 1e0 0e0 0e0 0e0 0e0 100e0 50e0',
  'gs /2f475330',
  'cs /2f435330',
  'scn 1e0',
  'm 0 0',
  'l -1 7',
  'W ',
  'n ',
  'DI /2f496d30 8 1 1 1 [1e0,0e0] /a5',
  'EX ',
  'LY 3 14',
  'Q ',
]);

final r3Dump = dumpText(['re 1000 2000 -3000 4000', 'l 1500 2100', 'h ', 'f ']);

const r1Sha =
    '7cfbb611b97ee1d8fd4df856d083fe9206b070e74d3ce4f64d4f077616adeefe';
const r2Sha =
    '8d59e473c73e7e6d88ffb4caa27f1c79b81dbcec020f157b9f2f96788a61c318';
const r3Sha =
    '8699f67f1c14244cbea6282062ef1f1b378781399eb291123b8c8bf2a0852495';

String sha256Of(String dump) => sha256.convert(ascii.encode(dump)).toString();

/// The dump of the uncompressed [record] under [table].
String dumpRecordOf(Uint8List record, SharedTable table) {
  final decoded = decodeRecord(record, table, pack: pack);
  return dumpOperators(decoded.operators, decoded.pool);
}
