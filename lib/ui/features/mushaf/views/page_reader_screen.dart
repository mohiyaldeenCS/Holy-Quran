import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';
import 'package:holyquran/domain/models/quran_address.dart';
import 'package:holyquran/domain/models/reader_mode.dart';
import 'package:holyquran/l10n/app_localizations.dart';
import 'package:holyquran/routing/route_table.dart';
import 'package:holyquran/routing/routes.dart';
import 'package:holyquran/ui/core/metrics/reader_screen_metrics.dart';
import 'package:holyquran/ui/core/reader/position_bar_button.dart';
import 'package:holyquran/ui/core/shell_chrome.dart';
import 'package:holyquran/ui/core/theme/theme_context.dart';
import 'package:holyquran/ui/core/widgets/position_bar.dart';
import 'package:holyquran/ui/features/mushaf/view_models/page_reader_view_model.dart';
import 'package:holyquran/ui/features/mushaf/view_models/reader_mode_view_model.dart';
import 'package:holyquran/ui/features/mushaf/views/page_reader_stage.dart';
import 'package:holyquran/ui/features/mushaf/views/pages_pack_alert.dart';
import 'package:holyquran/ui/features/mushaf/views/reader_mode_switch.dart';
import 'package:holyquran/ui/features/mushaf/views/text_scale_fit.dart';
import 'package:provider/provider.dart';

/// The reader in page mode (`RD-03`): the mushaf's page as drawn by the pages
/// pack, one at a time, turned by a horizontal swipe (`RD-11`), under the
/// position bar (`RD-05`), on the reading theme's ground. A tap off the ayat
/// hides everything but the page, and shows it again (`RD-09`), as in surah
/// mode, and hides the shell's tab bar with it. The bar, the mode switch and
/// the player bar keep their places while hidden, so that the page does not
/// move. A tap on an ayah selects it (D-262); a tap elsewhere, a turn of the
/// page, and leaving the reader end the selection (D-262). The position bar
/// opens «اذهب إلى» where that sheet has a route, as in surah mode (D-140,
/// 11).
///
/// Under the page stands its foot, a band of one height that shows the
/// selected ayah's toolbar, else «عُد إلى موضع التلاوة», else the page number
/// (D-292): nothing floats over the page and nothing moves it. Under the foot
/// the reader draws the player bar while a recitation it can name plays or is
/// paused, and holds the shell's mini player hidden for as long (D-290). The
/// page box keeps at least half of the height under the header: the foot and
/// the player bar, at the system text scale, are held to the rest by capping
/// their text scale (D-293); the header itself is held to half the column and
/// to what leaves the foot room (D-294, D-299).
///
/// In a short window (D-295), one under [ReaderScreenMetrics.pageShortHeight]
/// below the status bar, that is not enough: while it shows a page the reader
/// holds the shell's tab bar hidden, and the mini player with it, and the
/// player bar stands in the foot band instead of under it, so that the page
/// keeps its half.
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
  bool _short = false;
  bool _tabBarHidden = false;
  bool _miniHidden = false;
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
    // Read here, above the safe area, from the window and its top inset
    // alone: the bottom inset and the box's own height change when the tab
    // bar hides, and the reader would then give it back (D-295).
    _short =
        MediaQuery.sizeOf(context).height -
            MediaQuery.viewPaddingOf(context).top <
        ReaderScreenMetrics.pageShortHeight;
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
    if ((_tabBarHidden || _miniHidden) && chrome != null) {
      // The shell is built from the same frame as this reader is removed from.
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => chrome
          ..holdTabBarHidden(this, false)
          ..holdMiniPlayerHidden(this, false),
      );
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
  // while any holder asks. This reader hides the tab bar while it is shown
  // with its interface hidden (`RD-09`), and the mini player then too and
  // while it is shown with a running recitation, whose controls it draws
  // itself once it hears an ayah (D-290, D-296). In a short window it hides
  // the tab bar alone while it shows a page (D-295): the mini player stays
  // unless this reader holds a running recitation, so that a recitation is
  // never left with none. It always lets go.
  void _syncChrome() {
    final chrome = _chrome;
    if (chrome == null) return;
    final hide =
        _shown &&
        (_model.distractionFree ||
            (_short && _model.status == PageReaderStatus.ready));
    if (hide != _tabBarHidden) {
      _tabBarHidden = hide;
      chrome.holdTabBarHidden(this, hide);
    }
    final hideMini = _shown && (_model.distractionFree || _model.holdsPlayer);
    if (hideMini != _miniHidden) {
      _miniHidden = hideMini;
      chrome.holdMiniPlayerHidden(this, hideMini);
    }
  }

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
          PageReaderStatus.ready => _Reader(
            viewModel: _model,
            shortWindow: _short,
          ),
        },
      ),
    ),
  );
}

class _Reader extends StatelessWidget {
  const _Reader({required this.viewModel, required this.shortWindow});

  final PageReaderViewModel viewModel;
  final bool shortWindow;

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
    return LayoutBuilder(
      builder: (context, constraints) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // The header, held to half the column at most and to what leaves
          // the foot room, so that it never leaves the page none (D-299).
          TextScaleFit(
            maxHeight: constraints.maxHeight,
            budget: ReaderScreenMetrics.pageHeaderBudget(
              constraints.maxHeight,
              playerBar: viewModel.hasPlayerBar,
            ),
            hold: viewModel.distractionFree,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // A page whose bar is not known yet keeps the place of the
                // last.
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
              ],
            ),
          ),
          Expanded(
            child: PageReaderStage(
              viewModel: viewModel,
              shortWindow: shortWindow,
            ),
          ),
        ],
      ),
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
