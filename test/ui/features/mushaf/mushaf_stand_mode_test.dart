import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:holyquran/domain/models/pack_integrity.dart';
import 'package:holyquran/domain/models/playback_rules.dart';
import 'package:holyquran/domain/models/reading_theme.dart';
import 'package:holyquran/domain/models/ui_level.dart';
import 'package:holyquran/l10n/app_localizations.dart';
import 'package:holyquran/ui/core/reader/gesture_target.dart';
import 'package:holyquran/ui/core/reader/reader_block.dart';
import 'package:holyquran/ui/core/reader/target_geometry.dart';
import 'package:holyquran/ui/core/shell_chrome.dart';
import 'package:holyquran/ui/core/widgets/ayah_toolbar.dart';
import 'package:holyquran/ui/core/widgets/icon_paths.g.dart';
import 'package:holyquran/ui/core/widgets/mini_player.dart';
import 'package:holyquran/ui/core/widgets/position_bar.dart';
import 'package:holyquran/ui/core/widgets/reader_player_bar.dart';
import 'package:holyquran/ui/features/mushaf/view_models/mushaf_view_model.dart';
import 'package:holyquran/ui/features/mushaf/views/mushaf_screen.dart';

import '../../../../testing/fakes/fake_app_settings_repository.dart';
import '../../../../testing/fakes/fake_keep_awake_repository.dart';
import '../../../../testing/fakes/fake_player_repository.dart';
import '../../../../testing/golden.dart';
import '../../../../testing/open_files.dart';
import 'mushaf_harness.dart';
import 'recitation_fixture.dart';

final _l10n = lookupAppLocalizations(const Locale('ar'));

