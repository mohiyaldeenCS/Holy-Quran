import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/ui/core/metrics/reader_screen_metrics.dart';
import 'package:holyquran/ui/core/reader/page_mark.dart';
import 'package:holyquran/ui/core/widgets/position_bar.dart';
import 'package:holyquran/ui/core/widgets/reader_player_bar.dart';
import 'package:holyquran/ui/features/mushaf/view_models/page_reader_view_model.dart';
import 'package:holyquran/ui/features/mushaf/views/page_reader_stage.dart';

import '../../../../testing/fakes/fake_player_repository.dart';
import 'page_reader_rig.dart';
import 'page_reader_touch_rig.dart';
import 'recitation_fixture.dart';

// The page box keeps at least half of the height under the reader's header
// (D-293): when the foot band and the player bar at the system text scale
// would take more, their text scale is capped, never below 1, as the tab bar
// caps its labels. Nothing overflows at any text scale.
void main() {
  late Directory root;
  late PagesRig rig;

  setUpAll(() async {
    root = await Directory.systemTemp.createTemp('page_reader_scale_cap');
    rig = await PagesRig.load(root);
  });
  tearDownAll(() async {
    await rig.close();
    await root.delete(recursive: true);
  });

  double scaleOf(WidgetTester tester, Finder of) =>
      MediaQuery.textScalerOf(tester.element(of)).scale(1);

  Future<({double stage, double box, double band, double? bar})> open(
    WidgetTester tester,
    Size size,
    double textScale, {
    required bool playing,
  }) async {
    final player = FakePlayerRepository();
    final model = PageReaderViewModel(
      pages: fakeWithAyat(),
      index: rig.index,
      page: 5,
      player: player,
    );
    addTearDown(model.dispose);
    final touch = PageReaderTouch(model);
    await touch.pump(tester, size, textScale: textScale);
    if (playing) {
      player.reach(recitationPlan(), ayahSegment(1, 1));
      await tester.pumpAndSettle();
    }
    expect(tester.takeException(), isNull);
    return (
      stage: tester.getSize(find.byType(PageReaderStage)).height,
      box: tester.getSize(find.byKey(const ValueKey('deck'))).height,
      band: scaleOf(tester, find.byType(PageMark)),
      bar: playing ? scaleOf(tester, find.byType(ReaderPlayerBar)) : null,
    );
  }

  for (final size in [const Size(360, 640), const Size(640, 360)]) {
    for (final scale in [1.0, 2.0, 3.0]) {
      for (final playing in [false, true]) {
        testWidgets('at ${size.width.toInt()}x${size.height.toInt()}, text '
            'scale ${scale.toInt()}, ${playing ? 'with' : 'without'} the '
            'player bar: nothing overflows, the page box keeps its half '
            'unless the band is already at scale 1, and the band and the bar '
            'stay readable', (tester) async {
          final got = await open(tester, size, scale, playing: playing);

          final half = got.stage * ReaderScreenMetrics.pageBoxMinShare;
          final scales = [got.band, ?got.bar];
          for (final shown in scales) {
            expect(shown, greaterThanOrEqualTo(1));
            expect(shown, lessThanOrEqualTo(scale));
          }
          expect(
            got.box >= half - 0.5 || scales.every((shown) => shown == 1),
            isTrue,
            reason: 'box ${got.box} of ${got.stage}, scales $scales',
          );
          expect(got.box, greaterThan(0));
        });
      }
    }
  }

  testWidgets('a text scale that fits is not capped', (tester) async {
    final got = await open(tester, const Size(390, 844), 1, playing: true);

    expect(got.band, 1);
    expect(got.bar, 1);
    expect(got.box, greaterThanOrEqualTo(got.stage / 2));
  });

  testWidgets('a text scale that does not fit is capped, to a factor that '
      'is still above 1 where one fits', (tester) async {
    final got = await open(tester, const Size(390, 844), 3, playing: true);

    expect(got.band, lessThan(3));
    expect(got.band, greaterThanOrEqualTo(1));
    expect(got.box, greaterThanOrEqualTo(got.stage / 2 - 0.5));
  });

  testWidgets('the header is left as it is where it leaves the page room, and '
      'held to half the column where it would not', (tester) async {
    final model = PageReaderViewModel(
      pages: fakeWithAyat(),
      index: rig.index,
      page: 5,
    );
    addTearDown(model.dispose);
    final touch = PageReaderTouch(model);
    await touch.pump(tester, const Size(390, 844), textScale: 2);
    expect(scaleOf(tester, find.byType(PositionBar)), 2);
    await tester.pumpWidget(const SizedBox());

    final other = PageReaderViewModel(
      pages: fakeWithAyat(),
      index: rig.index,
      page: 5,
    );
    addTearDown(other.dispose);
    final crowded = PageReaderTouch(other);
    await crowded.pump(tester, const Size(360, 640), textScale: 3);
    expect(scaleOf(tester, find.byType(PositionBar)), lessThan(3));
    expect(scaleOf(tester, find.byType(PositionBar)), greaterThanOrEqualTo(1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('the cap is found again when the window turns', (tester) async {
    final player = FakePlayerRepository();
    final model = PageReaderViewModel(
      pages: fakeWithAyat(),
      index: rig.index,
      page: 5,
      player: player,
    );
    addTearDown(model.dispose);
    final touch = PageReaderTouch(model);
    await touch.pump(tester, const Size(390, 844), textScale: 2);
    player.reach(recitationPlan(), ayahSegment(1, 1));
    await tester.pumpAndSettle();
    final portrait = scaleOf(tester, find.byType(PageMark));

    tester.view.physicalSize = const Size(844, 390);
    await tester.pumpAndSettle();
    final landscape = scaleOf(tester, find.byType(PageMark));

    tester.view.physicalSize = const Size(390, 844);
    await tester.pumpAndSettle();
    expect(scaleOf(tester, find.byType(PageMark)), portrait);
    expect(landscape, lessThanOrEqualTo(portrait));
    expect(tester.takeException(), isNull);
  });
}
