import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/domain/models/reading_theme.dart';
import 'package:holyquran/l10n/app_localizations.dart';
import 'package:holyquran/ui/core/metrics/reader_screen_metrics.dart';
import 'package:holyquran/ui/core/reader/page_mark.dart';
import 'package:holyquran/ui/core/theme/app_theme.dart';
import 'package:holyquran/ui/core/widgets/position_bar.dart';
import 'package:holyquran/ui/core/widgets/quran_font.dart';
import 'package:holyquran/ui/core/widgets/reader_player_bar.dart';
import 'package:holyquran/ui/features/mushaf/view_models/page_reader_view_model.dart';
import 'package:holyquran/ui/features/mushaf/views/page_reader_stage.dart';
import 'package:holyquran/ui/features/mushaf/views/text_scale_fit.dart';

import '../../../../testing/fakes/fake_player_repository.dart';
import '../../../../testing/open_files.dart';
import 'page_reader_rig.dart';
import 'page_reader_touch_rig.dart';
import 'recitation_fixture.dart';

// The page box keeps at least half of the height under the reader's header
// (D-293): when the foot band and the player bar at the system text scale
// would take more, their text scale is capped, never below 1, as the tab bar
// caps its labels. Nothing overflows at any text scale. The cap is the largest
// step of a fixed ladder at which they fit, found off screen (D-297): it
// depends on the inputs alone, not on the way there.
typedef Shot = ({double stage, double deck, double band, double header});

