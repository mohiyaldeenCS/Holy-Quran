import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'package:holyquran/domain/models/spoken_range.dart';
import 'package:holyquran/ui/core/theme/theme_context.dart';

import 'block_layout.dart';
import 'highlight_painter.dart';
import 'highlight_shapes.dart';
import 'reader_highlights.dart';

/// The words being spoken (`SY-02`) in one block, under its text: the
/// `highlight-word` tint with its 2 px `highlight-word-line`, as
/// [HighlightPainter] paints [ReaderHighlights.spokenWords]. It listens to
/// [spoken] itself and rebuilds only when the range in this block changes,
/// so that a new word repaints the block of its ayah and nothing else.
final class SpokenWordsLayer extends StatefulWidget {
  const SpokenWordsLayer(this.layout, this.spoken, {super.key});

  final BlockLayout layout;
  final ValueListenable<SpokenRange?> spoken;

  @override
  State<SpokenWordsLayer> createState() => _SpokenWordsLayerState();
}

final class _SpokenWordsLayerState extends State<SpokenWordsLayer> {
  SpokenRange? _range;

  @override
  void initState() {
    super.initState();
    _range = _here(widget.spoken.value);
    widget.spoken.addListener(_onSpoken);
  }

  @override
  void didUpdateWidget(SpokenWordsLayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.spoken != widget.spoken) {
      oldWidget.spoken.removeListener(_onSpoken);
      widget.spoken.addListener(_onSpoken);
    }
    _range = _here(widget.spoken.value);
  }

  @override
  void dispose() {
    widget.spoken.removeListener(_onSpoken);
    super.dispose();
  }

  void _onSpoken() {
    final range = _here(widget.spoken.value);
    if (range != _range) setState(() => _range = range);
  }

  // [range] when its ayah has text in this block, else null.
  SpokenRange? _here(SpokenRange? range) {
    final text = widget.layout.plan.text;
    return range != null &&
            range.ayah.riwaya == text.riwaya &&
            range.ayah.surah == text.surah &&
            widget.layout.holdsAyah(range.ayah.ayah)
        ? range
        : null;
  }

  @override
  Widget build(BuildContext context) {
    final range = _range;
    if (range == null) return const SizedBox.shrink();
    return IgnorePointer(
      child: CustomPaint(
        painter: HighlightPainter(
          highlightShapes(widget.layout, ReaderHighlights(spokenWords: range)),
          context.colors,
        ),
      ),
    );
  }
}
