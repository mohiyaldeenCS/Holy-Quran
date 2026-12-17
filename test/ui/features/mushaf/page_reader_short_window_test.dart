import 'dart:async';
import 'dart:io';

import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/domain/models/pack_failure.dart';
import 'package:holyquran/domain/models/pack_text.dart';
import 'package:holyquran/domain/models/pages_failure.dart';
import 'package:holyquran/l10n/app_localizations.dart';
import 'package:holyquran/ui/core/metrics/reader_screen_metrics.dart';
import 'package:holyquran/ui/core/reader/page_mark.dart';
import 'package:holyquran/ui/core/shell_chrome.dart';
import 'package:holyquran/ui/core/widgets/ayah_toolbar.dart';
import 'package:holyquran/ui/core/widgets/icon_paths.g.dart';
import 'package:holyquran/ui/core/widgets/mini_player.dart';
import 'package:holyquran/ui/core/widgets/position_bar.dart';
import 'package:holyquran/ui/core/widgets/reader_player_bar.dart';
import 'package:holyquran/ui/core/widgets/tab_bar.dart' as shell;
import 'package:holyquran/ui/features/mushaf/view_models/page_reader_view_model.dart';
import 'package:holyquran/ui/features/mushaf/views/page_reader_stage.dart';
import 'package:holyquran/ui/features/mushaf/views/text_scale_fit.dart';
import 'package:holyquran/utils/result.dart';
import 'package:provider/provider.dart';

import '../../../../testing/fakes/fake_player_repository.dart';
import '../../../../testing/open_files.dart';
import 'mushaf_harness.dart';
import 'page_reader_fakes.dart';
import 'page_reader_rig.dart';
import 'page_reader_touch_rig.dart';
import 'recitation_fixture.dart';

final _l10n = lookupAppLocalizations(const Locale('ar'));

