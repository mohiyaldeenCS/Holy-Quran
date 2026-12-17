import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/data/repositories/quran_text_repository.dart';
import 'package:holyquran/domain/models/pack_text.dart';
import 'package:holyquran/domain/models/quran_address.dart';
import 'package:holyquran/domain/models/reader_mode.dart';
import 'package:holyquran/domain/models/reading_theme.dart';
import 'package:holyquran/l10n/app_localizations.dart';
import 'package:holyquran/routing/routes.dart';
import 'package:holyquran/ui/core/pages/page_pictures.dart';
import 'package:holyquran/ui/core/reader/position_bar_button.dart';
import 'package:holyquran/ui/core/theme/theme_context.dart';
import 'package:holyquran/ui/core/widgets/ayah_toolbar.dart';
import 'package:holyquran/ui/core/widgets/position_bar.dart';
import 'package:holyquran/ui/core/widgets/pressable.dart';
import 'package:holyquran/ui/features/mushaf/view_models/page_reader_view_model.dart';
import 'package:holyquran/ui/features/mushaf/views/page_deck.dart';
import 'package:holyquran/utils/result.dart';

import '../../../../testing/golden.dart';
import '../../../../testing/open_files.dart';
import 'page_reader_fakes.dart';
import 'page_reader_rig.dart';
import 'page_reader_touch_rig.dart';

/// A text repository of synthetic ayat, «نص تجريبي» and the ayah's number,
/// for what a screen reader is given.
final class _SyntheticText implements QuranTextRepository {
  @override
  Future<Result<PackText>> ayahText(QuranAddress address) async =>
      Ok(PackText.fromPack(_label(address)));

