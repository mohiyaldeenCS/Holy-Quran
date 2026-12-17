import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/ui/core/widgets/ayah_toolbar.dart';
import 'package:holyquran/ui/features/mushaf/view_models/page_reader_view_model.dart';

import '../../../../testing/open_files.dart';
import 'mushaf_harness.dart';
import 'page_reader_rig.dart';
import 'page_reader_touch_rig.dart';

// A selected ayah belongs to the page it is on and to the reader being shown
// (D-262): it ends when its page is no longer the current one, and when the
// reader is left, by another screen over it or by another tab, so that it is
// not there when the user comes back.
void main() {
  late Directory root;
  late PagesRig rig;
  late PageReaderViewModel model;
  late PageReaderTouch touch;

  setUpAll(() async {
    root = await Directory.systemTemp.createTemp('page_reader_selection');
    rig = await PagesRig.load(root);
  });
  tearDownAll(() async {
    await rig.close();
    expectNoOpenFilesUnder(root);
    await root.delete(recursive: true);
  });

  Future<void> open(WidgetTester tester) async {
    model = PageReaderViewModel(
      pages: fakeWithAyat(),
      index: rig.index,
      page: 5,
    );
    addTearDown(model.dispose);
    touch = PageReaderTouch(model);
    await touch.pump(tester, pageReaderPhone);
  }

  Future<void> select(WidgetTester tester) async {
    await tester.tapAt(middleOf(tester, firstAyahBox));
    await tester.pumpAndSettle();
    expect(model.selectedAyah, ayah(1));
    expect(find.byType(AyahToolbar), findsOneWidget);
  }

  void expectNoSelection() {
    expect(model.selectedAyah, isNull);
    expect(model.selectionOn(model.page), isEmpty);
    expect(find.byType(AyahToolbar), findsNothing);
  }

  group('swiping to another page', () {
    testWidgets('ends the selection, and it is not there on coming back', (
      tester,
    ) async {
      await open(tester);
      await select(tester);

      await tester.fling(pages.first, const Offset(300, 0), 1000);
      await loaded(tester, model);
      expect(model.page, 6);
      expectNoSelection();

      await tester.fling(pages.first, const Offset(-300, 0), 1000);
      await loaded(tester, model);
      expect(model.page, 5);
      expectNoSelection();
    });
  });

  group('leaving the reader', () {
    testWidgets('for another screen of the tab ends the selection, and it '
        'is not there when Back returns', (tester) async {
      await open(tester);
      await select(tester);

      unawaited(touch.router.push('/other'));
      await tester.pumpAndSettle();
      expect(model.selectedAyah, isNull);

      touch.router.pop();
      await tester.pumpAndSettle();
      expectNoSelection();
    });

    testWidgets('for another tab ends the selection, and it is not there '
        'when the tab is shown again', (tester) async {
      await open(tester);
      await select(tester);
      final shown = ValueNotifier(true);
      addTearDown(shown.dispose);
      await tester.pumpWidget(
        ValueListenableBuilder<bool>(
          valueListenable: shown,
          builder: (_, enabled, _) => TickerMode(
            enabled: enabled,
            child: readerRouterApp(touch.router),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(model.selectedAyah, ayah(1));

      shown.value = false;
      await tester.pump();
      await tester.pump();
      expect(model.selectedAyah, isNull);

      shown.value = true;
      await tester.pumpAndSettle();
      expectNoSelection();
    });
  });
}
