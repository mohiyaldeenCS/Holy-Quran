import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/ui/core/widgets/position_bar.dart';
import 'package:holyquran/ui/features/mushaf/view_models/page_reader_view_model.dart';

import 'page_reader_rig.dart';
import 'page_reader_touch_rig.dart';

// The page in portrait and in landscape (`RD-10`, Phase 1: one page at a
// time): contained in a box taller than wide; in one wider than tall, filling
// its width and scrolled up and down, which keeps the 15 lines as large as in
// portrait. The position bar and the page number, hidden, keep their places.
void main() {
  const landscape = Size(844, 390);

  late Directory root;
  late PagesRig rig;
  late PageReaderViewModel model;
  late PageReaderTouch touch;

  setUpAll(() async {
    root = await Directory.systemTemp.createTemp('page_reader_orientation');
    rig = await PagesRig.load(root);
  });
  tearDownAll(() async {
    await rig.close();
    await root.delete(recursive: true);
  });

  Future<void> open(WidgetTester tester, Size size, {int page = 5}) async {
    model = PageReaderViewModel(
      pages: fakeWithAyat(),
      index: rig.index,
      page: page,
    );
    addTearDown(model.dispose);
    touch = PageReaderTouch(model);
    await touch.pump(tester, size);
  }

  group('in landscape', () {
    testWidgets('the page fills the width and reaches below the box', (
      tester,
    ) async {
      await open(tester, landscape);

      final c = camera(tester);
      final slot = tester.getRect(pages.first);
      expect(c.fitted.width, slot.width);
      expect(c.fitted.height, greaterThan(slot.height));
      expect(
        c.fitted.width / c.fitted.height,
        closeTo(382.677 / 547.086, 1e-3),
      );
      expect(c.offset, Offset.zero);
      expect(tester.takeException(), isNull);
    });

    testWidgets('its lines are as large as in portrait or larger', (
      tester,
    ) async {
      await open(tester, pageReaderPhone);
      final portrait = camera(tester).scale;
      await tester.pumpWidget(const SizedBox());
      await open(tester, landscape);

      expect(camera(tester).scale, greaterThanOrEqualTo(portrait));
    });

    testWidgets('a vertical drag scrolls it, to either end and no further, '
        'and the page stays', (tester) async {
      await open(tester, landscape);
      final slot = tester.getRect(pages.first);

      await dragInSteps(tester, pages.first, const Offset(0, -150));
      expect(camera(tester).offset.dy, lessThan(-50));
      expect(camera(tester).offset.dy, greaterThanOrEqualTo(-150));
      expect(camera(tester).offset.dx, 0);

      await dragInSteps(tester, pages.first, const Offset(0, -2000));
      final c = camera(tester);
      expect(c.offset.dy, closeTo(slot.height - c.fitted.height, 1e-6));

      await dragInSteps(tester, pages.first, const Offset(0, 2000));
      expect(camera(tester).offset.dy, 0);
      expect(model.page, 5);
    });

    testWidgets('a horizontal swipe turns the page, as in portrait', (
      tester,
    ) async {
      await open(tester, landscape);

      await tester.fling(pages.first, const Offset(400, 0), 1000);
      await loaded(tester, model);

      expect(model.page, 6);
    });

    testWidgets('can be magnified, and the page is then moved by the drag', (
      tester,
    ) async {
      await open(tester, landscape);

      await pinch(
        tester,
        center: tester.getCenter(pages.first),
        from: 100,
        to: 400,
      );

      expect(camera(tester).zoom, 4);
      await tester.fling(pages.first, const Offset(400, 0), 1000);
      await tester.pumpAndSettle();
      expect(model.page, 5);
    });
  });

  testWidgets('turning the device starts the page again at 1x, fitted for '
      'the other orientation', (tester) async {
    await open(tester, pageReaderPhone);
    await pinch(
      tester,
      center: tester.getCenter(pages.first),
      from: 100,
      to: 300,
    );
    expect(camera(tester).zoomed, isTrue);

    tester.view.physicalSize = landscape;
    await tester.pumpAndSettle();

    expect(camera(tester).zoom, 1);
    expect(camera(tester).fitted.width, landscape.width);

    // Magnified again, the deck leaves turning to the page's own drag.
    tester.view.physicalSize = pageReaderPhone;
    await tester.pumpAndSettle();
    await tester.fling(pages.first, const Offset(300, 0), 1000);
    await loaded(tester, model);
    expect(model.page, 6);
  });

  testWidgets('a box that only changes in height, as when the shell\'s tab '
      'bar hides, keeps the magnification', (tester) async {
    await open(tester, pageReaderPhone);
    await pinch(
      tester,
      center: tester.getCenter(pages.first),
      from: 100,
      to: 300,
    );
    final zoom = camera(tester).zoom;

    tester.view.physicalSize = const Size(390, 900);
    await tester.pumpAndSettle();

    expect(camera(tester).zoom, zoom);
    expect(model.page, 5);
  });

  for (final (name, size) in [
    ('portrait', pageReaderPhone),
    ('landscape', landscape),
  ]) {
    testWidgets('hiding the position bar and the page number does not move '
        'the page, in $name', (tester) async {
      await open(tester, size);
      final before = (tester.getRect(pages.first), camera(tester).offset);
      expect(find.byType(PositionBar), findsOneWidget);

      model.setDistractionFree(true);
      await tester.pumpAndSettle();
      expect(find.byType(PositionBar), findsNothing);
      expect(tester.getRect(pages.first), before.$1);
      expect(camera(tester).offset, before.$2);

      model.setDistractionFree(false);
      await tester.pumpAndSettle();
      expect(find.byType(PositionBar), findsOneWidget);
      expect(tester.getRect(pages.first), before.$1);
      expect(camera(tester).offset, before.$2);
    });
  }
}
