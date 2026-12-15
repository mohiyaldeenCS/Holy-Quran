import 'dart:typed_data';

import '../../../domain/models/page_drawing.dart';

/// The most operators a record holds after `REF` expansion, and a page's
/// joined list (docs/CONTENT_PACKS.md, "Numbers"; a real page has about
/// 25,000).
const maxOperators = 1 << 20;

/// Operators and their operands in the flat arrays [PageDrawing] describes,
/// built one operator at a time. Each operator remembers where its operands
/// begin, so that a run of operators can be copied into another buffer.
final class OperatorBuffer {
  final List<int> codes = [];
  final List<int> coordinates = [];
  final List<int> digits = [];
  final List<int> places = [];
  final List<int> arguments = [];
  final List<PageImage> images = [];

  final List<int> _coordinateStarts = [];
  final List<int> _decimalStarts = [];
  final List<int> _argumentStarts = [];
  final List<int> _imageStarts = [];

  int get length => codes.length;

  int coordinateStart(int operator) =>
      _start(_coordinateStarts, operator, coordinates.length);
  int decimalStart(int operator) =>
      _start(_decimalStarts, operator, digits.length);
  int argumentStart(int operator) =>
      _start(_argumentStarts, operator, arguments.length);
  int imageStart(int operator) => _start(_imageStarts, operator, images.length);

  int _start(List<int> starts, int operator, int total) =>
      operator < length ? starts[operator] : total;

  /// Starts an operator; its operands are added next.
  void begin(int code) {
    codes.add(code);
    _coordinateStarts.add(coordinates.length);
    _decimalStarts.add(digits.length);
    _argumentStarts.add(arguments.length);
    _imageStarts.add(images.length);
  }

  void decimal(int value, int decimalPlaces) {
    digits.add(value);
    places.add(decimalPlaces);
  }

  /// Copies operators [first] up to [end] of [source] to the end of this one.
  void appendRange(OperatorBuffer source, int first, int end) {
    if (first >= end) return;
    final coordinateBase = coordinates.length - source.coordinateStart(first);
    final decimalBase = digits.length - source.decimalStart(first);
    final argumentBase = arguments.length - source.argumentStart(first);
    final imageBase = images.length - source.imageStart(first);
    for (var i = first; i < end; i++) {
      codes.add(source.codes[i]);
      _coordinateStarts.add(source.coordinateStart(i) + coordinateBase);
      _decimalStarts.add(source.decimalStart(i) + decimalBase);
      _argumentStarts.add(source.argumentStart(i) + argumentBase);
      _imageStarts.add(source.imageStart(i) + imageBase);
    }
    coordinates.addAll(
      source.coordinates.getRange(
        source.coordinateStart(first),
        source.coordinateStart(end),
      ),
    );
    digits.addAll(
      source.digits.getRange(
        source.decimalStart(first),
        source.decimalStart(end),
      ),
    );
    places.addAll(
      source.places.getRange(
        source.decimalStart(first),
        source.decimalStart(end),
      ),
    );
    arguments.addAll(
      source.arguments.getRange(
        source.argumentStart(first),
        source.argumentStart(end),
      ),
    );
    images.addAll(
      source.images.getRange(source.imageStart(first), source.imageStart(end)),
    );
  }

  PageDrawing toDrawing({
    required int page,
    required List<Uint8List> names,
    required Uint8List fills,
  }) => PageDrawing(
    page: page,
    operators: Uint8List.fromList(codes),
    coordinates: Int32List.fromList(coordinates),
    decimalDigits: Int64List.fromList(digits),
    decimalPlaces: Uint8List.fromList(places),
    arguments: Int32List.fromList(arguments),
    names: names,
    images: List.of(images, growable: false),
    fills: fills,
  );
}
