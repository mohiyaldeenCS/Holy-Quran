import 'package:flutter_test/flutter_test.dart';

import 'package:holyquran/domain/models/playback_plan.dart';
import 'package:holyquran/domain/models/playback_range.dart';
import 'package:holyquran/domain/models/player_state.dart';
import 'package:holyquran/domain/models/quran_address.dart';
import 'package:holyquran/domain/models/recitation.dart';
import 'package:holyquran/domain/models/repeat_mode.dart';
import 'package:holyquran/ui/features/listen/view_models/player_view_model.dart';

import '../../../../../testing/fakes/fake_player_repository.dart';
import '../../../../../testing/fakes/fake_quran_index_repository.dart';

final _recitation = Recitation(
  id: 'synthetic-recitation',
  reciter: 'Synthetic reciter',
  riwaya: 'hafs',
  style: 'Synthetic style',
  unit: RecitationUnit.ayah,
  hasWordTiming: false,
  rightsComplete: true,
);

PlayerState _withRepeat(RepeatMode repeat) => PlayerState(
  plan: PlaybackPlan(
    recitation: _recitation,
    range: FromAyahTool(QuranAddress('hafs', 1, 1), AyahToolEnd.surah),
    repeat: repeat,
    silence: Duration.zero,
    continuesToNextSurah: false,
    hasAyahBoundaries: true,
    segments: const [],
  ),
);

PlayerViewModel _viewModel(PlayerState state) {
  final viewModel = PlayerViewModel(
    player: FakePlayerRepository(state: state),
    index: FakeQuranIndexRepository.synthetic(),
  );
  addTearDown(viewModel.dispose);
  return viewModel;
}

void main() {
  group('repeat', () {
    test('with no plan it is not unlimited and has no count', () {
      final viewModel = _viewModel(PlayerState.idle);

      expect(viewModel.repeatUnlimited, isFalse);
      expect(viewModel.repeatCount, isNull);
    });

    test('a finite count is not unlimited', () {
      final viewModel = _viewModel(_withRepeat(RepeatMode(RepeatUnit.ayah, 3)));

      expect(viewModel.repeatUnlimited, isFalse);
      expect(viewModel.repeatCount, 3);
    });

    test('a plan heard once is not unlimited', () {
      final viewModel = _viewModel(_withRepeat(RepeatMode.once));

      expect(viewModel.repeatUnlimited, isFalse);
      expect(viewModel.repeatCount, isNull);
    });

    test('a plan with no count is unlimited and has no count to show', () {
      final viewModel = _viewModel(
        _withRepeat(const RepeatMode.unlimited(RepeatUnit.ayah)),
      );

      expect(viewModel.repeatUnlimited, isTrue);
      expect(viewModel.repeatCount, isNull);
    });
  });
}
