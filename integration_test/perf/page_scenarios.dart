import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/ui/features/mushaf/view_models/page_reader_view_model.dart';

import '../../test/ui/features/mushaf/page_reader_rig.dart';
import 'frame_stats.dart';
import 'perf_result.dart';
import 'perf_run.dart';

/// The engine reports frame timings in batches, up to a second late.
const _timingsBatch = Duration(milliseconds: 1500);

/// Time a turn is given to end before the next begins: the snap of the page
/// view is shorter, so the frames of two turns are two bursts.
const _turnTime = Duration(milliseconds: 500);

/// The reader's deck of pages (`PageReaderScreen`): a swipe starts in its
/// middle, where the shown page is, not on a neighbour built beside it.
const _deck = ValueKey('deck');

/// The speed of the swipe, as the page reader's own tests fling.
const _swipeSpeed = 1000.0;

/// The pages the reader is turned from, which the run keeps away from the
/// first two, whose drawing has fewer lines.
const perfFirstTurnedPage = 100;

/// `NF-02`: the page reader on the synthetic pages pack turned [turns] pages
/// forward and as many back by swipes in a right-to-left reader's order (a
/// swipe from left to right shows the next page, as a book of right-to-left
/// script is turned), each given [_turnTime] to end.
///
/// The pack's drawings are four made-up shapes in turn, far fewer paths than a
/// real page holds: the figure says what the deck, the picture cache and the
/// decoding cost, not what the real pages cost. The real pack's figures on a
/// phone are a pending human check.
Future<PerfResult> pageTurn(
  WidgetTester tester,
  PagesRig rig, {
  int turns = 20,
  int startPage = perfFirstTurnedPage,
}) async {
  final live = isLiveBinding(tester);
  if (!live) {
    // A phone, as a device would give; a plain widget test has a tiny view.
    tester.view
      ..physicalSize = const Size(1080, 2400)
      ..devicePixelRatio = 3;
    addTearDown(tester.view.reset);
  }
  final size = tester.view.physicalSize / tester.view.devicePixelRatio;
  final repository = (await tester.runAsync(rig.repository))!;
  final model = PageReaderViewModel(
    pages: repository,
    index: rig.index,
    page: startPage,
  );
  await tester.pumpWidget(pageReaderApp(model, size: size));
  await loaded(tester, model);
  if (live) {
    await tester.runAsync(() => Future<void>.delayed(_timingsBatch));
  }
  final recorder = FrameRecorder(engineTimings: live)..start();
  var turned = 0;
  final policy = live ? _fullyLive(tester) : null;
  try {
    for (var turn = 0; turn < 2 * turns; turn++) {
      final forward = turn < turns;
      final expected = forward
          ? startPage + turn + 1
          : startPage + 2 * turns - turn - 1;
      // The next page lies to the left: forward is a drag to the right.
      await tester.fling(
        find.byKey(_deck),
        Offset((forward ? 1 : -1) * size.width * 0.75, 0),
        _swipeSpeed,
      );
      await _settle(tester, recorder, live: live);
      if (model.page == expected) turned++;
    }
  } finally {
    policy?.call();
  }
  await tester.runAsync(() => Future<void>.delayed(_timingsBatch));
  recorder.stop();
  final shown = model.page;
  await tester.pumpWidget(const SizedBox());
  model.dispose();
  final summary = summariseBursts(recorder.frames);
  return resultOf(
    tester,
    'page_turn',
    {
      ...summary,
      'turnedShare': turned / (2 * turns),
      'burstsOffTurns': ((summary['bursts'] ?? 0) - 2 * turns).abs(),
    },
    {
      'frameSource': recorder.source,
      'turns': 2 * turns,
      'startPage': startPage,
      'endPage': shown,
      'drawings': 'synthetic',
    },
  );
}

// By default the live binding draws only the frames a pump asks for, which
// would leave a turn's animation to a handful of them.
void Function() _fullyLive(WidgetTester tester) {
  final binding = tester.binding as LiveTestWidgetsFlutterBinding;
  final policy = binding.framePolicy;
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;
  return () => binding.framePolicy = policy;
}

Future<void> _settle(
  WidgetTester tester,
  FrameRecorder recorder, {
  required bool live,
}) async {
  if (live) {
    await tester.pump(_turnTime);
    return;
  }
  const frame = Duration(microseconds: 16667);
  final clock = Stopwatch()..start();
  for (var at = Duration.zero; at < _turnTime; at += frame) {
    final started = clock.elapsedMicroseconds;
    final cost = Stopwatch()..start();
    await tester.pump(frame);
    recorder.addPumped(started, cost.elapsed);
  }
}
