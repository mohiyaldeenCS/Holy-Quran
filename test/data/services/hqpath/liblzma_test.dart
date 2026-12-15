import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/data/services/hqpath/hqpath.dart';
import 'package:holyquran/data/services/hqpath/xz_container.dart';

import '../../../../testing/packs/hqpath_encoder.dart';
import '../../../../testing/packs/synthetic_flat_page.dart';
import 'hqpath_support.dart';
import 'hqpath_vectors.dart' show hex;
import 'liblzma_vectors.dart';

void main() {
  final containers = [for (final text in liblzmaRecordContainers) hex(text)];
  final flat = syntheticFlatPage(1);
  final raws = [for (final record in cutRecords(flat)) encodeRecord(record)];

  test('unpacks containers a reference encoder wrote, to the exact bytes', () {
    for (final (k, container) in containers.indexed) {
      expect(unpackXz(container, pack: pack, what: 'record $k'), raws[k]);
    }
  });

  test('decodes a page whose records are compressed by liblzma', () {
    final blob = BytesBuilder();
    for (final container in containers) {
      blob
        ..add(uvarint(container.length))
        ..add(container);
    }

    final drawing = decodePageDrawing(
      blob.takeBytes(),
      SharedTable.empty(),
      page: 1,
      pack: pack,
    );

    expect(flatOf(drawing), flat);
  });

  test('refuses such a container with a byte changed', () {
    final damaged = Uint8List.fromList(containers[4])
      ..[containers[4].length ~/ 2] ^= 1;

    expect(
      () => unpackXz(damaged, pack: pack, what: 'record 4'),
      throwsA(isA<Exception>()),
    );
  });
}
