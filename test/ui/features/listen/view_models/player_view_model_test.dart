import 'package:flutter_test/flutter_test.dart';

import 'package:holyquran/domain/models/playback_plan.dart';
import 'package:holyquran/domain/models/playback_range.dart';
import 'package:holyquran/domain/models/playback_segment.dart';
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

PlayerState _inAyahFile({
  Duration? length,
  Duration position = const Duration(seconds: 3),
}) => _withRepeat(RepeatMode.once).copyWith(
  segment: PlaybackSegment(
    kind: SegmentKind.ayah,
    address: QuranAddress('hafs', 1, 2),
    source: AyahFile(QuranAddress('hafs', 1, 2)),
    repeat: 1,
  ),
  position: position,
  fileDuration: () => length,
);

PlayerViewModel _viewModel(PlayerState state, [FakePlayerRepository? player]) {
  final viewModel = PlayerViewModel(
    player: player ?? FakePlayerRepository(state: state),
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

  group('seeking an ayah file (D-245)', () {
    test('its progress, time and length follow the state', () {
      final viewModel = _viewModel(
        _inAyahFile(length: const Duration(seconds: 10)),
      );

      expect(viewModel.progress, closeTo(0.3, 1e-9));
      expect(viewModel.elapsed, const Duration(seconds: 3));
      expect(viewModel.total, const Duration(seconds: 10));
      expect(viewModel.seekable, isTrue);
    });

    test('before its length is known there is no progress nor time', () {
      final viewModel = _viewModel(_inAyahFile());

      expect(viewModel.progress, isNull);
      expect(viewModel.elapsed, isNull);
      expect(viewModel.seekable, isFalse);
    });

    test('a seek is held within the file and asked for only while '
        'seekable', () async {
      final state = _inAyahFile(
        length: const Duration(seconds: 10),
        position: const Duration(seconds: 8),
      );
      final player = FakePlayerRepository(state: state);
      final viewModel = _viewModel(state, player);

      await viewModel.seekBy(const Duration(seconds: 5));
      await viewModel.seekBy(const Duration(seconds: -20));
      await viewModel.seekTo(0.5);
      player.state = state.copyWith(inSilence: true);
      await viewModel.seekTo(0.5);
      await viewModel.seekBy(const Duration(seconds: 5));

      expect(player.commands, ['seek 10000', 'seek 0', 'seek 5000']);
    });
  });

  group('hearing', () {
    test('counts the hearing of a set repeat', () {
      final viewModel = _viewModel(
        _withRepeat(RepeatMode(RepeatUnit.ayah, 3)).copyWith(repeat: () => 2),
      );

      expect(viewModel.hearing, (current: 2, total: 3));
    });

    test('has no total while the repeat is unlimited (D-252)', () {
      final viewModel = _viewModel(
        _withRepeat(const RepeatMode.unlimited(RepeatUnit.ayah))
            .copyWith(repeat: () => 5),
      );

      expect(viewModel.hearing, (current: 5, total: null));
    });

    test('has none for a plan heard once or before a segment', () {
      for (final state in [
        _withRepeat(RepeatMode.once).copyWith(repeat: () => 1),
        _withRepeat(const RepeatMode.unlimited(RepeatUnit.ayah)),
        _withRepeat(RepeatMode(RepeatUnit.ayah, 3)),
      ]) {
        expect(_viewModel(state).hearing, isNull);
      }
    });
  });

  test('stop and the surah steps call the repository (AU-05, D-251)', () async {
    final player = FakePlayerRepository(state: _inAyahFile());
    final viewModel = _viewModel(_inAyahFile(), player);

    await viewModel.stop();
    await viewModel.previousSurah();
    await viewModel.nextSurah();

    expect(player.commands, ['stop', 'previousSurah', 'nextSurah']);
  });

  test('buffering follows the state', () {
    expect(_viewModel(const PlayerState(buffering: true)).buffering, isTrue);
  });
}
