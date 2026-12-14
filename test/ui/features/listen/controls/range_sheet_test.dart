import 'dart:async';

import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:holyquran/data/repositories/player_repository.dart';
import 'package:holyquran/domain/models/playback_plan.dart';
import 'package:holyquran/domain/models/playback_range.dart';
import 'package:holyquran/domain/models/player_state.dart';
import 'package:holyquran/domain/models/recitation.dart';
import 'package:holyquran/domain/models/repeat_mode.dart';
import 'package:holyquran/routing/routes.dart';
import 'package:holyquran/ui/core/widgets/button.dart';
import 'package:holyquran/ui/core/widgets/mode_chips.dart';
import 'package:holyquran/ui/core/widgets/stepper.dart';
import 'package:holyquran/ui/features/listen/view_models/controls/range_sheet_view_model.dart';

import '../../../../../testing/fakes/fake_player_repository.dart';
import 'controls_harness.dart';

void main() {
  final index = syntheticIndex();
  final builder = syntheticBuilder(index);

  RangeSheetViewModel viewModel(FakePlayerRepository player) =>
      RangeSheetViewModel(player: player, builder: builder, index: index);

  group('RangeSheetViewModel', () {
    test('starts where playback is, in each kind of range', () {
      final vm = viewModel(
        playerAt(planOf(builder, WholeSurah(1)), segment: 3),
      );
      expect(vm.kinds, RangeKind.values);
      final values = {
        for (final kind in RangeKind.values) kind: (vm..selectKind(kind)).value,
      };
      expect(values, {
        RangeKind.ayah: 4,
        RangeKind.page: 2,
        RangeKind.juz: 1,
        RangeKind.hizb: 2,
        RangeKind.surah: 1,
        RangeKind.surahSet: 1,
        RangeKind.toEndOfMushaf: 4,
      });
    });

    test('keeps each number within its bounds', () {
      final vm = viewModel(
        playerAt(planOf(builder, WholeSurah(1)), segment: 0),
      );
      final bounds = {
        for (final kind in RangeKind.values)
          kind: () {
            vm
              ..selectKind(kind)
              ..setValue(0);
            final low = vm.value;
            vm.setValue(1000);
            return (vm.min, low, vm.max, vm.value);
          }(),
      };
      expect(bounds, {
        RangeKind.ayah: (1, 1, 4, 4),
        RangeKind.page: (1, 1, 4, 4),
        RangeKind.juz: (1, 1, 2, 2),
        RangeKind.hizb: (1, 1, 4, 4),
        RangeKind.surah: (1, 1, 3, 3),
        RangeKind.surahSet: (1, 1, 3, 3),
        RangeKind.toEndOfMushaf: (1, 1, 4, 4),
      });
    });

    test('plays the range picked, keeping repeat and silence', () async {
      final player = playerAt(
        planOf(
          builder,
          WholeSurah(2),
          repeat: RepeatMode(RepeatUnit.ayah, 3),
          silence: const Duration(seconds: 4),
        ),
        segment: 4,
      );
      final vm = viewModel(player)..selectKind(RangeKind.hizb);
      expect(await vm.play(), isTrue);
      final plan = player.state.plan!;
      expect((plan.range as WholeHizb).hizb, 3);
      expect(plan.repeat, RepeatMode(RepeatUnit.ayah, 3));
      expect(plan.silence, const Duration(seconds: 4));
      expect(player.commands, ['play 0']);
    });

    test('builds an ayah, a page, a juz and a hizb', () {
      final vm = viewModel(
        playerAt(planOf(builder, WholeSurah(1)), segment: 2),
      );
      expect((vm.range as SingleAyah).ayah, at(1, 3));
      vm.selectKind(RangeKind.page);
      expect(vm.range, isA<PageSpan>().having((r) => r.first, 'first', 1));
      vm.selectKind(RangeKind.juz);
      expect(vm.range, isA<WholeJuz>().having((r) => r.juz, 'juz', 1));
      vm.selectKind(RangeKind.hizb);
      expect(vm.range, isA<WholeHizb>().having((r) => r.hizb, 'hizb', 2));
      vm.selectKind(RangeKind.surah);
      expect(vm.range, isA<WholeSurah>().having((r) => r.surah, 'surah', 1));
    });

    test('builds runs of ayat, pages and surahs, and to the end of the '
        'mushaf (AU-02)', () {
      final vm = viewModel(
        playerAt(planOf(builder, WholeSurah(1)), segment: 1),
      );
      expect(vm.end, 2);
      vm.setEnd(4);
      expect(
        vm.range,
        isA<AyahSpan>()
            .having((r) => r.range.start, 'start', at(1, 2))
            .having((r) => r.range.end, 'end', at(1, 4)),
      );
      vm
        ..selectKind(RangeKind.page)
        ..setEnd(3);
      expect(
        vm.range,
        isA<PageSpan>()
            .having((r) => r.first, 'first', 1)
            .having((r) => r.last, 'last', 3),
      );
      vm
        ..selectKind(RangeKind.surahSet)
        ..setEnd(3);
      expect(vm.surahName?.verbatim, 'Synthetic surah 1');
      expect(vm.endSurahName?.verbatim, 'Synthetic surah 3');
      expect(
        vm.range,
        isA<SurahSet>().having((r) => r.surahs, 'surahs', [1, 2, 3]),
      );
      vm.selectKind(RangeKind.toEndOfMushaf);
      expect(vm.end, isNull);
      expect(vm.endSurahName, isNull);
      expect(
        vm.range,
        isA<ToEndOfMushaf>().having((r) => r.from, 'from', at(1, 2)),
      );
      vm.selectKind(RangeKind.juz);
      expect(vm.end, isNull);
    });

    test('a run ends no earlier than it starts', () {
      final vm = viewModel(
        playerAt(planOf(builder, WholeSurah(1)), segment: 0),
      );
      vm
        ..setEnd(2)
        ..setValue(4);
      expect(vm.end, 4);
      vm.setEnd(1);
      expect(vm.end, 4);
      vm.setValue(1);
      expect(vm.end, 4);
      expect(vm.range, isA<AyahSpan>());
    });

    test('plays a run of surahs', () async {
      final player = playerAt(planOf(builder, WholeSurah(1)), segment: 0);
      final vm = viewModel(player)
        ..selectKind(RangeKind.surahSet)
        ..setEnd(2);
      expect(await vm.play(), isTrue);
      expect(
        player.state.plan!.range,
        isA<SurahSet>().having((r) => r.surahs, 'surahs', [1, 2]),
      );
    });

    test('a surah picked goes on into the next ones as the plan did', () async {
      final player = playerAt(
        planOf(builder, WholeSurah(1), continueToNextSurah: true),
        segment: 1,
      );
      final vm = viewModel(player)
        ..selectKind(RangeKind.surah)
        ..setValue(2);
      await vm.play();
      final plan = player.state.plan!;
      expect(plan.continuesToNextSurah, isTrue);
      expect(plan.recitation, syntheticRecitation());
      expect(plan.segments.map((s) => s.address.surah).toSet(), {2, 3});
      // The other kinds end where they end.
      await (vm..selectKind(RangeKind.hizb)).play();
      expect(player.state.plan!.continuesToNextSurah, isFalse);
    });

    test('a surah picked stops at its end when the plan did', () async {
      final player = playerAt(planOf(builder, WholeSurah(1)), segment: 1);
      await (viewModel(player)
            ..selectKind(RangeKind.surah)
            ..setValue(2))
          .play();
      final plan = player.state.plan!;
      expect(plan.continuesToNextSurah, isFalse);
      expect(plan.segments.map((s) => s.address.surah).toSet(), {2});
    });

    group('on a plan of surah files that went on into surah 18', () {
      final long = longIndex(20);
      final longBuilder = syntheticBuilder(long);
      final surahFiles = syntheticRecitation(unit: RecitationUnit.surah);
      final plan = planOf(
        longBuilder,
        WholeSurah(17),
        recitation: surahFiles,
        continueToNextSurah: true,
      );

      RangeSheetViewModel opened(FakePlayerRepository player) =>
          RangeSheetViewModel(
            player: player,
            builder: longBuilder,
            index: long,
          );

      test('opens at surah 18 though no ayah was followed', () {
        final player = playerAt(plan, segment: 1);
        expect(player.state.ayah, isNull);
        final vm = opened(player);
        expect(vm.kinds, [RangeKind.surah, RangeKind.surahSet]);
        expect(vm.value, 18);
      });

      test('opens at surah 18 over an ayah left by an earlier plan', () {
        final vm = opened(playerAt(plan, segment: 1, ayah: at(5, 2)));
        expect(vm.value, 18);
      });
    });

    test('a play the player refuses reports false', () async {
      final player = playerAt(planOf(builder, WholeSurah(1)), segment: 0)
        ..playFailure = Exception('refused');
      final vm = viewModel(player)..selectKind(RangeKind.juz);
      expect(await vm.play(), isFalse);
      expect(player.commands, isEmpty);
      expect(await vm.play(), isTrue);
    });

    test('plays with the plan playing at play time, not at opening', () async {
      final player = playerAt(planOf(builder, WholeSurah(1)), segment: 0);
      final vm = viewModel(player);
      final other = syntheticRecitation(unit: RecitationUnit.surah);
      player.state = player.state.copyWith(
        plan: planOf(builder, WholeSurah(3), recitation: other),
      );
      // Hizb 1 is part of surah 1, which the new recitation cannot play.
      vm.selectKind(RangeKind.hizb);
      expect(await vm.play(), isFalse);
      expect(player.commands, isEmpty);
    });

    test('offers whole surahs only from surah files without timing', () {
      final vm = viewModel(
        playerAt(
          planOf(
            builder,
            WholeSurah(1),
            recitation: syntheticRecitation(unit: RecitationUnit.surah),
          ),
          segment: 0,
        ),
      );
      expect(vm.kinds, [RangeKind.surah, RangeKind.surahSet]);
      expect(vm.kind, RangeKind.surah);
    });

    test('a second play while the first runs starts nothing', () async {
      final player = playerAt(planOf(builder, WholeSurah(1)), segment: 0);
      final vm = viewModel(player);
      expect(await Future.wait([vm.play(), vm.play()]), [true, false]);
      expect(player.commands, ['play 0']);
      expect(await vm.play(), isTrue);
      expect(player.commands, ['play 0', 'play 0']);
    });

    test('offers nothing before any plan', () async {
      final player = playerAt(null);
      final vm = viewModel(player);
      expect(vm.kinds, isEmpty);
      expect(await vm.play(), isFalse);
      expect(player.commands, isEmpty);
    });
  });

  group('RangeSheet', () {
    testWidgets('picks a page with the stepper and plays it', (tester) async {
      final player = playerAt(planOf(builder, WholeSurah(1)), segment: 0);
      final app = ControlsApp(player: player, builder: builder, index: index);
      await app.open(tester, Routes.rangeSheet);

      expect(find.byType(ModeChips), findsOneWidget);
      await tester.tap(find.text(l10n.goToPage));
      await tester.pumpAndSettle();
      expect(
        tester.widget<Stepper>(find.byType(Stepper).first).label,
        l10n.goToPage,
      );
      expect(
        tester.widget<Stepper>(find.byType(Stepper).last).label,
        l10n.rangeTo,
      );
      await tester.tap(
        find.bySemanticsLabel(l10n.stepperIncrease(l10n.goToPage)),
      );
      await tester.pumpAndSettle();
      // The run's end moves with its start.
      expect(find.text('٢'), findsNWidgets(2));

      await tester.tap(find.text(l10n.playerPlay));
      await tester.pumpAndSettle();
      expect((player.state.plan!.range as PageSpan).first, 2);
      expect(app.sheetOpen, isFalse);
    });

    testWidgets('is titled with the range selector, which names its chips', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final app = ControlsApp(
        player: playerAt(planOf(builder, WholeSurah(1)), segment: 0),
        builder: builder,
        index: index,
      );
      await app.open(tester, Routes.rangeSheet);

      final title = find.text(l10n.rangeSelectorTitle);
      expect(title, findsOneWidget);
      expect(tester.getSemantics(title), isSemantics(isHeader: true));
      expect(
        tester.getRect(title).bottom,
        lessThanOrEqualTo(tester.getRect(find.byType(ModeChips)).top),
      );
      final group = tester.getSemantics(find.byType(ModeChips));
      expect(group.label, l10n.rangeSelectorTitle);
      expect(group.label, isNot(l10n.searchModesLabel));
      expect(group.role, SemanticsRole.radioGroup);
      handle.dispose();
    });

    testWidgets('a fast double tap on play plays the range once', (
      tester,
    ) async {
      final player = _HeldPlayer(
        playerAt(planOf(builder, WholeSurah(1)), segment: 0),
      );
      final app = ControlsApp(player: player, builder: builder, index: index);
      await app.open(tester, Routes.rangeSheet);

      await tester.tap(find.text(l10n.playerPlay));
      await tester.pump();
      await tester.tap(find.text(l10n.playerPlay));
      await tester.pump();
      expect(player.plays, 1);
      expect(app.sheetOpen, isTrue);

      player.release();
      await tester.pumpAndSettle();
      expect(player.plays, 1);
      expect(player.inner.commands, ['play 0']);
      expect(app.sheetOpen, isFalse);
    });

    testWidgets('disables the stepper button at each bound', (tester) async {
      final app = ControlsApp(
        player: playerAt(planOf(builder, WholeSurah(1)), segment: 0),
        builder: builder,
        index: index,
      );
      await app.open(tester, Routes.rangeSheet);
      await tester.tap(find.text(l10n.goToJuz));
      await tester.pumpAndSettle();

      Matcher enabled({required bool value}) =>
          isSemantics(isButton: true, isEnabled: value);
      SemanticsNode node(String label) =>
          tester.getSemantics(find.bySemanticsLabel(label));
      final decrease = l10n.stepperDecrease(l10n.goToJuz);
      final increase = l10n.stepperIncrease(l10n.goToJuz);
      expect(node(decrease), enabled(value: false));
      await tester.tap(find.bySemanticsLabel(increase));
      await tester.pumpAndSettle();
      expect(node(increase), enabled(value: false));
      expect(node(decrease), enabled(value: true));
    });

    testWidgets('offers only surahs and runs of surahs when only surahs can '
        'play', (tester) async {
      final app = ControlsApp(
        player: playerAt(
          planOf(
            builder,
            WholeSurah(2),
            recitation: syntheticRecitation(unit: RecitationUnit.surah),
          ),
        ),
        builder: builder,
        index: index,
      );
      await app.open(tester, Routes.rangeSheet);
      expect(tester.widget<ModeChips>(find.byType(ModeChips)).options, [
        l10n.goToSurah,
        l10n.rangeSurahSet,
      ]);
      expect(find.text(l10n.surahTitle('Synthetic surah 2')), findsOneWidget);
      expect(
        tester.widget<Stepper>(find.byType(Stepper)).label,
        l10n.goToSurah,
      );
    });

    testWidgets('shows nothing to pick before any plan', (tester) async {
      final app = ControlsApp(
        player: playerAt(null),
        builder: builder,
        index: index,
      );
      await app.open(tester, Routes.rangeSheet);
      expect(find.byType(Stepper), findsNothing);
      expect(find.byType(Button), findsNothing);
    });

    testWidgets('a run of surahs names its first and last, each stepper '
        'labelled', (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        final player = playerAt(planOf(builder, WholeSurah(1)), segment: 0);
        final app = ControlsApp(player: player, builder: builder, index: index);
        await app.open(tester, Routes.rangeSheet);

        // The chip strip scrolls sideways; this chip is past its end.
        await tester.ensureVisible(find.text(l10n.rangeSurahSet));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text(l10n.rangeSurahSet));
        await tester.pumpAndSettle();
        await tester.tap(find.text(l10n.rangeSurahSet));
        await tester.pumpAndSettle();
        final steppers = find.byType(Stepper);
        expect(tester.widget<Stepper>(steppers.first).label, l10n.rangeFrom);
        expect(tester.widget<Stepper>(steppers.last).label, l10n.rangeTo);
        expect(
          find.text(l10n.surahTitle('Synthetic surah 1')),
          findsNWidgets(2),
        );

        await tester.tap(
          find.bySemanticsLabel(l10n.stepperIncrease(l10n.rangeTo)),
        );
        await tester.pumpAndSettle();
        final last = find.text(l10n.surahTitle('Synthetic surah 2'));
        expect(last, findsOneWidget);
        expect(tester.getSemantics(last), isSemantics(isLiveRegion: true));

        await tester.tap(find.text(l10n.playerPlay));
        await tester.pumpAndSettle();
        expect(
          player.state.plan!.range,
          isA<SurahSet>().having((r) => r.surahs, 'surahs', [1, 2]),
        );
      } finally {
        semantics.dispose();
      }
    });

    testWidgets('to the end of the mushaf starts at the ayah heard', (
      tester,
    ) async {
      final player = playerAt(planOf(builder, WholeSurah(1)), segment: 2);
      final app = ControlsApp(player: player, builder: builder, index: index);
      await app.open(tester, Routes.rangeSheet);

      await tester.ensureVisible(find.text(l10n.rangeToEndOfMushaf));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10n.rangeToEndOfMushaf));
      await tester.pumpAndSettle();
      final stepper = tester.widget<Stepper>(find.byType(Stepper));
      expect((stepper.label, stepper.value), (l10n.rangeFrom, 3));

      await tester.tap(find.text(l10n.playerPlay));
      await tester.pumpAndSettle();
      expect(
        player.state.plan!.range,
        isA<ToEndOfMushaf>().having((r) => r.from, 'from', at(1, 3)),
      );
    });

    testWidgets('fits at 200% text', (tester) async {
      final app = ControlsApp(
        player: playerAt(planOf(builder, WholeSurah(1)), segment: 0),
        builder: builder,
        index: index,
      );
      await app.open(tester, Routes.rangeSheet, textScale: 2);
      expect(tester.takeException(), isNull);
      expect(find.byType(Stepper), findsNWidgets(2));
    });
  });
}

/// A player whose every play waits for [release], as one still loading its
/// first file does; the sheet calls nothing it does not override.
final class _HeldPlayer extends PlayerRepository {
  _HeldPlayer(this.inner);

  final FakePlayerRepository inner;
  final _held = Completer<void>();
  int plays = 0;

  void release() => _held.complete();

  @override
  PlayerState get state => inner.state;

  @override
  Future<void> play(
    PlaybackPlan plan, {
    int startAt = 0,
    Duration from = Duration.zero,
  }) async {
    plays++;
    await _held.future;
    await inner.play(plan, startAt: startAt, from: from);
  }

  @override
  Object? noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
