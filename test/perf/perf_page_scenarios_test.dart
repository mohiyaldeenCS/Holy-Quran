import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../integration_test/perf/page_scenarios.dart' as scenarios;
import '../../testing/open_files.dart';
import '../ui/features/mushaf/page_reader_rig.dart';

// The page-turn scenario of the harness on the synthetic pages pack, so that
// it keeps working with the app between runs on a device. Its numbers say
// nothing: a debug build on a computer, with frames that are never drawn.
void main() {
  late Directory root;
  late PagesRig rig;

  setUpAll(() async {
    root = await Directory.systemTemp.createTemp('perf_page_turn');
    rig = await PagesRig.load(root);
  });
  tearDownAll(() async {
    await rig.close();
    expectNoOpenFilesUnder(root);
    await root.delete(recursive: true);
  });

  testWidgets('every swipe turns the page it asks for, forward then back', (
    tester,
  ) async {
    final result = await scenarios.pageTurn(tester, rig, turns: 3);

    expect(result.scenario, 'page_turn');
    expect(result.metrics['turnedShare'], 1);
    expect(result.metrics['burstsOffTurns'], isNotNull);
    expect(result.details['turns'], 6);
    expect(result.details['startPage'], scenarios.perfFirstTurnedPage);
    expect(
      result.details['endPage'],
      scenarios.perfFirstTurnedPage,
      reason: 'as many turns back as forward',
    );
    expect(result.details['frameSource'], 'pump-wall-clock');
    expect(result.metrics['frames'], greaterThan(60));
    expect(result.metrics['framesPerSecond'], greaterThan(0));
    expect(result.metrics['p99FrameMs'], greaterThan(0));
    expect(result.comparable, isFalse, reason: 'a debug build');
  });

  testWidgets('a swipe that does not turn the page is counted as such', (
    tester,
  ) async {
    // Starting on the last page, the first swipe forward has nowhere to go.
    final result = await scenarios.pageTurn(
      tester,
      rig,
      turns: 2,
      startPage: 604,
    );

    expect(result.metrics['turnedShare'], lessThan(1));
  });
}
