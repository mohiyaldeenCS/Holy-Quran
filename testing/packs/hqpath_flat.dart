import 'dart:typed_data';

/// A decimal as the drawing stores it: `digits` with the point removed and
/// the count of `places` after it (`-0.25` is `(-25, 2)`).
final class FlatDecimal {
  const FlatDecimal(this.digits, this.places);

  final int digits;
  final int places;

  @override
  bool operator ==(Object other) =>
      other is FlatDecimal && other.digits == digits && other.places == places;

  @override
  int get hashCode => Object.hash(digits, places);

  @override
  String toString() => '${digits}e$places';
}

/// One operator of a flattened page (docs/CONTENT_PACKS.md, "What is
/// encoded"), with its operands by kind:
///
/// - path operands in thousandths: `m l` x y, `c` x1 y1 x2 y2 x3 y3, `v y`
///   x y x3 y3, `re` x y w h; `REF` the start point x y.
/// - decimals: `cm` 6, `k` 4, `g TL scn` 1, `BX` 10 (`Matrix`, `BBox`), `DI`
///   its `Decode` array.
/// - names, each as the token with its `/`: `gs cs BX DI` one, `BDC` the two
///   of `/OC /<property>`.
/// - integers: `BDC` the layer, `DI` width, height, bits per component and
///   mask flag, `LY` the layer and the count, `REF` the table index.
/// - bytes: `DI` the image.
final class FlatOp {
  const FlatOp(
    this.op, {
    this.path = const [],
    this.decimals = const [],
    this.names = const [],
    this.ints = const [],
    this.bytes,
  });

  final String op;
  final List<int> path;
  final List<FlatDecimal> decimals;
  final List<String> names;
  final List<int> ints;
  final Uint8List? bytes;

  @override
  bool operator ==(Object other) =>
      other is FlatOp &&
      other.op == op &&
      _same(other.path, path) &&
      _same(other.decimals, decimals) &&
      _same(other.names, names) &&
      _same(other.ints, ints) &&
      _same(other.bytes ?? const <int>[], bytes ?? const <int>[]);

  @override
  int get hashCode => Object.hash(op, path.length, decimals.length);

  @override
  String toString() =>
      'FlatOp($op $path $decimals $names $ints ${bytes?.length})';
}

bool _same<T>(List<T> a, List<T> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
