import 'dart:typed_data';

/// What a painted operator (`f`, `f*`, `DI`) fills with (docs/CONTENT_PACKS.md,
/// "Colours, images and graphics state"; D-263): the theme's ink, or its
/// ground for a white shape. [none] marks every operator that paints nothing.
enum PageFill {
  none,
  ink,
  white;

  static PageFill fromByte(int byte) => values[byte];
}

/// An image mask of a page, drawn with the current fill over the unit square
/// of the current matrix. Its `Decode` array is the decimals the operator's
/// [PageDrawing.arguments] count names.
final class PageImage {
  const PageImage({
    required this.width,
    required this.height,
    required this.bitsPerComponent,
    required this.isMask,
    required this.bytes,
  });

  final int width;
  final int height;
  final int bitsPerComponent;
  final bool isMask;

  /// The image's decoded samples, exactly as the pack stores them.
  final Uint8List bytes;
}

/// The decoded drawing of one page: the operator list of its five records
/// joined in painting order (`LY` replaced by the layer's operators, `REF`
/// expanded), exactly as the pack's builder flattened the source, as flat
/// typed arrays. Nothing is simplified, merged, split or re-ordered
/// (docs/CONTENT_PACKS.md, "How the app paints").
///
/// Every array is read in order of the operators that use it:
///
/// | Operator | [coordinates] | decimals | [arguments] |
/// | --- | --- | --- | --- |
/// | `m`, `l` | x y | | |
/// | `c` | x1 y1 x2 y2 x3 y3 | | |
/// | `v`, `y` | x1 y1 x3 y3 | | |
/// | `re` | x y w h | | |
/// | `cm` | | 6 | |
/// | `k` | | 4 | |
/// | `g`, `TL` | | 1 | |
/// | `scn` | | 1 | |
/// | `gs`, `cs` | | | name |
/// | `BDC` | | | name of `/OC`, name of the property, layer |
/// | `BX` | | 10 (`Matrix`, `BBox`) | name |
/// | `DI` | | the `Decode` decimals | name, width, height, bits, mask flag, decode count |
///
/// Coordinates are thousandths of a point, a decimal is
/// `digits / 10^places`, and a name is an index into [names], each the
/// operand token as written, with its `/`. Images are in the order of the
/// `DI` operators.
final class PageDrawing {
  PageDrawing({
    required this.page,
    required this.operators,
    required this.coordinates,
    required this.decimalDigits,
    required this.decimalPlaces,
    required this.arguments,
    required this.names,
    required this.images,
    required this.fills,
  }) {
    if (fills.length != operators.length) {
      throw ArgumentError.value(fills, 'fills', 'is not one per operator');
    }
  }

  final int page;

  /// One [PageOperator] code per operator, never `LY` nor `REF`.
  final Uint8List operators;
  final Int32List coordinates;
  final Int64List decimalDigits;
  final Uint8List decimalPlaces;
  final Int32List arguments;
  final List<Uint8List> names;
  final List<PageImage> images;

  /// One [PageFill] index per operator.
  final Uint8List fills;
}
