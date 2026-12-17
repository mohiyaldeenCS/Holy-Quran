import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/ui/features/mushaf/view_models/page_reader_view_model.dart';
import 'package:holyquran/ui/features/mushaf/views/text_scale_fit.dart';

import '../../../../testing/fakes/fake_player_repository.dart';
import 'page_reader_rig.dart';
import 'page_reader_touch_rig.dart';
import 'recitation_fixture.dart';

// The window turns while the interface is hidden (D-299 (2)): the foot
// searches again for the new width, and no frame of that search shows it
// clipped, a selected ayah's toolbar cut (D-297 (2)).
void main() {
  late Directory root;
  late PagesRig rig;

  setUpAll(() async {
    root = await Directory.systemTemp.createTemp('page_reader_turn_hidden');
    rig = await PagesRig.load(root);
  });
  tearDownAll(() async {
    await rig.close();
    await root.delete(recursive: true);
  });

  Future<PageReaderViewModel> reader(
    WidgetTester tester,
    Size size, {
    double scale = 3,
  }) async {
    final player = FakePlayerRepository();
    final model = PageReaderViewModel(
      pages: fakeWithAyat(),
      index: rig.index,
      page: 5,
      player: player,
    );
    addTearDown(model.dispose);
    await PageReaderTouch(model).pump(tester, size, textScale: scale);
    player.reach(recitationPlan(), ayahSegment(1, 1));
    await tester.pumpAndSettle();
    return model;
  }

  void footWithinItsBox(WidgetTester tester, String reason) {
    final fit = tester.getRect(find.byType(TextScaleFit).last);
    final band = tester.getRect(find.byKey(const ValueKey('foot')));
    expect(band.top, greaterThanOrEqualTo(fit.top - 0.01), reason: reason);
    expect(band.bottom, lessThanOrEqualTo(fit.bottom + 0.01), reason: reason);
  }

  // 360x640 is the turn that clipped on main (223 px in 157 for six frames);
  // at 390x844 the band at the system factor happens to fit its budget.
  for (final (from, to) in const [
    (Size(360, 640), Size(640, 360)),
    (Size(390, 844), Size(844, 390)),
  ]) {
    final name = '${from.width.toInt()}x${from.height.toInt()}';
    final turned = '${to.width.toInt()}x${to.height.toInt()}';
    testWidgets('at $name, text scale 3, hidden with a selected ayah, a turn '
        'to $turned shows no frame with the foot clipped', (tester) async {
      final model = await reader(tester, from);
      model
        ..select(ayah(1))
        ..setDistractionFree(true);
      await tester.pumpAndSettle();
      expect(model.selectedAyah, ayah(1));
      footWithinItsBox(tester, 'before the turn');

      tester.view.physicalSize = to;
      var frames = 0;
      do {
        await tester.pump(const Duration(milliseconds: 16));
        expect(tester.takeException(), isNull);
        footWithinItsBox(tester, 'frame $frames');
        frames++;
      } while (tester.binding.hasScheduledFrame && frames < 100);
      expect(tester.binding.hasScheduledFrame, isFalse);
      expect(model.selectedAyah, ayah(1));
    });
  }

  ({double header, double foot, double bar, double mode}) heights(
    WidgetTester tester,
  ) {
    final fits = find.byType(TextScaleFit);
    double part(String key) => tester.getSize(find.byKey(ValueKey(key))).height;
    return (
      header: tester.getSize(fits.first).height,
      foot: tester.getSize(fits.last).height,
      bar: part('bar'),
      mode: part('mode'),
    );
  }

  // The header's parts keep the height they had when last shown while the
  // interface is hidden (RD-09); once it shows again after a turn, they and
  // the foot are what a fresh open in the new shape has.
  for (final scale in [1.0, 3.0]) {
    for (final (from, to) in const [
      (Size(390, 844), Size(844, 390)),
      (Size(844, 390), Size(390, 844)),
      (Size(360, 640), Size(640, 360)),
      (Size(640, 360), Size(360, 640)),
    ]) {
      final name = '${from.width.toInt()}x${from.height.toInt()}';
      final turned = '${to.width.toInt()}x${to.height.toInt()}';
      testWidgets('at text scale ${scale.toInt()}, a turn from $name to '
          '$turned while hidden: shown again, the header and the foot are '
          'those of a fresh open', (tester) async {
        final model = await reader(tester, from, scale: scale);
        model.setDistractionFree(true);
        await tester.pumpAndSettle();
        tester.view.physicalSize = to;
        await tester.pumpAndSettle();
        model.setDistractionFree(false);
        await tester.pumpAndSettle();
        final shown = heights(tester);
        await tester.pumpWidget(const SizedBox());

        await reader(tester, to, scale: scale);
        final fresh = heights(tester);
        expect(shown.header, closeTo(fresh.header, 1e-9));
        expect(shown.foot, closeTo(fresh.foot, 1e-9));
        expect(shown.bar, closeTo(fresh.bar, 1e-9));
        expect(shown.mode, closeTo(fresh.mode, 1e-9));
        expect(tester.takeException(), isNull);
      });
    }
  }
}