void main() {
  late Directory root;
  late PagesRig rig;

  setUpAll(() async {
    root = await Directory.systemTemp.createTemp('page_reader_scale_cap');
    rig = await PagesRig.load(root);
  });
  tearDownAll(() async {
    await rig.close();
    expectNoOpenFilesUnder(root);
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

  for (final size in [
    const Size(360, 640),
    const Size(640, 360),
    const Size(844, 390),
    const Size(915, 412),
  ]) {
    for (final scale in [1.0, 2.0, 3.0]) {
      for (final playing in [false, true]) {
        testWidgets('at ${size.width.toInt()}x${size.height.toInt()}, text '
            'scale ${scale.toInt()}, ${playing ? 'with' : 'without'} the '
            'player bar: nothing overflows, the page box keeps its half, and '
            'the band and the bar stay readable', (tester) async {
          final got = await open(tester, size, scale, playing: playing);

          final half = got.stage * ReaderScreenMetrics.pageBoxMinShare;
          final scales = [got.band, ?got.bar];
          for (final shown in scales) {
            expect(shown, greaterThanOrEqualTo(1));
            expect(shown, lessThanOrEqualTo(scale));
          }
          expect(
            got.box,
            greaterThanOrEqualTo(half - 0.5),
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

  // The ladder of D-297: 1, then steps of `scaleFitRung`, up to [system].
  List<double> ladder(double system) => [
    for (var i = 0; 1 + i * ReaderScreenMetrics.scaleFitRung < system; i++)
      1 + i * ReaderScreenMetrics.scaleFitRung,
    system,
  ];

  Widget keyboardAround(BuildContext context, Widget reader) => Padding(
    padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
    child: reader,
  );

  Finder deck() => find.byKey(const ValueKey('deck'));

  Shot shot(WidgetTester tester) => (
    stage: tester.getSize(find.byType(PageReaderStage)).height,
    deck: tester.getSize(deck()).height,
    band: scaleOf(tester, find.byKey(const ValueKey('foot'))),
    header: scaleOf(tester, find.byKey(const ValueKey('bar'))),
  );

  Future<List<Shot>> frames(WidgetTester tester) async {
    final shots = <Shot>[];
    for (var i = 0; i < 300; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      shots.add(shot(tester));
      if (!tester.binding.hasScheduledFrame) break;
    }
    return shots;
  }

  // The reader with a recitation playing, [keyboard] as a shell that makes
  // room for the keyboard.
  Future<({PageReaderViewModel model, FakePlayerRepository player})> reader(
    WidgetTester tester,
    Size size,
    double textScale, {
    bool playing = true,
    bool playFirst = false,
    bool keyboard = false,
  }) async {
    final player = FakePlayerRepository();
    final model = PageReaderViewModel(
      pages: fakeWithAyat(),
      index: rig.index,
      page: 5,
      player: player,
    );
    addTearDown(model.dispose);
    if (playing && playFirst) player.reach(recitationPlan(), ayahSegment(1, 1));
    final touch = PageReaderTouch(
      model,
      around: keyboard ? keyboardAround : null,
    );
    await touch.pump(tester, size, textScale: textScale);
    if (playing && !playFirst) {
      player.reach(recitationPlan(), ayahSegment(1, 1));
      await tester.pumpAndSettle();
    }
    expect(tester.takeException(), isNull);
    return (model: model, player: player);
  }

  // The band alone, in a box of [height], at the system text scale [system]:
  // it keeps [system] exactly when it fits there.
  Future<double> bandAlone(
    WidgetTester tester,
    double height,
    double system,
  ) async {
    final player = FakePlayerRepository();
    final model = PageReaderViewModel(
      pages: fakeWithAyat(),
      index: rig.index,
      page: 5,
      player: player,
    );
    addTearDown(model.dispose);
    tester.view
      ..physicalSize = Size(360, height)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(ReadingTheme.paper),
        locale: const Locale('ar'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        builder: (context, child) => QuranFontScope(
          font: QuranFont.app,
          child: MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(system)),
            child: child!,
          ),
        ),
        home: Align(
          alignment: Alignment.topCenter,
          child: SizedBox(
            height: height,
            child: ListenableBuilder(
              listenable: model,
              builder: (context, _) => PageReaderStage(viewModel: model),
            ),
          ),
        ),
      ),
    );
    unawaited(model.open());
    await loaded(tester, model);
    player.reach(recitationPlan(), ayahSegment(1, 1));
    await tester.pumpAndSettle();
    final factor = scaleOf(tester, find.byType(PageMark));
    await tester.pumpWidget(const SizedBox());
    return factor;
  }

  for (final scale in [2.0, 3.0]) {
    testWidgets('at 360x640, text scale ${scale.toInt()}, with a recitation, '
        'the band and the header settle on the largest fitting step of the '
        'ladder, whichever way they got there', (tester) async {
      const size = Size(360, 640);
      await reader(tester, size, scale);
      final after = shot(tester);
      await tester.pumpWidget(const SizedBox());
      await reader(tester, size, scale, playFirst: true);
      final before = shot(tester);
      expect(before.band, closeTo(after.band, 1e-9));
      expect(before.header, closeTo(after.header, 1e-9));
      expect(before.stage, closeTo(after.stage, 1e-9));
      await tester.pumpWidget(const SizedBox());

      // The header's room depends on the foot's alone (D-299): the largest
      // step that is kept when the system asks for it is the cap.
      double? header;
      for (final step in ladder(scale).reversed) {
        await reader(tester, size, step);
        final kept = scaleOf(tester, find.byType(PositionBar));
        await tester.pumpWidget(const SizedBox());
        if ((kept - step).abs() < 1e-9) {
          header = step;
          break;
        }
      }
      expect(after.header, closeTo(header!, 1e-9));

      double? band;
      for (final step in ladder(scale).reversed) {
        final kept = await bandAlone(tester, after.stage, step);
        if ((kept - step).abs() < 1e-9) {
          band = step;
          break;
        }
      }
      expect(after.band, closeTo(band!, 1e-9));
    });
  }

  for (final inset in [250.0, 450.0]) {
    testWidgets(
      'at 390x844, text scale 2, a keyboard of ${inset.toInt()} that takes room and gives '
      'it back brings the band and the header back to their factors, with the '
      'page box at its half in every frame and every factor shown either the '
      'old or the new one',
      (tester) async {
        await reader(tester, const Size(390, 844), 2, keyboard: true);
        final open = shot(tester);

        tester.view.viewInsets = FakeViewPadding(bottom: inset);
        final shrinking = await frames(tester);
        final shut = shot(tester);
        expect(
          [shut.band, shut.header],
          isNot([open.band, open.header]),
          reason: 'the keyboard must change a factor for this to mean anything',
        );

        tester.view.viewInsets = FakeViewPadding.zero;
        final growing = await frames(tester);
        final back = shot(tester);

        expect(back.band, closeTo(open.band, 1e-9));
        expect(back.header, closeTo(open.header, 1e-9));
        for (final (shots, old, now) in [
          (shrinking, open, shut),
          (growing, shut, open),
        ]) {
          for (final frame in shots) {
            expect(
              frame.band,
              anyOf(closeTo(old.band, 1e-9), closeTo(now.band, 1e-9)),
            );
            expect(
              frame.header,
              anyOf(closeTo(old.header, 1e-9), closeTo(now.header, 1e-9)),
            );
            // Above its floor of 1 the band is held to the page's half (D-295).
            if (frame.band > 1) {
              expect(
                frame.deck,
                greaterThanOrEqualTo(frame.stage / 2 - 0.5),
                reason: '$frame, old $old, new $now',
              );
            }
          }
        }
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('toggling distraction-free changes no factor, and a height that '
      'changes meanwhile is dealt with when the interface comes back', (
    tester,
  ) async {
    final shell = await reader(tester, const Size(390, 844), 2, keyboard: true);
    final open = shot(tester);

    shell.model.setDistractionFree(true);
    await tester.pumpAndSettle();
    var held = shot(tester);
    expect(held.band, open.band);
    expect(held.header, open.header);

    tester.view.viewInsets = const FakeViewPadding(bottom: 330);
    await tester.pumpAndSettle();
    held = shot(tester);
    expect(held.band, open.band);
    expect(held.header, open.header);

    shell.model.setDistractionFree(false);
    await tester.pumpAndSettle();
    final shut = shot(tester);

    tester.view.viewInsets = FakeViewPadding.zero;
    await tester.pumpAndSettle();
    final back = shot(tester);
    expect(back.band, closeTo(open.band, 1e-9));
    expect(back.header, closeTo(open.header, 1e-9));
    expect(shut.band, lessThanOrEqualTo(open.band));

    shell.model.setDistractionFree(true);
    await tester.pumpAndSettle();
    shell.model.setDistractionFree(false);
    await tester.pumpAndSettle();
    final again = shot(tester);
    expect(again.band, back.band);
    expect(again.header, back.header);
    expect(tester.takeException(), isNull);
  });

  // What the two fits hold is whole: the foot and the header's parts lie
  // within the boxes of their fits, so that nothing is clipped.
  void keepsWithinItsBox(
    WidgetTester tester,
    String reason, {
    bool header = true,
  }) {
    final fits = find.byType(TextScaleFit);
    final headerBox = tester.getRect(fits.first);
    final foot = tester.getRect(fits.last);
    final band = tester.getRect(find.byKey(const ValueKey('foot')));
    expect(band.top, greaterThanOrEqualTo(foot.top - 0.01), reason: reason);
    expect(band.bottom, lessThanOrEqualTo(foot.bottom + 0.01), reason: reason);
    for (final key in header ? const ['bar', 'mode'] : const <String>[]) {
      final part = find.byKey(ValueKey(key));
      if (part.evaluate().isEmpty) continue;
      final rect = tester.getRect(part);
      expect(
        rect.bottom,
        lessThanOrEqualTo(headerBox.bottom + 0.01),
        reason: key,
      );
    }
  }

  // The inputs change while the interface is hidden, and what the band and
  // the header end at, once it is back, is what a fresh open's are.
  Future<void> turnsWhileHidden(
    WidgetTester tester, {
    required Size from,
    required Size to,
    required Future<void> Function(PageReaderViewModel, FakePlayerRepository)
    change,
  }) async {
    final shell = await reader(tester, from, 3, playing: false);
    shell.model.setDistractionFree(true);
    await tester.pumpAndSettle();
    await change(shell.model, shell.player);
    await tester.pumpAndSettle();
    keepsWithinItsBox(tester, 'hidden', header: false);

    shell.model.setDistractionFree(false);
    await tester.pumpAndSettle();
    keepsWithinItsBox(tester, 'shown again');
    final shown = shot(tester);
    await tester.pumpWidget(const SizedBox());

    final fresh = await reader(tester, to, 3);
    final open = shot(tester);
    expect(shown.band, closeTo(open.band, 1e-9));
    expect(shown.header, closeTo(open.header, 1e-9));
    expect(shown.deck, closeTo(open.deck, 1e-9));
    expect(fresh.model.status, PageReaderStatus.ready);
    expect(tester.takeException(), isNull);
  }

  testWidgets('turning the window while the interface is hidden searches as '
      'it does shown: the band, the header when it comes back and the page '
      'box are those of a fresh open, and nothing is clipped', (tester) async {
    await turnsWhileHidden(
      tester,
      from: const Size(390, 844),
      to: const Size(844, 390),
      change: (model, player) async {
        player.reach(recitationPlan(), ayahSegment(1, 1));
        tester.view.physicalSize = const Size(844, 390);
      },
    );
  });

  testWidgets('a recitation that starts while the interface is hidden '
      'searches as it does shown: the band, the header when it comes back and '
      'the page box are those of a fresh open, and nothing is clipped', (
    tester,
  ) async {
    await turnsWhileHidden(
      tester,
      from: const Size(390, 844),
      to: const Size(390, 844),
      change: (model, player) async =>
          player.reach(recitationPlan(), ayahSegment(1, 1)),
    );
  });

  testWidgets('a height that climbs over ten frames ends at the cap a single '
      'jump ends at', (tester) async {
    const low = Size(390, 600);
    const high = Size(390, 844);
    await reader(tester, low, 2);
    final start = shot(tester);
    for (var i = 1; i <= 10; i++) {
      tester.view.physicalSize = Size(390, 600 + (844 - 600) * i / 10);
      await tester.pump(const Duration(milliseconds: 16));
    }
    await tester.pumpAndSettle();
    final climbed = shot(tester);
    await tester.pumpWidget(const SizedBox());

    await reader(tester, low, 2);
    tester.view.physicalSize = high;
    await tester.pumpAndSettle();
    final jumped = shot(tester);
    await tester.pumpWidget(const SizedBox());

    await reader(tester, high, 2);
    final fresh = shot(tester);

    expect(climbed.band, closeTo(jumped.band, 1e-9));
    expect(climbed.header, closeTo(jumped.header, 1e-9));
    expect(climbed.band, closeTo(fresh.band, 1e-9));
    expect(climbed.header, closeTo(fresh.header, 1e-9));
    expect(start.band, lessThanOrEqualTo(climbed.band));
  });

  testWidgets('the copy that is measured off screen is invisible to finders '
      'and to semantics', (tester) async {
    final handle = tester.ensureSemantics();
    await reader(tester, const Size(390, 844), 3);
    final digits = tester
        .widget<Text>(
          find.descendant(
            of: find.byType(PageMark),
            matching: find.byType(Text),
          ),
        )
        .data!;
    final label = lookupAppLocalizations(const Locale('ar')).pageLabel(digits);

    final before = find.bySemanticsLabel(label).evaluate().length;
    expect(before, greaterThan(0));
    tester.view.physicalSize = const Size(390, 560);
    var copies = 0;
    for (var i = 0; i < 100 && tester.binding.hasScheduledFrame; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      final both = find.byType(PageMark, skipOffstage: false).evaluate().length;
      if (both < 2) continue;
      copies++;
      expect(find.byType(PageMark), findsOneWidget);
      expect(find.text(digits), findsOneWidget);
      expect(find.text(digits, skipOffstage: false), findsNWidgets(2));
      expect(find.bySemanticsLabel(label), findsNWidgets(before));
    }
    expect(copies, greaterThan(0), reason: 'a search must have run');
    await tester.pumpAndSettle();
    expect(find.byType(PageMark, skipOffstage: false), findsOneWidget);
    handle.dispose();
  });
}
