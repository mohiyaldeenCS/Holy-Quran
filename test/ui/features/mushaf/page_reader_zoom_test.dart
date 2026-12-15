import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/ui/core/pages/page_painter.dart';
import 'package:holyquran/ui/core/pages/zoomable_page.dart';
import 'package:holyquran/ui/features/mushaf/view_models/page_reader_view_model.dart';

import 'page_reader_fakes.dart';
import 'page_reader_rig.dart';
import 'page_reader_touch_rig.dart';

// Magnifying a page (`RD-07`): a pinch up to 4x and no further, a drag that
// moves the magnified page and does not turn it, and a turn that starts the
// next page again at 1x.
void main() {
  late FakeMushafPageRepository pack;
  late PageReaderViewModel model;
  late PageReaderTouch touch;

  Future<void> open(WidgetTester tester, {int page = 5}) async {
    pack = fakeWithAyat();
    model = PageReaderViewModel(pages: pack, page: page);
    addTearDown(model.dispose);
    touch = PageReaderTouch(model);
    await touch.pump(tester, pageReaderPhone);
  }

  Offset centre(WidgetTester tester) => tester.getCenter(pages.first);

  group('a pinch', () {
    testWidgets('magnifies the page as it is: twice as far apart, twice as '
        'big', (tester) async {
      await open(tester);
      final fitted = camera(tester).fitted;

      await pinch(tester, center: centre(tester), from: 100, to: 200);

      expect(camera(tester).zoom, closeTo(2, 1e-6));
      expect(camera(tester).fitted, fitted);
      expect(camera(tester).scale, closeTo(camera(tester).zoom * 1.019, 0.01));
      expect(tester.takeException(), isNull);
    });

    testWidgets('magnifies up to 4x and no further', (tester) async {
      await open(tester);

      await pinch(tester, center: centre(tester), from: 60, to: 360);

      expect(camera(tester).zoom, 4);
    });

    testWidgets('never reduces the page below 1x', (tester) async {
      await open(tester);

      await pinch(tester, center: centre(tester), from: 300, to: 100);

      expect(camera(tester).zoom, 1);
      expect(camera(tester).zoomed, isFalse);
    });

    testWidgets('is drawn through the canvas, not through a transform of an '
        'image of the page, so it stays sharp', (tester) async {
      await open(tester);

      await pinch(tester, center: centre(tester), from: 60, to: 360);

      expect(
        find.descendant(
          of: find.byType(ZoomablePage),
          matching: find.byType(Transform),
        ),
        findsNothing,
      );
      expect(
        find.descendant(
          of: find.byType(ZoomablePage),
          matching: find.byType(ImageFiltered),
        ),
        findsNothing,
      );
      final painter =
          tester.widget<CustomPaint>(pages.first).painter! as PagePainter;
      expect(painter.camera.scale, closeTo(painter.camera.zoom * 1.019, 0.01));
    });
  });

  group('while magnified', () {
    testWidgets('a horizontal drag moves the page and does not turn it', (
      tester,
    ) async {
      await open(tester);
      await pinch(tester, center: centre(tester), from: 100, to: 400);
      final before = camera(tester).offset;

      await tester.drag(pages.first, const Offset(100, 0));
      await tester.pumpAndSettle();

      expect(model.page, 5);
      expect(camera(tester).offset.dx, isNot(before.dx));
      expect(camera(tester).zoom, 4);
    });

    testWidgets('a fling across the page does not turn it either', (
      tester,
    ) async {
      await open(tester);
      await pinch(tester, center: centre(tester), from: 100, to: 400);

      await tester.fling(pages.first, const Offset(300, 0), 2000);
      await tester.pumpAndSettle();
      await tester.fling(pages.first, const Offset(-300, 0), 2000);
      await tester.pumpAndSettle();

      expect(model.page, 5);
    });

    testWidgets('a vertical drag moves it up and down, never past its '
        'edges', (tester) async {
      await open(tester);
      await pinch(tester, center: centre(tester), from: 100, to: 400);

      await tester.drag(pages.first, const Offset(0, 5000));
      await tester.pump();
      expect(camera(tester).offset.dy, 0);

      await tester.drag(pages.first, const Offset(0, -5000));
      await tester.pump();
      final c = camera(tester);
      expect(
        c.offset.dy + c.fitted.height * c.zoom,
        closeTo(c.viewport.height, 1e-6),
      );
    });

    testWidgets('and back at 1x swiping turns the page again', (tester) async {
      await open(tester);
      await pinch(tester, center: centre(tester), from: 400, to: 100);
      expect(camera(tester).zoomed, isFalse);

      await tester.fling(pages.first, const Offset(300, 0), 1000);
      await loaded(tester, model);

      expect(model.page, 6);
    });
  });

  group('at 1x', () {
    testWidgets('a drag that is fast enough to cross the slop in one event '
        'still turns the page, once after another', (tester) async {
      await open(tester);

      for (final page in [6, 7, 8]) {
        await tester.drag(pages.first, const Offset(300, 0));
        await loaded(tester, model);
        expect(model.page, page);
      }
    });
  });

  group('turning', () {
    testWidgets('to another page starts it at 1x, and turning back finds the '
        'first at 1x too', (tester) async {
      await open(tester);
      await pinch(tester, center: centre(tester), from: 100, to: 400);
      expect(camera(tester).zoom, 4);

      model.turnTo(6);
      await loaded(tester, model);
      expect(camera(tester).zoom, 1);

      model.turnTo(5);
      await loaded(tester, model);
      expect(camera(tester).zoom, 1);
      expect(find.byType(PageView), findsOneWidget);
    });

    testWidgets('lets the drag turn pages again at once', (tester) async {
      await open(tester);
      await pinch(tester, center: centre(tester), from: 100, to: 400);
      model.turnTo(6);
      await loaded(tester, model);

      await tester.fling(pages.first, const Offset(300, 0), 1000);
      await loaded(tester, model);

      expect(model.page, 7);
    });
  });
}
