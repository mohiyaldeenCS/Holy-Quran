import 'dart:ui';

import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:holyquran/domain/models/ayah_span.dart';
import 'package:holyquran/ui/core/pages/page_ayah_semantics.dart';
import 'package:holyquran/ui/core/pages/page_camera.dart';
import 'package:holyquran/ui/core/pages/page_highlight_painter.dart';
import 'package:holyquran/ui/core/pages/page_painter.dart';
import 'package:holyquran/ui/core/theme/theme_context.dart';

/// A recorded page in the box it is given, magnified by pinch and moved by
/// drag (`RD-07`), fitted for the window's orientation (`RD-10`), with the
/// rectangles of the recited and the selected ayah behind it and a tap read as
/// a point of the page's own units.
///
/// [onTap] gets that point, or null for a tap off the page; it is the same
/// reading the painter draws by, magnification included. [onZoomChanged]
/// tells whether the page is magnified, so that the deck can leave turning to
/// the drag that moves the page. A page that is no longer [active] goes back
/// to 1x.
class ZoomablePage extends StatefulWidget {
  const ZoomablePage({
    required this.picture,
    required this.pageSize,
    required this.active,
    required this.onZoomChanged,
    required this.onTap,
    this.selection = const [],
    this.recited = const [],
    this.ayat = const [],
    super.key,
  });

  final Picture picture;

  /// The page's size in points.
  final Size pageSize;

  /// Whether this is the page shown, rather than one beside it.
  final bool active;
  final ValueChanged<bool> onZoomChanged;
  final ValueChanged<({int x, int y})?> onTap;

  /// The selected ayah's rectangles on this page, in the drawing's own units.
  final List<PageBox> selection;

  /// The rectangles of the ayah being recited on this page (`SY-01`).
  final List<PageBox> recited;

  /// The ayat of the page as a screen reader and a keyboard meet them, in the
  /// mushaf's order; none for a page beside the one shown.
  final List<PageAyah> ayat;

  @override
  State<ZoomablePage> createState() => _ZoomablePageState();
}

class _ZoomablePageState extends State<ZoomablePage> {
  late PageCamera _camera;
  bool _reported = false;

  @override
  void initState() {
    super.initState();
    _camera = PageCamera(pageSize: widget.pageSize)..addListener(_follow);
  }

  @override
  void didUpdateWidget(ZoomablePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pageSize != widget.pageSize) {
      _camera
        ..removeListener(_follow)
        ..dispose();
      _camera = PageCamera(pageSize: widget.pageSize)..addListener(_follow);
    }
    if (oldWidget.active && !widget.active) _camera.reset();
  }

  @override
  void dispose() {
    _camera
      ..removeListener(_follow)
      ..dispose();
    if (_reported) {
      // The deck is rebuilding the frame this page leaves in.
      final report = widget.onZoomChanged;
      WidgetsBinding.instance.addPostFrameCallback((_) => report(false));
    }
    super.dispose();
  }

  // Tells whether the page is magnified when that changed. While the tree is
  // building, which a new box or a page turned away from is, the deck is told
  // after the frame.
  void _follow() {
    if (_camera.zoomed == _reported) return;
    _reported = _camera.zoomed;
    final report = widget.onZoomChanged;
    final reported = _reported;
    if (SchedulerBinding.instance.schedulerPhase !=
        SchedulerPhase.persistentCallbacks) {
      report(reported);
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) report(reported);
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return LayoutBuilder(
      builder: (context, constraints) {
        _camera.fit(
          constraints.biggest,
          landscape: MediaQuery.orientationOf(context) == Orientation.landscape,
        );
        _follow();
        return RawGestureDetector(
          behavior: HitTestBehavior.opaque,
          // The page's owner gives a screen reader the tap.
          excludeFromSemantics: true,
          gestures: {
            TapGestureRecognizer:
                GestureRecognizerFactoryWithHandlers<TapGestureRecognizer>(
                  TapGestureRecognizer.new,
                  (tap) {
                    tap.onTapUp = (details) =>
                        widget.onTap(_camera.unitsAt(details.localPosition));
                  },
                ),
            _PageScaleRecognizer:
                GestureRecognizerFactoryWithHandlers<_PageScaleRecognizer>(
                  () => _PageScaleRecognizer(() => _camera.zoomed),
                  (scale) {
                    scale.onStart = (details) =>
                        _camera.startGesture(details.localFocalPoint);
                    scale.onUpdate = (details) => _camera.updateGesture(
                      details.localFocalPoint,
                      details.scale,
                    );
                  },
                ),
          },
          child: Stack(
            fit: StackFit.expand,
            children: [
              CustomPaint(
                painter: PageRecitationPainter(
                  camera: _camera,
                  boxes: widget.recited,
                  colors: colors,
                ),
              ),
              CustomPaint(
                painter: PageSelectionPainter(
                  camera: _camera,
                  boxes: widget.selection,
                  colors: colors,
                ),
              ),
              CustomPaint(
                painter: PageRecitationLinePainter(
                  camera: _camera,
                  boxes: widget.recited,
                  colors: colors,
                ),
              ),
              RepaintBoundary(
                child: CustomPaint(
                  painter: PagePainter(
                    picture: widget.picture,
                    camera: _camera,
                  ),
                ),
              ),
              if (widget.ayat.isNotEmpty)
                PageAyahSemantics(camera: _camera, ayat: widget.ayat),
            ],
          ),
        );
      },
    );
  }
}

/// The pinch and the drag that moves a page. A page at 1x is turned by a
/// horizontal drag, which the deck's own recogniser takes, so a single finger
/// that has gone more horizontally than vertically leaves this one: the page
/// then has nothing to move that way, and a drag that is fast enough to cross
/// both recognisers' slop in one event would otherwise be won by this one,
/// which was asked first.
final class _PageScaleRecognizer extends ScaleGestureRecognizer {
  _PageScaleRecognizer(this._zoomed);

  final bool Function() _zoomed;
  final _down = <int, Offset>{};

  @override
  void addAllowedPointer(PointerDownEvent event) {
    _down[event.pointer] = event.position;
    super.addAllowedPointer(event);
  }

  @override
  void rejectGesture(int pointer) {
    _down.remove(pointer);
    super.rejectGesture(pointer);
  }

  @override
  void handleEvent(PointerEvent event) {
    if (event is PointerUpEvent || event is PointerCancelEvent) {
      _down.remove(event.pointer);
    } else if (event is PointerMoveEvent && _down.length == 1 && !_zoomed()) {
      final start = _down[event.pointer];
      final moved = start == null ? Offset.zero : event.position - start;
      if (moved.distance > kTouchSlop && moved.dx.abs() > moved.dy.abs()) {
        resolvePointer(event.pointer, GestureDisposition.rejected);
        return;
      }
    }
    super.handleEvent(event);
  }
}