// In a short window (D-295), one under `pageShortHeight` below the status
// bar, the page reader holds the shell's tab bar hidden while it shows a
// page (the mini player stays unless the reader holds a running recitation,
// D-296, whose controls it draws once an ayah is heard),
// and the player bar stands in the foot band instead of under it, so
// that the page box keeps at least half of the column under the header
// (D-293) in landscape too, with the shell, while a recitation plays.
void main() {
  const windows = [Size(640, 360), Size(844, 390), Size(915, 412)];

  late Directory root;
  late PagesRig rig;
  late PageReaderViewModel model;
  late PageReaderTouch touch;
  late FakePlayerRepository player;
  late ShellChrome chrome;
  late ValueNotifier<bool> tab;

  setUpAll(() async {
    root = await Directory.systemTemp.createTemp('page_reader_short_window');
    rig = await PagesRig.load(root);
  });
  tearDownAll(() async {
    await rig.close();
    expectNoOpenFilesUnder(root);
    await root.delete(recursive: true);
  });

  // [wholeSurah] is a plan of whole surahs: no ayah is heard, so the reader
  // has no surah name for its player bar and draws none.
  Future<void> play(WidgetTester tester, {bool wholeSurah = false}) async {
    if (wholeSurah) {
      player.reach(recitationPlan(boundaries: false), surahSegment(1));
    } else {
      player.reach(recitationPlan(), ayahSegment(1, 1));
    }
    await tester.pumpAndSettle();
  }

  // The reader as the shell holds it: the chrome provided, and the real tab
  // bar under the reader only while the chrome shows it. [fake] stands for a
  // pack that does not serve, [inShell] false for a reader outside any shell.
  Future<void> open(
    WidgetTester tester,
    Size size, {
    double scale = 1,
    bool inShell = true,
    bool playing = false,
    bool wholeSurah = false,
    bool mini = false,
    FakeMushafPageRepository? fake,
    EdgeInsets padding = EdgeInsets.zero,
  }) async {
    final pack = fake ?? fakeWithAyat();
    for (var number = 1; number <= 3; number++) {
      pack.pages[ayah(number)] = const Ok(5);
    }
    addTearDown(pack.dispose);
    player = FakePlayerRepository();
    chrome = ShellChrome();
    addTearDown(chrome.dispose);
    tab = ValueNotifier(true);
    addTearDown(tab.dispose);
    // The reader gives the shell back what it holds as it is removed, in a
    // frame of its own: that is done before the shell is disposed.
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    });
    model = PageReaderViewModel(
      pages: pack,
      index: rig.index,
      page: 5,
      player: player,
    );
    addTearDown(model.dispose);
    touch = PageReaderTouch(
      model,
      around: !inShell
          ? null
          : (context, reader) => ChangeNotifierProvider.value(
              value: chrome,
              child: ListenableBuilder(
                listenable: chrome,
                builder: (context, _) {
                  final l10n = AppLocalizations.of(context);
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(child: reader),
                      // As the shell draws it above the tab bar while the
                      // chrome shows it.
                      if (mini && chrome.miniPlayerVisible)
                        MiniPlayer(
                          surah: PackText.fromPack(l10n.sampleSurahName),
                          ayah: 1,
                          speed: l10n.gallerySpeed,
                          playing: true,
                        ),
                      if (chrome.tabBarVisible)
                        shell.TabBar(
                          items: [
                            shell.TabBarItem(IconName.home, l10n.tabHome),
                            shell.TabBarItem(IconName.mushaf, l10n.tabMushaf),
                            shell.TabBarItem(IconName.listen, l10n.tabListen),
                            shell.TabBarItem(IconName.study, l10n.tabStudy),
                            shell.TabBarItem(IconName.more, l10n.tabMore),
                          ],
                          currentIndex: 1,
                          onSelected: (_) {},
                          semanticLabel: l10n.mainNavigationLabel,
                        ),
                    ],
                  );
                },
              ),
            ),
    );
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1
      ..padding = FakeViewPadding(top: padding.top)
      ..viewPadding = FakeViewPadding(top: padding.top);
    addTearDown(tester.view.reset);
    addTearDown(touch.router.dispose);
    await tester.pumpWidget(
      ValueListenableBuilder<bool>(
        valueListenable: tab,
        builder: (_, enabled, _) => TickerMode(
          enabled: enabled,
          child: readerRouterApp(touch.router, textScale: scale),
        ),
      ),
    );
    await loaded(tester, model);
    if (playing || wholeSurah) await play(tester, wholeSurah: wholeSurah);
  }

  Finder deck() => find.byKey(const ValueKey('deck'));
  Finder foot() => find.byKey(const ValueKey('foot'));
  Finder bar() => find.byType(ReaderPlayerBar);
  Finder tabBar() => find.byType(shell.TabBar);
  Finder toolbar() => find.byType(AyahToolbar);
  Finder mark() => find.byType(PageMark);
  Finder way() => find.text(_l10n.returnToRecitation);

  double scaleOf(WidgetTester tester, Finder of) =>
      MediaQuery.textScalerOf(tester.element(of)).scale(1);

  Offset tapPoint(WidgetTester tester) =>
      tester.getTopLeft(pages.first) +
      camera(tester).rectOf(firstAyahBox).center;

  // What a screen reader is given inside [inside].
  Set<String> readIn(WidgetTester tester, Finder inside) {
    final area = tester.getRect(inside);
    final labels = <String>{};
    void walk(SemanticsNode node, Matrix4 toScreen) {
      final matrix = node.transform == null
          ? toScreen
          : (toScreen.clone()..multiply(node.transform!));
      if (area.overlaps(MatrixUtils.transformRect(matrix, node.rect))) {
        labels.add(node.getSemanticsData().label);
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
    return labels;
  }

  // Hidden holders are laid out and not painted, touched or read.
  bool shown(Finder of) => of.hitTestable().evaluate().isNotEmpty;

  final padded = ReaderScreenMetrics.playerBarPadding.vertical;
  final plainBand =
      ReaderScreenMetrics.pageFootPadding.vertical + AyahToolbar.height;

  group('in a short window', () {
    for (final size in windows) {
      for (final inShell in [true, false]) {
        for (final playing in [false, true]) {
          for (final scale in [1.0, 2.0]) {
            testWidgets('at ${size.width.toInt()}x${size.height.toInt()}, '
                '${inShell ? 'with' : 'without'} the shell, '
                '${playing ? 'with' : 'without'} a recitation, text scale '
                '${scale.toInt()}: the page keeps its half, the bar stands in '
                'the band', (tester) async {
              await open(
                tester,
                size,
                scale: scale,
                inShell: inShell,
                playing: playing,
              );

              expect(tester.takeException(), isNull);
              if (inShell) {
                expect(chrome.tabBarVisible, isFalse);
                expect(chrome.miniPlayerVisible, equals(!playing));
                expect(tabBar(), findsNothing);
              }
              final stage = tester.getRect(find.byType(PageReaderStage));
              final box = tester.getRect(deck());
              final band = tester.getRect(foot());
              expect(box.height, greaterThan(0));
              expect(
                box.height,
                greaterThanOrEqualTo(stage.height / 2 - 0.5),
                reason: 'box ${box.height} of ${stage.height}',
              );
              expect(box.bottom, lessThanOrEqualTo(band.top + 0.01));
              expect(band.bottom, closeTo(stage.bottom, 0.01));

              final markScale = scaleOf(tester, mark());
              expect(markScale, inInclusiveRange(1, scale));
              if (playing) {
                final rect = tester.getRect(bar());
                expect(rect.top, greaterThanOrEqualTo(band.top - 0.01));
                expect(rect.bottom, lessThanOrEqualTo(band.bottom + 0.01));
                expect(band.height, closeTo(rect.height + padded, 0.01));
                expect(scaleOf(tester, bar()), inInclusiveRange(1, scale));
                expect(shown(bar()), isTrue);
                expect(shown(mark()), isFalse);
              } else {
                expect(bar(), findsNothing);
                expect(band.height, greaterThanOrEqualTo(plainBand));
                expect(shown(mark()), isTrue);
              }
            });
          }
        }
      }
    }

    // A recitation the reader draws no player bar for leaves the shell's mini
    // player in place: the tab bar alone is held hidden (D-295).
    for (final size in const [Size(640, 360), Size(844, 390)]) {
      for (final scale in [1.0, 2.0]) {
        testWidgets('at ${size.width.toInt()}x${size.height.toInt()}, text '
            'scale ${scale.toInt()}, a recitation with no player bar of the '
            'reader\'s: the mini player shows, the tab bar does not, nothing '
            'overflows', (tester) async {
          await open(tester, size, scale: scale, wholeSurah: true, mini: true);

          expect(model.hasPlayerBar, isFalse);
          expect(tester.takeException(), isNull);
          expect(chrome.tabBarVisible, isFalse);
          expect(tabBar(), findsNothing);
          expect(chrome.miniPlayerVisible, isTrue);
          expect(find.byType(MiniPlayer), findsOneWidget);
          expect(bar(), findsNothing);
          // The header and the mini player leave the page what they leave:
          // the box may be empty, as in any window this low, and nothing
          // raises.
          expect(tester.getSize(deck()).height, greaterThanOrEqualTo(0));
        });
      }
    }

    testWidgets('a recitation the reader draws a player bar for hides the '
        'mini player and the tab bar, and a recitation that goes back to '
        'having none gives the mini player back', (tester) async {
      await open(tester, const Size(844, 390), playing: true, mini: true);
      expect(model.hasPlayerBar, isTrue);
      expect(chrome.tabBarVisible, isFalse);
      expect(chrome.miniPlayerVisible, isFalse);
      expect(find.byType(MiniPlayer), findsNothing);

      player.reach(recitationPlan(boundaries: false), surahSegment(1));
      await tester.pumpAndSettle();

      expect(model.hasPlayerBar, isFalse);
      expect(chrome.tabBarVisible, isFalse);
      expect(chrome.miniPlayerVisible, isTrue);
      expect(find.byType(MiniPlayer), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    // D-296: the mini player is hidden from the plan's publication, and the
    // reader draws no bar until it hears an ayah.
    for (final size in const [Size(844, 390), Size(640, 360), Size(390, 844)]) {
      for (final scale in [1.0, 2.0]) {
        testWidgets('at ${size.width.toInt()}x${size.height.toInt()}, text '
            'scale ${scale.toInt()}, between a plan\'s start and its first '
            'segment the mini player and the bar are both absent, the page '
            'box keeps its half, and the bar comes with the segment', (
          tester,
        ) async {
          await open(tester, size, scale: scale, mini: true);
          expect(chrome.miniPlayerVisible, isTrue);
          expect(find.byType(MiniPlayer), findsOneWidget);

          void keepsHalf(String reason) {
            final stage = tester.getRect(find.byType(PageReaderStage));
            expect(
              tester.getSize(deck()).height,
              greaterThanOrEqualTo(stage.height / 2 - 0.5),
              reason: reason,
            );
          }

          // The player holds the segment of the plan before, which the
          // follower ignores.
          player.reach(recitationPlan(), ayahSegment(1, 1));
          await tester.pumpAndSettle();
          await player.stop();
          await tester.pumpAndSettle();
          expect(chrome.miniPlayerVisible, isTrue);

          final plan = recitationPlan();
          player.publish(plan);
          for (var frame = 0; frame < 5; frame++) {
            await tester.pump(const Duration(milliseconds: 16));
            expect(model.holdsPlayer, isTrue);
            expect(model.hasPlayerBar, isFalse);
            expect(chrome.miniPlayerVisible, isFalse);
            expect(find.byType(MiniPlayer), findsNothing);
            expect(bar(), findsNothing);
            keepsHalf('frame $frame');
          }
          await tester.pumpAndSettle();
          expect(chrome.miniPlayerVisible, isFalse);
          expect(bar(), findsNothing);
          keepsHalf('settled');

          player.reach(plan, ayahSegment(1, 1));
          await tester.pumpAndSettle();
          expect(model.hasPlayerBar, isTrue);
          expect(chrome.miniPlayerVisible, isFalse);
          expect(find.byType(MiniPlayer), findsNothing);
          expect(bar(), findsOneWidget);
          keepsHalf('with the bar');
          expect(tester.takeException(), isNull);

          await player.stop();
          await tester.pumpAndSettle();
          expect(model.holdsPlayer, isFalse);
          expect(chrome.miniPlayerVisible, isTrue);
          expect(bar(), findsNothing);
        });
      }
    }

    testWidgets('a plan of whole surahs, from its start to its segment, never '
        'hides the mini player', (tester) async {
      await open(tester, const Size(844, 390), mini: true);

      final plan = recitationPlan(boundaries: false);
      player.publish(plan);
      await tester.pumpAndSettle();
      expect(model.holdsPlayer, isFalse);
      expect(chrome.miniPlayerVisible, isTrue);

      player.reach(plan, surahSegment(1));
      await tester.pumpAndSettle();
      expect(model.holdsPlayer, isFalse);
      expect(chrome.miniPlayerVisible, isTrue);
      expect(find.byType(MiniPlayer), findsOneWidget);
      expect(bar(), findsNothing);
    });

    testWidgets('a heard ayah without a surah name draws no bar and leaves '
        'the mini player shown (D-296)', (tester) async {
      await open(tester, const Size(844, 390), mini: true);

      final plan = recitationPlan();
      player.publish(plan);
      player.reach(plan, ayahSegment(999, 1));
      await tester.pumpAndSettle();

      expect(model.playerSurahName, isNull);
      expect(model.holdsPlayer, isFalse);
      expect(chrome.miniPlayerVisible, isTrue);
      expect(find.byType(MiniPlayer), findsOneWidget);
      expect(bar(), findsNothing);
    });

    testWidgets('a plan of whole surahs published over a plan with ayah '
        'boundaries gives the mini player back before any segment', (
      tester,
    ) async {
      await open(tester, const Size(844, 390), mini: true);

      player.publish(recitationPlan());
      await tester.pumpAndSettle();
      expect(model.holdsPlayer, isTrue);
      expect(chrome.miniPlayerVisible, isFalse);

      player.publish(recitationPlan(boundaries: false));
      await tester.pumpAndSettle();
      expect(model.holdsPlayer, isFalse);
      expect(chrome.miniPlayerVisible, isTrue);
      expect(find.byType(MiniPlayer), findsOneWidget);
      expect(bar(), findsNothing);
    });

    testWidgets('a hand-over to a queued plan keeps the mini player hidden '
        'and the bar drawn in every step', (tester) async {
      await open(tester, const Size(844, 390), playing: true, mini: true);
      expect(bar(), findsOneWidget);

      await player.handOver(
        recitationPlan(),
        ayahSegment(1, 2),
        between: () async {
          await tester.pump();
          expect(chrome.miniPlayerVisible, isFalse);
          expect(find.byType(MiniPlayer), findsNothing);
        },
      );
      await tester.pumpAndSettle();

      expect(bar(), findsOneWidget);
      expect(chrome.miniPlayerVisible, isFalse);
    });

    testWidgets('distraction-free hides the mini player of a recitation the '
        'reader draws no bar for, and showing the interface gives it back', (
      tester,
    ) async {
      await open(tester, const Size(844, 390), wholeSurah: true, mini: true);
      expect(chrome.miniPlayerVisible, isTrue);

      model.setDistractionFree(true);
      await tester.pumpAndSettle();
      expect(chrome.tabBarVisible, isFalse);
      expect(chrome.miniPlayerVisible, isFalse);

      model.setDistractionFree(false);
      await tester.pumpAndSettle();
      expect(chrome.tabBarVisible, isFalse);
      expect(chrome.miniPlayerVisible, isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a status bar over the window counts against it: under a 24 '
        'inset, 561 is short and 562 is not', (tester) async {
      await open(
        tester,
        const Size(360, 561),
        padding: const EdgeInsets.only(top: 24),
      );
      expect(chrome.tabBarVisible, isFalse);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();

      await open(
        tester,
        const Size(360, 562),
        padding: const EdgeInsets.only(top: 24),
      );
      expect(chrome.tabBarVisible, isTrue);
      expect(tabBar(), findsOneWidget);
    });
  });

  group('the band at 844x390 with a recitation', () {
    const landscape = Size(844, 390);

    testWidgets('holds one thing at a time, in the order of D-295, and '
        'neither the deck nor the band moves', (tester) async {
      final semantics = tester.ensureSemantics();
      await open(tester, landscape, playing: true);
      final deckRect = tester.getRect(deck());
      final band = tester.getRect(foot());
      final finger = tapPoint(tester);
      void unmoved() {
        expect(tester.getRect(deck()), deckRect);
        expect(tester.getRect(foot()), band);
        expect(tester.takeException(), isNull);
      }

      // Following: the bar, and neither the number nor the way back.
      expect(shown(bar()), isTrue);
      expect(shown(mark()), isFalse);
      expect(shown(way()), isFalse);
      expect(readIn(tester, foot()), contains(_l10n.playerPause));
      unmoved();

      // A page turned by hand: the way back, and the bar neither painted nor
      // read.
      await tester.fling(pages.first, const Offset(400, 0), 1000);
      await loaded(tester, model);
      expect(model.showReturn, isTrue);
      expect(shown(way()), isTrue);
      expect(shown(bar()), isFalse);
      expect(shown(mark()), isFalse);
      expect(readIn(tester, foot()), isNot(contains(_l10n.playerPause)));
      unmoved();

      // A selection takes the band, and clearing it brings the way back.
      model.select(ayah(1));
      await tester.pumpAndSettle();
      expect(shown(toolbar()), isTrue);
      expect(shown(way()), isFalse);
      expect(shown(bar()), isFalse);
      unmoved();
      model.clearSelection();
      await tester.pumpAndSettle();
      expect(shown(way()), isTrue);
      expect(shown(toolbar()), isFalse);
      unmoved();

      // Following again: the bar, and a selection over it comes and goes.
      await tester.tap(way());
      await loaded(tester, model);
      expect(model.showReturn, isFalse);
      expect(shown(bar()), isTrue);
      expect(shown(way()), isFalse);
      unmoved();
      await tester.tapAt(finger);
      await tester.pumpAndSettle();
      expect(model.selectedAyah, isNotNull);
      expect(shown(toolbar()), isTrue);
      expect(shown(bar()), isFalse);
      expect(readIn(tester, foot()), isNot(contains(_l10n.playerPause)));
      unmoved();
      model.clearSelection();
      await tester.pumpAndSettle();
      expect(shown(bar()), isTrue);
      expect(shown(toolbar()), isFalse);
      unmoved();

      // Distraction-free keeps the height and shows only a toolbar.
      model.setDistractionFree(true);
      await tester.pumpAndSettle();
      expect(shown(bar()), isFalse);
      expect(shown(mark()), isFalse);
      expect(shown(way()), isFalse);
      expect(find.byType(PositionBar), findsNothing);
      expect(chrome.tabBarVisible, isFalse);
      unmoved();
      model.select(ayah(1));
      await tester.pumpAndSettle();
      expect(shown(toolbar()), isTrue);
      unmoved();
      model.clearSelection();
      model.setDistractionFree(false);
      await tester.pumpAndSettle();
      expect(shown(bar()), isTrue);
      expect(chrome.tabBarVisible, isFalse);
      unmoved();
      semantics.dispose();
    });

    testWidgets('a recitation that stops gives the band its page number, and '
        'the band is as tall as the toolbar needs', (tester) async {
      await open(tester, landscape, playing: true);
      final deckRect = tester.getRect(deck());

      await player.stop();
      await tester.pumpAndSettle();

      expect(bar(), findsNothing);
      expect(shown(mark()), isTrue);
      expect(chrome.miniPlayerVisible, isTrue);
      expect(tester.getRect(foot()).height, greaterThanOrEqualTo(plainBand));
      expect(
        tester.getRect(deck()).height,
        greaterThanOrEqualTo(deckRect.height),
      );
      expect(tester.takeException(), isNull);
    });
  });

  group('the shell\'s tab bar and mini player', () {
    const landscape = Size(844, 390);

    testWidgets('the tab bar is held hidden while the reader shows a page in a '
        'short window, the mini player is not held, and the tab bar is given '
        'back when it is disposed', (tester) async {
      await open(tester, landscape);
      expect(chrome.tabBarVisible, isFalse);
      expect(chrome.miniPlayerVisible, isTrue);

      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();

      expect(chrome.tabBarVisible, isTrue);
      expect(chrome.miniPlayerVisible, isTrue);
    });

    testWidgets('are given back when the reader is covered, and held again '
        'when it is shown', (tester) async {
      await open(tester, landscape);

      unawaited(touch.router.push('/other'));
      await tester.pumpAndSettle();
      expect(chrome.tabBarVisible, isTrue);
      expect(chrome.miniPlayerVisible, isTrue);

      touch.router.pop();
      await tester.pumpAndSettle();
      expect(chrome.tabBarVisible, isFalse);
      expect(chrome.miniPlayerVisible, isTrue);
    });

    testWidgets('are given back when the tab is left, and held again when '
        'it is returned to', (tester) async {
      await open(tester, landscape);

      tab.value = false;
      await tester.pumpAndSettle();
      expect(chrome.tabBarVisible, isTrue);
      expect(chrome.miniPlayerVisible, isTrue);

      tab.value = true;
      await tester.pumpAndSettle();
      expect(chrome.tabBarVisible, isFalse);
    });

    testWidgets('are given back when the window stops being short, and held '
        'again when it is', (tester) async {
      await open(tester, landscape);
      expect(chrome.tabBarVisible, isFalse);

      tester.view.physicalSize = const Size(390, 844);
      await tester.pumpAndSettle();
      expect(chrome.tabBarVisible, isTrue);
      expect(tabBar(), findsOneWidget);
      expect(chrome.miniPlayerVisible, isTrue);

      tester.view.physicalSize = landscape;
      await tester.pumpAndSettle();
      expect(chrome.tabBarVisible, isFalse);
      expect(tabBar(), findsNothing);
    });

    testWidgets('keep hiding while a selection or distraction-free mode '
        'asks too, and the tab bar stays hidden when it ends', (tester) async {
      await open(tester, landscape);

      model.setDistractionFree(true);
      await tester.pumpAndSettle();
      expect(chrome.tabBarVisible, isFalse);
      model.setDistractionFree(false);
      await tester.pumpAndSettle();
      expect(chrome.tabBarVisible, isFalse);
    });

    testWidgets('are not held while the pack is not served: the download '
        'prompt shows', (tester) async {
      final fake = FakeMushafPageRepository()
        ..layoutResult = const Failure(PagesPackNotInstalled());
      await open(tester, landscape, fake: fake);

      expect(model.status, PageReaderStatus.unavailable);
      expect(chrome.tabBarVisible, isTrue);
      expect(tabBar(), findsOneWidget);
    });

    testWidgets('are not held while the integrity alert shows', (tester) async {
      final fake = FakeMushafPageRepository()
        ..layoutResult = const Failure(SignatureRejected('pack'));
      await open(tester, landscape, fake: fake);

      expect(model.status, PageReaderStatus.failed);
      expect(chrome.tabBarVisible, isTrue);
      expect(tabBar(), findsOneWidget);
    });
  });

  group('in a window that is not short', () {
    for (final size in [const Size(360, 640), const Size(390, 844)]) {
      for (final scale in [1.0, 2.0]) {
        for (final playing in [false, true]) {
          testWidgets(
            'at ${size.width.toInt()}x${size.height.toInt()}, text scale '
            '${scale.toInt()}, ${playing ? 'with' : 'without'} a recitation: '
            'the tab bar shows, the bar stands under the band, the page '
            'keeps its half',
            (tester) async {
              await open(tester, size, scale: scale, playing: playing);

              expect(tester.takeException(), isNull);
              expect(chrome.tabBarVisible, isTrue);
              expect(tabBar(), findsOneWidget);
              expect(chrome.miniPlayerVisible, !playing);
              final stage = tester.getRect(find.byType(PageReaderStage));
              final box = tester.getRect(deck());
              final band = tester.getRect(foot());
              expect(box.height, greaterThan(0));
              expect(box.height, greaterThanOrEqualTo(stage.height / 2 - 0.5));
              if (playing) {
                expect(
                  tester.getRect(bar()).top,
                  greaterThanOrEqualTo(band.bottom - 0.01),
                );
              }
            },
          );
        }
      }
    }
  });

  group('the threshold', () {
    testWidgets('is the measured sum at 360x640, scale 1: header + tab bar '
        '+ 2 x (foot band + padded player bar)', (tester) async {
      await open(tester, const Size(360, 640), playing: true);

      final header = tester.getRect(find.byType(PageReaderStage)).top;
      final tabHeight = tester.getSize(tabBar()).height;
      final bandHeight = tester.getSize(foot()).height;
      final barHeight = tester.getSize(bar()).height + padded;

      expect(
        header + tabHeight + 2 * (bandHeight + barHeight),
        closeTo(ReaderScreenMetrics.pageShortHeight, 0.5),
      );
    });

    testWidgets('360x538 is not short', (tester) async {
      await open(tester, const Size(360, 538));
      expect(chrome.tabBarVisible, isTrue);
    });

    testWidgets('360x537 is short', (tester) async {
      await open(tester, const Size(360, 537));
      expect(chrome.tabBarVisible, isFalse);
    });

    testWidgets('360x300 does not overflow and keeps a page box', (
      tester,
    ) async {
      await open(tester, const Size(360, 300), playing: true);

      expect(tester.takeException(), isNull);
      expect(tester.getSize(deck()).height, greaterThan(0));
    });
  });

  group('the text scale fit', () {
    testWidgets('at 360x640, scale 3, with a recitation, the page box keeps '
        'its half after the first frame and one more', (tester) async {
      final pack = fakeWithAyat();
      addTearDown(pack.dispose);
      player = FakePlayerRepository();
      model = PageReaderViewModel(
        pages: pack,
        index: rig.index,
        page: 5,
        player: player,
      );
      addTearDown(model.dispose);
      player.reach(recitationPlan(), ayahSegment(1, 1));
      touch = PageReaderTouch(model);
      tester.view
        ..physicalSize = const Size(360, 640)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      addTearDown(touch.router.dispose);
      await tester.pumpWidget(readerRouterApp(touch.router, textScale: 3));

      // The frame that first shows the page, and the one after it.
      var frames = 0;
      while (find.byType(PageReaderStage).evaluate().isEmpty && frames < 500) {
        frames++;
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump();
      }
      void keepsHalf() {
        final stage = tester.getSize(find.byType(PageReaderStage)).height;
        expect(
          tester.getSize(deck()).height,
          greaterThanOrEqualTo(stage / 2 - 0.5),
        );
      }

      keepsHalf();
      await tester.pump();
      keepsHalf();
      expect(tester.takeException(), isNull);
    });

    testWidgets('at 390x844, scale 3, with the shell, hiding the interface '
        'never shrinks the page box, in any frame', (tester) async {
      await open(tester, const Size(390, 844), scale: 3, playing: true);
      final before = tester.getSize(deck()).height;

      model.setDistractionFree(true);
      for (var frame = 0; frame < 30; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
        expect(
          tester.getSize(deck()).height,
          greaterThanOrEqualTo(before - 0.01),
          reason: 'frame $frame',
        );
      }
      await tester.pumpAndSettle();
      expect(tester.getSize(deck()).height, greaterThanOrEqualTo(before));

      model.setDistractionFree(false);
      for (var frame = 0; frame < 30; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
        expect(
          tester.getSize(deck()).height,
          greaterThanOrEqualTo(before - 0.01),
          reason: 'frame $frame after showing again',
        );
      }
      expect(tester.takeException(), isNull);
    });

    for (final size in const [Size(360, 640), Size(844, 390)]) {
      testWidgets('at ${size.width.toInt()}x${size.height.toInt()}, scale 3, '
          'a player bar that appears is held to half in every frame, the '
          'first one included', (tester) async {
        await open(tester, size, scale: 3);
        void keepsHalf(String reason) {
          final stage = tester.getSize(find.byType(PageReaderStage)).height;
          expect(
            tester.getSize(deck()).height,
            greaterThanOrEqualTo(stage / 2 - 0.5),
            reason: reason,
          );
        }

        keepsHalf('before the recitation');
        player.reach(recitationPlan(), ayahSegment(1, 1));
        for (var frame = 0; frame < 40; frame++) {
          await tester.pump(const Duration(milliseconds: 16));
          keepsHalf('frame $frame');
        }
        expect(bar(), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }

    for (final scale in [2.0, 3.0]) {
      for (final playing in [false, true]) {
        testWidgets(
          'at 360x300, scale ${scale.toInt()}, ${playing ? 'with' : 'without'} '
          'a recitation: the band\'s and the bar\'s text scale never go '
          'below 1',
          (tester) async {
            await open(
              tester,
              const Size(360, 300),
              scale: scale,
              playing: playing,
            );

            expect(scaleOf(tester, foot()), greaterThanOrEqualTo(1));
            if (playing) {
              expect(scaleOf(tester, bar()), greaterThanOrEqualTo(1));
            }
            expect(tester.takeException(), isNull);
          },
        );
      }
    }

    for (final playing in [false, true]) {
      testWidgets('at 360x300, scale 1, ${playing ? 'with' : 'without'} a '
          'recitation: the band\'s whole content is laid out within its box, '
          'nothing is clipped', (tester) async {
        await open(tester, const Size(360, 300), playing: playing);

        final fit = tester.getRect(find.byType(TextScaleFit).last);
        final band = tester.getRect(foot());
        expect(band.top, greaterThanOrEqualTo(fit.top - 0.01));
        expect(band.bottom, lessThanOrEqualTo(fit.bottom + 0.01));
        if (playing) {
          final rect = tester.getRect(bar());
          expect(rect.top, greaterThanOrEqualTo(fit.top - 0.01));
          expect(rect.bottom, lessThanOrEqualTo(fit.bottom + 0.01));
        }
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('the band\'s scale grows back after playback stops', (
      tester,
    ) async {
      await open(tester, const Size(390, 844), scale: 3, playing: true);
      final capped = scaleOf(tester, mark());
      expect(capped, lessThan(3));

      await player.stop();
      await tester.pumpAndSettle();

      expect(bar(), findsNothing);
      expect(scaleOf(tester, mark()), greaterThan(capped));
      expect(tester.takeException(), isNull);
    });
  });
}
