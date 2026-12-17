import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:holyquran/l10n/app_localizations.dart';
import 'package:holyquran/ui/core/l10n/arabic_digits.dart';
import 'package:holyquran/ui/core/reader/page_mark.dart';
import 'package:holyquran/ui/core/shell_chrome.dart';
import 'package:holyquran/ui/core/widgets/ayah_toolbar.dart';
import 'package:holyquran/ui/core/widgets/icon_paths.g.dart';
import 'package:holyquran/ui/core/widgets/reader_player_bar.dart';
import 'package:holyquran/ui/core/widgets/tab_bar.dart' as shell;
import 'package:holyquran/ui/features/mushaf/view_models/mushaf_view_model.dart';
import 'package:holyquran/ui/features/mushaf/views/mushaf_screen.dart';
import 'package:holyquran/ui/features/mushaf/views/mushaf_scroll_view.dart';
import 'package:holyquran/ui/features/mushaf/views/text_scale_fit.dart';
import 'package:provider/provider.dart';

import '../../../../testing/fakes/fake_player_repository.dart';
import '../../../../testing/open_files.dart';
import '../bookmarks/gated_text_repository.dart';
import 'mushaf_harness.dart';
import 'recitation_fixture.dart';

final _l10n = lookupAppLocalizations(const Locale('ar'));

