/// Page-mode reader metrics that no board draws and no token holds: how far a
/// page may be magnified, which the PRD sets, and the tolerance of an
/// engineering comparison.
abstract final class PageReaderMetrics {
  /// The smallest magnification: the page as it is fitted (`RD-07`: the page
  /// is magnified as it is, never reduced).
  static const double minZoom = 1;

  /// The greatest magnification: «تكبير بالقرص حتى 4 أضعاف» (`RD-07`).
  static const double maxZoom = 4;

  /// How far above [minZoom] a page must be to count as magnified, so that a
  /// pinch that ends a rounding error away from 1 lets pages turn again. An
  /// engineering margin, not a drawn value.
  static const double zoomTolerance = 0.001;
}
