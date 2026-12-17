import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:holyquran/domain/models/quran_address.dart';
import 'package:holyquran/domain/models/reader_mode.dart';
import 'package:holyquran/l10n/app_localizations.dart';
import 'package:holyquran/routing/routes.dart';
import 'package:holyquran/ui/core/widgets/mode_chips.dart';
import 'package:holyquran/ui/features/mushaf/view_models/mushaf_view_model.dart';
import 'package:holyquran/ui/features/mushaf/view_models/page_reader_view_model.dart';
import 'package:holyquran/ui/features/mushaf/view_models/reader_mode_view_model.dart';
import 'package:holyquran/ui/features/mushaf/views/mushaf_screen.dart';
import 'package:holyquran/ui/features/mushaf/views/page_reader_screen.dart';
import 'package:holyquran/ui/features/mushaf/views/reader_mode_switch.dart';
import 'package:holyquran/utils/result.dart';
import 'package:provider/provider.dart';

import '../../../../testing/fakes/fake_app_settings_repository.dart';
import '../../../../testing/open_files.dart';
import 'mushaf_harness.dart';
import 'page_reader_fakes.dart';
import 'page_reader_rig.dart';

final _l10n = lookupAppLocalizations(const Locale('ar'));

QuranAddress _at(int surah, int ayah) => QuranAddress('hafs', surah, ayah);

// The extras the stub routes were given, in order.
final _extras = <Object?>[];

ScrollPosition modeStrip(WidgetTester tester) => tester
    .state<ScrollableState>(
      find.descendant(
        of: find.byType(ModeChips),
        matching: find.byType(Scrollable),
      ),
    )
    .position;

double modeScale(WidgetTester tester) => MediaQuery.textScalerOf(
  tester.element(
    find
        .descendant(of: find.byType(ModeChips), matching: find.byType(Text))
        .first,
  ),
).scale(1);

// Both chips whole in the strip, the text scale capped to what lets them, and
// not lower than that (the header's own cap, D-299, is a factor of the same
// ladder, so it may only lower it further).
void expectModesFit(WidgetTester tester, double system) {
  expect(tester.takeException(), isNull);
  expect(modeStrip(tester).maxScrollExtent, lessThanOrEqualTo(0.01));
  expect(modeScale(tester), inInclusiveRange(1, system));
  expect(modeScale(tester), lessThan(system));
  final strip = tester.getRect(find.byType(ModeChips));
  for (final label in [_l10n.displayModeSurah, _l10n.displayModePage]) {
    final chip = tester.getRect(
      find.descendant(of: find.byType(ModeChips), matching: find.text(label)),
    );
    expect(strip.left - 0.01, lessThanOrEqualTo(chip.left));
    expect(chip.right, lessThanOrEqualTo(strip.right + 0.01));
  }
}

