import 'dart:async';

import 'package:flutter/widgets.dart';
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
/// ground. A tap hides everything but the page, and shows it again (`RD-09`),
/// as in surah mode, and hides the shell's tab bar and mini player with it.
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
          PageReaderStatus.ready => _Reader(viewModel: _model),
        },
      ),
    ),
  );
}

class _Reader extends StatelessWidget {
  const _Reader({required this.viewModel});

  final PageReaderViewModel viewModel;

  @override
  Widget build(BuildContext context) {
    final chrome = !viewModel.distractionFree;
    final bar = viewModel.bar;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (chrome && bar != null)
          Padding(
            padding: ReaderScreenMetrics.barPadding,
            child: PositionBar(
              surahName: bar.surah,
              juz: bar.juz,
              hizb: bar.hizb,
            ),
          ),
        Expanded(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: viewModel.toggleInterface,
            child: PageDeck(viewModel: viewModel),
          ),
        ),
        if (chrome)
          Padding(
            padding: ReaderScreenMetrics.footerPadding,
            child: PageMark(page: viewModel.page),
          ),
      ],
    );
  }
}
