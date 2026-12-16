import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/ui/core/reader/page_mark.dart';
import 'package:holyquran/ui/core/widgets/ayah_toolbar.dart';
import 'package:holyquran/ui/features/mushaf/view_models/page_reader_view_model.dart';

import 'page_reader_rig.dart';
import 'page_reader_touch_rig.dart';

// The selected ayah's toolbar takes room from the page and does not float
// over it: the page's lower frame and its printed number, at the foot of the
// drawing, stay in view above the toolbar, and so does the page number
// under the page (RD-03, RD-10).
void main() {
  late Directory root;
  late PagesRig rig;
  late PageReaderViewModel model;
  late PageReaderTouch touch;

  setUpAll(() async {
    root = await Directory.systemTemp.createTemp('page_reader_toolbar_room');
    rig = await PagesRig.load(root);
  });
  tearDownAll(() async {
    await rig.close();
    await root.delete(recursive: true);
  });

  Future<void> select(WidgetTester tester, Size size, double textScale) async {
    model = PageReaderViewModel(
      pages: fakeWithAyat(),
      index: rig.index,
      page: 5,
    );
    addTearDown(model.dispose);
    touch = PageReaderTouch(model);
    await touch.pump(tester, size, textScale: textScale);
    model.select(ayah(1));
    await tester.pumpAndSettle();
    expect(find.byType(AyahToolbar), findsOneWidget);
  }

  final sizes = {'portrait': pageReaderPhone, 'landscape': pageReaderLandscape};

  for (final MapEntry(key: orientation, value: size) in sizes.entries) {
    for (final scale in [1.0, 2.0]) {
      group('in $orientation at text scale $scale', () {
        testWidgets('the toolbar is under the page, not over it', (
          tester,
        ) async {
          await select(tester, size, scale);

          final bar = tester.getRect(find.byType(AyahToolbar));
          final page = tester.getRect(pages.first);
          expect(page.height, greaterThan(0));
          expect(page.bottom, lessThanOrEqualTo(bar.top));
          expect(bar.bottom, lessThanOrEqualTo(size.height));
          expect(tester.takeException(), isNull);
        });

        testWidgets('the page number stays clear of the toolbar', (
          tester,
        ) async {
          await select(tester, size, scale);

          final bar = tester.getRect(find.byType(AyahToolbar));
          final number = tester.getRect(find.byType(PageMark));
          expect(number.overlaps(bar), isFalse);
          expect(number.top, greaterThanOrEqualTo(bar.bottom));
        });

        testWidgets('the foot of the page, scrolled to, is above the '
            'toolbar', (tester) async {
          await select(tester, size, scale);

          await dragInSteps(tester, pages.first, const Offset(0, -2000));
          await tester.pumpAndSettle();

          final bar = tester.getRect(find.byType(AyahToolbar));
          final page = tester.getRect(pages.first);
          final c = camera(tester);
          final foot = page.top + c.offset.dy + c.fitted.height;
          expect(foot, lessThanOrEqualTo(bar.top + 0.5));
        });
      });
    }
  }

  testWidgets('the page is where it was once the selection is cleared', (
    tester,
  ) async {
    await select(tester, pageReaderPhone, 1);
    model.clearSelection();
    await tester.pumpAndSettle();

    expect(find.byType(AyahToolbar), findsNothing);
    final page = tester.getRect(pages.first);
    final number = tester.getRect(find.byType(PageMark));
    expect(page.bottom, lessThanOrEqualTo(number.top));
  });
}