// In a short window (D-298, read as D-295 reads it for the page reader) the
// surah reader holds the shell's tab bar hidden while it shows a text, its
// foot shows the player bar in place of the page number, and its header and
// foot are each held by `TextScaleFit` so that the text keeps its half of
// what lies under the header (D-293), with the real widgets and the real tab
// bar in a shell column.
void main() {
  late Directory root;
  late MushafRig rig;

  setUpAll(() async {
    root = await Directory.systemTemp.createTemp('mushaf_short_window');
    rig = await MushafRig.load(root);
  });
  tearDownAll(() async {
    rig.close();
    expectNoOpenFilesUnder(root);
    await root.delete(recursive: true);
  });

  late FakePlayerRepository player;
  late MushafViewModel viewModel;
  late ShellChrome chrome;
  late ValueNotifier<bool> shown;

  Future<void> open(
    WidgetTester tester,
    Size size, {
    double scale = 1,
    double top = 0,
    bool playing = false,
    bool pristine = false,
    bool loading = false,
  }) async {
    player = FakePlayerRepository();
    chrome = ShellChrome();
    addTearDown(chrome.dispose);
    shown = ValueNotifier(true);
    addTearDown(shown.dispose);
    // A model with no text is unavailable as it opens; one whose reads wait
    // stays loading.
    viewModel = pristine
        ? MushafViewModel()
        : loading
        ? MushafViewModel(
            text: GatedTextRepository(rig.text),
            index: rig.index,
            integrity: rig.integrity,
            address: ayahAt(2, 1),
            player: player,
          )
        : rig.viewModel(address: ayahAt(2, 1), player: player);
    addTearDown(viewModel.dispose);
    // The reader gives the shell back what it holds as it is removed, in a
    // frame of its own: that is done before the shell is disposed.
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    });
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (context, state) => ChangeNotifierProvider.value(
            value: chrome,
            child: ValueListenableBuilder<bool>(
              valueListenable: shown,
              builder: (_, enabled, _) => TickerMode(
                enabled: enabled,
                child: ListenableBuilder(
                  listenable: chrome,
                  builder: (context, _) {
                    final l10n = AppLocalizations.of(context);
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(
                          child: MushafScreen(
                            key: ObjectKey(viewModel),
                            viewModel: viewModel,
                          ),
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
            ),
          ),
        ),
      ],
    );
    addTearDown(router.dispose);
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1
      ..padding = FakeViewPadding(top: top)
      ..viewPadding = FakeViewPadding(top: top);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(readerRouterApp(router, textScale: scale));
    await tester.pumpAndSettle();
    if (playing) {
      player.reach(recitationPlan(), ayahSegment(2, 1));
      await tester.pumpAndSettle();
    }
  }

  Finder tabBar() => find.byType(shell.TabBar);
  Finder text() => find.byType(MushafScrollView);
  Finder bar() => find.byType(ReaderPlayerBar);
  // The page number of the foot as it is drawn; the text carries marks of its
  // own where a page begins.
  Finder mark() => find.descendant(
    of: find.descendant(
      of: find.byType(TextScaleFit).at(1),
      matching: find.byType(PageMark),
    ),
    matching: find.byType(Text),
  );
  // The same number as a screen reader is given it, drawn or not: a node of
  // the semantics tree, which drops one that has no area.
  SemanticsFinder announced() => find.semantics.byLabel(
    _l10n.pageLabel(arabicDigits(viewModel.position!.page)),
  );
  Finder fit(int index) => find.byType(TextScaleFit).at(index);

  // The column the reader draws in, under the status bar.
  Rect column(WidgetTester tester) => tester.getRect(
    find
        .descendant(
          of: find.byType(MushafScreen),
          matching: find.byType(LayoutBuilder),
        )
        .first,
  );

  // What lies under the header, which the text and the foot share.
  double under(WidgetTester tester) =>
      column(tester).height - tester.getSize(fit(0)).height;

  double scaleIn(WidgetTester tester, Finder inside) => MediaQuery.textScalerOf(
    tester.element(
      find.descendant(of: inside, matching: find.byType(Column)).first,
    ),
  ).scale(1);

  Future<void> leaveAndReturn(WidgetTester tester) async {
    shown.value = false;
    await tester.pumpAndSettle();
    expect(chrome.tabBarVisible, isTrue);
    shown.value = true;
    await tester.pumpAndSettle();
    expect(chrome.tabBarVisible, isFalse);
  }

  final rows = <String>[];
  tearDownAll(() {
    // The measured heights, for the report.
    debugPrint(
      'window | top | scale | recitation | column | header | foot | '
      'text | text share of the column under the header | foot scale',
    );
    rows.forEach(debugPrint);
  });

  group('in a short window', () {
    const windows = [(Size(640, 360), 24.0), (Size(844, 390), 0.0)];
    for (final (size, top) in windows) {
      for (final scale in [1.0, 1.3, 2.0]) {
        for (final playing in [false, true]) {
          final name =
              '${size.width.toInt()}x${size.height.toInt()} top ${top.toInt()}, '
              'text scale $scale, ${playing ? 'with' : 'without'} a recitation';
          testWidgets('$name: nothing overflows, the tab bar gives way, the '
              'text keeps its half', (tester) async {
            await open(tester, size, scale: scale, top: top, playing: playing);

            expect(tester.takeException(), isNull);
            expect(chrome.tabBarVisible, isFalse);
            expect(tabBar(), findsNothing);

            final textHeight = tester.getSize(text()).height;
            final under0 = under(tester);
            final footScale = scaleIn(tester, fit(1));
            rows.add(
              '${size.width.toInt()}x${size.height.toInt()} | '
              '${top.toInt()} | $scale | ${playing ? 'yes' : 'no'} | '
              '${column(tester).height.toStringAsFixed(1)} | '
              '${tester.getSize(fit(0)).height.toStringAsFixed(1)} | '
              '${tester.getSize(fit(1)).height.toStringAsFixed(1)} | '
              '${textHeight.toStringAsFixed(1)} | '
              '${(textHeight / under0).toStringAsFixed(2)} | '
              '${footScale.toStringAsFixed(2)}',
            );
            expect(textHeight, greaterThan(0));
            // The header leaves the foot room (D-299) and the foot is held to
            // half of what lies under the header, so the text keeps its half.
            expect(
              textHeight,
              greaterThanOrEqualTo(under0 / 2 - 0.5),
              reason: 'text $textHeight of $under0',
            );
            expect(footScale, inInclusiveRange(1, scale));
            expect(scaleIn(tester, fit(0)), inInclusiveRange(1, scale));

            if (playing) {
              expect(bar(), findsOneWidget);
              expect(mark(), findsNothing);
              expect(chrome.miniPlayerVisible, isFalse);
            } else {
              expect(bar(), findsNothing);
              expect(mark(), findsOneWidget);
              expect(chrome.miniPlayerVisible, isTrue);
            }
          });
        }
      }
    }

    testWidgets('the tab bar is released on leaving and on disposal', (
      tester,
    ) async {
      await open(tester, const Size(640, 360), top: 24);
      expect(chrome.tabBarVisible, isFalse);

      await leaveAndReturn(tester);

      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      expect(chrome.tabBarVisible, isTrue);
    });

    testWidgets('the player bar is a bar the reader draws, with the controls '
        'it needs, while an ayah is selected or the text is not followed', (
      tester,
    ) async {
      await open(tester, const Size(844, 390), playing: true);
      expect(bar(), findsOneWidget);

      viewModel.select(ayahAt(2, 3));
      await tester.pumpAndSettle();
      expect(find.byType(AyahToolbar), findsOneWidget);
      expect(bar(), findsOneWidget);
      expect(tester.takeException(), isNull);
      viewModel.clearSelection();

      await tester.drag(find.byType(CustomScrollView), const Offset(0, -150));
      await tester.pumpAndSettle();
      expect(find.text(_l10n.returnToRecitation), findsOneWidget);
      expect(bar(), findsOneWidget);
      expect(chrome.tabBarVisible, isFalse);
      expect(tester.takeException(), isNull);
    });

    testWidgets('distraction-free keeps the tab bar and the mini player '
        'hidden, with both foot widgets in the tree', (tester) async {
      await open(tester, const Size(844, 390), playing: true);
      final before = tester.getSize(text()).height;

      viewModel.setDistractionFree(true);
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(chrome.tabBarVisible, isFalse);
      expect(chrome.miniPlayerVisible, isFalse);
      expect(find.byType(TextScaleFit), findsNWidgets(2));
      expect(bar(), findsNothing);
      expect(mark(), findsNothing);
      expect(tester.getSize(text()).height, greaterThan(before));

      viewModel.setDistractionFree(false);
      await tester.pumpAndSettle();
      expect(bar(), findsOneWidget);
      expect(chrome.tabBarVisible, isFalse);
      expect(tester.getSize(text()).height, closeTo(before, 0.01));
    });

    testWidgets('stand mode hides the interface as before and gives it back', (
      tester,
    ) async {
      await open(tester, const Size(844, 390), playing: true);

      viewModel.setStandMode(true);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(chrome.tabBarVisible, isFalse);
      expect(chrome.miniPlayerVisible, isFalse);
      expect(bar(), findsNothing);
      expect(mark(), findsNothing);

      viewModel.setStandMode(false);
      await tester.pumpAndSettle();
      expect(bar(), findsOneWidget);
      expect(chrome.tabBarVisible, isFalse);
    });

    testWidgets('a recitation that stops gives the page number back', (
      tester,
    ) async {
      await open(tester, const Size(844, 390), playing: true);
      expect(mark(), findsNothing);

      await player.stop();
      await tester.pumpAndSettle();

      expect(bar(), findsNothing);
      expect(mark(), findsOneWidget);
      expect(chrome.miniPlayerVisible, isTrue);
      expect(chrome.tabBarVisible, isFalse);
    });

    testWidgets('the page number is still read while the player bar holds the '
        'foot, and takes no room', (tester) async {
      final semantics = tester.ensureSemantics();
      await open(tester, const Size(844, 390));
      expect(mark(), findsOneWidget);
      expect(announced(), findsOneWidget);
      final under0 = tester.getSize(fit(1));

      player.reach(recitationPlan(), ayahSegment(2, 1));
      await tester.pumpAndSettle();

      expect(bar(), findsOneWidget);
      expect(mark(), findsNothing);
      expect(announced(), findsOneWidget);
      expect(tester.takeException(), isNull);
      // The number's own padding is not laid out in its place: the foot is
      // the bar's alone.
      expect(
        tester.getSize(fit(1)).height,
        lessThan(under0.height + tester.getSize(bar()).height),
      );

      viewModel.setDistractionFree(true);
      await tester.pumpAndSettle();
      expect(announced(), findsNothing);
      semantics.dispose();
    });

    testWidgets('a short window that is loading or unavailable holds nothing: '
        'the tab bar shows', (tester) async {
      await open(tester, const Size(844, 390), pristine: true);

      expect(viewModel.status, ReaderStatus.unavailable);
      expect(chrome.tabBarVisible, isTrue);
      expect(tabBar(), findsOneWidget);
    });

    testWidgets('a short window while the text loads holds nothing', (
      tester,
    ) async {
      await open(tester, const Size(844, 390), loading: true);

      expect(viewModel.status, ReaderStatus.loading);
      expect(chrome.tabBarVisible, isTrue);
      expect(tabBar(), findsOneWidget);
    });

    testWidgets('a window that turns gives the tab bar back in portrait and '
        'takes it again in landscape', (tester) async {
      await open(tester, const Size(844, 390));
      expect(chrome.tabBarVisible, isFalse);

      tester.view.physicalSize = const Size(390, 844);
      await tester.pumpAndSettle();
      expect(chrome.tabBarVisible, isTrue);
      expect(tabBar(), findsOneWidget);

      tester.view.physicalSize = const Size(844, 390);
      await tester.pumpAndSettle();
      expect(chrome.tabBarVisible, isFalse);
      expect(tabBar(), findsNothing);

      tester.view.physicalSize = const Size(390, 844);
      await tester.pumpAndSettle();
      expect(chrome.tabBarVisible, isTrue);
    });
  });

  group('in a window that is not short', () {
    const portraits = [
      (Size(390, 844), [1.0, 2.0], [false, true]),
      (Size(360, 640), [2.0, 3.0], [true]),
    ];
    for (final (size, scales, recitations) in portraits) {
      for (final scale in scales) {
        for (final playing in recitations) {
          testWidgets(
            '${size.width.toInt()}x${size.height.toInt()}, text scale $scale, '
            '${playing ? 'with' : 'without'} a recitation: the tab bar stays, '
            'the page number stays under the player bar, the text keeps '
            'its half',
            (tester) async {
              await open(tester, size, scale: scale, top: 24, playing: playing);

              expect(tester.takeException(), isNull);
              expect(chrome.tabBarVisible, isTrue);
              expect(tabBar(), findsOneWidget);
              expect(mark(), findsOneWidget);
              expect(bar(), playing ? findsOneWidget : findsNothing);

              final textHeight = tester.getSize(text()).height;
              final under0 = under(tester);
              rows.add(
                '${size.width.toInt()}x${size.height.toInt()} | 24 | $scale | ${playing ? 'yes' : 'no'} | '
                '${column(tester).height.toStringAsFixed(1)} | '
                '${tester.getSize(fit(0)).height.toStringAsFixed(1)} | '
                '${tester.getSize(fit(1)).height.toStringAsFixed(1)} | '
                '${textHeight.toStringAsFixed(1)} | '
                '${(textHeight / under0).toStringAsFixed(2)} | '
                '${scaleIn(tester, fit(1)).toStringAsFixed(2)}',
              );
              expect(textHeight, greaterThanOrEqualTo(under0 / 2 - 0.5));
            },
          );
        }
      }
    }

    testWidgets('the page number is drawn and read once, with or without a '
        'recitation', (tester) async {
      final semantics = tester.ensureSemantics();
      await open(tester, const Size(390, 844), top: 24, playing: true);
      expect(mark(), findsOneWidget);
      expect(announced(), findsOneWidget);
      expect(bar(), findsOneWidget);
      semantics.dispose();
    });

    testWidgets('leaving the reader keeps the tab bar', (tester) async {
      await open(tester, const Size(390, 844), top: 24);
      shown.value = false;
      await tester.pumpAndSettle();
      expect(chrome.tabBarVisible, isTrue);
    });
  });
}
