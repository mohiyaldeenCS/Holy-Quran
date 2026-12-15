import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/data/services/hqpath/shared_table.dart';

import 'hqpath_vectors.dart';

void main() {
  group('the shared vectors', () {
    test('table T has one entry: l, c and h', () {
      final table = parseSharedTable(tableT, pack: pack);

      expect(table.length, 1);
      expect(table.operators, [34, 22, 30]);
      expect(table.coordinates, [2000, 0, 2000, 2000, 0, 2000, 0, 0]);
    });

    test('R1 with table T gives the printed dump and hash', () {
      final dump = dumpRecordOf(r1, parseSharedTable(tableT, pack: pack));

      expect(dump, r1Dump);
      expect(sha256Of(dump), r1Sha);
    });

    test('R1 written without a table gives the same dump', () {
      final dump = dumpRecordOf(r1NoTable, SharedTable.empty());

      expect(dump, r1Dump);
      expect(sha256Of(dump), r1Sha);
    });

    test('R2 gives the printed dump and hash', () {
      final dump = dumpRecordOf(r2, SharedTable.empty());

      expect(dump, r2Dump);
      expect(sha256Of(dump), r2Sha);
    });

    test('R3 gives the printed dump and hash (the base after re)', () {
      final dump = dumpRecordOf(r3, SharedTable.empty());

      expect(dump, r3Dump);
      expect(sha256Of(dump), r3Sha);
    });

    test('the records have the lengths the spec prints', () {
      expect(r1.length, 51);
      expect(r2.length, 96);
      expect(r3.length, 20);
    });
  });
}
