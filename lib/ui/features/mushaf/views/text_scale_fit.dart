import 'package:flutter/widgets.dart';
import 'package:holyquran/ui/core/metrics/reader_screen_metrics.dart';

typedef _Basis = ({double width, double system, Object? basis});
typedef _Inputs = ({double width, double system, Object? basis, double height});
typedef _Search = ({int low, int high, double height});

/// Holds [child] to the room it leaves the page (D-293): at most
/// `1 - pageBoxMinShare` of [maxHeight]. When it would take more at the
/// system text scale, its text scale is capped to the largest factor, never
/// below 1, that does, as the tab bar caps its labels; nothing overflows at
/// any text scale.
///
/// The cap is the largest step of a fixed ladder at which [child] fits (D-297):
/// 1, then steps of `scaleFitRung`, up to the system factor as the top step.
/// It depends only on the system scale, the window width, [basis] and
/// [maxHeight], not on the path that led there, so a height that shrinks and
/// returns brings the cap back. It is found by binary search, a step a frame,
/// on a copy of [child] that is laid out but not painted, focused, read aloud
/// or touched, and that exists only while a search runs; the child in view
/// keeps the cap in force until the search ends, then changes once. When only
/// the height grew the search goes up from the cap in force; when it shrank,
/// down from it, and nothing is searched if the child in view still fits.
/// Whatever else changes starts the search over.
///
/// While the factor in use is above 1 [child] is held to the room, so that no
/// frame shows the page under half, and what does not fit is clipped, not
/// reported as an overflow; at 1 it is held to [maxHeight] alone, so that
/// nothing is clipped at the least text scale (D-295).
class TextScaleFit extends StatefulWidget {
  const TextScaleFit({
    required this.maxHeight,
    required this.child,
    this.basis,
    this.hold = false,
    super.key,
  });

  /// The height the page box and [child] share.
  final double maxHeight;

  /// What else, besides the height, the width and the system text scale,
  /// changes how tall [child] is.
  final Object? basis;

  /// While true, as in distraction-free mode, nothing is searched and the cap
  /// stays whatever the height does. When it turns false the search runs only
  /// if the inputs differ from those the cap was found for.
  final bool hold;

  final Widget child;

  @override
  State<TextScaleFit> createState() => _TextScaleFitState();
}

class _TextScaleFitState extends State<TextScaleFit> {
  final _visible = GlobalKey();
  final _trial = GlobalKey();

  _Basis? _basis;
  List<double> _ladder = const [1];

  // The step in force, null while the system factor, the top step, is.
  int? _capIndex;
  // What the cap in force was found for; null until it was.
  _Inputs? _found;
  // The steps still to try, while a search runs.
  _Search? _search;

  _Inputs? _now;
  bool _hold = false;
  bool _scheduled = false;

  static List<double> _ladderOf(double system) {
    final steps = <double>[];
    for (var i = 0; ; i++) {
      final step = 1 + i * ReaderScreenMetrics.scaleFitRung;
      if (step >= system) break;
      steps.add(step);
    }
    return [...steps, system];
  }

  double? _taken(GlobalKey key) {
    final box = key.currentContext?.findRenderObject();
    return box is RenderBox && box.hasSize ? box.size.height : null;
  }

  void _finish(_Inputs now, int index) {
    setState(() {
      _capIndex = index >= _ladder.length - 1 ? null : index;
      _found = now;
      _search = null;
    });
  }

  void _afterFrame(Duration _) {
    _scheduled = false;
    final now = _now;
    if (!mounted || _hold || now == null) return;
    final budget = now.height * (1 - ReaderScreenMetrics.pageBoxMinShare);
    final top = _ladder.length - 1;
    final search = _search;
    if (search != null) {
      if (search.low >= search.high) return _finish(now, search.low);
      final trial = (search.low + search.high + 1) >> 1;
      final taken = _taken(_trial);
      if (taken == null) return;
      final fits = taken <= budget;
      final low = fits ? trial : search.low;
      final high = fits ? search.high : trial - 1;
      if (low >= high) return _finish(now, low);
      setState(() => _search = (low: low, high: high, height: search.height));
      return;
    }
    final found = _found;
    if (found == now) return;
    if (top == 0) {
      _found = now;
      return;
    }
    final current = _capIndex ?? top;
    final int low;
    final int high;
    if (found == null || now.height < found.height) {
      final taken = _taken(_visible);
      if (taken == null) return;
      if (taken <= budget) {
        _found = now;
        return;
      }
      low = 0;
      high = current - 1;
    } else {
      if (current == top) {
        _found = now;
        return;
      }
      low = current;
      high = top;
    }
    if (high <= low) return _finish(now, low);
    setState(() => _search = (low: low, high: high, height: now.height));
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final system = media.textScaler;
    final factor = system.scale(1);
    final height = widget.maxHeight;
    final basis = (
      width: media.size.width,
      system: factor,
      basis: widget.basis,
    );
    if (basis != _basis) {
      _basis = basis;
      _ladder = _ladderOf(factor);
      _capIndex = null;
      _found = null;
      _search = null;
    }
    final now = (
      width: basis.width,
      system: factor,
      basis: basis.basis,
      height: height,
    );
    _now = now;
    _hold = widget.hold;

    final top = _ladder.length - 1;
    var search = _search;
    if (widget.hold) {
      search = null;
    } else if (search != null && search.height != height) {
      final grew = height > search.height;
      search = (
        low: grew ? search.low : 0,
        high: grew ? top : search.high,
        height: height,
      );
    }
    _search = search;
    if (!widget.hold && (search != null || _found != now) && !_scheduled) {
      _scheduled = true;
      WidgetsBinding.instance.addPostFrameCallback(_afterFrame);
    }

    final capIndex = _capIndex;
    final cap = capIndex == null ? null : _ladder[capIndex];
    final held = (cap ?? factor) > 1;
    final trial = search == null || search.low >= search.high
        ? null
        : _ladder[(search.low + search.high + 1) >> 1];
    return Stack(
      fit: StackFit.passthrough,
      children: [
        ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: held
                ? height * (1 - ReaderScreenMetrics.pageBoxMinShare)
                : height,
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
              child: KeyedSubtree(key: _visible, child: widget.child),
            ),
          ),
        ),
        if (trial != null)
          Offstage(
            child: TickerMode(
              enabled: false,
              child: ExcludeFocus(
                child: ExcludeSemantics(
                  child: UnconstrainedBox(
                    constrainedAxis: Axis.horizontal,
                    child: MediaQuery(
                      data: media.copyWith(
                        textScaler: system.clamp(maxScaleFactor: trial),
                      ),
                      child: KeyedSubtree(key: _trial, child: widget.child),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
