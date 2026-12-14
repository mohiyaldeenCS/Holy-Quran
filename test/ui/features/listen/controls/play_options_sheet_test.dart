import 'package:flutter_test/flutter_test.dart';

import 'package:holyquran/domain/models/catalogue_entry.dart';
import 'package:holyquran/domain/models/playback_range.dart';
import 'package:holyquran/domain/models/quran_address.dart';
import 'package:holyquran/domain/models/recitation.dart';
import 'package:holyquran/domain/models/repeat_mode.dart';
import 'package:holyquran/routing/routes.dart';
import 'package:holyquran/ui/core/widgets/button.dart';
import 'package:holyquran/ui/features/listen/view_models/controls/play_options_view_model.dart';
import 'package:holyquran/ui/features/listen/views/controls/play_options_sheet.dart';

import '../../../../../testing/fakes/fake_chosen_recitation_repository.dart';
import '../../../../../testing/fakes/fake_player_repository.dart';
import 'controls_harness.dart';

void main() {
  final index = syntheticIndex();
  final builder = syntheticBuilder(index);
  final allLabels = [
    l10n.playOnlyAyah,
    l10n.playToPageEnd,
    l10n.playToSurahEnd,
    l10n.playToJuzEnd,
    l10n.playUntilStopped,
  ];

  PlayOptionsViewModel viewModel(
    FakePlayerRepository player,
    QuranAddress address, {
    FakeChosenRecitationRepository? chosen,
  }) => PlayOptionsViewModel(
    address: address,
    player: player,
    builder: builder,
    index: index,
    chosen: chosen,
  );

  /// The app's current recitation, of another id than the plans'.
  final current = CatalogueRecitation(
    recitation: Recitation(
      id: 'synthetic-current',
      reciter: 'Synthetic current reciter',
      riwaya: 'hafs',
      style: 'Synthetic style',
      unit: RecitationUnit.ayah,
      hasWordTiming: false,
      rightsComplete: true,
    ),
    qualities: const [64],
    packId: 'synthetic-current-pack',
  );
  FakeChosenRecitationRepository chosen() =>
      FakeChosenRecitationRepository(recitations: [current]);

  group('PlayOptionsViewModel', () {
    test('offers the five ends of AU-03 in order', () {
      final vm = viewModel(playerAt(planOf(builder, WholeSurah(3))), at(1, 2));
      expect(vm.options, AyahToolEnd.values);
    });

    test('plays from the ayah to the end picked', () async {
      final player = playerAt(
        planOf(builder, WholeSurah(3), repeat: RepeatMode(RepeatUnit.ayah, 2)),
      );
      final vm = viewModel(player, at(1, 2));
      expect(await vm.play(AyahToolEnd.page), isTrue);
      final plan = player.state.plan!;
      final range = plan.range as FromAyahTool;
      expect((range.ayah, range.until), (at(1, 2), AyahToolEnd.page));
      expect(plan.repeat, RepeatMode(RepeatUnit.ayah, 2));
      expect(builder.ayatOf(range), [at(1, 2), at(1, 3)]);
    });

    test('a second play while the first runs starts nothing', () async {
      final player = playerAt(planOf(builder, WholeSurah(3)));
      final vm = viewModel(player, at(1, 2));
      final plays = [vm.play(AyahToolEnd.page), vm.play(AyahToolEnd.surah)];
      expect(await Future.wait(plays), [true, false]);
      expect(player.commands, ['play 0']);
      final range = player.state.plan!.range as FromAyahTool;
      expect(range.until, AyahToolEnd.page);
    });

    test('a word address plays from its ayah', () async {
      final player = playerAt(planOf(builder, WholeSurah(3)));
      final vm = viewModel(player, QuranAddress('hafs', 2, 1, 3));
      await vm.play(AyahToolEnd.ayah);
      expect((player.state.plan!.range as FromAyahTool).ayah, at(2, 1));
    });

    test('offers only whole surahs from surah files without timing', () {
      final vm = viewModel(
        playerAt(
          planOf(
            builder,
            WholeSurah(1),
            recitation: syntheticRecitation(unit: RecitationUnit.surah),
          ),
        ),
        at(1, 1),
      );
      expect(vm.options, [
        AyahToolEnd.surah,
        AyahToolEnd.juz,
        AyahToolEnd.untilStopped,
      ]);
    });

    test('adds the ayah to its surah end after the plans queued', () {
      final playing = planOf(
        builder,
        WholeSurah(3),
        repeat: RepeatMode(RepeatUnit.ayah, 2),
      );
      final player = playerAt(playing);
      expect(viewModel(player, at(1, 2)).enqueue(), isTrue);
      expect(viewModel(player, at(2, 1)).enqueue(), isTrue);
      final queued = player.state.queue;
      expect(queued.map((plan) => (plan.range as FromAyahTool).ayah), [
        at(1, 2),
        at(2, 1),
      ]);
      expect(queued.map((plan) => (plan.range as FromAyahTool).until).toSet(), {
        AyahToolEnd.surah,
      });
      expect(queued.first.repeat, playing.repeat);
      expect(player.state.plan, same(playing));
      expect(player.commands, isEmpty);
    });

    test('adds nothing before any plan or outside the edition', () {
      final none = playerAt(null);
      expect(viewModel(none, at(1, 1)).canEnqueue, isFalse);
      expect(viewModel(none, at(1, 1)).enqueue(), isFalse);
      final player = playerAt(planOf(builder, WholeSurah(1)));
      expect(viewModel(player, at(4, 1)).enqueue(), isFalse);
      expect(player.state.queue, isEmpty);
    });

    test('offers nothing before any plan or outside the edition', () {
      expect(viewModel(playerAt(null), at(1, 1)).options, isEmpty);
      final player = playerAt(planOf(builder, WholeSurah(1)));
      expect(viewModel(player, at(1, 5)).options, isEmpty);
      expect(viewModel(player, at(4, 1)).options, isEmpty);
      expect(viewModel(player, QuranAddress('warsh', 1, 1)).options, isEmpty);
    });
  });

  group('with the app\'s current recitation (D-224)', () {
    test('before any plan, offers the five ends and plays with it', () async {
      final player = playerAt(null);
      final vm = viewModel(player, at(1, 2), chosen: chosen());

      expect(vm.options, AyahToolEnd.values);
      expect(await vm.play(AyahToolEnd.surah), isTrue);

      final plan = player.state.plan!;
      expect(plan.recitation, current.recitation);
      expect((plan.range as FromAyahTool).until, AyahToolEnd.surah);
      expect(plan.repeat, RepeatMode.once);
      expect(plan.silence, Duration.zero);
    });

    test('with a plan, plays with it and keeps the plan\'s repeat and '
        'silence', () async {
      final player = playerAt(
        planOf(
          builder,
          WholeSurah(3),
          repeat: RepeatMode(RepeatUnit.ayah, 2),
          silence: const Duration(seconds: 3),
        ),
      );
      final vm = viewModel(player, at(1, 2), chosen: chosen());

      expect(await vm.play(AyahToolEnd.page), isTrue);

      final plan = player.state.plan!;
      expect(plan.recitation, current.recitation);
      expect(plan.repeat, RepeatMode(RepeatUnit.ayah, 2));
      expect(plan.silence, const Duration(seconds: 3));
    });

    testWidgets('the sheet offers the ends of AU-03 before any plan', (
      tester,
    ) async {
      final player = playerAt(null);
      final app = ControlsApp(
        player: player,
        builder: builder,
        index: index,
        chosen: chosen(),
      );
      await app.open(tester, Routes.playOptionsSheet(at(1, 2)));

      expect(
        tester.widgetList<Button>(find.byType(Button)).map((b) => b.label),
        [...allLabels, l10n.addToQueue],
      );
      await tester.tap(find.text(l10n.playToSurahEnd));
      await tester.pumpAndSettle();

      expect(player.state.plan!.recitation, current.recitation);
      expect(app.sheetOpen, isFalse);
    });

    testWidgets('the open sheet offers the ends once the catalogue lists a '
        'recitation', (tester) async {
      final chosen = FakeChosenRecitationRepository();
      final app = ControlsApp(
        player: playerAt(null),
        builder: builder,
        index: index,
        chosen: chosen,
      );
      await app.open(tester, Routes.playOptionsSheet(at(1, 2)));
      expect(find.byType(Button), findsNothing);

      chosen.recitations = [current];
      await tester.pumpAndSettle();

      expect(
        tester.widgetList<Button>(find.byType(Button)).map((b) => b.label),
        [...allLabels, l10n.addToQueue],
      );
    });

    test('offers nothing with a current recitation of another riwaya and '
        'no plan', () {
      final other = FakeChosenRecitationRepository(
        recitations: [
          CatalogueRecitation(
            recitation: Recitation(
              id: 'synthetic-other-riwaya',
              reciter: 'Synthetic reciter',
              riwaya: 'synthetic_riwaya',
              style: 'Synthetic style',
              unit: RecitationUnit.ayah,
              hasWordTiming: false,
              rightsComplete: true,
            ),
            qualities: const [64],
            packId: 'synthetic-other-pack',
          ),
        ],
      );
      final vm = viewModel(playerAt(null), at(1, 2), chosen: other);

      expect(vm.options, isEmpty);
      expect(vm.canEnqueue, isFalse);
    });
  });

  group('PlayOptionsSheet', () {
    testWidgets('lists the options and plays the one tapped', (tester) async {
      final player = playerAt(planOf(builder, WholeSurah(3)));
      final app = ControlsApp(player: player, builder: builder, index: index);
      await app.open(tester, Routes.playOptionsSheet(at(1, 2)));

      expect(
        tester.widgetList<Button>(find.byType(Button)).map((b) => b.label),
        [...allLabels, l10n.addToQueue],
      );
      expect(
        find.text(l10n.surahAyahReference('Synthetic surah 1', '٢')),
        findsOneWidget,
      );
      await tester.tap(find.text(l10n.playToSurahEnd));
      await tester.pumpAndSettle();
      expect(
        (player.state.plan!.range as FromAyahTool).until,
        AyahToolEnd.surah,
      );
      expect(app.sheetOpen, isFalse);
    });

    testWidgets('adds to the play list and closes', (tester) async {
      final player = playerAt(planOf(builder, WholeSurah(3)));
      final app = ControlsApp(player: player, builder: builder, index: index);
      await app.open(tester, Routes.playOptionsSheet(at(1, 2)));
      final add = find.widgetWithText(Button, l10n.addToQueue);
      expect(tester.widget<Button>(add).variant, ButtonVariant.tonal);
      await tester.tap(add);
      await tester.pumpAndSettle();
      expect(player.state.queue, hasLength(1));
      expect(player.commands, isEmpty);
      expect(app.sheetOpen, isFalse);
    });

    testWidgets('stays open when the player refuses to play', (tester) async {
      final player = playerAt(planOf(builder, WholeSurah(3)))
        ..playFailure = Exception('refused');
      final app = ControlsApp(player: player, builder: builder, index: index);
      await app.open(tester, Routes.playOptionsSheet(at(1, 2)));
      await tester.tap(find.text(l10n.playToSurahEnd));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(app.sheetOpen, isTrue);
      expect(player.commands, isEmpty);
    });

    testWidgets('keeps its view model when the route rebuilds', (tester) async {
      final app = ControlsApp(
        player: playerAt(planOf(builder, WholeSurah(3))),
        builder: builder,
        index: index,
      );
      await app.open(tester, Routes.playOptionsSheet(at(1, 2)));
      PlayOptionsViewModel shown() => tester
          .widget<PlayOptionsSheet>(find.byType(PlayOptionsSheet))
          .viewModel;
      final first = shown();
      app.router.refresh();
      await tester.pumpAndSettle();
      expect(shown(), same(first));
    });

    testWidgets('shows nothing before any plan', (tester) async {
      final app = ControlsApp(
        player: playerAt(null),
        builder: builder,
        index: index,
      );
      await app.open(tester, Routes.playOptionsSheet(at(1, 2)));
      expect(find.byType(Button), findsNothing);
    });

    testWidgets('fits at 200% text', (tester) async {
      final app = ControlsApp(
        player: playerAt(planOf(builder, WholeSurah(3))),
        builder: builder,
        index: index,
      );
      await app.open(tester, Routes.playOptionsSheet(at(1, 2)), textScale: 2);
      expect(tester.takeException(), isNull);
      await tester.scrollUntilVisible(find.text(l10n.playUntilStopped), 100);
      expect(find.text(l10n.playUntilStopped), findsOneWidget);
    });
  });
}
