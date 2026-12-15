import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/data/services/hqpath/drawing_dump.dart';
import 'package:holyquran/data/services/hqpath/fill_tracker.dart';
import 'package:holyquran/data/services/hqpath/hqpath.dart';
import 'package:holyquran/data/services/hqpath/shared_table.dart';
import 'package:holyquran/data/services/hqpath/xz_container.dart';
import 'package:holyquran/domain/models/pack_failure.dart';
import 'package:holyquran/domain/models/page_drawing.dart';
import 'package:holyquran/domain/models/page_operator.dart';

const _folder = 'testing/packs/pages_vectors';
const _pack = 'test-pages';

/// The files of task P-1 (`testing/packs/pages_vectors/README.md`), the
/// vectors that the Python verifier and this decoder must read alike (D-269).
/// A missing folder, index or listed file fails; nothing is skipped.
void main() {
  final index = _readIndex();
  final tables = <String, SharedTable>{};

  SharedTable tableNamed(String? name) {
    if (name == null) return SharedTable.empty();
    return tables.putIfAbsent(
      name,
      () => parseSharedTable(_bytes('$name.table'), pack: _pack),
    );
  }

  group('pages vectors, from the files', () {
    test('the folder holds exactly the files the index lists', () {
      final listed = {
        '.gitattributes',
        'README.md',
        'vectors.json',
        for (final t in index.tables) '$t.table',
        for (final r in index.records) ...[
          '${r.name}.record',
          '${r.name}.record.xz',
          '${r.name}.dump',
        ],
        for (final p in index.pages) ...['${p.name}.page', '${p.name}.dump'],
        for (final b in index.bad) b.file,
      };
      final present = {
        for (final entity in Directory(_folder).listSync())
          entity.uri.pathSegments.last,
      };

      expect(present, listed);
    });

    for (final table in index.tables) {
      test('table $table parses', () {
        expect(tableNamed(table).length, greaterThan(0));
      });
    }

    for (final record in index.records) {
      for (final suffix in const ['record', 'record.xz']) {
        test('${record.name}.$suffix decodes to its dump and fills', () {
          final bytes = _bytes('${record.name}.$suffix');
          final raw = suffix == 'record'
              ? bytes
              : unpackXz(bytes, pack: _pack, what: 'record');
          final decoded = decodeRecord(
            raw,
            tableNamed(record.table),
            pack: _pack,
          );

          expect(
            dumpOperators(decoded.operators, decoded.pool),
            _text('${record.name}.dump'),
          );
          expect(
            _fillKinds(
              decoded.operators.codes,
              computeFills(decoded.operators, pack: _pack),
            ),
            record.fills,
          );
        });
      }
    }

    for (final page in index.pages) {
      test('${page.name}.page decodes to its dump and fills', () {
        final blob = _bytes('${page.name}.page');
        final table = tableNamed(page.table);
        final drawing = decodePageDrawing(blob, table, page: 1, pack: _pack);

        expect(dumpPage(blob, table, pack: _pack), _text('${page.name}.dump'));
        expect(_fillKinds(drawing.operators, drawing.fills), page.fills);
      });
    }

    for (final bad in index.bad) {
      test('${bad.file} is refused as ${bad.as}', () {
        final bytes = _bytes(bad.file);
        final table = tableNamed(bad.table);
        final Object? Function() read = switch (bad.as) {
          'record' => () => decodeRecord(bytes, table, pack: _pack),
          'table' => () => parseSharedTable(bytes, pack: _pack),
          'xz' => () => unpackXz(bytes, pack: _pack, what: 'xz'),
          'page' => () => decodePageDrawing(bytes, table, page: 1, pack: _pack),
          final other => throw StateError('${bad.file}: unknown "as" $other'),
        };

        expect(read, throwsA(isA<PackInconsistent>()), reason: bad.why);
      });
    }
  });
}

Uint8List _bytes(String file) {
  final path = '$_folder/$file';
  final entry = File(path);
  if (!entry.existsSync()) throw StateError('missing vector file $path');
  return entry.readAsBytesSync();
}

String _text(String file) => ascii.decode(_bytes(file));

List<String> _fillKinds(List<int> codes, Uint8List fills) => [
  for (var i = 0; i < codes.length; i++)
    if (_isPainting(codes[i])) _kind(PageFill.fromByte(fills[i])),
];

bool _isPainting(int code) =>
    code == PageOperator.f.code ||
    code == PageOperator.fStar.code ||
    code == PageOperator.di.code;

String _kind(PageFill fill) => switch (fill) {
  PageFill.ink => 'ink',
  PageFill.white => 'white',
  PageFill.none => throw StateError('a painting operator with no fill'),
};

typedef _Entry = ({String name, String? table, List<String> fills});
typedef _Bad = ({String file, String as, String? table, String why});

_Index _readIndex() {
  final json = jsonDecode(_text('vectors.json')) as Map<String, Object?>;
  _Entry entry(Object? item) {
    final map = item! as Map<String, Object?>;
    return (
      name: map['name']! as String,
      table: map['table'] as String?,
      fills: (map['fills']! as List<Object?>).cast<String>(),
    );
  }

  return _Index(
    tables: (json['tables']! as List<Object?>).cast<String>(),
    records: [for (final r in json['records']! as List<Object?>) entry(r)],
    pages: [for (final p in json['pages']! as List<Object?>) entry(p)],
    bad: [
      for (final item in json['bad']! as List<Object?>)
        _bad(item! as Map<String, Object?>),
    ],
  );
}

_Bad _bad(Map<String, Object?> map) => (
  file: map['file']! as String,
  as: map['as']! as String,
  table: map['table'] as String?,
  why: map['why']! as String,
);

final class _Index {
  const _Index({
    required this.tables,
    required this.records,
    required this.pages,
    required this.bad,
  });

  final List<String> tables;
  final List<_Entry> records;
  final List<_Entry> pages;
  final List<_Bad> bad;
}
