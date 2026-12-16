import 'package:flutter/widgets.dart';
import 'package:holyquran/ui/core/metrics/reader_screen_metrics.dart';

/// Holds [child] to the room it leaves the page (D-293): at most
/// `1 - pageBoxMinShare` of [maxHeight]. When it would take more at the
/// system text scale, its text scale is capped to the largest factor, never
/// below 1, that does, as the tab bar caps its labels; nothing overflows at
/// any text scale.
///
/// The factor is found by measuring [child] as laid out and trying a smaller
/// one, a frame at a time, until it fits. While the factor in use is above 1
/// [child] is held to that room, so that no frame shows the page under half,
/// and what does not fit is clipped, not reported as an overflow; at 1 it is
/// held to [maxHeight] alone, so that nothing is clipped at the least text
/// scale (D-295). A new system scale, window width or [basis] starts the
/// search again; a new [maxHeight], as when the shell's tab bar hides, goes
/// on from the factor found, down.
class TextScaleFit extends StatefulWidget {
  const TextScaleFit({
    required this.maxHeight,
    required this.child,
    this.basis,
    super.key,
  });

  /// The height the page box and [child] share.
  final double maxHeight;

  /// What else, besides the height and the system text scale, changes how
  /// tall [child] is.
  final Object? basis;

  final Widget child;

  @override
  State<TextScaleFit> createState() => _TextScaleFitState();
}

class _TextScaleFitState extends State<TextScaleFit> {
  final _measured = GlobalKey();

  // The cap in force, null while the system scale fits, and what it was found
  // for. The height is not part of it: a box that only changes in height
  // would show a frame at the system scale before the search was done.
  double? _cap;
  Object? _basis;

  void _fit(double system) {
    if (!mounted) return;
    final box = _measured.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return;
    final budget = widget.maxHeight * (1 - ReaderScreenMetrics.pageBoxMinShare);
    final taken = box.size.height;
    final factor = _cap ?? system;
    if (taken <= budget || factor <= 1) return;
    setState(
      () => _cap = (factor * budget / taken * ReaderScreenMetrics.scaleFitStep)
          .clamp(1, factor),
    );
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final system = media.textScaler;
    final factor = system.scale(1);
    final basis = (media.size.width, factor, widget.basis);
    if (basis != _basis) {
      _basis = basis;
      _cap = null;
    }
    final cap = _cap;
    WidgetsBinding.instance.addPostFrameCallback((_) => _fit(factor));
    final held = (cap ?? factor) > 1;
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: held
            ? widget.maxHeight * (1 - ReaderScreenMetrics.pageBoxMinShare)
            : widget.maxHeight,
      ),
      child: UnconstrainedBox(
        constrainedAxis: Axis.horizontal,
        clipBehavior: Clip.hardEdge,
        child: MediaQuery(
          data: media.copyWith(
            textScaler: cap == null
                ? system
                : system.clamp(maxScaleFactor: cap),
          ),
          child: KeyedSubtree(key: _measured, child: widget.child),
        ),
      ),
    );
  }
}
