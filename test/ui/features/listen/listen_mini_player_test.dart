import 'package:flutter/material.dart' hide RepeatMode;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:holyquran/data/repositories/player_repository.dart';
import 'package:holyquran/data/repositories/quran_index_repository.dart';
import 'package:holyquran/domain/models/playback_plan.dart';
import 'package:holyquran/domain/models/playback_range.dart';
import 'package:holyquran/domain/models/playback_segment.dart';
import 'package:holyquran/domain/models/player_state.dart';
import 'package:holyquran/domain/models/quran_address.dart';
import 'package:holyquran/domain/models/reading_theme.dart';
import 'package:holyquran/domain/models/recitation.dart';
import 'package:holyquran/domain/models/repeat_mode.dart';
import 'package:holyquran/l10n/app_localizations.dart';
import 'package:holyquran/ui/core/theme/app_theme.dart';
import 'package:holyquran/ui/core/widgets/icon_paths.g.dart';
import 'package:holyquran/ui/core/widgets/mini_player.dart';
import 'package:holyquran/ui/features/listen/views/listen_mini_player.dart';
import 'package:provider/provider.dart';

import '../../../../testing/fakes/fake_player_repository.dart';
import '../../../../testing/fakes/fake_quran_index_repository.dart';

final _l10n = lookupAppLocalizations(const Locale('ar'));

final _recitation = Recitation(
  id: 'synthetic-recitation',
  reciter: 'Synthetic reciter',
  riwaya: 'hafs',
  style: 'Synthetic style',
  unit: RecitationUnit.ayah,
  hasWordTiming: false,
  rightsComplete: true,
);

PlayerState _playing(RepeatMode repeat) {
  final address = QuranAddress('hafs', 1, 2);
  return PlayerState(
    plan: PlaybackPlan(
      recitation: _recitation,
      range: FromAyahTool(QuranAddress('hafs', 1, 1), AyahToolEnd.surah),
      repeat: repeat,
      silence: Duration.zero,
      continuesToNextSurah: false,
      hasAyahBoundaries: true,
      segments: const [],
    ),
    segment: PlaybackSegment(
      kind: SegmentKind.ayah,
      address: address,
      source: AyahFile(address),
      repeat: 1,
    ),
    segmentIndex: 0,
    ayah: address,
    playing: true,
  );
}

Future<void> _pump(WidgetTester tester, RepeatMode repeat) async {
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (context, state) =>
            createListenMiniPlayer(context)!.build(context)!,
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<PlayerRepository>.value(
          value: FakePlayerRepository(state: _playing(repeat)),
        ),
        Provider<QuranIndexRepository>.value(
          value: FakeQuranIndexRepository.synthetic(),
        ),
      ],
      child: MaterialApp.router(
        routerConfig: router,
        theme: buildAppTheme(ReadingTheme.paper),
        locale: const Locale('ar'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

PlayerButton _repeat(WidgetTester tester) => tester.widget<PlayerButton>(
  find.byWidgetPredicate(
    (widget) => widget is PlayerButton && widget.icon == IconName.repeat,
  ),
);

void main() {
  testWidgets('an unlimited plan shows the set repeat with no count', (
    tester,
  ) async {
    await _pump(tester, const RepeatMode.unlimited(RepeatUnit.ayah));

    final button = _repeat(tester);
    expect(button.count, isNull);
    expect(button.accented, isTrue);
    expect(button.label, _l10n.playerRepeatUnlimited);
  });

  testWidgets('a finite plan keeps its count', (tester) async {
    await _pump(tester, RepeatMode(RepeatUnit.ayah, 3));

    final button = _repeat(tester);
    expect(button.count, 3);
    expect(button.accented, isFalse);
  });
}
