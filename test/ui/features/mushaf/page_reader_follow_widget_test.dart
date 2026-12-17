import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/domain/models/ayah_span.dart';
import 'package:holyquran/l10n/app_localizations.dart';
import 'package:holyquran/ui/core/pages/page_highlight_painter.dart';
import 'package:holyquran/ui/core/reader/highlight_shapes.dart';
import 'package:holyquran/ui/core/theme/theme_context.dart';
import 'package:holyquran/ui/core/widgets/ayah_toolbar.dart';
import 'package:holyquran/ui/features/mushaf/view_models/page_reader_view_model.dart';
import 'package:holyquran/ui/features/mushaf/views/page_slot.dart';
import 'package:holyquran/utils/result.dart';

import '../../../../testing/fakes/fake_player_repository.dart';
import 'page_reader_fakes.dart';
import 'page_reader_rig.dart';
import 'page_reader_touch_rig.dart';
import 'recitation_fixture.dart';

final _l10n = lookupAppLocalizations(const Locale('ar'));

// The page reader while a recitation plays (SY-01, SY-03, D-262): the recited
// ayah behind the ink of its page, in the surah reader's highlight and apart
// from a selection; the deck turning to the page the recitation reaches, with
// or without reduced motion; «عُد إلى موضع التلاوة» after a page turned by
// hand.
void main() {
  late FakeMushafPageRepository pack;
  late FakePlayerRepository player;
  late PageReaderViewModel model;
  final plan = recitationPlan();

  // Ayat 1 to 3 are on page 5, ayah 4 on page 6.
  setUp(() {
    pack = fakeWithAyat()
      ..spanResults[6] = Ok([
        AyahSpan(address: ayah(4), boxes: [firstAyahBox]),
      ]);
    for (var number = 1; number <= 3; number++) {
      pack.pages[ayah(number)] = const Ok(5);
    }
    pack.pages[ayah(4)] = const Ok(6);
    player = FakePlayerRepository();
  });
  tearDown(() => pack.dispose());

  Future<void> open(
    WidgetTester tester, {
    int page = 5,
    bool reduceMotion = false,
    Size size = pageReaderPhone,
  }) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    model = PageReaderViewModel(pages: pack, page: page, player: player);
    addTearDown(model.dispose);
    await tester.pumpWidget(pageReaderApp(model, reduceMotion: reduceMotion));
    await loaded(tester, model);
  }

  Future<void> reach(WidgetTester tester, int number) async {
    player.reach(plan, ayahSegment(1, number));
    await tester.pumpAndSettle();
  }

  Finder recitedPainter() => find.byWidgetPredicate(
    (widget) =>
        widget is CustomPaint && widget.painter is PageRecitationPainter,
    skipOffstage: false,
  );

  Finder selectionPainter() => find.byWidgetPredicate(
    (widget) => widget is CustomPaint && widget.painter is PageSelectionPainter,
    skipOffstage: false,
  );

  // The recited ayah's painter on [page] of the deck.
  PageRecitationPainter recited(WidgetTester tester, {int? page}) {
    final slot = find.byWidgetPredicate(
      (widget) => widget is PageSlot && widget.page == (page ?? model.page),
    );
    return tester
            .widget<CustomPaint>(
              find.descendant(of: slot, matching: recitedPainter()),
            )
            .painter!
        as PageRecitationPainter;
  }

  // The recited ayah's line on [page] of the deck.
  PageRecitationLinePainter recitedLine(WidgetTester tester) {
    final slot = find.byWidgetPredicate(
      (widget) => widget is PageSlot && widget.page == model.page,
    );
    return tester
            .widget<CustomPaint>(
              find.descendant(
                of: slot,
                matching: find.byWidgetPredicate(
                  (widget) =>
                      widget is CustomPaint &&
                      widget.painter is PageRecitationLinePainter,
                  skipOffstage: false,
                ),
              ),
            )
            .painter!
        as PageRecitationLinePainter;
  }

  double deckPage(WidgetTester tester) =>
      tester.widget<PageView>(find.byType(PageView)).controller!.page!;

  // The foot lays the way back out always and shows it while it is offered
  // (D-292), so it is found by being touchable.
  Finder returnButton() => find.text(_l10n.returnToRecitation).hitTestable();

  Future<void> turnByHand(WidgetTester tester, double dx) async {
    await tester.fling(pages.first, Offset(dx, 0), 1000);
    await tester.pumpAndSettle();
  }

  group('the recited ayah (SY-01)', () {
    testWidgets('on the last ayah of a page, at 360x640, has its rectangles '
        'inside the visible box', (tester) async {
      // Two lines at the very foot of the page.
      const foot = [
        PageBox(left: 20000, right: 300000, top: 30000, bottom: 15000),
        PageBox(left: 20000, right: 150000, top: 15000, bottom: 0),
      ];
      pack.spanResults[5] = Ok([
        AyahSpan(address: ayah(1), boxes: [firstAyahBox]),
        AyahSpan(address: ayah(9), boxes: foot),
      ]);
      pack.pages[ayah(9)] = const Ok(5);
      await open(tester, size: const Size(360, 640));

      await reach(tester, 9);

      final painted = recited(tester).boxes;
      expect(painted, foot);
      final c = camera(tester);
      final visible = Offset.zero & c.viewport;
      expect(visible.height, greaterThan(0));
      for (final box in painted) {
        final rect = c.rectOf(box);
        expect(rect.top, greaterThanOrEqualTo(visible.top - 1e-6));
        expect(rect.bottom, lessThanOrEqualTo(visible.bottom + 1e-6));
        expect(rect.left, greaterThanOrEqualTo(visible.left - 1e-6));
        expect(rect.right, lessThanOrEqualTo(visible.right + 1e-6));
      }
    });

    testWidgets('is painted from its rectangles, and cleared at the end', (
      tester,
    ) async {
      await open(tester);
      expect(recited(tester).boxes, isEmpty);

      await reach(tester, 2);
      expect(recited(tester).boxes, secondAyahBoxes);
      expect(recited(tester).kind, HighlightKind.recitedAyah);

      await reach(tester, 3);
      expect(recited(tester).boxes, [middleAyahBox]);

      await player.stop();
      await tester.pumpAndSettle();
      expect(recited(tester).boxes, isEmpty);
    });

    testWidgets('has the recitation line on every rectangle of its span, and '
        'none when nothing is recited (AX-05, D-277)', (tester) async {
      await open(tester);
      expect(recitedLine(tester).boxes, isEmpty);

      await reach(tester, 2);
      expect(recitedLine(tester).boxes, secondAyahBoxes);
      expect(recitedLine(tester).boxes, recited(tester).boxes);
      expect(recitedLine(tester).kind, HighlightKind.recitedLine);
      expect(recitedLine(tester).colors, recited(tester).colors);

      await player.stop();
      await tester.pumpAndSettle();
      expect(recitedLine(tester).boxes, isEmpty);
    });

    testWidgets('is painted in the surah reader\'s colour, behind the ink', (
      tester,
    ) async {
      await open(tester);
      await reach(tester, 1);

      final painter = recited(tester);
      final slot = find.byWidgetPredicate(
        (widget) => widget is PageSlot && widget.page == 5,
      );
      final pageLayer = tester
          .widgetList<CustomPaint>(
            find.descendant(of: slot, matching: find.byType(CustomPaint)),
          )
          .toList();
      final colors = tester.element(recitedPainter().first).colors;

      expect(painter.colors, colors);
      final order = [
        for (final paint in pageLayer) paint.painter.runtimeType.toString(),
      ];
      expect(
        order.indexOf('PageRecitationPainter'),
        lessThan(order.indexOf('PagePainter')),
      );
    });

    testWidgets('is kept apart from a selection by its own painter', (
      tester,
    ) async {
      await open(tester);
      await reach(tester, 1);

      await tester.tapAt(middleOf(tester, secondAyahBoxes.first));
      await tester.pumpAndSettle();

      final selected =
          tester
                  .widget<CustomPaint>(
                    find.descendant(
                      of: find.byWidgetPredicate(
                        (widget) => widget is PageSlot && widget.page == 5,
                      ),
                      matching: selectionPainter(),
                    ),
                  )
                  .painter!
              as PageSelectionPainter;
      expect(selected.boxes, secondAyahBoxes);
      expect(recited(tester).boxes, [firstAyahBox]);
      expect(selected.kind, isNot(recited(tester).kind));
    });

    testWidgets('is painted on the page that has it, and not on another', (
      tester,
    ) async {
      await open(tester);
      await reach(tester, 1);

      await turnByHand(tester, 300);

      expect(model.page, 6);
      expect(recited(tester, page: 6).boxes, isEmpty);
    });
  });

  group('turning to the recitation (SY-03)', () {
    for (final reduce in [false, true]) {
      testWidgets('the deck turns to the page the recitation reaches'
          '${reduce ? ', without sliding' : ''}', (tester) async {
        await open(tester, reduceMotion: reduce);
        await reach(tester, 1);
        expect(deckPage(tester), 4.0);

        await reach(tester, 4);

        expect(model.page, 6);
        expect(deckPage(tester), 5.0);
        expect(returnButton(), findsNothing);
      });
    }

    for (final reduce in [false, true]) {
      testWidgets('the recitation\'s turn '
          '${reduce ? 'fades in place' : 'slides'}, halfway through', (
        tester,
      ) async {
        await open(tester, reduceMotion: reduce);
        await reach(tester, 1);
        final slot = find.byWidgetPredicate(
          (widget) => widget is PageSlot && widget.page == 6,
        );

        player.reach(plan, ayahSegment(1, 4));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        expect(deckPage(tester), inExclusiveRange(4.0, 5.0));
        final left = tester.getTopLeft(slot).dx;
        if (reduce) {
          expect(left, 0);
        } else {
          expect(left, isNot(0));
        }
        await tester.pumpAndSettle();
        expect(deckPage(tester), 5.0);
      });
    }

    testWidgets('a page turned by hand stops it and offers the way back', (
      tester,
    ) async {
      await open(tester);
      await reach(tester, 1);
      expect(returnButton(), findsNothing);

      await turnByHand(tester, 300);
      expect(model.page, 6);
      expect(returnButton(), findsOneWidget);

      await reach(tester, 2);
      expect(model.page, 6);
      expect(returnButton(), findsOneWidget);
    });

    testWidgets('the way back returns to the recited page and follows on', (
      tester,
    ) async {
      await open(tester);
      await reach(tester, 1);
      await turnByHand(tester, 300);
      await turnByHand(tester, 300);
      expect(model.page, 7);

      await tester.tap(returnButton());
      await tester.pumpAndSettle();

      expect(model.page, 5);
      expect(deckPage(tester), 4.0);
      expect(returnButton(), findsNothing);

      await reach(tester, 4);
      expect(model.page, 6);
      expect(deckPage(tester), 5.0);
    });

    testWidgets('the way back is not offered without a recitation', (
      tester,
    ) async {
      await open(tester);

      await turnByHand(tester, 300);

      expect(returnButton(), findsNothing);
    });

    testWidgets('the way back is hidden with the rest in distraction-free '
        'mode, and kept when it ends', (tester) async {
      await open(tester);
      await reach(tester, 1);
      await turnByHand(tester, 300);
      expect(returnButton(), findsOneWidget);

      model.setDistractionFree(true);
      await tester.pumpAndSettle();
      expect(returnButton(), findsNothing);

      model.setDistractionFree(false);
      await tester.pumpAndSettle();
      expect(returnButton(), findsOneWidget);
    });

    testWidgets('a selected ayah\'s toolbar takes the way back\'s place in '
        'the foot, which gives it back when the selection ends', (
      tester,
    ) async {
      await open(tester);
      await reach(tester, 1);
      await turnByHand(tester, 300);
      await turnByHand(tester, -300);
      final foot = tester.getRect(find.byKey(const ValueKey('foot')));
      final button = tester.getRect(find.text(_l10n.returnToRecitation));

      model.select(ayah(1));
      await tester.pumpAndSettle();
      expect(returnButton(), findsNothing);
      expect(find.byType(AyahToolbar), findsOneWidget);
      expect(tester.getRect(find.byKey(const ValueKey('foot'))), foot);

      model.clearSelection();
      await tester.pumpAndSettle();
      expect(returnButton(), findsOneWidget);
      expect(tester.getRect(find.text(_l10n.returnToRecitation)), button);
    });
  });

  group('opening during a recitation (SY-03, D-275)', () {
    testWidgets('opening on another page than the recited one offers the way '
        'back and does not move', (tester) async {
      player.reach(plan, ayahSegment(1, 4));

      await open(tester);

      expect(model.page, 5);
      expect(deckPage(tester), 4.0);
      expect(returnButton(), findsOneWidget);
      expect(recited(tester).boxes, isEmpty);

      await reach(tester, 2);
      expect(model.page, 5);
      expect(returnButton(), findsOneWidget);
    });

    testWidgets('the way back goes to the recited page and follows again', (
      tester,
    ) async {
      player.reach(plan, ayahSegment(1, 4));
      await open(tester);

      await tester.tap(returnButton());
      await tester.pumpAndSettle();

      expect(model.page, 6);
      expect(deckPage(tester), 5.0);
      expect(returnButton(), findsNothing);
      expect(recited(tester).boxes, [firstAyahBox]);
    });

    testWidgets('opening on the recited page follows from there', (
      tester,
    ) async {
      player.reach(plan, ayahSegment(1, 2));

      await open(tester);

      expect(model.page, 5);
      expect(returnButton(), findsNothing);

      await reach(tester, 4);

      expect(model.page, 6);
      expect(deckPage(tester), 5.0);
      expect(returnButton(), findsNothing);
    });
  });
}
