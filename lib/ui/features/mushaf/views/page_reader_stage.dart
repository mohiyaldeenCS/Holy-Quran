import 'package:flutter/widgets.dart';
import 'package:holyquran/ui/core/metrics/reader_screen_metrics.dart';
import 'package:holyquran/ui/features/mushaf/view_models/page_reader_view_model.dart';
import 'package:holyquran/ui/features/mushaf/views/page_deck.dart';
import 'package:holyquran/ui/features/mushaf/views/page_reader_foot.dart';
import 'package:holyquran/ui/features/mushaf/views/recitation_player_bar.dart';
import 'package:holyquran/ui/features/mushaf/views/text_scale_fit.dart';

/// What lies under the page reader's header: the page, then its foot band and
/// the player bar (D-292, D-290). The page box keeps at least half of this
/// height: the foot band and the player bar are held to the rest by capping
/// their text scale (D-293, [TextScaleFit]). In a [shortWindow] (D-295) the
/// player bar stands in the foot band instead of under it.
class PageReaderStage extends StatelessWidget {
  const PageReaderStage({
    required this.viewModel,
    this.shortWindow = false,
    super.key,
  });

  final PageReaderViewModel viewModel;
  final bool shortWindow;

  Widget _bar() => Padding(
    padding: ReaderScreenMetrics.playerBarPadding,
    child: RecitationPlayerBar(
      follow: viewModel.follow,
      surah: viewModel.playerSurahName!,
    ),
  );

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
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
        TextScaleFit(
          maxHeight: constraints.maxHeight,
          budget:
              constraints.maxHeight * (1 - ReaderScreenMetrics.pageBoxMinShare),
          basis: viewModel.hasPlayerBar,
          hold: viewModel.distractionFree,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // One thing at a time in a band that never changes its height,
              // so that nothing floats over the page or moves it (D-292).
              PageReaderFoot(
                viewModel: viewModel,
                player: shortWindow && viewModel.hasPlayerBar ? _bar() : null,
              ),
              if (!shortWindow && viewModel.hasPlayerBar)
                // Hidden, it keeps its place, laid out and not read, so that
                // the page does not move when it shows (D-290).
                Visibility(
                  key: const ValueKey('player'),
                  visible: viewModel.showPlayerBar,
                  maintainSize: true,
                  maintainAnimation: true,
                  maintainState: true,
                  child: _bar(),
                ),
            ],
          ),
        ),
      ],
    ),
  );
}
