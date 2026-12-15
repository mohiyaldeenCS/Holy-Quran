import 'dart:typed_data';

import '../../../domain/models/page_drawing.dart';
import '../../../domain/models/page_operator.dart';
import 'byte_reader.dart';
import 'name_pool.dart';
import 'operator_buffer.dart';
import 'operator_codes.dart';
import 'shared_table.dart';

/// One record (docs/CONTENT_PACKS.md, "A record"): its operators with `REF`
/// expanded, and the pool its names were added to.
final class DecodedRecord {
  const DecodedRecord(this.operators, this.pool);

  final OperatorBuffer operators;
  final NamePool pool;
}

/// Decodes one uncompressed record. [pool] collects the names of the whole
/// page; without one the record has its own.
DecodedRecord decodeRecord(
  Uint8List raw,
  SharedTable table, {
  required String pack,
  NamePool? pool,
}) {
  final names = pool ?? NamePool();
  final buffer = OperatorBuffer();
  _RecordDecoder(raw, table, pack, names, buffer).run();
  return DecodedRecord(buffer, names);
}

const _int32Min = -(1 << 31);
const _int32Max = (1 << 31) - 1;
const _maxPlaces = 9;
const _maxLayer = 3;

final class _RecordDecoder {
  _RecordDecoder(this._raw, this._table, this._pack, this._pool, this._out);

  final Uint8List _raw;
  final SharedTable _table;
  final String _pack;
  final NamePool _pool;
  final OperatorBuffer _out;

  final List<Uint8List> _names = [];
  late final List<int?> _nameIds;
  late final ByteReader _coords;
  late final ByteReader _misc;
  int _px = 0;
  int _py = 0;

  void run() {
    final head = ByteReader(_raw, pack: _pack, what: 'record');
    final nameCount = head.uvarint();
    for (var i = 0; i < nameCount; i++) {
      final name = head.take(head.uvarint());
      if (_names.isNotEmpty && _compare(_names.last, name) >= 0) {
        head.fail('names are not in ascending order');
      }
      _names.add(name);
    }
    _nameIds = List.filled(_names.length, null);
    final opCount = head.uvarint();
    if (head.uvarint() != opCount) {
      head.fail('ops_length differs from op_count');
    }
    final coordsLength = head.uvarint();
    final opsStart = head.skip(opCount);
    final coordsStart = head.skip(coordsLength);
    _coords = ByteReader(
      _raw,
      pack: _pack,
      what: 'record coordinates',
      start: coordsStart,
      end: coordsStart + coordsLength,
    );
    _misc = ByteReader(
      _raw,
      pack: _pack,
      what: 'record operands',
      start: head.position,
    );
    for (var i = 0; i < opCount; i++) {
      _operator(_raw[opsStart + i]);
    }
    if (!_coords.atEnd) _coords.fail('stream ends before its length');
    if (!_misc.atEnd) _misc.fail('stream ends before the record does');
  }

  void _operator(int code) {
    final operator = PageOperator.byCode(code);
    if (operator == null || !PageOperator.allowed.contains(operator)) {
      _misc.fail('operator code $code is not allowed');
    }
    if (operator == PageOperator.ref) {
      _reference();
      return;
    }
    _out.begin(code);
    switch (operator) {
      case PageOperator.m || PageOperator.l:
        _pair();
      case PageOperator.c:
        for (var i = 0; i < 3; i++) {
          _pair();
        }
      case PageOperator.v || PageOperator.y:
        _pair();
        _pair();
      case PageOperator.re:
        _pair();
        for (var i = 0; i < 2; i++) {
          _out.coordinates.add(_int32(_coords.svarint(), _coords));
        }
      case PageOperator.ex:
        if (_misc.uvarint() != 0) _misc.fail('EX has an operand');
      case PageOperator.cm:
        _decimals(6);
      case PageOperator.k:
        _decimals(4);
      case PageOperator.g || PageOperator.tl:
        _decimals(1);
      case PageOperator.scn:
        if (_misc.uvarint() != 1) _misc.fail('scn has not one operand');
        _decimals(1);
      case PageOperator.gs || PageOperator.cs:
        _out.arguments.add(_name());
      case PageOperator.bdc:
        _out.arguments
          ..add(_name())
          ..add(_name())
          ..add(_layer());
      case PageOperator.bx:
        _out.arguments.add(_name());
        _decimals(10);
      case PageOperator.di:
        _image();
      case PageOperator.ly:
        _out.arguments
          ..add(_layer())
          ..add(_misc.uvarint());
      default:
        break;
    }
  }

  void _pair() {
    _px = _int32(_px + _coords.svarint(), _coords);
    _py = _int32(_py + _coords.svarint(), _coords);
    _out.coordinates
      ..add(_px)
      ..add(_py);
  }

  void _reference() {
    _px = _int32(_px + _coords.svarint(), _coords);
    _py = _int32(_py + _coords.svarint(), _coords);
    final index = _misc.uvarint();
    if (index >= _table.length) _misc.fail('table index $index out of range');
    final (x0, y0) = (_px, _py);
    _out
      ..begin(PageOperator.m.code)
      ..coordinates.add(x0)
      ..coordinates.add(y0);
    var coordinate = _table.coordinateStarts[index];
    for (
      var i = _table.operatorStarts[index];
      i < _table.operatorStarts[index + 1];
      i++
    ) {
      final code = _table.operators[i];
      _out.begin(code);
      for (var pair = 0; pair < tablePairs[code]!; pair++) {
        _px = _int32(x0 + _table.coordinates[coordinate++], _coords);
        _py = _int32(y0 + _table.coordinates[coordinate++], _coords);
        _out.coordinates
          ..add(_px)
          ..add(_py);
      }
    }
  }

  void _decimals(int count) {
    for (var i = 0; i < count; i++) {
      final places = _misc.uvarint();
      if (places > _maxPlaces) _misc.fail('decimal with $places places');
      _out.decimal(_misc.svarint(), places);
    }
  }

  void _image() {
    final name = _name();
    final width = _argument();
    final height = _argument();
    final bits = _argument();
    final mask = _argument();
    if (mask > 1) _misc.fail('mask flag $mask');
    final decodeCount = _misc.uvarint();
    _decimals(decodeCount);
    final bytes = _misc.take(_misc.uvarint());
    _out.arguments.addAll([name, width, height, bits, mask, decodeCount]);
    _out.images.add(
      PageImage(
        width: width,
        height: height,
        bitsPerComponent: bits,
        isMask: mask == 1,
        bytes: bytes,
      ),
    );
  }

  int _name() {
    final index = _misc.uvarint();
    if (index >= _names.length) _misc.fail('name index $index out of range');
    return _nameIds[index] ??= _pool.idOf(_names[index]);
  }

  int _layer() {
    final layer = _misc.uvarint();
    if (layer > _maxLayer) _misc.fail('layer $layer');
    return layer;
  }

  int _argument() => _int32(_misc.uvarint(), _misc);

  int _int32(int value, ByteReader reader) {
    if (value < _int32Min || value > _int32Max) {
      reader.fail('number outside 32 bits');
    }
    return value;
  }
}

int _compare(Uint8List a, Uint8List b) {
  final shared = a.length < b.length ? a.length : b.length;
  for (var i = 0; i < shared; i++) {
    if (a[i] != b[i]) return a[i] - b[i];
  }
  return a.length - b.length;
}
