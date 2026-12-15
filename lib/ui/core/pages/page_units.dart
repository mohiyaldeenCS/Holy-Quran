import 'dart:ui';

import 'package:holyquran/domain/models/pack_manifest.dart';

/// How many of the drawing's units make a point: path coordinates and the
/// page size are in thousandths of a point (docs/CONTENT_PACKS.md, "The
/// drawing (`hqpath` 1)" and the manifest's `page_size`).
const double pageUnitsPerPoint = 1000;

/// A page's size in points, the space the drawing is recorded in.
Size pageSizeOf(PagesLayout layout) => Size(
  layout.pageWidth / pageUnitsPerPoint,
  layout.pageHeight / pageUnitsPerPoint,
);