  static String _label(QuranAddress address) => 'نص تجريبي ${address.ayah}';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

String _textOf(int ayah) => _SyntheticText._label(ayah_(ayah));

QuranAddress ayah_(int number) => ayah(number);

// What the page reader gives a screen reader and the toolbar and the bar it
// shares with the surah reader (AX-01, AX-09, RD-05, D-169): the page is its
// image, each ayah of the page shown follows in the mushaf's order with the
// stored text and its number, and a tap on the node does what a tap does.
void main() {
  late Directory root;
  late PagesRig rig;
  late PageReaderViewModel model;
  late PageReaderTouch touch;
  late AppLocalizations l10n;

  setUpAll(() async {
    root = await Directory.systemTemp.createTemp('page_reader_access');
    rig = await PagesRig.load(root);
    l10n = await AppLocalizations.delegate.load(const Locale('ar'));
  });
  tearDownAll(() async {
    await rig.close();
    expectNoOpenFilesUnder(root);
    await root.delete(recursive: true);
  });

  var disposed = false;

  Future<void> open(WidgetTester tester, {bool withText = true}) async {
    model = PageReaderViewModel(
      pages: fakeWithAyat(),
      index: rig.index,
      text: withText ? _SyntheticText() : null,
      page: 5,
    );
    disposed = false;
    addTearDown(() => disposed ? null : model.dispose());
    touch = PageReaderTouch(model);
    await touch.pump(tester, pageReaderPhone);
  }

  // The footer's page mark says the number too: the page is the image.
  SemanticsFinder pageFinder() => find.semantics.byPredicate(
    (node) => node.flagsCollection.isImage && node.label == l10n.pageLabel('٥'),
  );

  SemanticsNode pageNode(WidgetTester tester) => pageFinder().evaluate().single;

  List<SemanticsNode> ayatOf(SemanticsNode page) {
    final nodes = <SemanticsNode>[];
    page.visitChildren((child) {
      nodes.add(child);
      return true;
    });
    return nodes;
  }

  group('the position bar', () {
    testWidgets('is a button for «اذهب إلى», as in surah mode', (tester) async {
      final semantics = tester.ensureSemantics();
      await open(tester);

      final button = find.byType(PositionBarButton);
      expect(button, findsOneWidget);
      expect(
        find.descendant(of: button, matching: find.byType(PositionBar)),
        findsOneWidget,
      );
      expect(tester.getSize(button).height, greaterThanOrEqualTo(48));
      expect(find.bySemanticsLabel(RegExp(l10n.goToTitle)), findsOneWidget);

      await tester.tap(find.byType(Pressable).first);
      await tester.pumpAndSettle();
      expect(touch.opened, [Routes.goToSheetFrom(ReaderMode.page)]);
      semantics.dispose();
    });

    testWidgets('is the plain bar where the app has no such sheet', (
      tester,
    ) async {
      model = PageReaderViewModel(
        pages: fakeWithAyat(),
        index: rig.index,
        page: 5,
      );
      addTearDown(model.dispose);
      touch = PageReaderTouch(model, withSheet: false);
      await touch.pump(tester, pageReaderPhone);

      expect(find.byType(PositionBar), findsOneWidget);
      expect(find.byType(PositionBarButton), findsNothing);
    });
  });

  group('a screen reader', () {
    testWidgets('meets the page as its image, then each ayah of the page in '
        'the mushaf\'s order with its text and number', (tester) async {
      final semantics = tester.ensureSemantics();
      await open(tester);

      final page = pageNode(tester);
      expect(page.flagsCollection.isImage, isTrue);
      final ayat = ayatOf(page);
      expect(ayat.map((node) => node.label), [
        for (final number in [1, 2, 3]) _textOf(number),
      ]);
      expect(ayat.map((node) => node.value), [
        for (final number in [1, 2, 3]) l10n.ayahMarkerLabel(_digit(number)),
      ]);
      for (final node in ayat) {
        expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
        expect(node.flagsCollection.isButton, isTrue);
      }
      semantics.dispose();
    });

    testWidgets('reads an ayah by its number while its text is not there', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await open(tester, withText: false);

      final labels = ayatOf(pageNode(tester)).map((node) => node.label);
      expect(labels, [
        for (final number in [1, 2, 3]) l10n.ayahMarkerLabel(_digit(number)),
      ]);
      semantics.dispose();
    });

    testWidgets('lays each node on its ayah, through the page\'s camera, '
        'also when magnified', (tester) async {
      final semantics = tester.ensureSemantics();
      await open(tester);
      Rect rectOf(int ayahNumber) {
        final node = ayatOf(pageNode(tester))
            .singleWhere((node) => node.label == _textOf(ayahNumber));
        var rect = node.rect;
        for (SemanticsNode? up = node; up != null; up = up.parent) {
          if (up.transform case final matrix?) {
            rect = MatrixUtils.transformRect(matrix, rect);
          }
        }
        return rect;
      }

      final first = middleOf(tester, firstAyahBox);
      expect(rectOf(1).contains(first), isTrue);
      expect(rectOf(1).contains(middleOf(tester, middleAyahBox)), isFalse);
      // The second ayah's two lines are one node over both.
      expect(rectOf(2).contains(middleOf(tester, secondAyahBoxes.first)), true);
      expect(rectOf(2).contains(middleOf(tester, secondAyahBoxes.last)), true);

      final centre = tester.getCenter(pages.first);
      await pinch(tester, center: centre, from: 100, to: 200);
      expect(camera(tester).zoom, greaterThan(1.5));
      final zoomed = camera(tester);
      final expected = zoomed
          .rectOf(middleAyahBox)
          .shift(tester.getTopLeft(pages.first));
      expect(rectOf(3).contains(expected.center), isTrue);
      expect(rectOf(3).width, closeTo(expected.width, 0.5));
      semantics.dispose();
    });

    testWidgets('activating an ayah selects it, as a tap on it does, and '
        'its toolbar shows', (tester) async {
      final semantics = tester.ensureSemantics();
      await open(tester);

      tester.semantics.performAction(
        find.semantics.byLabel(_textOf(2)),
        SemanticsAction.tap,
      );
      await tester.pumpAndSettle();

      expect(model.selectedAyah, ayah(2));
      expect(find.byType(AyahToolbar), findsOneWidget);
      final selected = [
        for (final node in ayatOf(pageNode(tester)))
          node.flagsCollection.isSelected,
      ];
      expect(selected.map((state) => state.name), ['none', 'isTrue', 'none']);
      expect(model.distractionFree, isFalse);
      semantics.dispose();
    });

    testWidgets('a tap action on the page toggles the interface as a tap '
        'off the ayat does, and first ends a selection', (tester) async {
      final semantics = tester.ensureSemantics();
      await open(tester);
      model.select(ayah(1));
      await tester.pumpAndSettle();
      final page = pageFinder();

      tester.semantics.performAction(page, SemanticsAction.tap);
      await tester.pumpAndSettle();
      expect(model.selectedAyah, isNull);
      expect(model.distractionFree, isFalse);

      tester.semantics.performAction(page, SemanticsAction.tap);
      await tester.pumpAndSettle();
      expect(model.distractionFree, isTrue);
      expect(find.byType(PositionBar), findsNothing);

      tester.semantics.performAction(page, SemanticsAction.tap);
      await tester.pumpAndSettle();
      expect(model.distractionFree, isFalse);
      semantics.dispose();
    });

    testWidgets('has no ayah nodes on a page with no geometry', (tester) async {
      final semantics = tester.ensureSemantics();
      model = PageReaderViewModel(
        pages: FakeMushafPageRepository(),
        index: rig.index,
        text: _SyntheticText(),
        page: 5,
      );
      addTearDown(model.dispose);
      touch = PageReaderTouch(model);
      await touch.pump(tester, pageReaderPhone);

      expect(ayatOf(pageNode(tester)), isEmpty);
      semantics.dispose();
    });
  });

