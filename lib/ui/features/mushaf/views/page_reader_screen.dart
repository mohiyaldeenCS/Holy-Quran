import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';
import 'package:holyquran/routing/route_table.dart';
import 'package:holyquran/routing/routes.dart';
import 'package:holyquran/ui/core/metrics/reader_screen_metrics.dart';
import 'package:holyquran/ui/core/reader/page_mark.dart';
import 'package:holyquran/ui/core/shell_chrome.dart';
import 'package:holyquran/ui/core/theme/theme_context.dart';
import 'package:holyquran/ui/core/widgets/position_bar.dart';
import 'package:holyquran/ui/features/mushaf/view_models/page_reader_view_model.dart';
import 'package:holyquran/ui/features/mushaf/views/page_deck.dart';
import 'package:holyquran/ui/features/mushaf/views/pages_pack_alert.dart';
import 'package:provider/provider.dart';

/// The reader in page mode (`RD-03`): the mushaf's page as drawn by the pages
/// pack, one at a time, turned by a horizontal swipe (`RD-11`), under the
/// position bar (`RD-05`) and above the page number, on the reading theme's
/// ground. A tap off the ayat hides everything but the page, and shows it
/// again (`RD-09`), as in surah mode, and hides the shell's tab bar and mini
/// player with it. The bar and the page number keep their places while
/// hidden, so that the page does not move. A tap on an ayah selects it and
/// opens its sheet (D-262); the selection ends with the sheet.
///
/// With no pages pack to draw from it shows nothing; a pack that failed its
/// checks shows the integrity alert and no page (PRD §9.5).
class PageReaderScreen extends StatefulWidget {
  const PageReaderScreen({required this.viewModel, super.key});

  final PageReaderViewModel viewModel;

  @override
  State<PageReaderScreen> createState() => _PageReaderScreenState();
}

class _PageReaderScreenState extends State<PageReaderScreen> {
  ShellChrome? _chrome;
  bool _shown = true;
  bool _hiding = false;

  PageReaderViewModel get _model => widget.viewModel;

  @override
  void initState() {
    super.initState();
    _model.addListener(_syncChrome);
    unawaited(_model.open());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _chrome = context.read<ShellChrome?>();
    // A screen outside a navigator is shown.
    _shown =
        (ModalRoute.isCurrentOf(context) ?? true) &&
        TickerMode.valuesOf(context).enabled;
    // The dependencies change while the tree builds, when the shell may not
    // be told.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _syncChrome();
    });
  }

  @override
  void dispose() {
    _model.removeListener(_syncChrome);
    final chrome = _chrome;
    if (_hiding && chrome != null) {
      // The shell is built from the same frame as this reader is removed from.
      WidgetsBinding.instance.addPostFrameCallback((_) => _hold(chrome, false));
    }
    super.dispose();
  }

  // The tab bar and the mini player are the shell's, which keeps them hidden
  // while any holder asks; this reader asks only while it is shown with its
  // interface hidden, and always lets go.
  void _syncChrome() {
    final chrome = _chrome;
    final hide = _shown && _model.distractionFree;
    if (chrome == null || hide == _hiding) return;
    _hiding = hide;
    _hold(chrome, hide);
  }

  void _hold(ShellChrome chrome, bool hide) => chrome
    ..holdTabBarHidden(this, hide)
    ..holdMiniPlayerHidden(this, hide);

  // The ayah sheet is the surah reader's: where the app has no route for it
  // the ayah stays selected until the next tap.
  void _tapped(int page, ({int x, int y})? point) {
    final ayah = _model.tap(page, point);
    final router = GoRouter.maybeOf(context);
    if (ayah == null || router == null) return;
    final sheet = Routes.ayahSheet(ayah);
    if (!hasRoute(router, sheet)) return;
    unawaited(context.push<Object?>(sheet).whenComplete(_model.clearSelection));
  }

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: context.colors.ground,
    child: SafeArea(
      child: ListenableBuilder(
        listenable: _model,
        builder: (context, _) => switch (_model.status) {
          PageReaderStatus.loading ||
          PageReaderStatus.unavailable => const SizedBox.expand(),
          PageReaderStatus.failed => const PagesPackAlert(),
          PageReaderStatus.ready => _Reader(viewModel: _model, onTap: _tapped),
        },
      ),
    ),
  );
}

class _Reader extends StatelessWidget {
  const _Reader({required this.viewModel, required this.onTap});

  final PageReaderViewModel viewModel;
  final void Function(int page, ({int x, int y})? point) onTap;

  @override
  Widget build(BuildContext context) {
    final chrome = !viewModel.distractionFree;
    final bar = viewModel.bar;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // A page whose bar is not known yet keeps the place of the last.
        _Kept(
          key: const ValueKey('bar'),
          shown: chrome && bar != null,
          child: bar == null
              ? const SizedBox.shrink()
              : Padding(
                  padding: ReaderScreenMetrics.barPadding,
                  child: PositionBar(
                    surahName: bar.surah,
                    juz: bar.juz,
                    hizb: bar.hizb,
                  ),
                ),
        ),
        Expanded(
          key: const ValueKey('deck'),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: viewModel.toggleInterface,
            child: PageDeck(viewModel: viewModel, onTap: onTap),
          ),
        ),
        _Kept(
          key: const ValueKey('footer'),
          shown: chrome,
          child: Padding(
            padding: ReaderScreenMetrics.footerPadding,
            child: PageMark(page: viewModel.page),
          ),
        ),
      ],
    );
  }
}

/// A part of the interface that keeps its place while hidden, so that the
/// page below does not move when it hides or shows (`RD-09`, `RD-10`). Hidden,
/// it is not built: only its size is kept, from when it was last shown.
class _Kept extends StatefulWidget {
  const _Kept({required this.shown, required this.child, super.key});

  final bool shown;
  final Widget child;

  @override
  State<_Kept> createState() => _KeptState();
}

class _KeptState extends State<_Kept> {
  final _key = GlobalKey();
  double _height = 0;

  @override
  Widget build(BuildContext context) {
    if (widget.shown) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final box = _key.currentContext?.findRenderObject();
        if (box is RenderBox && box.hasSize) _height = box.size.height;
      });
      return KeyedSubtree(key: _key, child: widget.child);
    }
    return SizedBox(height: _height);
  }
}
