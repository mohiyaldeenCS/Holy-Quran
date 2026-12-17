import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/l10n/app_localizations.dart';
import 'package:holyquran/ui/core/l10n/arabic_digits.dart';
import 'package:holyquran/ui/core/metrics/reader_screen_metrics.dart';
import 'package:holyquran/ui/core/reader/page_mark.dart';
import 'package:holyquran/ui/core/widgets/ayah_toolbar.dart';
import 'package:holyquran/ui/core/widgets/reader_player_bar.dart';
import 'package:holyquran/ui/features/mushaf/view_models/page_reader_view_model.dart';
import 'package:holyquran/utils/result.dart';

import '../../../../testing/fakes/fake_bookmark_repository.dart';
import '../../../../testing/fakes/fake_category_repository.dart';
import '../../../../testing/fakes/fake_player_repository.dart';
import '../../../../testing/open_files.dart';
import 'page_reader_rig.dart';
import 'page_reader_touch_rig.dart';
import 'recitation_fixture.dart';

final _l10n = lookupAppLocalizations(const Locale('ar'));

// The semantics nodes of the tree whose rectangle on screen meets [inside]'s.
Iterable<SemanticsNode> semanticsOf(WidgetTester tester, Finder inside) {
  final area = tester.getRect(inside);
  final found = <SemanticsNode>[];
  void walk(SemanticsNode node, Matrix4 toScreen) {
    final matrix = node.transform == null
        ? toScreen
        : (toScreen.clone()..multiply(node.transform!));
    if (area.overlaps(MatrixUtils.transformRect(matrix, node.rect))) {
      found.add(node);
    }
    node.visitChildren((child) {
      walk(child, matrix);
      return true;
    });
  }

  walk(
    tester
        .binding
        .rootElement!
        .renderObject!
        .owner!
        .semanticsOwner!
        .rootSemanticsNode!,
    Matrix4.identity(),
  );
  return found;
}