void main() {
  late Directory root;
  late MushafRig rig;

  setUpAll(() async {
    root = await Directory.systemTemp.createTemp('mushaf_stand_mode');
    rig = await MushafRig.load(root);
  });
  tearDownAll(() async {
    rig.close();
    expectNoOpenFilesUnder(root);
    await root.delete(recursive: true);
  });

  late FakePlayerRepository player;
  late FakeKeepAwakeRepository keepAwake;
  late MushafViewModel viewModel;
  late SheetLog sheets;

  void build({UiLevel level = UiLevel.simple}) {
    player = FakePlayerRepository();
    keepAwake = FakeKeepAwakeRepository(settingOn: false);
    viewModel = rig.viewModel(
      address: ayahAt(2, 1),
      player: player,
      keepAwake: keepAwake,
      settings: FakeAppSettingsRepository(level: level),
    );
    addTearDown(viewModel.dispose);
  }

  Future<void> pumpReader(WidgetTester tester) async {
    setReaderView(tester);
    build();
    await tester.pumpWidget(readerApp(viewModel));
    await tester.pumpAndSettle();
  }

  Future<void> pumpRouted(WidgetTester tester, {UiLevel? level}) async {
    setReaderView(tester);
    build(level: level ?? UiLevel.simple);
    sheets = SheetLog();
    final router = sheets.router(viewModel);
    addTearDown(router.dispose);
    await tester.pumpWidget(readerRouterApp(router));
    await tester.pumpAndSettle();
  }

  Future<void> playAyah(WidgetTester tester, int ayah) async {
    player.reach(recitationPlan(), ayahSegment(2, ayah));
    await tester.pumpAndSettle();
  }

  Finder standButton() => find.byWidgetPredicate(
    (widget) => widget is PlayerButton && widget.icon == IconName.mushaf,
  );

  Offset wordPoint(WidgetTester tester) {
    final layout = tester
        .widget<ReaderBlock>(find.byType(ReaderBlock).first)
        .layout;
    final origin = tester.getTopLeft(find.byType(ReaderBlock).first);
    final rect = TargetGeometry.of(layout).words.values
        .firstWhere((r) => (origin + r.center).dy < readerHeight - 160);
    return origin + rect.center;
  }

  Future<void> enterStand(WidgetTester tester) async {
    await playAyah(tester, 2);
    await tester.tap(standButton());
    await tester.pumpAndSettle();
    expect(viewModel.standMode, isTrue);
  }

  group('the button', () {
    testWidgets('shows only while the player bar does', (tester) async {
      await pumpReader(tester);
      expect(standButton(), findsNothing);

      await playAyah(tester, 2);
      expect(find.byType(ReaderPlayerBar), findsOneWidget);
      expect(standButton(), findsOneWidget);

      viewModel.setDistractionFree(true);
      await tester.pumpAndSettle();
      expect(find.byType(ReaderPlayerBar), findsNothing);
      expect(standButton(), findsNothing);
    });

    testWidgets('is read as «وضع الحامل» and turns stand mode on', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await pumpReader(tester);
      await playAyah(tester, 2);
      expect(find.bySemanticsLabel(_l10n.standMode), findsOneWidget);
      expect(_l10n.standMode, 'وضع الحامل');

      await tester.tap(find.bySemanticsLabel(_l10n.standMode));
      await tester.pumpAndSettle();

      expect(viewModel.standMode, isTrue);
      expect(find.byType(ReaderPlayerBar), findsNothing);
      expect(find.byType(PositionBar), findsNothing);
      expect(keepAwake.standActive, isTrue);
      semantics.dispose();
    });
  });

  group('while it is on', () {
    testWidgets('a tap on the margin leaves it and the interface returns', (
      tester,
    ) async {
      await pumpReader(tester);
      await enterStand(tester);

      await tester.tapAt(const Offset(6, 300));
      await tester.pumpAndSettle();

      expect(viewModel.standMode, isFalse);
      expect(find.byType(PositionBar), findsOneWidget);
      expect(find.byType(ReaderPlayerBar), findsOneWidget);
      expect(keepAwake.standActive, isFalse);
    });

    testWidgets('a long press changes nothing and selects nothing', (
      tester,
    ) async {
      await pumpReader(tester);
      await enterStand(tester);

      await tester.longPressAt(wordPoint(tester));
      await tester.pumpAndSettle();

      expect(viewModel.standMode, isTrue);
      expect(viewModel.selectedAyah, isNull);
      expect(find.byType(AyahToolbar), findsNothing);
    });

    testWidgets('a tap on a word leaves it and opens no word sheet', (
      tester,
    ) async {
      await pumpRouted(tester, level: UiLevel.study);
      await enterStand(tester);

      await tester.tapAt(wordPoint(tester));
      await tester.pumpAndSettle();

      expect(viewModel.standMode, isFalse);
      expect(sheets.opened, isEmpty);
      expect(viewModel.selectedAyah, isNull);
      expect(viewModel.distractionFree, isFalse);
    });

    testWidgets('stopping the recitation ends it', (tester) async {
      await pumpReader(tester);
      await enterStand(tester);

      await player.stop();
      await tester.pumpAndSettle();

      expect(viewModel.standMode, isFalse);
      expect(find.byType(PositionBar), findsOneWidget);
      expect(find.byType(ReaderPlayerBar), findsNothing);
      expect(keepAwake.standActive, isFalse);
    });

    testWidgets(
      'a queued plan taking over from the one that ended does not end '
      'it',
      (tester) async {
        await pumpReader(tester);
        await enterStand(tester);

        await player.handOver(
          recitationPlan(),
          ayahSegment(2, 1),
          between: () async {
            await tester.pump();
            expect(viewModel.standMode, isTrue);
            expect(keepAwake.standActive, isTrue);
          },
        );
        await tester.pumpAndSettle();

        expect(viewModel.standMode, isTrue);
        expect(keepAwake.standActive, isTrue);
        expect(find.byType(PositionBar), findsNothing);
        expect(find.byType(ReaderPlayerBar), findsNothing);

        await player.stop();
        await tester.pumpAndSettle();
        expect(viewModel.standMode, isFalse);
        expect(keepAwake.standActive, isFalse);
      },
    );

    testWidgets('the last plan ending, with nothing queued, ends it', (
      tester,
    ) async {
      await pumpReader(tester);
      await enterStand(tester);

      player.state = player.state.copyWith(
        playing: false,
        stopReason: () => StopReason.endOfPlan,
      );
      await tester.pumpAndSettle();

      expect(viewModel.standMode, isFalse);
      expect(keepAwake.standActive, isFalse);
    });

    testWidgets('the pack becoming unavailable ends it and the tab bar '
        'returns', (tester) async {
      final chrome = ShellChrome();
      addTearDown(chrome.dispose);
      setReaderView(tester);
      build();
      await tester.pumpWidget(readerApp(viewModel, chrome: chrome));
      await tester.pumpAndSettle();
      await enterStand(tester);
      expect(chrome.tabBarVisible, isFalse);
      addTearDown(
        () => rig.integrity.report(MushafRig.packId, const IntegrityOk()),
      );

      rig.integrity.report(MushafRig.packId, const IntegrityRepairing());
      await tester.pumpAndSettle();

      expect(viewModel.status, ReaderStatus.unavailable);
      expect(viewModel.standMode, isFalse);
      expect(keepAwake.standActive, isFalse);
      expect(chrome.tabBarVisible, isTrue);
    });

    testWidgets('removing the screen ends it', (tester) async {
      await pumpReader(tester);
      await enterStand(tester);

      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();

      expect(viewModel.standMode, isFalse);
      expect(keepAwake.standActive, isFalse);
    });

    testWidgets('pausing the recitation does not end it', (tester) async {
      await pumpReader(tester);
      await enterStand(tester);

      await player.pause();
      await tester.pumpAndSettle();

      expect(viewModel.standMode, isTrue);
    });

    testWidgets('a recitation that moves to the next ayah does not end it', (
      tester,
    ) async {
      await pumpReader(tester);
      await enterStand(tester);

      player.reach(recitationPlan(), ayahSegment(2, 3), index: 1);
      await tester.pumpAndSettle();

      expect(viewModel.standMode, isTrue);
    });

    testWidgets('leaving the reader ends it', (tester) async {
      final shown = ValueNotifier(true);
      addTearDown(shown.dispose);
      setReaderView(tester);
      build();
      await tester.pumpWidget(readerApp(viewModel, shown: shown));
      await tester.pumpAndSettle();
      await enterStand(tester);

      shown.value = false;
      await tester.pumpAndSettle();

      expect(viewModel.standMode, isFalse);
      expect(keepAwake.standActive, isFalse);
    });
  });

  group('the app in the background (D-267)', () {
    late ShellChrome chrome;

    setUp(() {
      chrome = ShellChrome();
      addTearDown(chrome.dispose);
    });

    Future<void> pumpWithChrome(WidgetTester tester) async {
      setReaderView(tester);
      build();
      await tester.pumpWidget(readerApp(viewModel, chrome: chrome));
      await tester.pumpAndSettle();
      await enterStand(tester);
      expect(keepAwake.standActive, isTrue);
      expect(chrome.tabBarVisible, isFalse);
    }

    Future<void> lifecycle(
      WidgetTester tester,
      List<AppLifecycleState> states,
    ) async {
      for (final state in states) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await tester.pumpAndSettle();
    }

    for (final (name, states) in [
      (
        'paused',
        [
          AppLifecycleState.inactive,
          AppLifecycleState.hidden,
          AppLifecycleState.paused,
        ],
      ),
      ('hidden', [AppLifecycleState.inactive, AppLifecycleState.hidden]),
    ]) {
      testWidgets('$name keeps stand mode and only releases the claim', (
        tester,
      ) async {
        await pumpWithChrome(tester);

        await lifecycle(tester, states);

        expect(viewModel.standMode, isTrue);
        expect(keepAwake.standActive, isFalse);
        expect(chrome.tabBarVisible, isTrue);

        await lifecycle(tester, [
          AppLifecycleState.hidden,
          AppLifecycleState.inactive,
          AppLifecycleState.resumed,
        ]);

        expect(viewModel.standMode, isTrue);
        expect(keepAwake.standActive, isTrue);
        expect(chrome.tabBarVisible, isFalse);
        expect(find.byType(PositionBar), findsNothing);
        expect(find.byType(ReaderPlayerBar), findsNothing);
      });
    }

    testWidgets('inactive changes nothing', (tester) async {
      await pumpWithChrome(tester);

      await lifecycle(tester, [AppLifecycleState.inactive]);

      expect(viewModel.standMode, isTrue);
      expect(keepAwake.standActive, isTrue);
      expect(chrome.tabBarVisible, isFalse);
      expect(find.byType(PositionBar), findsNothing);
    });

    testWidgets('a recitation stopped meanwhile ends it', (tester) async {
      await pumpWithChrome(tester);
      await lifecycle(tester, [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
      ]);

      await player.stop();
      await tester.pumpAndSettle();

      expect(viewModel.standMode, isFalse);
      expect(keepAwake.standActive, isFalse);

      await lifecycle(tester, [
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]);

      expect(viewModel.standMode, isFalse);
      expect(keepAwake.standActive, isFalse);
      expect(chrome.tabBarVisible, isTrue);
      expect(find.byType(PositionBar), findsOneWidget);
    });

    testWidgets('a route covering the reader meanwhile ends it on return', (
      tester,
    ) async {
      setReaderView(tester);
      build();
      await tester.pumpWidget(
        goldenApp(ReadingTheme.paper, const Text('home')),
      );
      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      unawaited(
        navigator.push(
          MaterialPageRoute<void>(
            builder: (_) => SizedBox.fromSize(
              size: const Size(readerWidth, readerHeight),
              child: MushafScreen(viewModel: viewModel),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await enterStand(tester);
      await lifecycle(tester, [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
      ]);
      expect(viewModel.standMode, isTrue);

      unawaited(
        navigator.push(
          MaterialPageRoute<void>(builder: (_) => const Text('covering')),
        ),
      );
      // Frames are off in the background: the route change is read on the
      // first frame after the app returns.
      await lifecycle(tester, [
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]);

      expect(viewModel.standMode, isFalse);
      expect(keepAwake.standActive, isFalse);
    });
  });

  group('Android back', () {
    testWidgets('leaves stand mode first and the reader on the second', (
      tester,
    ) async {
      setReaderView(tester);
      build();
      await tester.pumpWidget(
        goldenApp(ReadingTheme.paper, const Text('home')),
      );
      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      unawaited(
        navigator.push(
          MaterialPageRoute<void>(
            builder: (_) => SizedBox.fromSize(
              size: const Size(readerWidth, readerHeight),
              child: MushafScreen(viewModel: viewModel),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await enterStand(tester);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(viewModel.standMode, isFalse);
      expect(find.byType(MushafScreen), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(MushafScreen), findsNothing);
      expect(find.text('home'), findsOneWidget);
    });

    testWidgets('leaves stand mode and does not pop at the root of the '
        "mushaf tab's branch", (tester) async {
      setReaderView(tester);
      build();
      final router = GoRouter(
        initialLocation: '/mushaf',
        routes: [
          StatefulShellRoute.indexedStack(
            builder: (context, state, shell) => shell,
            branches: [
              StatefulShellBranch(
                routes: [
                  GoRoute(
                    path: '/mushaf',
                    builder: (context, state) => SizedBox.fromSize(
                      size: const Size(readerWidth, readerHeight),
                      child: MushafScreen(viewModel: viewModel),
                    ),
                  ),
                ],
              ),
              StatefulShellBranch(
                routes: [
                  GoRoute(
                    path: '/home',
                    builder: (context, state) => const Text('home'),
                  ),
                ],
              ),
            ],
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(readerRouterApp(router));
      await tester.pumpAndSettle();
      await enterStand(tester);

      final handled = await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      expect(handled, isTrue);
      expect(viewModel.standMode, isFalse);
      expect(find.byType(MushafScreen), findsOneWidget);
      expect(router.routeInformationProvider.value.uri.path, '/mushaf');
      expect(find.byType(PositionBar), findsOneWidget);
    });

    testWidgets('leaves the reader at once when it is not in stand mode', (
      tester,
    ) async {
      setReaderView(tester);
      build();
      await tester.pumpWidget(
        goldenApp(ReadingTheme.paper, const Text('home')),
      );
      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      unawaited(
        navigator.push(
          MaterialPageRoute<void>(
            builder: (_) => SizedBox.fromSize(
              size: const Size(readerWidth, readerHeight),
              child: MushafScreen(viewModel: viewModel),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      expect(find.byType(MushafScreen), findsNothing);
    });
  });

  group('the view model', () {
    test('a tap leaves stand mode and does nothing else', () async {
      build();
      await viewModel.open.execute();
      viewModel.setStandMode(true);

      final word = viewModel.tap(WordTarget(ayahAt(2, 1)), wordSheet: true);

      expect(word, isNull);
      expect(viewModel.standMode, isFalse);
      expect(viewModel.selectedAyah, isNull);
      expect(viewModel.distractionFree, isFalse);
      expect(viewModel.follow.following, isTrue);
    });

    test('a tap on a marker leaves it without selecting', () async {
      build();
      await viewModel.open.execute();
      viewModel.setStandMode(true);

      viewModel.tap(MarkerTarget(ayahAt(2, 2)), wordSheet: false);

      expect(viewModel.standMode, isFalse);
      expect(viewModel.selectedAyah, isNull);
    });

    test('a long press neither leaves it nor selects', () async {
      build();
      await viewModel.open.execute();
      viewModel.setStandMode(true);

      viewModel.longPress(WordTarget(ayahAt(2, 1)));
      viewModel.longPress(MarkerTarget(ayahAt(2, 2)));

      expect(viewModel.standMode, isTrue);
      expect(viewModel.selectedAyah, isNull);
    });

    test('leaving the reader only releases the claim', () async {
      build();
      await viewModel.open.execute();
      viewModel.setStandMode(true);
      expect(keepAwake.standActive, isTrue);

      await viewModel.leave();

      expect(viewModel.standMode, isTrue);
      expect(keepAwake.standActive, isFalse);

      await viewModel.open.execute();
      expect(keepAwake.standActive, isTrue);
    });

    test('a recitation that stops ends it, one that pauses does not', () async {
      build();
      await viewModel.open.execute();
      player.reach(recitationPlan(), ayahSegment(2, 2));
      viewModel.setStandMode(true);

      await player.pause();
      expect(viewModel.standMode, isTrue);

      await player.stop();
      expect(viewModel.standMode, isFalse);
      expect(viewModel.follow.heard, isNull);
    });

    test(
      'a queued plan taking over keeps stand mode and what is heard',
      () async {
        build();
        await viewModel.open.execute();
        player.reach(recitationPlan(), ayahSegment(2, 2));
        viewModel.setStandMode(true);
        final standing = <bool>[];
        Future<void> seen() async {
          standing.add(viewModel.standMode && keepAwake.standActive);
        }

        await player.handOver(
          recitationPlan(),
          ayahSegment(2, 3),
          between: seen,
        );
        standing.add(viewModel.standMode && keepAwake.standActive);

        expect(standing, [true, true, true, true]);
        expect(viewModel.follow.heard, ayahAt(2, 3));
      },
    );

    test('the last plan ending, with nothing queued, ends it', () async {
      build();
      await viewModel.open.execute();
      player.reach(recitationPlan(), ayahSegment(2, 2));
      viewModel.setStandMode(true);

      player.state = player.state.copyWith(
        playing: false,
        stopReason: () => StopReason.endOfPlan,
      );

      expect(viewModel.standMode, isFalse);
      expect(viewModel.follow.heard, isNull);
    });

    test('a plan replaced at the ayah being heard does not end it', () async {
      build();
      await viewModel.open.execute();
      player.reach(recitationPlan(), ayahSegment(2, 2));
      viewModel.setStandMode(true);

      player.reach(recitationPlan(), ayahSegment(2, 2));

      expect(viewModel.standMode, isTrue);
    });

    test(
      'notifies twice when it is left by a tap: the follower, then itself',
      () async {
        build();
        await viewModel.open.execute();
        viewModel.setStandMode(true);
        var notified = 0;
        viewModel.addListener(() => notified++);

        viewModel.tap(const MarginTarget(), wordSheet: false);

        expect(notified, 2);
        expect(viewModel.standMode, isFalse);
      },
    );
  });
}
