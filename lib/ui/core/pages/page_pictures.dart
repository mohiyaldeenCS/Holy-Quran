import 'dart:ui';

import 'package:flutter/scheduler.dart';
import 'package:holyquran/domain/models/page_drawing.dart';
import 'package:holyquran/ui/core/pages/page_commands.dart';
import 'package:holyquran/ui/core/pages/page_picture.dart';

/// The pictures of the pages the reader keeps ready, one per page (S2c: the
/// operators are interpreted into paths once per decoded drawing and the
/// picture is recorded once; neither is rebuilt per frame). A picture is
/// vector, so it serves every size and zoom; it is recorded again only for a
/// new drawing of the page or another pair of theme colours.
final class PagePictures {
  final _entries = <int, _Entry>{};

  /// The picture of [drawing], or null when the painter refuses the drawing
  /// (the page is then not drawn at all).
  Picture? of(
    PageDrawing drawing, {
    required Size pageSize,
    required Color ink,
    required Color ground,
  }) {
    var entry = _entries[drawing.page];
    if (entry == null || !identical(entry.drawing, drawing)) {
      _retire(entry);
      entry = _entries[drawing.page] = _Entry(drawing);
    }
    if (entry.refused) return null;
    final commands = entry.commands ??= _interpret(drawing);
    if (commands == null) {
      entry.refused = true;
      return null;
    }
    if (entry.picture == null || entry.ink != ink || entry.ground != ground) {
      final old = entry.picture;
      entry
        ..picture = recordPage(
          commands,
          pageSize: pageSize,
          ink: ink,
          ground: ground,
        )
        ..ink = ink
        ..ground = ground;
      _disposeAfterFrame(old);
    }
    return entry.picture;
  }

  /// Whether the picture of [drawing] in these colours is recorded, or the
  /// drawing is known to be refused: asking for it then costs nothing.
  bool isReady(
    PageDrawing drawing, {
    required Color ink,
    required Color ground,
  }) {
    final entry = _entries[drawing.page];
    if (entry == null || !identical(entry.drawing, drawing)) return false;
    return entry.refused ||
        (entry.picture != null && entry.ink == ink && entry.ground == ground);
  }

  /// Forgets the pages not in [pages].
  void retain(Set<int> pages) {
    for (final page in [..._entries.keys]) {
      if (!pages.contains(page)) _retire(_entries.remove(page));
    }
  }

  void dispose() {
    for (final entry in _entries.values) {
      entry.picture?.dispose();
    }
    _entries.clear();
  }

  static List<PageCommand>? _interpret(PageDrawing drawing) {
    try {
      return interpretPage(drawing);
    } on PageDrawingRefused {
      return null;
    }
  }

  void _retire(_Entry? entry) => _disposeAfterFrame(entry?.picture);

  // A painter still holds the picture in the frame that replaces it.
  static void _disposeAfterFrame(Picture? picture) {
    if (picture == null) return;
    SchedulerBinding.instance
      ..addPostFrameCallback((_) => picture.dispose())
      ..ensureVisualUpdate();
  }
}

final class _Entry {
  _Entry(this.drawing);

  final PageDrawing drawing;
  List<PageCommand>? commands;
  bool refused = false;
  Picture? picture;
  Color? ink;
  Color? ground;
}