// Nothing floats over the page in page mode and nothing moves it (D-292):
// the foot band under the page holds the page number, «عُد إلى موضع
// التلاوة» or the selected ayah's toolbar, in one height whatever it shows,
// so that selecting, clearing, following lost or resumed, and distraction-free
// mode leave the page's box, and the ayah under the finger, where they are
// (RD-03, SY-01, RD-09).
void main() {
  late Directory root;
  late PagesRig rig;
  late PageReaderViewModel model;
  late PageReaderTouch touch;
  late FakePlayerRepository player;
  late FakeBookmarkRepository bookmarkStore;

  setUpAll(() async {
    root = await Directory.systemTemp.createTemp('page_reader_toolbar_room');
    rig = await PagesRig.load(root);
  });
  tearDownAll(() async {
    await rig.close();
    expectNoOpenFilesUnder(root);
    await root.delete(recursive: true);
  });

  Future<void> open(WidgetTester tester, Size size, double textScale) async {
    final pack = fakeWithAyat();
    for (var number = 1; number <= 3; number++) {
      pack.pages[ayah(number)] = const Ok(5);
    }
    player = FakePlayerRepository();
    bookmarkStore = FakeBookmarkRepository();
    model = PageReaderViewModel(
      pages: pack,
      index: rig.index,
      page: 5,
      player: player,
      bookmarks: bookmarkStore,
      categories: FakeCategoryRepository(),
    );
    addTearDown(model.dispose);
    addTearDown(pack.dispose);
    addTearDown(bookmarkStore.dispose);
    touch = PageReaderTouch(model);
    await touch.pump(tester, size, textScale: textScale);
  }

  // A recitation that is heard and followed: the reader draws the player bar
  // under the foot, which takes its room once, as the recitation starts.
  Future<void> recitationFollowed(WidgetTester tester) async {
    player.reach(recitationPlan(), ayahSegment(1, 1));
    await tester.pumpAndSettle();
    expect(find.byType(ReaderPlayerBar), findsOneWidget);
  }

  // The same recitation, no longer followed: the way back is offered.
  Future<void> recitationLost(WidgetTester tester) async {
    await recitationFollowed(tester);
    model.follow.userScrolled();
    await tester.pumpAndSettle();
    expect(model.showReturn, isTrue);
  }

  Finder returnButton() => find.text(_l10n.returnToRecitation);
  Finder foot() => find.byKey(const ValueKey('foot'));

  // Where the first ayah is on screen, worked out from the camera.
  Offset tapPoint(WidgetTester tester) =>
      tester.getTopLeft(pages.first) +
      camera(tester).rectOf(firstAyahBox).center;

  // What must not change when something other than the page changes: the
  // page's box, how it is fitted in it, and the page's point under a finger.
  ({Rect page, Rect foot, Size fitted, Offset offset, Size box, Offset under})
  snapshot(WidgetTester tester, Offset finger) {
    final c = camera(tester);
    final page = tester.getRect(pages.first);
    return (
      page: page,
      foot: tester.getRect(foot()),
      fitted: c.fitted,
      offset: c.offset,
      box: c.viewport,
      under: c.toPage(finger - page.topLeft),
    );
  }

  final sizes = {
    '360x640 portrait': const Size(360, 640),
    '390x844 portrait': pageReaderPhone,
    '640x360 landscape': const Size(640, 360),
    '844x390 landscape': pageReaderLandscape,
  };

  for (final MapEntry(key: name, value: size) in sizes.entries) {
    for (final scale in [1.0, 2.0]) {
      group('at $name, text scale $scale', () {
        testWidgets('a tap that selects an ayah, and one that clears it, '
            'leave the page where it is', (tester) async {
          await open(tester, size, scale);
          final finger = tapPoint(tester);
          final before = snapshot(tester, finger);
          expect(before.page.height, greaterThan(0));

          await tester.tapAt(finger);
          await tester.pumpAndSettle();
          expect(model.selectedAyah, ayah(1));
          expect(find.byType(AyahToolbar), findsOneWidget);
          expect(snapshot(tester, finger), before);

          await tester.tapAt(finger);
          await tester.pumpAndSettle();
          expect(model.selectedAyah, isNull);
          expect(find.byType(AyahToolbar), findsNothing);
          expect(snapshot(tester, finger), before);
          expect(tester.takeException(), isNull);
        });

        testWidgets('the way back appearing and going leaves the page where '
            'it is', (tester) async {
          await open(tester, size, scale);
          await recitationFollowed(tester);
          final finger = tapPoint(tester);
          final before = snapshot(tester, finger);

          model.follow.userScrolled();
          await tester.pumpAndSettle();
          expect(returnButton().hitTestable(), findsOneWidget);
          expect(snapshot(tester, finger).page, before.page);
          expect(snapshot(tester, finger).under, before.under);
          expect(snapshot(tester, finger).foot, before.foot);

          await tester.tap(returnButton());
          await tester.pumpAndSettle();
          expect(model.showReturn, isFalse);
          expect(returnButton().hitTestable(), findsNothing);
          expect(snapshot(tester, finger).page, before.page);
          expect(snapshot(tester, finger).under, before.under);
          expect(snapshot(tester, finger).foot, before.foot);
          expect(tester.takeException(), isNull);
        });

        testWidgets('distraction-free mode toggled, with and without a '
            'selection, leaves the page and the band where they are', (
          tester,
        ) async {
          await open(tester, size, scale);
          final finger = tapPoint(tester);
          final before = snapshot(tester, finger);

          model.setDistractionFree(true);
          await tester.pumpAndSettle();
          expect(find.byType(PageMark).hitTestable(), findsNothing);
          final freeSnapshot = snapshot(tester, finger);
          expect(freeSnapshot.page, before.page);
          expect(freeSnapshot.under, before.under);
          expect(freeSnapshot.foot, before.foot);

          model.select(ayah(1));
          await tester.pumpAndSettle();
          expect(find.byType(AyahToolbar).hitTestable(), findsOneWidget);
          final bar = tester.getRect(find.byType(AyahToolbar));
          expect(bar.top, greaterThanOrEqualTo(before.foot.top));
          expect(bar.bottom, lessThanOrEqualTo(before.foot.bottom));
          expect(snapshot(tester, finger), freeSnapshot);

          model.clearSelection();
          model.setDistractionFree(false);
          await tester.pumpAndSettle();
          expect(find.byType(PageMark).hitTestable(), findsOneWidget);
          expect(snapshot(tester, finger), before);
        });

        testWidgets('the toolbar is inside the band, under the page, and the '
            'number is not touchable while it shows', (tester) async {
          await open(tester, size, scale);
          final band = tester.getRect(foot());
          model.select(ayah(1));
          await tester.pumpAndSettle();

          final bar = tester.getRect(find.byType(AyahToolbar));
          final page = tester.getRect(pages.first);
          expect(page.height, greaterThan(0));
          expect(page.bottom, lessThanOrEqualTo(bar.top));
          expect(band.top, lessThanOrEqualTo(bar.top));
          expect(bar.bottom, lessThanOrEqualTo(band.bottom));
          expect(tester.getRect(foot()), band);
          expect(find.byType(PageMark).hitTestable(), findsNothing);
          expect(tester.takeException(), isNull);
        });

        testWidgets('the toolbar lies inside the band\'s own room, which is '
            'never less than the toolbar\'s height', (tester) async {
          await open(tester, size, scale);
          final outer = tester.getRect(foot());
          model.select(ayah(1));
          await tester.pumpAndSettle();

          final padding = ReaderScreenMetrics.pageFootPadding.resolve(
            TextDirection.rtl,
          );
          final inner = Rect.fromLTRB(
            outer.left + padding.left,
            outer.top + padding.top,
            outer.right - padding.right,
            outer.bottom - padding.bottom,
          );
          final bar = tester.getRect(find.byType(AyahToolbar));
          expect(inner.height, greaterThanOrEqualTo(AyahToolbar.height));
          expect(bar.top, greaterThanOrEqualTo(inner.top - 0.01));
          expect(bar.bottom, lessThanOrEqualTo(inner.bottom + 0.01));
          expect(bar.left, greaterThanOrEqualTo(inner.left - 0.01));
          expect(bar.right, lessThanOrEqualTo(inner.right + 0.01));
        });

        testWidgets('while the toolbar shows, neither the number nor the '
            'way back is read by a screen reader', (tester) async {
          final semantics = tester.ensureSemantics();
          await open(tester, size, scale);
          // The deck names its page too: only a node inside the foot counts.
          bool read(String label) => semanticsOf(
            tester,
            foot(),
          ).any((node) => node.getSemanticsData().label == label);
          final number = _l10n.pageLabel(arabicDigits(model.page));
          final way = _l10n.returnToRecitation;
          expect(read(number), isTrue);
          expect(read(way), isFalse);

          model.select(ayah(1));
          await tester.pumpAndSettle();
          expect(read(number), isFalse);
          expect(read(way), isFalse);

          model.clearSelection();
          await recitationLost(tester);
          expect(read(number), isFalse);
          expect(read(way), isTrue);

          model.select(ayah(1));
          await tester.pumpAndSettle();
          expect(read(number), isFalse);
          expect(read(way), isFalse);
          semantics.dispose();
        });

        testWidgets('with a selection and the way back, only the toolbar '
            'shows; once cleared the way back can be tapped', (tester) async {
          await open(tester, size, scale);
          await recitationLost(tester);
          final band = tester.getRect(foot());
          expect(find.byType(PageMark).hitTestable(), findsNothing);

          model.select(ayah(1));
          await tester.pumpAndSettle();
          expect(find.byType(AyahToolbar).hitTestable(), findsOneWidget);
          expect(returnButton().hitTestable(), findsNothing);
          expect(find.byType(PageMark).hitTestable(), findsNothing);
          expect(tester.getRect(foot()), band);

          model.clearSelection();
          await tester.pumpAndSettle();
          expect(returnButton().hitTestable(), findsOneWidget);
          expect(find.byType(PageMark).hitTestable(), findsNothing);
          expect(tester.getRect(foot()), band);
        });

        testWidgets('the foot of the page, scrolled to, is above the '
            'toolbar', (tester) async {
          await open(tester, size, scale);
          model.select(ayah(1));
          await tester.pumpAndSettle();

          await dragInSteps(tester, pages.first, const Offset(0, -2000));
          await tester.pumpAndSettle();

          final bar = tester.getRect(find.byType(AyahToolbar));
          final page = tester.getRect(pages.first);
          final c = camera(tester);
          final foot = page.top + c.offset.dy + c.fitted.height;
          expect(foot, lessThanOrEqualTo(bar.top + 0.5));
        });

        testWidgets('a refused bookmark shows its notice, and neither the '
            'page nor the band moves', (tester) async {
          await open(tester, size, scale);
          final finger = tapPoint(tester);
          model.select(ayah(1));
          await tester.pumpAndSettle();
          final before = snapshot(tester, finger);

          bookmarkStore.failure = Exception('synthetic refusal');
          await model.bookmarks.toggle(ayah(1));
          await tester.pumpAndSettle();

          expect(find.text(_l10n.changeNotSaved), findsOneWidget);
          expect(snapshot(tester, finger), before);
          expect(tester.takeException(), isNull);
        });

        testWidgets('with a selection, the way back and the player bar '
            'together, the band keeps clear of the bar', (tester) async {
          await open(tester, size, scale);
          await recitationLost(tester);
          model.select(ayah(1));
          await tester.pumpAndSettle();

          final bar = tester.getRect(find.byType(ReaderPlayerBar));
          final band = tester.getRect(foot());
          expect(tester.takeException(), isNull);
          expect(tester.getRect(pages.first).height, greaterThan(0));
          if (size.height < ReaderScreenMetrics.pageShortHeight) {
            // The bar stands in the band, which shows the toolbar (D-295).
            expect(band.contains(bar.topLeft), isTrue);
            expect(band.contains(bar.bottomRight), isTrue);
            expect(find.byType(ReaderPlayerBar).hitTestable(), findsNothing);
            expect(find.byType(AyahToolbar).hitTestable(), findsOneWidget);
          } else {
            expect(band.overlaps(bar), isFalse);
            expect(band.bottom, lessThanOrEqualTo(bar.top));
          }
        });
      });
    }
  }
}