// The mode switch of RD-04 in both readers: the other mode opens at the ayah
// in view, and the choice is remembered.
void main() {
  late Directory root;
  late MushafRig rig;

  setUpAll(() async {
    root = await Directory.systemTemp.createTemp('reader_mode_switch');
    rig = await MushafRig.load(root);
  });
  tearDownAll(() async {
    rig.close();
    expectNoOpenFilesUnder(root);
    await root.delete(recursive: true);
  });

  setUp(_extras.clear);

  Finder chip(String label) =>
      find.descendant(of: find.byType(ModeChips), matching: find.text(label));

  /// [screen] at `/reader`, over stub routes that record where the app went.
  GoRouter routerOf(Widget screen, List<String> went) => GoRouter(
    initialLocation: '/reader',
    routes: [
      GoRoute(path: '/reader', builder: (context, state) => screen),
      for (final path in [
        '/mushaf/read/:address',
        '/mushaf/page-of/:address',
        '/mushaf/page/:page',
        Routes.mushaf,
      ])
        GoRoute(
          path: path,
          builder: (context, state) {
            went.add(state.uri.path);
            _extras.add(state.extra);
            // A going to the tab itself says that it wants the surah reader.
            if (state.uri.path == Routes.mushaf) {
              expect(state.extra, Routes.surahReaderExtra);
            }
            return const SizedBox();
          },
        ),
    ],
  );

  group('in surah mode', () {
    late FakeAppSettingsRepository settings;
    late List<String> went;

    Future<MushafViewModel> open(
      WidgetTester tester, {
      QuranAddress? address,
    }) async {
      setReaderView(tester);
      settings = FakeAppSettingsRepository();
      went = [];
      final model = rig.viewModel(address: address, settings: settings);
      addTearDown(model.dispose);
      final router = routerOf(
        SizedBox.fromSize(
          size: const Size(readerWidth, readerHeight),
          child: Provider<ReaderModeViewModel?>.value(
            value: ReaderModeViewModel(settings),
            child: MushafScreen(viewModel: model),
          ),
        ),
        went,
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(readerRouterApp(router));
      await tester.pumpAndSettle();
      return model;
    }

    testWidgets('names both modes, surah mode selected, under the bar', (
      tester,
    ) async {
      await open(tester);

      expect(chip(_l10n.displayModeSurah), findsOneWidget);
      expect(chip(_l10n.displayModePage), findsOneWidget);
      final chips = tester.widget<ModeChips>(find.byType(ModeChips));
      expect(chips.selectedIndex, ReaderMode.surah.index);
      expect(chips.label, _l10n.readerModeGroup);
      expect(tester.getSize(find.byType(ModeChips)).height, 48);
    });

    testWidgets('is a radio group named «وضع العرض», surah mode checked', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await open(tester);

      expectModeRadios(tester, checked: ReaderMode.surah);
      handle.dispose();
    });

    testWidgets('page mode opens the page of the first visible ayah and is '
        'remembered', (tester) async {
      final model = await open(tester, address: _at(2, 1));
      final first = model.position!.address;

      await tester.tap(chip(_l10n.displayModePage));
      await tester.pumpAndSettle();

      expect(went, [Routes.mushafPageOf(first)]);
      // The switch keeps the place: the reader it opens saves no position.
      expect(_extras, [Routes.keepsPlaceExtra]);
      expect(settings.readerMode, ReaderMode.page);
    });

    testWidgets('a selected ayah is the one kept', (tester) async {
      final model = await open(tester, address: _at(2, 1));
      model.select(_at(2, 3));
      await tester.pump();

      await tester.tap(chip(_l10n.displayModePage));
      await tester.pumpAndSettle();

      expect(went, [Routes.mushafPageOf(_at(2, 3))]);
    });

    testWidgets('with no ayah known, page mode opens the first page, still '
        'keeping the place', (tester) async {
      final went = <String>[];
      final router = routerOf(
        Provider<ReaderModeViewModel?>.value(
          value: ReaderModeViewModel(FakeAppSettingsRepository()),
          child: const ReaderModeSwitch(mode: ReaderMode.surah, ayah: null),
        ),
        went,
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(readerRouterApp(router));
      await tester.pumpAndSettle();

      await tester.tap(chip(_l10n.displayModePage));
      await tester.pumpAndSettle();

      expect(went, [Routes.mushafPage(1)]);
      expect(_extras, [Routes.keepsPlaceExtra]);
    });

    testWidgets('the chip of the mode shown does nothing', (tester) async {
      await open(tester);

      await tester.tap(chip(_l10n.displayModeSurah));
      await tester.pumpAndSettle();

      expect(went, isEmpty);
      expect(settings.readerMode, ReaderMode.surah);
    });

    testWidgets('is part of the interface that distraction-free mode hides', (
      tester,
    ) async {
      final model = await open(tester);

      model.setDistractionFree(true);
      await tester.pumpAndSettle();

      expect(find.byType(ModeChips), findsNothing);
    });

    testWidgets('stays reachable at 200% text', (tester) async {
      setReaderView(tester);
      settings = FakeAppSettingsRepository();
      final model = rig.viewModel(settings: settings);
      addTearDown(model.dispose);
      await tester.pumpWidget(readerApp(model, textScale: 2));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(
        tester.getSize(find.byType(ModeChips)).height,
        greaterThanOrEqualTo(48),
      );
      expect(chip(_l10n.displayModePage), findsOneWidget);
    });

    for (final width in [390.0, 360.0]) {
      for (final scale in [2.0, 3.0]) {
        testWidgets('both modes stand in ${width.toInt()} wide at x$scale, '
            'without scrolling (D-300)', (tester) async {
          final size = Size(width, readerHeight);
          setReaderView(tester, size);
          final model = rig.viewModel(settings: FakeAppSettingsRepository());
          addTearDown(model.dispose);
          await tester.pumpWidget(
            readerApp(model, textScale: scale, size: size),
          );
          await tester.pumpAndSettle();

          expectModesFit(tester, scale);
        });
      }
    }

    testWidgets('at the least scale the strip is as before', (tester) async {
      setReaderView(tester, const Size(360, readerHeight));
      final model = rig.viewModel(settings: FakeAppSettingsRepository());
      addTearDown(model.dispose);
      await tester.pumpWidget(readerApp(model));
      await tester.pumpAndSettle();

      expect(modeStrip(tester).maxScrollExtent, 0);
      expect(modeScale(tester), 1);
    });
  });

  group('in page mode', () {
    late FakeMushafPageRepository fake;
    late FakeAppSettingsRepository settings;
    late List<String> went;

    Future<PageReaderViewModel> open(WidgetTester tester) async {
      tester.view
        ..physicalSize = pageReaderPhone
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      fake = FakeMushafPageRepository()
        ..spanResults[1] = Ok([spanOf(_at(1, 1)), spanOf(_at(1, 2))])
        ..spanResults[2] = Ok([spanOf(_at(2, 1)), spanOf(_at(2, 2))]);
      addTearDown(fake.dispose);
      settings = FakeAppSettingsRepository(readerMode: ReaderMode.page);
      went = [];
      final model = PageReaderViewModel(pages: fake, index: rig.index);
      addTearDown(model.dispose);
      final router = routerOf(
        SizedBox.fromSize(
          size: pageReaderPhone,
          child: Provider<ReaderModeViewModel?>.value(
            value: ReaderModeViewModel(settings),
            child: PageReaderScreen(viewModel: model),
          ),
        ),
        went,
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(readerRouterApp(router));
      await loaded(tester, model);
      return model;
    }

    for (final width in [390.0, 360.0]) {
      for (final scale in [2.0, 3.0]) {
        testWidgets('both modes stand in ${width.toInt()} wide at x$scale, '
            'without scrolling (D-300)', (tester) async {
          final size = Size(width, 844);
          tester.view
            ..physicalSize = size
            ..devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          fake = FakeMushafPageRepository()
            ..spanResults[1] = Ok([spanOf(_at(1, 1)), spanOf(_at(1, 2))]);
          addTearDown(fake.dispose);
          final model = PageReaderViewModel(pages: fake, index: rig.index);
          addTearDown(model.dispose);
          final router = routerOf(
            SizedBox.fromSize(
              size: size,
              child: PageReaderScreen(viewModel: model),
            ),
            [],
          );
          addTearDown(router.dispose);
          await tester.pumpWidget(readerRouterApp(router, textScale: scale));
          await loaded(tester, model);

          expectModesFit(tester, scale);
        });
      }
    }

    testWidgets('is a radio group named «وضع العرض», page mode checked', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await open(tester);

      expectModeRadios(tester, checked: ReaderMode.page);
      handle.dispose();
    });

    testWidgets('page mode is the one selected, and surah mode opens at the '
        "page's first ayah, remembered", (tester) async {
      await open(tester);
      expect(
        tester.widget<ModeChips>(find.byType(ModeChips)).selectedIndex,
        ReaderMode.page.index,
      );

      await tester.tap(chip(_l10n.displayModeSurah));
      await tester.pumpAndSettle();

      expect(went, [Routes.mushafRead(_at(1, 1))]);
      expect(_extras, [Routes.keepsPlaceExtra]);
      expect(settings.readerMode, ReaderMode.surah);
    });

    testWidgets('the first ayah of the page the reader turned to', (
      tester,
    ) async {
      final model = await open(tester);
      model.turnTo(2);
      await loaded(tester, model);

      await tester.tap(chip(_l10n.displayModeSurah));
      await tester.pumpAndSettle();

      expect(went, [Routes.mushafRead(_at(2, 1))]);
    });

    testWidgets('a selected ayah is the one kept', (tester) async {
      final model = await open(tester);
      model.select(_at(1, 2));
      await tester.pump();

      await tester.tap(chip(_l10n.displayModeSurah));
      await tester.pumpAndSettle();

      expect(went, [Routes.mushafRead(_at(1, 2))]);
    });

    testWidgets('a page with no ayat known leaves it to the tab reader', (
      tester,
    ) async {
      final model = await open(tester);
      fake.spanResults[3] = const Ok([]);
      model.turnTo(3);
      await loaded(tester, model);

      await tester.tap(chip(_l10n.displayModeSurah));
      await tester.pumpAndSettle();

      expect(went, [Routes.mushaf]);
    });

    testWidgets('hides with the rest of the interface, and the page does not '
        'move', (tester) async {
      final model = await open(tester);
      final before = tester.getRect(pages.first);

      model.setDistractionFree(true);
      await tester.pumpAndSettle();

      expect(find.byType(ModeChips), findsNothing);
      expect(tester.getRect(pages.first), before);
    });
  });
}

// The chips as a screen reader meets them: a radio group named for the mode
// choice, each mode a radio with its checked state.
void expectModeRadios(WidgetTester tester, {required ReaderMode checked}) {
  final group = tester.getSemantics(find.byType(ModeChips));
  expect(group.label, _l10n.readerModeGroup);
  expect(group.role, SemanticsRole.radioGroup);
  for (final (index, label) in [
    _l10n.displayModeSurah,
    _l10n.displayModePage,
  ].indexed) {
    expect(
      tester.getSemantics(
        find.descendant(of: find.byType(ModeChips), matching: find.text(label)),
      ),
      matchesSemantics(
        label: label,
        hasCheckedState: true,
        isChecked: index == checked.index,
        isInMutuallyExclusiveGroup: true,
        isFocusable: true,
        hasTapAction: true,
        hasFocusAction: true,
      ),
      reason: label,
    );
  }
}
