import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/l10n/app_localizations.dart';
import 'package:holyquran/ui/core/shell_chrome.dart';
import 'package:holyquran/ui/core/widgets/reader_player_bar.dart';
import 'package:holyquran/ui/features/mushaf/view_models/page_reader_view_model.dart';
import 'package:holyquran/utils/result.dart';
import 'package:provider/provider.dart';

import '../../../../testing/fakes/fake_player_repository.dart';
import 'mushaf_harness.dart';
import 'page_reader_rig.dart';
import 'page_reader_touch_rig.dart';
import 'recitation_fixture.dart';

final _l10n = lookupAppLocalizations(const Locale('ar'));

// The page reader draws the reader's own player bar under the page's foot
// while a recitation it can name plays or is paused, in place of the shell's
// mini player (D-290), as the surah reader does.
void main() {
  late Directory root;
  late PagesRig rig;

  setUpAll(() async {
    root = await Directory.systemTemp.createTemp('page_reader_player_bar');
    rig = await PagesRig.load(root);
  });
  tearDownAll(() async {
    await rig.close();
    await root.delete(recursive: true);
  });

  late FakePlayerRepository player;
  late PageReaderViewModel model;
  late PageReaderTouch touch;
  late ShellChrome chrome;
  late ValueNotifier<bool> tab;

  Future<void> pumpReader(WidgetTester tester, {double textScale = 1}) async {
    tester.view
      ..physicalSize = pageReaderPhone
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final pack = fakeWithAyat();
    for (var number = 1; number <= 3; number++) {
      pack.pages[ayah(number)] = const Ok(5);
    }
    addTearDown(pack.dispose);
    player = FakePlayerRepository();
    chrome = ShellChrome();
    addTearDown(chrome.dispose);
    tab = ValueNotifier(true);
    addTearDown(tab.dispose);
    model = PageReaderViewModel(
      pages: pack,
      index: rig.index,
      page: 5,
      player: player,
    );
    addTearDown(model.dispose);
    touch = PageReaderTouch(model);
    addTearDown(touch.router.dispose);
    await tester.pumpWidget(
      ValueListenableBuilder<bool>(
        valueListenable: tab,
        builder: (_, enabled, _) => ChangeNotifierProvider.value(
          value: chrome,
          child: TickerMode(
            enabled: enabled,
            child: readerRouterApp(touch.router, textScale: textScale),
          ),
        ),
      ),
    );
    await loaded(tester, model);
  }

  Finder bar() => find.byType(ReaderPlayerBar);

  Future<void> playAyah(WidgetTester tester, int number) async {
    player.reach(recitationPlan(), ayahSegment(1, number));
    await tester.pumpAndSettle();
  }

  group('the player bar in page mode', () {
    testWidgets('shows what is recited while it plays or is paused', (
      tester,
    ) async {
      await pumpReader(tester);
      expect(bar(), findsNothing);
      expect(chrome.miniPlayerVisible, isTrue);

      await playAyah(tester, 2);
      final shownBar = tester.widget<ReaderPlayerBar>(bar());
      expect(shownBar.ayah, 2);
      expect(shownBar.reciter, 'Synthetic reciter');
      expect(shownBar.playing, isTrue);
      expect(shownBar.surah.verbatim, 'Synthetic surah 1');

      await player.pause();
      await tester.pumpAndSettle();
      expect(bar(), findsOneWidget);
      expect(tester.widget<ReaderPlayerBar>(bar()).playing, isFalse);
    });

    testWidgets('stands under the foot of the page, in the reader\'s column', (
      tester,
    ) async {
      await pumpReader(tester);
      await playAyah(tester, 2);

      final foot = tester.getRect(find.byKey(const ValueKey('foot')));
      final page = tester.getRect(pages.first);
      final barRect = tester.getRect(bar());
      expect(page.bottom, lessThanOrEqualTo(foot.top));
      expect(foot.bottom, lessThanOrEqualTo(barRect.top));
      expect(barRect.bottom, lessThanOrEqualTo(pageReaderPhone.height));
    });

    testWidgets('follows the heard ayah', (tester) async {
      await pumpReader(tester);
      final plan = recitationPlan();
      player.reach(plan, ayahSegment(1, 2));
      await tester.pumpAndSettle();
      player.reach(plan, ayahSegment(1, 3), index: 1);
      await tester.pumpAndSettle();

      expect(tester.widget<ReaderPlayerBar>(bar()).ayah, 3);
    });

    testWidgets('is gone once playback stops, and the page grows back', (
      tester,
    ) async {
      await pumpReader(tester);
      final before = tester.getRect(pages.first);
      await playAyah(tester, 2);

      await player.stop();
      await tester.pumpAndSettle();

      expect(bar(), findsNothing);
      expect(chrome.miniPlayerVisible, isTrue);
      expect(tester.getRect(pages.first), before);
    });

    testWidgets('is none for a recitation served as whole surahs', (
      tester,
    ) async {
      await pumpReader(tester);
      player.reach(recitationPlan(boundaries: false), surahSegment(1));
      await tester.pumpAndSettle();

      expect(bar(), findsNothing);
      expect(chrome.miniPlayerVisible, isTrue);
    });

    testWidgets('takes the mini player\'s place, and gives it back when the '
        'reader is covered by another screen, and holds it again when it '
        'is shown', (tester) async {
      await pumpReader(tester);
      await playAyah(tester, 2);
      expect(chrome.miniPlayerVisible, isFalse);

      unawaited(touch.router.push('/other'));
      await tester.pumpAndSettle();
      expect(chrome.miniPlayerVisible, isTrue);

      touch.router.pop();
      await tester.pumpAndSettle();
      expect(bar(), findsOneWidget);
      expect(chrome.miniPlayerVisible, isFalse);
    });

    testWidgets('gives the mini player back when the tab is switched', (
      tester,
    ) async {
      await pumpReader(tester);
      await playAyah(tester, 2);
      expect(chrome.miniPlayerVisible, isFalse);

      tab.value = false;
      await tester.pumpAndSettle();
      expect(chrome.miniPlayerVisible, isTrue);

      tab.value = true;
      await tester.pumpAndSettle();
      expect(chrome.miniPlayerVisible, isFalse);
    });

    testWidgets('gives the mini player back when the reader is popped', (
      tester,
    ) async {
      await pumpReader(tester);
      await playAyah(tester, 2);
      expect(chrome.miniPlayerVisible, isFalse);

      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();

      expect(chrome.miniPlayerVisible, isTrue);
    });

    testWidgets('its buttons act on the player', (tester) async {
      final semantics = tester.ensureSemantics();
      await pumpReader(tester);
      await playAyah(tester, 2);

      await tester.tap(find.bySemanticsLabel(_l10n.playerPause));
      await tester.pumpAndSettle();
      expect(player.commands, ['pause']);
      expect(find.bySemanticsLabel(_l10n.playerPlay), findsOneWidget);

      await tester.tap(find.bySemanticsLabel(_l10n.playerPlay));
      await tester.pumpAndSettle();
      expect(player.commands, ['pause', 'resume']);

      await tester.tap(find.bySemanticsLabel(_l10n.playerNextAyah));
      await tester.pumpAndSettle();
      expect(player.commands.last, 'nextAyah');
      semantics.dispose();
    });

    testWidgets('has no stand-mode button', (tester) async {
      final semantics = tester.ensureSemantics();
      await pumpReader(tester);
      await playAyah(tester, 2);

      expect(tester.widget<ReaderPlayerBar>(bar()).onStandMode, isNull);
      expect(find.bySemanticsLabel(_l10n.standMode), findsNothing);
      semantics.dispose();
    });

    testWidgets('is hidden in distraction-free mode without moving the page, '
        'and a tap brings it back', (tester) async {
      await pumpReader(tester);
      await playAyah(tester, 2);
      final page = tester.getRect(pages.first);
      final foot = tester.getRect(find.byKey(const ValueKey('foot')));

      model.setDistractionFree(true);
      await tester.pumpAndSettle();
      expect(bar(), findsNothing);
      expect(chrome.miniPlayerVisible, isFalse);
      expect(tester.getRect(pages.first), page);
      expect(tester.getRect(find.byKey(const ValueKey('foot'))), foot);

      // A tap off the ayat, in the corner of the page's box.
      await tester.tapAt(tester.getTopLeft(pages.first) + const Offset(2, 2));
      await tester.pumpAndSettle();
      expect(model.distractionFree, isFalse);
      expect(bar(), findsOneWidget);
      expect(tester.getRect(pages.first), page);
    });

    testWidgets('lays out at 200% text without overflow', (tester) async {
      await pumpReader(tester, textScale: 2);
      await playAyah(tester, 2);

      expect(bar(), findsOneWidget);
      expect(tester.getRect(pages.first).height, greaterThan(0));
      expect(tester.takeException(), isNull);
    });
  });
}
