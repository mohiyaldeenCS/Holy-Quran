/// Why page mode has no pages to draw. A part that fails its checks is a
/// `PackFailure` instead, since the pack is unsound; these say only that the
/// pack cannot be used now.
sealed class PagesUnavailable implements Exception {
  const PagesUnavailable();
}

/// No pages pack is installed.
final class PagesPackNotInstalled extends PagesUnavailable {
  const PagesPackNotInstalled();

  @override
  String toString() => 'PagesPackNotInstalled()';
}

/// The installed pages pack was checked against another text than the one in
/// use, so page mode does not offer it.
final class PagesPackNotBound extends PagesUnavailable {
  const PagesPackNotBound();

  @override
  String toString() => 'PagesPackNotBound()';
}

/// [page] is not a page of the pack.
final class PageOutOfRange extends PagesUnavailable {
  const PageOutOfRange(this.page);

  final int page;

  @override
  String toString() => 'PageOutOfRange($page)';
}
