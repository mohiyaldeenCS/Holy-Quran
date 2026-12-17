import 'package:flutter/widgets.dart';
import 'package:holyquran/ui/core/metrics/reader_screen_metrics.dart';

// Steps are sums of a rung with no exact binary form, so 1.15 is stored as
// 1.1500000000000001 and would not count as at most 1.15.
const _stepTolerance = 1e-9;

typedef _Basis = ({double width, double system, Object? basis});
typedef _Inputs = ({double width, double system, Object? basis, double budget});
typedef _Search = ({int low, int high, double budget});

/// Holds [child] to the room it leaves the page (D-293): at most [budget]
/// above the least text scale. When it would take more at the system text
/// scale, its text scale is capped to the largest factor, never below 1, that
/// does, as the tab bar caps its labels; nothing overflows at any text scale.
///
/// The cap is the largest step of a fixed ladder at which [child] fits (D-297):
/// 1, then steps of `scaleFitRung`, up to the system factor as the top step.
/// It depends only on the system scale, the window width, [basis] and
/// [budget], not on the path that led there, so a budget that shrinks and
/// returns brings the cap back. It is found by binary search, a step a frame,
/// on a copy of [child] that is laid out but not painted, focused, read aloud
/// or touched, and that exists only while a search runs; the child in view
/// keeps the cap in force until the search ends, then changes once. When only
/// the budget grew the search goes up from the cap in force; when it shrank,
/// down from it, and nothing is searched if the child in view still fits. A
/// child in view that no longer fits its budget with the inputs unchanged,
/// because its content grew, starts a search down from the cap in force
/// (D-299). Whatever else changes starts the search over, the cap in force
/// still in view: it is tried first, and the search goes up from it if the
/// child fits there, else down. With a budget at or below zero the cap is 1
/// at once, with no search; while another screen covers this one, which is
/// then not laid out, the search waits, asking for no frame, until it is
/// shown again.
///
/// While the factor in use is above 1 [child] is held to the budget, so that no
/// frame shows the page under half, and what does not fit is clipped, not
/// reported as an overflow; at 1 it is held to [maxHeight] alone, so that
/// nothing is clipped at the least text scale (D-295).
class TextScaleFit extends StatefulWidget {
  const TextScaleFit({
    required this.maxHeight,
    required this.budget,
    required this.child,
    this.basis,
    this.hold = false,
    super.key,
  });

  /// The height [child] has at the least text scale.
  final double maxHeight;

  /// The height [child] may take above it, which is what the page box leaves.
  final double budget;

  /// What else, besides the budget, the width and the system text scale,
  /// changes how tall [child] is.
  final Object? basis;

  /// While true, as in distraction-free mode, a change of the budget alone is
  /// not searched for and the cap stays; a change of the width, the system
  /// text scale or [basis] still is, so that nothing is clipped when the
  /// window turns (D-299). When it turns false the search runs only if the
  /// inputs differ from those the cap was found for.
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
  bool _scheduled = false;
  // Off while another screen covers this one, which then is not laid out.
  bool _active = true;

  // Held with a cap found for this width, system scale and basis.
  bool get _frozen => widget.hold && _found != null;

  static List<double> _ladderOf(double system) {
    final steps = <double>[];
    for (var i = 0; ; i++) {
      final step = 1 + i * ReaderScreenMetrics.scaleFitRung;
      if (step >= system) break;
      steps.add(step);
    }
    return [...steps, system];
  }

  // The largest step not above [cap], null for the top step.
  int? _stepAtMost(double cap) {
    final index = _ladder.lastIndexWhere(
      (step) => step <= cap + _stepTolerance,
    );
    return index < 0 || index == _ladder.length - 1 ? null : index;
  }

  double? _taken(GlobalKey key) {
    final box = key.currentContext?.findRenderObject();
    return box is RenderBox && box.hasSize ? box.size.height : null;
  }

  void _check({bool frame = false}) {
    if (_scheduled) return;
    _scheduled = true;
    final binding = WidgetsBinding.instance;
    binding.addPostFrameCallback(_afterFrame);
    if (frame) binding.scheduleFrame();
  }

  void _finish(_Inputs now, int index) {
    setState(() {
      _capIndex = index >= _ladder.length - 1 ? null : index;
      _found = now;
      _search = null;
    });
  }

  void _start(_Inputs now, int low, int high) {
    if (high <= low) return _finish(now, low);
    setState(() => _search = (low: low, high: high, budget: now.budget));
  }

  void _afterFrame(Duration _) {
    _scheduled = false;
    final now = _now;
    if (!mounted || now == null || _frozen || !_active) return;
    final top = _ladder.length - 1;
    if (now.budget <= 0 && top > 0) {
      // No room above the least scale.
      _capIndex = 0;
      _found = now;
      _search = null;
      return;
    }
    final search = _search;
    if (search != null) {
      if (search.low >= search.high) return _finish(now, search.low);
      final trial = (search.low + search.high + 1) >> 1;
      final taken = _taken(_trial);
      if (taken == null) return _check(frame: true);
      final fits = taken <= now.budget;
      final low = fits ? trial : search.low;
      final high = fits ? search.high : trial - 1;
      if (low >= high) return _finish(now, low);
      setState(() => _search = (low: low, high: high, budget: search.budget));
      return;
    }
    final found = _found;
    if (top == 0) {
      _found = now;
      return;
    }
    final current = _capIndex ?? top;
    if (current > 0) {
      final taken = _taken(_visible);
      if (taken == null) return;
      if (taken > now.budget) return _start(now, 0, current - 1);
    }
    if (current < top && (found == null || now.budget > found.budget)) {
      return _start(now, current, top);
    }
    _found = now;
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    _active = TickerMode.valuesOf(context).enabled;
    final system = media.textScaler;
    final factor = system.scale(1);
    final budget = widget.budget;
    final basis = (
      width: media.size.width,
      system: factor,
      basis: widget.basis,
    );
    if (basis != _basis) {
      // The cap in force stays in view until the search for the new inputs
      // ends, and is its first bound (D-297 (2)).
      final capIndex = _capIndex;
      final cap = capIndex == null ? _basis?.system : _ladder[capIndex];
      _basis = basis;
      _ladder = _ladderOf(factor);
      _capIndex = cap == null ? null : _stepAtMost(cap);
      _found = null;
      _search = null;
    }
    _now = (
      width: basis.width,
      system: factor,
      basis: basis.basis,
      budget: budget,
    );

    final top = _ladder.length - 1;
    var search = _search;
    if (_frozen || budget <= 0) {
      search = null;
    } else if (search != null && search.budget != budget) {
      final grew = budget > search.budget;
      search = (
        low: grew ? search.low : 0,
        high: grew ? top : search.high,
        budget: budget,
      );
    }
    _search = search;
    if (!_frozen) _check();

    // With no room above the least scale nothing larger fits: no frame needs
    // to show one to find that out.
    final capIndex = budget > 0 ? _capIndex : 0;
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
            maxHeight: held ? budget : widget.maxHeight,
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
