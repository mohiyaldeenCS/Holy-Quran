import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/data/repositories/mushaf_page_repository.dart';
import 'package:holyquran/domain/models/pack_failure.dart';
import 'package:holyquran/domain/models/pages_failure.dart';
import 'package:holyquran/l10n/app_localizations.dart';
import 'package:holyquran/ui/core/l10n/arabic_digits.dart';
import 'package:holyquran/ui/core/pages/page_camera.dart';
import 'package:holyquran/ui/core/pages/page_painter.dart';
import 'package:holyquran/ui/core/reader/page_mark.dart';
import 'package:holyquran/ui/core/shell_chrome.dart';
import 'package:holyquran/ui/core/theme/theme_context.dart';
import 'package:holyquran/ui/core/widgets/integrity_alert.dart';
import 'package:holyquran/ui/core/widgets/position_bar.dart';
import 'package:holyquran/ui/features/mushaf/view_models/page_reader_view_model.dart';
import 'package:holyquran/utils/result.dart';

import 'page_reader_fakes.dart';
import 'page_reader_rig.dart';

final _l10n = lookupAppLocalizations(const Locale('ar'));

/// Where the page shown is placed, which the painter draws by.
PageCamera camera(WidgetTester tester) =>
    (tester.widget<CustomPaint>(pages.first).painter! as PagePainter).camera;

/// The pages being drawn on screen.
final pages = find.byWidgetPredicate(
  (widget) => widget is CustomPaint && widget.painter is PagePainter,
);