  group('the selected ayah\'s toolbar', () {
    testWidgets('opens the study sheet from its button, and stays after '
        'it', (tester) async {
      await open(tester);
      await tester.tapAt(middleOf(tester, firstAyahBox));
      await tester.pumpAndSettle();

      await tester.tap(find.bySemanticsLabel(RegExp(l10n.toolbarStudy)));
      await tester.pumpAndSettle();
      expect(touch.opened, [Routes.ayahSheet(ayah(1))]);

      touch.router.pop();
      await tester.pumpAndSettle();
      expect(model.selectedAyah, ayah(1));
      expect(find.byType(AyahToolbar), findsOneWidget);
    });

    testWidgets('is gone with the reader: removing it while the toolbar or '
        'the sheet is open leaves nothing to touch the view model', (
      tester,
    ) async {
      await open(tester);
      await tester.tapAt(middleOf(tester, firstAyahBox));
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel(RegExp(l10n.toolbarStudy)));
      await tester.pumpAndSettle();

      await tester.pumpWidget(const SizedBox());
      model.dispose();
      disposed = true;
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
    });

    testWidgets('is gone with the reader while no sheet is open', (
      tester,
    ) async {
      await open(tester);
      await tester.tapAt(middleOf(tester, firstAyahBox));
      await tester.pumpAndSettle();

      await tester.pumpWidget(const SizedBox());
      model.dispose();
      disposed = true;
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
    });
  });

  group('the pictures of the pages either side', () {
    testWidgets('are recorded when their drawings arrive, before the page '
        'is shown', (tester) async {
      final pictures = PagePictures();
      addTearDown(pictures.dispose);
      model = PageReaderViewModel(pages: fakeWithAyat(), page: 5);
      addTearDown(model.dispose);
      await model.open();
      await tester.pumpWidget(
        goldenApp(
          ReadingTheme.paper,
          SizedBox.fromSize(
            size: pageReaderPhone,
            child: PageDeck(
              viewModel: model,
              onTap: model.tap,
              pictures: pictures,
            ),
          ),
        ),
      );
      await loaded(tester, model);

      final colors = tester.element(find.byType(PageDeck)).colors;
      for (final page in [4, 5, 6]) {
        final drawn = model.contentOf(page) as PageDrawn;
        expect(
          pictures.isReady(
            drawn.drawing,
            ink: colors.quranInk,
            ground: colors.ground,
          ),
          isTrue,
          reason: 'page $page',
        );
      }
      // Only the page shown is built: the others were recorded without it.
      expect(pages, findsOneWidget);
    });
  });
}

String _digit(int number) => const ['٠', '١', '٢', '٣'][number];
