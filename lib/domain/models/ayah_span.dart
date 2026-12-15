import 'quran_address.dart';

/// A rectangle of a page in the drawing's own space: thousandths of a point,
/// the origin at the bottom-left corner of the page, y upwards, so that
/// `top > bottom` and `right > left`.
final class PageBox {
  const PageBox({
    required this.left,
    required this.right,
    required this.top,
    required this.bottom,
  });

  final int left;
  final int right;
  final int top;
  final int bottom;

  bool get isEmpty => right <= left || top <= bottom;

  bool contains(int x, int y) =>
      x >= left && x < right && y > bottom && y <= top;

  @override
  bool operator ==(Object other) =>
      other is PageBox &&
      other.left == left &&
      other.right == right &&
      other.top == top &&
      other.bottom == bottom;

  @override
  int get hashCode => Object.hash(left, right, top, bottom);

  @override
  String toString() => 'PageBox($left, $right, $top, $bottom)';
}

/// Where an ayah lies on its page, for highlight and selection (D-262): one
/// rectangle per line, from the previous end-of-ayah mark to its own, in
/// reading order from the first line. Geometry only; it holds no text.
final class AyahSpan {
  AyahSpan({required this.address, required List<PageBox> boxes})
    : boxes = List.unmodifiable(boxes) {
    if (boxes.isEmpty) throw ArgumentError.value(boxes, 'boxes', 'is empty');
  }

  final QuranAddress address;
  final List<PageBox> boxes;

  bool contains(int x, int y) => boxes.any((box) => box.contains(x, y));
}
