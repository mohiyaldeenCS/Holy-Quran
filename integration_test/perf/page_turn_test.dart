// WARNING: a run on a phone uses the app's real id, com.example.holyquran, and
// writes a synthetic pages pack to the app's temporary folder. `flutter drive`
// also uninstalls an installed build signed with another key, which erases
// everything that build holds. Use a phone with no build of the app that holds
// anything to keep (README, "On a reference device").

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider/path_provider.dart';

import '../../test/ui/features/mushaf/page_reader_rig.dart';
import 'page_scenarios.dart' as scenarios;
import 'perf_binding.dart';
import 'perf_result.dart';
import 'perf_run.dart';

// NF-02. The page reader over the synthetic pages pack of the page-reader
// tests, turned forward and back by swipes, three runs in one process as the
// scroll is. The reader is opened on its own screen, not through the app's
// start-up: the pages pack of the app is not part of it yet.
void main() {
  initPerfBinding();

  testWidgets('NF-02 page turning by swipe, forward and back', (tester) async {
    final folder = (await tester.runAsync(getTemporaryDirectory))!;
    final root = (await tester.runAsync(
      () => Directory(folder.path).createTemp('perf_pages'),
    ))!;
    final rig = (await tester.runAsync(() => PagesRig.load(root)))!;
    addTearDown(() async {
      await rig.close();
      await root.delete(recursive: true);
    });
    final results = <PerfResult>[];
    try {
      for (var run = 0; run < 3; run++) {
        results.add(await scenarios.pageTurn(tester, rig));
      }
    } catch (error) {
      publish(
        resultOf(tester, 'page_turn', const {}, {
          'failed': true,
          'reason': '$error'.length > 300
              ? '$error'.substring(0, 300)
              : '$error',
        }),
      );
      rethrow;
    }
    // The framework holds an error raised during a frame and fails the test
    // only after the body returns, when the results would already be good.
    final Object? held = tester.takeException();
    if (held != null) Error.throwWithStackTrace(held, StackTrace.current);
    results.forEach(publish);
  }, timeout: const Timeout(Duration(minutes: 15)));
}
