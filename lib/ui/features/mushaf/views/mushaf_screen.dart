import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';
import 'package:holyquran/domain/models/pack_text.dart';
import 'package:holyquran/domain/models/quran_position.dart';
import 'package:holyquran/domain/models/reader_mode.dart';
import 'package:holyquran/l10n/app_localizations.dart';
import 'package:holyquran/routing/route_table.dart';
import 'package:holyquran/routing/routes.dart';
import 'package:holyquran/ui/core/base_pack_problem.dart';
import 'package:holyquran/ui/core/metrics/reader_screen_metrics.dart';
import 'package:holyquran/ui/core/reader/page_mark.dart';
import 'package:holyquran/ui/core/reader/position_bar_button.dart';
import 'package:holyquran/ui/core/shell_chrome.dart';
import 'package:holyquran/ui/core/theme/tokens.g.dart';
import 'package:holyquran/ui/core/widgets/base_pack_alert.dart';
import 'package:holyquran/ui/core/widgets/position_bar.dart';
import 'package:holyquran/ui/core/widgets/small_button.dart';
import 'package:holyquran/ui/features/mushaf/view_models/mushaf_view_model.dart';
import 'package:holyquran/ui/features/mushaf/views/mushaf_scroll_view.dart';
import 'package:holyquran/ui/features/mushaf/views/reader_mode_switch.dart';
import 'package:holyquran/ui/features/mushaf/views/recitation_player_bar.dart';
import 'package:holyquran/ui/features/mushaf/views/selected_ayah_toolbar.dart';
import 'package:holyquran/ui/features/mushaf/views/text_scale_fit.dart';
import 'package:provider/provider.dart';

/// The reader in surah mode (`RD-02`), as the Screens and Mushaf boards draw
/// it: the position bar, the surahs as one scroll, and the reference page
/// number under them. While the base pack fails its check it shows the
/// integrity alert and no text (PRD §9.5).
///
/// The reader is active while its route is the current one, its tab is the
/// one shown and the app is in the foreground. It opens when it becomes
/// active and leaves, saving the reading position (`RD-12`), when it stops
/// being; an inactive reader neither loads nor saves. Stand mode (`SY-05`)
/// survives the app going to the background and ends when the route or tab
/// stops showing the reader (D-267), and so does a selected ayah. In
/// distraction-free mode (`RD-09`) it also hides the shell's tab bar.
///
/// In a short window (D-298, as D-295 reads it for the page reader) it holds
/// the tab bar hidden while it shows a text, and the player bar stands in the
/// foot in place of the page number. The header and the foot are each held by
/// [TextScaleFit] so that the text keeps at least half of the column under
/// the header (D-293).
class MushafScreen extends StatefulWidget {
  const MushafScreen({required this.viewModel, super.key});

  final MushafViewModel viewModel;

  @override
  State<MushafScreen> createState() => _MushafScreenState();
}

class _MushafScreenState extends State<MushafScreen> {
  late final AppLifecycleListener _lifecycle;
  ShellChrome? _chrome;
  bool _shown = true;
  bool _foreground = true;
  bool _short = false;
  bool _active = false;
  bool _tabBarHidden = false;
  bool _miniHidden = false;

  MushafViewModel get _model => widget.viewModel;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onStateChange: _onLifecycle);
    _model.addListener(_syncChrome);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _chrome = context.read<ShellChrome?>();
    // Read here, above the safe area, from the window and its top inset
    // alone, as the page reader does: the box's own height changes when the
    // tab bar hides, and the reader would then give it back (D-295).
    _short =
        MediaQuery.sizeOf(context).height -
            MediaQuery.viewPaddingOf(context).top <
        ReaderScreenMetrics.pageShortHeight;
    // A screen outside a navigator is shown.
    _shown =
        (ModalRoute.isCurrentOf(context) ?? true) &&
        TickerMode.valuesOf(context).enabled;
    _refreshAfterBuild();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _model.removeListener(_syncChrome);
    if (_active) unawaited(_model.leave());
    _model.setStandMode(false);
    if (_tabBarHidden || _miniHidden) _letGoOfChromeAfterFrame(_chrome);
    super.dispose();
  }

  void _onLifecycle(AppLifecycleState state) {
    _foreground =
        state != AppLifecycleState.hidden &&
        state != AppLifecycleState.paused &&
        state != AppLifecycleState.detached;
    _refresh();
  }

  // The dependencies change while the tree is building, when a view model may
  // not notify.
  void _refreshAfterBuild() =>
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _refresh();
        _syncChrome();
      });

  // Going to the background keeps stand mode (it only releases the claim);
  // navigation that stops showing the reader ends it (D-267).
  void _refresh() {
    if (!_shown) {
      _model.setStandMode(false);
      _model.clearSelection();
    }
    final active = _shown && _foreground;
    if (active == _active) return;
    setState(() => _active = active);
    if (active) {
      unawaited(_model.open.execute());
    } else {
      unawaited(_model.leave());
    }
    _syncChrome();
  }

  // The tab bar and the mini player are the shell's, which keeps them hidden
  // while any holder asks. This reader hides the tab bar while it is shown
  // in distraction-free mode, and in a short window while it shows a text
  // (D-298), and the mini player while it is shown with a running recitation
  // (D-296), whose controls it draws itself once it hears an ayah and hides
  // with the rest of the interface. It always lets go.
  void _syncChrome() {
    final chrome = _chrome;
    if (chrome == null) return;
    final hide =
        _active &&
        (_model.distractionFree ||
            (_short && _model.status == ReaderStatus.ready));
    if (hide != _tabBarHidden) {
      _tabBarHidden = hide;
      chrome.holdTabBarHidden(this, hide);
    }
    final hideMini = _active && _model.holdsPlayer;
    if (hideMini != _miniHidden) {
      _miniHidden = hideMini;
      chrome.holdMiniPlayerHidden(this, hideMini);
    }
  }

  // The shell is built from the same frame as this reader is removed from.
  void _letGoOfChromeAfterFrame(ShellChrome? chrome) =>
      WidgetsBinding.instance.addPostFrameCallback((_) {
        chrome
          ?..holdTabBarHidden(this, false)
          ..holdMiniPlayerHidden(this, false);
      });

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _model,
    // Back leaves stand mode first, then the reader (`SY-05`, D-243 (3)).
    builder: (context, _) => PopScope(
      canPop: !_model.standMode,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _model.setStandMode(false);
      },
      child: SafeArea(
        child: switch (_model.status) {
          ReaderStatus.loading => const SizedBox.expand(),
          ReaderStatus.unavailable => _Unavailable(_model.unavailableProblem),
          ReaderStatus.ready => _Reader(
            viewModel: _model,
            active: _active,
            shortWindow: _short,
          ),
        },
      ),
    ),
  );
}