// The page reader over a synthetic pages pack (and, for a part that fails, a
// repository that fails on cue): swipe order for a right-to-left reader, the
// fade that replaces the slide under "reduce motion", the states with no
// pages, and distraction-free mode.
void main() {
  late Directory root;
  late PagesRig rig;

  setUpAll(() async {
    root = await Directory.systemTemp.createTemp('page_reader_screen');
    rig = await PagesRig.load(root);
  });
  tearDownAll(() async {
    await rig.close();
    await root.delete(recursive: true);
  });

  Future<PageReaderViewModel> pump(
    WidgetTester tester, {
    int page = 1,
    bool reduceMotion = false,
    double textScale = 1,
    ShellChrome? chrome,
    FakeMushafPageRepository? fake,
  }) async {
    tester.view
      ..physicalSize = pageReaderPhone
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final MushafPageRepository? repository =
        fake ?? await tester.runAsync(rig.repository);
    final model = PageReaderViewModel(
      pages: repository,
      index: rig.index,
      page: page,
    );
    addTearDown(model.dispose);
    await tester.pumpWidget(
      pageReaderApp(
        model,
        reduceMotion: reduceMotion,
        textScale: textScale,
        chrome: chrome,
      ),
    );
    await loaded(tester, model);
    return model;
  }

  String footer(WidgetTester tester) => tester
      .widget<Text>(
        find.descendant(of: find.byType(PageMark), matching: find.byType(Text)),
      )
      .data!;

  group('the page', () {
    testWidgets('is drawn once, with the bar above and the page number '
        'below', (tester) async {
      final model = await pump(tester, page: 12);

      expect(model.status, PageReaderStatus.ready);
      expect(pages, findsOneWidget);
      expect(find.byType(PositionBar), findsOneWidget);
      expect(footer(tester), arabicDigits(12));
    });

    testWidgets('is scaled to fit with the page\'s proportions', (
      tester,
    ) async {
      await pump(tester);

      final size = camera(tester).fitted;
      expect(size.width / size.height, closeTo(382.677 / 547.086, 1e-3));
      expect(size.width, lessThanOrEqualTo(pageReaderPhone.width));
    });

    testWidgets('is on the theme\'s ground', (tester) async {
      await pump(tester);

      final ground = tester
          .widgetList<ColoredBox>(find.byType(ColoredBox))
          .map((box) => box.color);
      final context = tester.element(find.byType(PositionBar));

      expect(ground, contains(context.colors.ground));
    });

    testWidgets('is read out as «صفحة n»', (tester) async {
      final handle = tester.ensureSemantics();
      await pump(tester, page: 12);

      expect(
        find.bySemanticsLabel(_l10n.pageLabel(arabicDigits(12))),
        findsWidgets,
      );
      handle.dispose();
    });

    testWidgets('draws every made-up page of the pack, for the painter to '
        'take every operand', (tester) async {
      final model = await pump(tester);

      for (final page in [1, 2, 3, 4, 5, 6, 7, 8]) {
        model.turnTo(page);
        await loaded(tester, model);
        expect(model.contentOf(page), isA<PageDrawn>(), reason: 'page $page');
        expect(pages, findsOneWidget, reason: 'page $page');
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('lets the text scale up to 200% reach the bar and the page '
        'number, and nothing else', (tester) async {
      await pump(tester, textScale: 2);

      expect(tester.takeException(), isNull);
      expect(find.byType(PositionBar), findsOneWidget);
      expect(pages, findsOneWidget);
    });
  });

  group('turning', () {
    testWidgets('a swipe from left to right shows the next page, as a book '
        'of right-to-left script is turned', (tester) async {
      final model = await pump(tester, page: 5);

      await tester.fling(pages, const Offset(300, 0), 1000);
      await loaded(tester, model);

      expect(model.page, 6);
      expect(footer(tester), arabicDigits(6));
    });

    testWidgets('a swipe from right to left shows the page before', (
      tester,
    ) async {
      final model = await pump(tester, page: 5);

      await tester.fling(pages, const Offset(-300, 0), 1000);
      await loaded(tester, model);

      expect(model.page, 4);
      expect(footer(tester), arabicDigits(4));
    });

    testWidgets('turns on in mushaf order: 1, 2, 3, then back to 2', (
      tester,
    ) async {
      final model = await pump(tester);
      final seen = <int>[];

      for (final dx in [300.0, 300.0, -300.0]) {
        await tester.fling(pages, Offset(dx, 0), 1000);
        await loaded(tester, model);
        seen.add(model.page);
      }

      expect(seen, [2, 3, 2]);
    });

    testWidgets('does not go before the first page', (tester) async {
      final model = await pump(tester);

      await tester.fling(pages, const Offset(-300, 0), 1000);
      await loaded(tester, model);

      expect(model.page, 1);
    });

    testWidgets('does not go past the last page', (tester) async {
      final model = await pump(tester, page: 604);

      await tester.fling(pages, const Offset(300, 0), 1000);
      await loaded(tester, model);

      expect(model.page, 604);
    });

    testWidgets('a page the view model turns to is shown', (tester) async {
      final model = await pump(tester, page: 5);

      model.turnTo(6);
      await loaded(tester, model);
      expect(footer(tester), arabicDigits(6));

      model.turnTo(100);
      await loaded(tester, model);
      expect(footer(tester), arabicDigits(100));
      expect(pages, findsOneWidget);
    });

    testWidgets('slides while motion is not reduced: half way, the page '
        'is half out of the way', (tester) async {
      await pump(tester, page: 5);
      final centre = tester.getCenter(pages).dx;

      final gesture = await tester.startGesture(tester.getCenter(pages));
      await gesture.moveBy(const Offset(100, 0));
      await tester.pump();
      await gesture.moveBy(const Offset(100, 0));
      await tester.pump();

      expect(tester.getCenter(pages.first).dx, isNot(closeTo(centre, 20)));
      expect(find.byType(Opacity), findsNothing);
      await gesture.up();
      await tester.pumpAndSettle();
    });
  });

  group('with motion reduced', () {
    testWidgets('a swipe still turns the page, in the same order', (
      tester,
    ) async {
      final model = await pump(tester, page: 5, reduceMotion: true);

      await tester.fling(pages, const Offset(300, 0), 1000);
      await loaded(tester, model);
      expect(model.page, 6);

      await tester.fling(pages, const Offset(-300, 0), 1000);
      await loaded(tester, model);
      expect(model.page, 5);
    });

    testWidgets('the page does not slide: it stays where it is and fades into '
        'the next', (tester) async {
      final model = await pump(tester, page: 5, reduceMotion: true);
      final centre = tester.getCenter(pages).dx;

      final gesture = await tester.startGesture(tester.getCenter(pages));
      // The first move starts the drag; the second is the one that scrolls.
      await gesture.moveBy(const Offset(40, 0));
      await tester.pump();
      await gesture.moveBy(const Offset(240, 0));
      await tester.pump();

      final fading = tester
          .widgetList<Opacity>(find.byType(Opacity))
          .map((widget) => widget.opacity)
          .where((opacity) => opacity > 0 && opacity < 1)
          .toList();
      expect(fading, hasLength(2));
      expect(fading.reduce((a, b) => a + b), closeTo(1, 1e-6));
      for (final element in pages.evaluate()) {
        expect(
          (element.renderObject! as RenderBox)
              .localToGlobal(
                (element.renderObject! as RenderBox).size.center(Offset.zero),
              )
              .dx,
          closeTo(centre, 1),
        );
      }
      await gesture.up();
      await loaded(tester, model);
      expect(model.page, 6);
    });

    testWidgets('only the page shown takes taps and has semantics', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pump(tester, page: 5, reduceMotion: true);

      expect(
        find.bySemanticsLabel(_l10n.pageLabel(arabicDigits(5))),
        findsWidgets,
      );
      expect(
        find.bySemanticsLabel(_l10n.pageLabel(arabicDigits(6))),
        findsNothing,
      );
      handle.dispose();
    });

    testWidgets('a page the view model turns to fades in', (tester) async {
      final model = await pump(tester, page: 5, reduceMotion: true);

      model.turnTo(6);
      await loaded(tester, model);

      expect(footer(tester), arabicDigits(6));
      expect(pages, findsOneWidget);
    });
  });

  group('without pages', () {
    testWidgets('a build with no pages shows nothing, and no error', (
      tester,
    ) async {
      tester.view
        ..physicalSize = pageReaderPhone
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final model = PageReaderViewModel(pages: null);
      addTearDown(model.dispose);
      await tester.pumpWidget(pageReaderApp(model));
      await tester.pumpAndSettle();

      expect(pages, findsNothing);
      expect(find.byType(PositionBar), findsNothing);
      expect(find.byType(PageMark), findsNothing);
      expect(find.byType(IntegrityAlert), findsNothing);
      expect(tester.takeException(), isNull);
    });

    for (final (name, error) in [
      ('no pack installed', const PagesPackNotInstalled()),
      ('a pack not bound to the text in use', const PagesPackNotBound()),
    ]) {
      testWidgets('$name shows nothing, and no alert: it is not a '
          'failure', (tester) async {
        final fake = FakeMushafPageRepository()..layoutResult = Failure(error);
        addTearDown(fake.dispose);

        final model = await pump(tester, fake: fake);

        expect(model.status, PageReaderStatus.unavailable);
        expect(pages, findsNothing);
        expect(find.byType(PositionBar), findsNothing);
        expect(find.byType(IntegrityAlert), findsNothing);
      });
    }

    testWidgets('a pack that fails its checks shows the integrity alert and '
        'no page', (tester) async {
      final fake = FakeMushafPageRepository()
        ..layoutResult = const Failure(SignatureRejected('pack'));
      addTearDown(fake.dispose);

      await pump(tester, fake: fake);

      expect(find.text(_l10n.integrityPackTitle), findsOneWidget);
      expect(find.text(_l10n.integrityPackBody), findsOneWidget);
      expect(pages, findsNothing);
    });

    testWidgets('the real repository, with no pages pack installed, shows '
        'nothing', (tester) async {
      final repository = await tester.runAsync(
        () => rig.repository(texts: const []),
      );
      final model = PageReaderViewModel(pages: repository);
      addTearDown(model.dispose);
      tester.view
        ..physicalSize = pageReaderPhone
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(pageReaderApp(model));
      await loaded(tester, model);

      expect(model.status, PageReaderStatus.unavailable);
      expect(pages, findsNothing);
    });
  });

  group('a part that fails', () {
    late FakeMushafPageRepository fake;

    setUp(() {
      fake = FakeMushafPageRepository()
        ..drawings[2] = const Failure(FileHashMismatch('pack', 'pages-01'));
    });
    tearDown(() => fake.dispose());

    testWidgets('shows the integrity alert in place of its page, and the '
        'other pages still show', (tester) async {
      final model = await pump(tester, fake: fake);
      expect(pages, findsOneWidget);
      expect(find.byType(IntegrityAlert), findsNothing);

      await tester.fling(pages, const Offset(300, 0), 1000);
      await loaded(tester, model);
      expect(model.page, 2);
      expect(find.text(_l10n.integrityPackTitle), findsOneWidget);
      expect(pages, findsNothing);

      await tester.fling(
        find.byType(IntegrityAlert),
        const Offset(300, 0),
        1000,
      );
      await loaded(tester, model);
      expect(model.page, 3);
      expect(find.byType(IntegrityAlert), findsNothing);
      expect(pages, findsOneWidget);
    });

    testWidgets('the position bar and page number stay with the page '
        'shown', (tester) async {
      final model = await pump(tester, page: 2, fake: fake);

      expect(model.contentOf(2), isA<PageFailed>());
      expect(footer(tester), arabicDigits(2));
    });
  });

  group('distraction-free mode', () {
    testWidgets('a tap on the page hides the bar and the page number, and a '
        'second shows them', (tester) async {
      await pump(tester);

      await tester.tap(pages);
      await tester.pumpAndSettle();
      expect(find.byType(PositionBar), findsNothing);
      expect(find.byType(PageMark), findsNothing);
      expect(pages, findsOneWidget);

      await tester.tap(pages);
      await tester.pumpAndSettle();
      expect(find.byType(PositionBar), findsOneWidget);
      expect(find.byType(PageMark), findsOneWidget);
    });

    testWidgets('hides the shell\'s tab bar and mini player while it lasts, '
        'and lets go when the reader leaves', (tester) async {
      final chrome = ShellChrome();
      addTearDown(chrome.dispose);
      await pump(tester, chrome: chrome);
      expect(chrome.tabBarVisible, isTrue);

      await tester.tap(pages);
      await tester.pumpAndSettle();
      expect(chrome.tabBarVisible, isFalse);
      expect(chrome.miniPlayerVisible, isFalse);

      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
      expect(chrome.tabBarVisible, isTrue);
      expect(chrome.miniPlayerVisible, isTrue);
    });

    testWidgets('turning the page keeps the mode', (tester) async {
      final model = await pump(tester);
      await tester.tap(pages);
      await tester.pumpAndSettle();

      await tester.fling(pages, const Offset(300, 0), 1000);
      await loaded(tester, model);

      expect(model.page, 2);
      expect(find.byType(PositionBar), findsNothing);
    });
  });
}
