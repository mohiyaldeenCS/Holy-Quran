import 'package:flutter/widgets.dart';
import 'package:holyquran/domain/models/ayah_span.dart';
import 'package:holyquran/domain/models/pack_text.dart';
import 'package:holyquran/ui/core/pages/page_camera.dart';
import 'package:holyquran/ui/core/reader/reader_paragraph.dart';

/// One ayah of the page shown, as a screen reader and a keyboard meet it
/// (`AX-01`, `AX-09`, D-169): where it lies, what is read for it, and what
/// activating it does. [label] and [value] are handed over as they are.
final class PageAyah {
  const PageAyah({
    required this.key,
    required this.span,
    required this.number,
    required this.onActivate,
    this.text,
    this.selected = false,
  });

  /// What tells this ayah from the others between frames.
  final Object key;

  /// Its rectangles, in the drawing's own units.
  final AyahSpan span;

  /// The ayah's stored text once it is read; null before.
  final PackText? text;

  /// The ayah's number as it is spoken.
  final String number;
  final bool selected;
  final VoidCallback onActivate;
}

/// The ayat of a page as semantics nodes over the page, in the order of
/// [ayat] (the mushaf's), each at the rectangles of its span as the page's
/// own [camera] places them, so that a node lies on its ayah at every
/// magnification. They draw nothing and take no touch: the page's own
/// recogniser reads a tap. They are the surah reader's ayah nodes
/// (`labelledAyahSemantics`), so a keyboard reaches them in the same order
/// and the identity's focus ring is drawn round their lines.
final class PageAyahSemantics extends StatelessWidget {
  const PageAyahSemantics({
    required this.camera,
    required this.ayat,
    super.key,
  });

  final PageCamera camera;
  final List<PageAyah> ayat;

  @override
  Widget build(BuildContext context) => FocusTraversalGroup(
    policy: OrderedTraversalPolicy(),
    child: ListenableBuilder(
      listenable: camera,
      builder: (context, _) => Stack(
        clipBehavior: Clip.none,
        children: [
          for (final (order, ayah) in ayat.indexed) _node(ayah, order),
        ],
      ),
    ),
  );

  Widget _node(PageAyah ayah, int order) {
    final lines = [for (final box in ayah.span.boxes) camera.rectOf(box)];
    final bounds = lines.reduce((a, b) => a.expandToInclude(b));
    return Positioned.fromRect(
      key: ValueKey(ayah.key),
      rect: bounds,
      child: labelledAyahSemantics(
        ayah.text,
        order.toDouble(),
        number: ayah.number,
        selected: ayah.selected ? true : null,
        reveal: false,
        activation: (
          onActivate: ayah.onActivate,
          focusLines: () => [
            for (final line in lines) line.shift(-bounds.topLeft),
          ],
        ),
      ),
    );
  }
}
