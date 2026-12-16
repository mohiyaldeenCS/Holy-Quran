import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';
import 'package:holyquran/domain/models/quran_address.dart';
import 'package:holyquran/domain/models/reader_mode.dart';
import 'package:holyquran/l10n/app_localizations.dart';
import 'package:holyquran/routing/route_table.dart';
import 'package:holyquran/routing/routes.dart';
import 'package:holyquran/ui/core/metrics/reader_screen_metrics.dart';
import 'package:holyquran/ui/core/reader/page_mark.dart';
import 'package:holyquran/ui/core/reader/position_bar_button.dart';
import 'package:holyquran/ui/core/shell_chrome.dart';
import 'package:holyquran/ui/core/theme/theme_context.dart';
import 'package:holyquran/ui/core/widgets/position_bar.dart';
import 'package:holyquran/ui/features/mushaf/view_models/page_reader_view_model.dart';
import 'package:holyquran/ui/features/mushaf/view_models/reader_mode_view_model.dart';
import 'package:holyquran/ui/features/mushaf/views/page_deck.dart';
import 'package:holyquran/ui/features/mushaf/views/page_reader_controls.dart';
import 'package:holyquran/ui/features/mushaf/views/pages_pack_alert.dart';
import 'package:holyquran/ui/features/mushaf/views/reader_mode_switch.dart';
import 'package:provider/provider.dart';

/// The reader in page mode (`RD-03`): the mushaf's page as drawn by the pages
/// pack, one at a time, turned by a horizontal swipe (`RD-11`), under the
/// position bar (`RD-05`) and above the page number, on the reading theme's
/// ground. A tap off the ayat hides everything but the page, and shows it
/// again (`RD-09`), as in surah mode, and hides the shell's tab bar and mini
/// player with it. The bar and the page number keep their places while
/// hidden, so that the page does not move. A tap on an ayah selects it
/// (D-262) and shows the toolbar the surah reader shows for its selected
/// ayah, under the page so that the page and its number stay in view; a tap
/// elsewhere, a turn of the page, and leaving the reader end the selection
/// (D-262). The position bar opens «اذهب
/// إلى» where that sheet has a route, as in surah mode (D-140, 11).
///
/// The mode switch of `RD-04` sits under the position bar. With no pages pack
/// to draw from it shows what the routes give (the offer to download the pack,
/// or to go back to surah mode), else nothing; a pack
/// that failed its checks shows the integrity alert and no page (PRD §9.5).
class PageReaderScreen extends StatefulWidget {
  const PageReaderScreen({
    required this.viewModel,
    this.unavailableBuilder,
    this.onAddressUnplaced,
    super.key,
  });

  final PageReaderViewModel viewModel;

  /// What stands in for the page while no pages pack serves it, which the
  /// routes give from the feature that downloads packs; nothing without it.
  final WidgetBuilder? unavailableBuilder;

  /// Called, once, when the pack has no page for the ayah the reader was
  /// opened at, so that the routes can open the surah reader at it instead.
  final ValueChanged<QuranAddress>? onAddressUnplaced;

  @override
  State<PageReaderScreen> createState() => _PageReaderScreenState();
}

class _PageReaderScreenState extends State<PageReaderScreen> {
  ShellChrome? _chrome;
  bool _shown = true;
  bool _hiding = false;
  bool _unplacedHandled = false;

  PageReaderViewModel get _model => widget.viewModel;

  @override
  void initState() {
    super.initState();
    _model.addListener(_syncChrome);
    _model.addListener(_handleUnplaced);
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
    // The dependencies change while the tree builds, when the shell and the
    // view model may not be told. A reader that stops being shown, covered by
    // another screen or left for another tab, does not keep its selection:
    // it would be there when the user comes back.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _syncChrome();
      if (!_shown) _model.clearSelection();
    });
  }

  @override
  void dispose() {
    _model.removeListener(_syncChrome);
    _model.removeListener(_handleUnplaced);
    final chrome = _chrome;
    if (_hiding && chrome != null) {
      // The shell is built from the same frame as this reader is removed from.
      WidgetsBinding.instance.addPostFrameCallback((_) => _hold(chrome, false));
    }
    super.dispose();
  }

  void _handleUnplaced() {
    final address = _model.unplacedAddress;
    if (address == null || _unplacedHandled) return;
    _unplacedHandled = true;
    widget.onAddressUnplaced?.call(address);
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

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: context.colors.ground,
    child: SafeArea(
      child: ListenableBuilder(
        listenable: _model,
        builder: (context, _) => switch (_model.status) {
          PageReaderStatus.loading => const SizedBox.expand(),
          PageReaderStatus.unavailable =>
            widget.unavailableBuilder?.call(context) ?? const SizedBox.expand(),
          PageReaderStatus.failed => const PagesPackAlert(),
          PageReaderStatus.ready => _Reader(viewModel: _model),
        },
      ),
    ),
  );
}

class _Reader extends StatelessWidget {
  const _Reader({required this.viewModel});

  final PageReaderViewModel viewModel;

  // The bar opens «اذهب إلى» where that sheet has a route (D-140, 11).
  Widget _positionBar(BuildContext context, PageBarData bar) {
    final router = GoRouter.maybeOf(context);
    final positionBar = PositionBar(
      surahName: bar.surah,
      juz: bar.juz,
      hizb: bar.hizb,
    );
    if (router == null || !hasRoute(router, Routes.goToSheet)) {
      return positionBar;
    }
    return PositionBarButton(
      label: AppLocalizations.of(context).goToTitle,
      onPressed: () => unawaited(
        context.push<Object?>(Routes.goToSheetFrom(ReaderMode.page)),
      ),
      child: positionBar,
    );
  }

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
                  child: _positionBar(context, bar),
                ),
        ),
        _Kept(
          key: const ValueKey('mode'),
          shown: chrome,
          child: ReaderModeSwitch(
            mode: ReaderMode.page,
            ayah: viewModel.currentAyah,
          ),
        ),
        Expanded(
          key: const ValueKey('deck'),
          // The page has the action for a screen reader.
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            excludeFromSemantics: true,
            onTap: viewModel.toggleInterface,
            child: PageDeck(viewModel: viewModel, onTap: viewModel.tap),
          ),
        ),
        // Under the page, not over it: the page's lower frame and its printed
        // number stay in view while the toolbar shows.
        PageReaderControls(viewModel: viewModel),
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
