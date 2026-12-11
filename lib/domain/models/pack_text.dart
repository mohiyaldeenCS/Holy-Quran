/// A string read from a content pack, carried unchanged. Only the sinks listed
/// in D-062 and D-084 read [verbatim]; `test/guards/pack_text_guard_test.dart`
/// enforces it.
final class PackText {
  const PackText.fromPack(this._value);

  final String _value;

  String get verbatim => _value;

  /// The number of UTF-16 code units, the unit of every offset of a pack. A
  /// count, not the text.
  int get length => _value.length;

  /// The text between two stored offsets, unchanged: the one way a part of a
  /// pack text is taken, at offsets the pack stores. Throws a [RangeError]
  /// unless both are slice boundaries and [start] is not after [end].
  PackText slice(int start, int end) {
    if (start > end || !isSliceBoundary(start) || !isSliceBoundary(end)) {
      throw RangeError.range(start, 0, end, 'start', 'not a slice of the text');
    }
    return PackText.fromPack(_value.substring(start, end));
  }

  /// Whether every code unit from [start] to [end] is U+0020: a predicate on
  /// the text that gives none of it. False when the range is not within the
  /// text; an empty range within it is true.
  bool isSpaces(int start, int end) {
    if (start < 0 || start > end || end > _value.length) return false;
    for (var offset = start; offset < end; offset++) {
      if (_value.codeUnitAt(offset) != 0x20) return false;
    }
    return true;
  }

  /// Whether any code unit from [start] to [end] is U+0020, with the same
  /// guarantees as [isSpaces]: false when the range is not within the text.
  bool hasSpace(int start, int end) {
    if (start < 0 || start > end || end > _value.length) return false;
    for (var offset = start; offset < end; offset++) {
      if (_value.codeUnitAt(offset) == 0x20) return true;
    }
    return false;
  }

  /// Whether a slice may start or end at [offset], in UTF-16 code units:
  /// within the text and not between the two halves of a surrogate pair. The
  /// text itself is not exposed.
  bool isSliceBoundary(int offset) =>
      offset >= 0 &&
      offset <= _value.length &&
      !(offset > 0 &&
          offset < _value.length &&
          _isHighSurrogate(_value.codeUnitAt(offset - 1)) &&
          _isLowSurrogate(_value.codeUnitAt(offset)));

  static bool _isHighSurrogate(int unit) => (unit & 0xFC00) == 0xD800;

  static bool _isLowSurrogate(int unit) => (unit & 0xFC00) == 0xDC00;

  @override
  bool operator ==(Object other) => other is PackText && other._value == _value;

  @override
  int get hashCode => _value.hashCode;

  @override
  String toString() => 'PackText(${_value.length} code units)';
}
