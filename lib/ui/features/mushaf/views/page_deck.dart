import 'package:flutter/widgets.dart';
import 'package:holyquran/ui/core/pages/page_pictures.dart';
import 'package:holyquran/ui/core/theme/motion.dart';
import 'package:holyquran/ui/features/mushaf/view_models/page_reader_view_model.dart';
import 'package:holyquran/ui/features/mushaf/views/page_slot.dart';

/// The pages of the mushaf side by side, one shown, turned by a horizontal
/// drag in mushaf order (`RD-11`): under a right-to-left reader the next
/// page lies to the left, so it follows a drag from left to right, as a
/// book of right-to-left script is turned.
///
/// While a page is magnified (`RD-07`) the deck does not turn: a drag moves
/// the page, and turning is again the drag of a page at 1x.
///
/// While the system asks to reduce motion (D-097) a page does not slide: the
/// drag, the snap and the programmatic turn are the same, but each page stays
/// in place and fades into the next.
class PageDeck extends StatefulWidget {
  const PageDeck({required this.viewModel, required this.onTap, super.key});

  final PageReaderViewModel viewModel;

  /// A tap on [page], at a point of its own units or off it.
  final void Function(int page, ({int x, int y})? point) onTap;

  @override
  State<PageDeck> createState() => _PageDeckState();
}

class _PageDeckState extends State<PageDeck> {
  late final PageController _controller;
  final _pictures = PagePictures();
  final _magnified = <int>{};

  PageReaderViewModel get _model => widget.viewModel;

  @override
  void initState() {
    super.initState();
    _controller = PageController(initialPage: _model.page - 1);
    _model.addListener(_follow);
  }

  @override
  void didUpdateWidget(PageDeck oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.viewModel != _model) {
      oldWidget.viewModel.removeListener(_follow);
      _model.addListener(_follow);
    }
  }

  @override
  void dispose() {
    _model.removeListener(_follow);
    _controller.dispose();
    _pictures.dispose();
    super.dispose();
  }

  // The user's drag reports the page it reaches to the view model; a page
  // the view model turns to by itself is shown here.
  void _follow() {
    _pictures.retain(_model.retained);
    if (!_controller.hasClients) return;
    final target = _model.page - 1;
    final shown = _controller.page?.round();
    if (shown == null || shown == target) return;
    if ((shown - target).abs() == 1) {
      _controller.animateToPage(
        target,
        duration: motionNormal,
        curve: motionCurve,
      );
    } else {
      _controller.jumpToPage(target);
    }
  }

  void _zoomChanged(int page, bool zoomed) {
    if (!mounted || zoomed == _magnified.contains(page)) return;
    setState(() => zoomed ? _magnified.add(page) : _magnified.remove(page));
  }

  @override
  Widget build(BuildContext context) => PageView.builder(
    controller: _controller,
    physics: _magnified.isEmpty ? null : const NeverScrollableScrollPhysics(),
    itemCount: _model.pageCount,
    onPageChanged: (index) => _model.turnTo(index + 1),
    itemBuilder: (context, index) => _Fade(
      controller: _controller,
      index: index,
      child: PageSlot(
        viewModel: _model,
        pictures: _pictures,
        page: index + 1,
        onZoomChanged: (zoomed) => _zoomChanged(index + 1, zoomed),
        onTap: (point) => widget.onTap(index + 1, point),
      ),
    ),
  );
}

/// Swaps a page's slide for a fade while motion is reduced: the page is held
/// where the scroll would have carried it from, and its opacity follows its
/// distance from the page shown.
class _Fade extends StatelessWidget {
  const _Fade({
    required this.controller,
    required this.index,
    required this.child,
  });

  final PageController controller;
  final int index;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!MediaQuery.disableAnimationsOf(context)) return child;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return LayoutBuilder(
      builder: (context, constraints) => AnimatedBuilder(
        animation: controller,
        child: child,
        builder: (context, child) {
          final position =
              controller.hasClients && controller.position.haveDimensions
              ? controller.page!
              : controller.initialPage.toDouble();
          final distance = index - position;
          return IgnorePointer(
            ignoring: distance.round() != 0,
            child: Opacity(
              opacity: (1 - distance.abs()).clamp(0.0, 1.0),
              child: Transform.translate(
                offset: Offset(
                  distance * constraints.maxWidth * (rtl ? 1 : -1),
                  0,
                ),
                child: child,
              ),
            ),
          );
        },
      ),
    );
  }
}
