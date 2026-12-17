import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/domain/models/ayah_span.dart';
import 'package:holyquran/ui/core/pages/page_highlight_painter.dart';
import 'package:holyquran/ui/core/pages/page_painter.dart';
import 'package:holyquran/ui/core/pages/zoomable_page.dart';
import 'package:holyquran/ui/core/theme/theme_context.dart';
import 'package:holyquran/ui/core/widgets/ayah_toolbar.dart';
import 'package:holyquran/ui/core/widgets/position_bar.dart';
import 'package:holyquran/ui/features/mushaf/view_models/page_reader_view_model.dart';
import 'package:holyquran/utils/result.dart';

import '../../../../testing/open_files.dart';
import 'page_reader_fakes.dart';
import 'page_reader_rig.dart';
import 'page_reader_touch_rig.dart';

// A tap on a page of the page reader (D-262): on an ayah's rectangles it
// selects the ayah and shows its toolbar, as in surah mode, anywhere else it
// shows or hides the interface. The selection is drawn from the span behind
// the page, at every magnification, and ends with the next tap.
void main() {
  late Directory root;
  late PagesRig rig;
  late PageReaderViewModel model;
  late PageReaderTouch touch;

  setUpAll(() async {
    root = await Directory.systemTemp.createTemp('page_reader_ayah');
    rig = await PagesRig.load(root);
  });
  tearDownAll(() async {
    await rig.close();
    expectNoOpenFilesUnder(root);
    await root.delete(recursive: true);
  });

  Future<void> open(
    WidgetTester tester, {
    FakeMushafPageRepository? pack,
    Size size = pageReaderPhone,
  }) async {
    model = PageReaderViewModel(
      pages: pack ?? fakeWithAyat(),
      index: rig.index,
      page: 5,
    );
    addTearDown(model.dispose);
    touch = PageReaderTouch(model);
    await touch.pump(tester, size);
  }

  // The sheets of these tests are routes of their own over the reader, which
  // is then off stage.
  Finder selection() => find.byWidgetPredicate(
    (widget) => widget is CustomPaint && widget.painter is PageSelectionPainter,
    skipOffstage: false,
  );

  Finder toolbar() => find.byType(AyahToolbar);

  PageSelectionPainter painter(WidgetTester tester) =>
      tester.widget<CustomPaint>(selection()).painter! as PageSelectionPainter;

  // What the rectangle of [box] is on screen at 1x, worked out from the box.
  Rect rectOnScreen(WidgetTester tester, PageBox box) {
    final slot = tester.getRect(pages.first);
    return Rect.fromPoints(
      pointOfUnits(tester, box.left, box.top) - slot.topLeft,
      pointOfUnits(tester, box.right, box.bottom) - slot.topLeft,
    );
  }

  group('a tap on an ayah', () {
    testWidgets('selects it and shows its toolbar', (tester) async {
      await open(tester);
      expect(toolbar(), findsNothing);

      await tester.tapAt(middleOf(tester, firstAyahBox));
      await tester.pumpAndSettle();

      expect(model.selectedAyah, ayah(1));
      expect(toolbar(), findsOneWidget);
      expect(touch.opened, isEmpty);
    });

    testWidgets('on a line of an ayah of two lines is that ayah\'s, on '
        'either line', (tester) async {
      await open(tester);

      await tester.tapAt(middleOf(tester, secondAyahBoxes.last));
      await tester.pumpAndSettle();

      expect(model.selectedAyah, ayah(2));
    });

    testWidgets('does not toggle the interface', (tester) async {
      await open(tester);

      await tester.tapAt(middleOf(tester, firstAyahBox));
      await tester.pumpAndSettle();

      expect(model.distractionFree, isFalse);
      expect(find.byType(PositionBar, skipOffstage: false), findsOneWidget);
    });

    testWidgets('on the edge: its first unit is in, the one after its last '
        'is out', (tester) async {
      await open(tester);
      const box = firstAyahBox;

      await tester.tapAt(pointOfUnits(tester, box.right - 1, 485000));
      await tester.pumpAndSettle();
      expect(model.selectedAyah, ayah(1));

      model.clearSelection();
      await tester.pumpAndSettle();
      await tester.tapAt(pointOfUnits(tester, box.right + 2000, 485000));
      await tester.pumpAndSettle();
      expect(model.selectedAyah, isNull);
      expect(model.distractionFree, isTrue);
    });
  });

  group('a tap outside every ayah', () {
    testWidgets('on the page, off the spans, hides everything but the page, '
        'and a second shows it again', (tester) async {
      await open(tester);
      final off = pointOfUnits(tester, 200000, 300000);

      await tester.tapAt(off);
      await tester.pumpAndSettle();
      expect(model.distractionFree, isTrue);
      expect(find.byType(PositionBar), findsNothing);
      expect(touch.opened, isEmpty);
      expect(model.selectedAyah, isNull);

      await tester.tapAt(off);
      await tester.pumpAndSettle();
      expect(model.distractionFree, isFalse);
      expect(find.byType(PositionBar), findsOneWidget);
    });

    testWidgets('beside the page does the same', (tester) async {
      await open(tester);

      await tester.tapAt(
        Offset(
          tester.getCenter(pages.first).dx,
          tester.getTopLeft(pages.first).dy + 2,
        ),
      );
      await tester.pumpAndSettle();

      expect(model.distractionFree, isTrue);
    });

    testWidgets('on a page with no geometry does the same', (tester) async {
      await open(tester, pack: FakeMushafPageRepository());

      await tester.tapAt(tester.getCenter(pages.first));
      await tester.pumpAndSettle();

      expect(model.distractionFree, isTrue);
      expect(touch.opened, isEmpty);
    });

    testWidgets('on a page whose geometry failed does the same', (
      tester,
    ) async {
      final pack = FakeMushafPageRepository()
        ..spanResults[5] = Failure(Exception('geometry'));
      await open(tester, pack: pack);

      await tester.tapAt(tester.getCenter(pages.first));
      await tester.pumpAndSettle();

      expect(model.distractionFree, isTrue);
    });
  });

  group('the selection', () {
    testWidgets('is painted from the span\'s rectangles, one for each line, '
        'in the theme\'s selection colours', (tester) async {
      await open(tester);
      final wanted = [
        for (final box in secondAyahBoxes) rectOnScreen(tester, box),
      ];
      final colors = tester.element(find.byType(PositionBar)).colors;

      await tester.tapAt(middleOf(tester, secondAyahBoxes.first));
      await tester.pump();

      final selected = painter(tester);
      expect(selected.boxes, secondAyahBoxes);
      expect(selected.rects, hasLength(2));
      for (final (index, want) in wanted.indexed) {
        final got = selected.rects[index];
        expect(got.left, closeTo(want.left, 1e-6));
        expect(got.top, closeTo(want.top, 1e-6));
        expect(got.right, closeTo(want.right, 1e-6));
        expect(got.bottom, closeTo(want.bottom, 1e-6));
      }
      expect(selected.colors, colors);
    });

    testWidgets('is behind the page, which is not altered', (tester) async {
      await open(tester);

      await tester.tapAt(middleOf(tester, firstAyahBox));
      await tester.pump();

      final order = find
          .descendant(
            of: find.byType(ZoomablePage, skipOffstage: false),
            matching: find.byType(CustomPaint, skipOffstage: false),
          )
          .evaluate()
          .map((element) => (element.widget as CustomPaint).painter)
          .toList();
      final selection = order.indexWhere((p) => p is PageSelectionPainter);
      expect(selection, lessThan(order.indexWhere((p) => p is PagePainter)));
      expect(
        order.indexWhere((p) => p is PageRecitationPainter),
        lessThan(selection),
      );
      // The recitation line is over the selection, which is opaque, and under
      // the page (D-277).
      final line = order.indexWhere((p) => p is PageRecitationLinePainter);
      expect(line, greaterThan(selection));
      expect(line, lessThan(order.indexWhere((p) => p is PagePainter)));
    });

    testWidgets('follows the page when it is magnified', (tester) async {
      await open(tester);
      final at1x = rectOnScreen(tester, middleAyahBox);
      final middle = middleOf(tester, middleAyahBox);
      await pinch(
        tester,
        center: tester.getCenter(pages.first),
        from: 100,
        to: 200,
      );
      final zoom = camera(tester).zoom;
      expect(zoom, closeTo(2, 1e-6));

      await tester.tapAt(middle);
      await tester.pump();

      expect(model.selectedAyah, ayah(3));
      final after = painter(tester).rects.single;
      expect(after.width, closeTo(at1x.width * zoom, 1e-6));
      expect(after.height, closeTo(at1x.height * zoom, 1e-6));
    });

    testWidgets('ends with the next tap, which hides the toolbar', (
      tester,
    ) async {
      await open(tester);
      await tester.tapAt(middleOf(tester, firstAyahBox));
      await tester.pumpAndSettle();
      expect(painter(tester).boxes, isNotEmpty);

      await tester.tapAt(pointOfUnits(tester, 200000, 300000));
      await tester.pumpAndSettle();
      expect(toolbar(), findsNothing);

      expect(model.selectedAyah, isNull);
      expect(painter(tester).boxes, isEmpty);
      expect(model.distractionFree, isFalse);
    });

    testWidgets('ends when the page is turned', (tester) async {
      await open(tester, pack: fakeWithAyat());
      await tester.tapAt(middleOf(tester, firstAyahBox));
      await tester.pumpAndSettle();

      model.turnTo(6);
      await loaded(tester, model);

      expect(model.selectedAyah, isNull);
    });
  });

  testWidgets('a tap in a magnified page is read through the same '
      'transform: a point beside an ayah at 1x is on it at 2x', (tester) async {
    await open(tester);
    final centre = tester.getCenter(pages.first);
    // Half as wide as the ayah again, to the right of its middle: off it at
    // 1x (it is 80 points wide), on it at 2x about the middle of the box.
    final beside = middleOf(tester, middleAyahBox) + const Offset(60, 0);
    await pinch(tester, center: centre, from: 100, to: 200);

    await tester.tapAt(beside);
    await tester.pumpAndSettle();

    expect(model.selectedAyah, ayah(3));
  });

  testWidgets('the same point at 1x is off every ayah', (tester) async {
    await open(tester);

    await tester.tapAt(middleOf(tester, middleAyahBox) + const Offset(60, 0));
    await tester.pumpAndSettle();

    expect(model.selectedAyah, isNull);
    expect(model.distractionFree, isTrue);
  });
}
