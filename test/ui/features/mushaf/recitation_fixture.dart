import 'package:holyquran/domain/models/playback_plan.dart';
import 'package:holyquran/domain/models/playback_range.dart';
import 'package:holyquran/domain/models/playback_rules.dart';
import 'package:holyquran/domain/models/playback_segment.dart';
import 'package:holyquran/domain/models/player_state.dart';
import 'package:holyquran/domain/models/quran_address.dart';
import 'package:holyquran/domain/models/recitation.dart';
import 'package:holyquran/domain/models/repeat_mode.dart';

import '../../../../testing/fakes/fake_player_repository.dart';

QuranAddress ayahAt(int surah, int ayah) => QuranAddress('hafs', surah, ayah);

final _recitation = Recitation(
  id: 'synthetic-recitation',
  reciter: 'Synthetic reciter',
  riwaya: 'hafs',
  style: 'Synthetic style',
  unit: RecitationUnit.ayah,
  hasWordTiming: false,
  rightsComplete: true,
);

/// A plan the player can hold; its segments are never read, the tests give
/// the player's state the segments to show. [boundaries] false is a
/// recitation served as whole surahs without timing data (D-112).
PlaybackPlan recitationPlan({bool boundaries = true}) => PlaybackPlan(
  recitation: _recitation,
  range: FromAyahTool(ayahAt(2, 1), AyahToolEnd.surah),
  repeat: RepeatMode.once,
  silence: Duration.zero,
  continuesToNextSurah: false,
  hasAyahBoundaries: boundaries,
  segments: const [],
);

PlaybackSegment ayahSegment(int surah, int ayah) => PlaybackSegment(
  kind: SegmentKind.ayah,
  address: ayahAt(surah, ayah),
  source: AyahFile(ayahAt(surah, ayah)),
  repeat: 1,
);

PlaybackSegment basmalaSegment(int surah) => PlaybackSegment(
  kind: SegmentKind.basmala,
  address: ayahAt(surah, 1),
  source: const BasmalaFile(),
  repeat: 1,
);

PlaybackSegment surahSegment(int surah) => PlaybackSegment(
  kind: SegmentKind.surah,
  address: ayahAt(surah, 1),
  source: SurahFile(surah),
  repeat: 1,
);

extension RecitationStates on FakePlayerRepository {
  /// The player publishes [plan] before its first segment, as the real one
  /// does when it starts: the segment it still holds is the plan before's, or
  /// the one a stop left behind.
  void publish(PlaybackPlan plan) =>
      state = state.copyWith(plan: plan, playing: true, stopReason: () => null);

  /// The player reaches [segment] of [plan], as the real one announces an
  /// ayah's segment together with its ayah event.
  void reach(PlaybackPlan plan, PlaybackSegment segment, {int index = 0}) {
    state = PlayerState(
      plan: plan,
      segment: segment,
      segmentIndex: index,
      ayah: segment.kind == SegmentKind.ayah ? segment.address : state.ayah,
      playing: true,
      speed: state.speed,
    );
  }

  /// The plan being played ends with [next] queued behind it, and the player
  /// hands over to it as the real one does: it announces the stop with the
  /// queue still full, takes the plan from the queue with the old one still
  /// held, then starts [next] before it reaches its first segment. [between] runs
  /// after each step, for a test to let the screen settle.
  Future<void> handOver(
    PlaybackPlan next,
    PlaybackSegment first, {
    Future<void> Function()? between,
  }) async {
    enqueue(next);
    state = state.copyWith(
      playing: false,
      stopReason: () => StopReason.endOfPlan,
    );
    await between?.call();
    state = state.copyWith(queue: const []);
    await between?.call();
    state = state.copyWith(plan: next, stopReason: () => null);
    await between?.call();
    reach(next, first);
  }
}