class _Reader extends StatelessWidget {
  const _Reader({
    required this.viewModel,
    required this.active,
    required this.shortWindow,
  });

  final MushafViewModel viewModel;
  final bool active;
  final bool shortWindow;

  Widget _positionBar(
    BuildContext context,
    GoRouter? router,
    PackText name,
    QuranPosition position,
  ) {
    final bar = PositionBar(
      surahName: name,
      juz: position.juz,
      hizb: position.hizb,
    );
    if (router == null || !hasRoute(router, Routes.goToSheet)) return bar;
    return PositionBarButton(
      label: AppLocalizations.of(context).goToTitle,
      onPressed: () => unawaited(context.push<Object?>(Routes.goToSheet)),
      child: bar,
    );
  }

  // Where it holds the page number's place, the bar is the page's name for a
  // screen reader (AX-02, D-300).
  Widget _playerBar(QuranPosition? named) {
    final bar = Padding(
      padding: ReaderScreenMetrics.playerBarPadding,
      child: RecitationPlayerBar(
        follow: viewModel.follow,
        surah: viewModel.playerSurahName!,
        onStandMode: () => viewModel.setStandMode(true),
      ),
    );
    return named == null ? bar : PageAnnounced(page: named.page, child: bar);
  }

  @override
  Widget build(BuildContext context) {
    final name = viewModel.positionSurahName;
    final position = viewModel.position;
    final chrome = !viewModel.distractionFree && position != null;
    final router = GoRouter.maybeOf(context);
    // «عُد إلى موضع التلاوة» is interface: the distraction-free state hides
    // it with the rest (`RD-09`).
    final showReturn =
        viewModel.follow.showReturn && !viewModel.distractionFree;
    // In a short window the player bar takes the page number's place in the
    // foot (D-298); the number is still read (AX-02, D-300).
    final showMark = chrome && !(shortWindow && viewModel.showPlayerBar);
    return LayoutBuilder(
      builder: (context, constraints) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // The header, held to half the column at most and to what leaves
          // the foot room, so that it never leaves the text none (D-299).
          TextScaleFit(
            maxHeight: constraints.maxHeight,
            budget: ReaderScreenMetrics.surahHeaderBudget(
              constraints.maxHeight,
              playerBar: viewModel.hasPlayerBar,
            ),
            hold: viewModel.distractionFree,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (chrome && name != null)
                  Padding(
                    padding: ReaderScreenMetrics.barPadding,
                    // The bar opens «اذهب إلى» (D-140, 11) where that sheet
                    // has a route.
                    child: _positionBar(context, router, name, position),
                  ),
                if (chrome)
                  ReaderModeSwitch(
                    mode: ReaderMode.surah,
                    ayah: viewModel.selectedAyah ?? position.address,
                  ),
              ],
            ),
          ),
          Expanded(
            child: LayoutBuilder(
              builder: (context, area) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: Stack(
                      children: [
                        Positioned.fill(
                          child: MushafScrollView(
                            viewModel: viewModel,
                            active: active,
                          ),
                        ),
                        if (viewModel.selectedAyah != null || showReturn)
                          Align(
                            alignment: Alignment.bottomCenter,
                            child: Padding(
                              padding: ReaderScreenMetrics.toolbarPadding,
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                spacing: AppSpacing.space3,
                                children: [
                                  if (showReturn)
                                    SmallButton(
                                      label: AppLocalizations.of(context)
                                          .returnToRecitation,
                                      onPressed: viewModel.follow.resume,
                                    ),
                                  if (viewModel.selectedAyah case final ayah?)
                                    SelectedAyahToolbar(
                                      tools: viewModel.tools,
                                      bookmarks: viewModel.bookmarks,
                                      ayah: ayah,
                                    ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  // The page number and the player bar, held to half of what
                  // lies under the header (D-293, D-298). Both stay in the
                  // tree, their children come and go with the state.
                  TextScaleFit(
                    maxHeight: area.maxHeight,
                    budget:
                        area.maxHeight *
                        (1 - ReaderScreenMetrics.pageBoxMinShare),
                    basis: viewModel.hasPlayerBar,
                    hold: viewModel.distractionFree,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (showMark)
                          Padding(
                            padding: ReaderScreenMetrics.footerPadding,
                            child: PageMark(page: position.page),
                          ),
                        if (viewModel.showPlayerBar)
                          _playerBar(chrome && !showMark ? position : null),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Unavailable extends StatelessWidget {
  const _Unavailable(this.problem);

  final BasePackProblem problem;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: ReaderScreenMetrics.messagePadding,
      child: BasePackAlert(problem),
    ),
  );
}
