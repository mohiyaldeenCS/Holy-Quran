import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/domain/models/playback_plan.dart';
import 'package:holyquran/domain/models/playback_range.dart';
import 'package:holyquran/domain/models/playback_rules.dart';
import 'package:holyquran/domain/models/playback_segment.dart';
import 'package:holyquran/domain/models/player_state.dart';
import 'package:holyquran/domain/models/quran_address.dart';
import 'package:holyquran/domain/models/recitation.dart';
import 'package:holyquran/domain/models/repeat_mode.dart';

void main() {
  group('PlaybackSpeed', () {
    test('has the seven steps of AU-06, normal among them', () {
      expect(PlaybackSpeed.all.map((speed) => speed.factor), [
        0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0, //
      ]);
      expect(PlaybackSpeed.all, contains(PlaybackSpeed.normal));
      expect(PlaybackSpeed.normal.factor, 1.0);
    });

    test('steps one at a time and stops at both ends', () {
      for (final (index, speed) in PlaybackSpeed.all.indexed) {
        final last = PlaybackSpeed.all.length - 1;
        expect(
          speed.faster,
          PlaybackSpeed.all[index == last ? last : index + 1],
        );
        expect(speed.slower, PlaybackSpeed.all[index == 0 ? 0 : index - 1]);
      }
      expect(PlaybackSpeed.all.first.isSlowest, isTrue);
      expect(PlaybackSpeed.all.last.isFastest, isTrue);
      expect(
        PlaybackSpeed.normal.isSlowest || PlaybackSpeed.normal.isFastest,
        isFalse,
      );
    });
  });

  group('PlayerState', () {
    test('starts idle at normal speed', () {
      expect(PlayerState.idle.playing, isFalse);
      expect(PlayerState.idle.speed, PlaybackSpeed.normal);
      expect(PlayerState.idle.queue, isEmpty);
      expect(PlayerState.idle.repeat, isNull);
    });

    test('copyWith keeps what it is not given and clears on request', () {
      const failed = PlayerState(
        error: PlayerError.connectionFailed,
        stopReason: StopReason.user,
        position: Duration(seconds: 7),
      );
      final kept = failed.copyWith(playing: true);
      expect(kept.error, PlayerError.connectionFailed);
      expect(kept.stopReason, StopReason.user);
      expect(kept.position, const Duration(seconds: 7));
      final cleared = failed.copyWith(
        error: () => null,
        stopReason: () => null,
      );
      expect(cleared.error, isNull);
      expect(cleared.stopReason, isNull);
      expect(cleared.position, const Duration(seconds: 7));
    });

    group('seeking (AU-05)', () {
      final ayah = QuranAddress('x', 1, 1);
      PlaybackSegment segment(PlaybackSource source) => PlaybackSegment(
        kind: SegmentKind.ayah,
        address: ayah,
        source: source,
        repeat: 1,
      );
      final file = PlayerState(
        segment: segment(AyahFile(ayah)),
        fileDuration: const Duration(seconds: 8),
      );

      test('moves within an ayah file of known length, held to its ends', () {
        expect(file.seekLength, const Duration(seconds: 8));
        expect(file.seekable, isTrue);
        expect(
          file.seekTarget(const Duration(seconds: 3)),
          const Duration(seconds: 3),
        );
        expect(
          file.seekTarget(const Duration(seconds: 9)),
          const Duration(seconds: 8),
        );
        expect(file.seekTarget(const Duration(seconds: -2)), Duration.zero);
      });

      test('moves within a surah clip by its timing boundaries (D-135)', () {
        final clip = PlayerState(
          segment: segment(
            SurahClip(
              1,
              const Duration(seconds: 10),
              const Duration(seconds: 14),
            ),
          ),
        );
        expect(clip.seekLength, const Duration(seconds: 4));
        expect(clip.seekable, isTrue);
      });

      test('is not offered without a length, in a silence, once stopped or '
          'failed', () {
        for (final state in [
          PlayerState(segment: segment(AyahFile(ayah))),
          PlayerState(segment: segment(const BasmalaFile())),
          PlayerState(segment: segment(const SurahFile(1))),
          file.copyWith(inSilence: true),
          file.copyWith(stopReason: () => StopReason.user),
          file.copyWith(error: () => PlayerError.connectionFailed),
        ]) {
          expect(state.seekable, isFalse);
        }
        expect(
          PlayerState(segment: segment(const SurahFile(1)))
              .seekTarget(const Duration(minutes: 5)),
          const Duration(minutes: 5),
        );
      });

      test('copyWith clears the file length on request only', () {
        expect(
          file.copyWith(playing: true).fileDuration,
          const Duration(seconds: 8),
        );
        expect(file.copyWith(fileDuration: () => null).fileDuration, isNull);
      });
    });

    test('reads the repeat count, and an unlimited repeat only with a plan '
        '(D-204)', () {
      PlaybackPlan plan(RepeatMode repeat) => PlaybackPlan(
        recitation: Recitation(
          id: 'synthetic',
          reciter: 'Synthetic reciter',
          riwaya: 'x',
          style: 'Synthetic style',
          unit: RecitationUnit.ayah,
          hasWordTiming: false,
          rightsComplete: true,
        ),
        range: SingleAyah(QuranAddress('x', 1, 1)),
        repeat: repeat,
        silence: Duration.zero,
        continuesToNextSurah: false,
        hasAyahBoundaries: true,
        segments: const [],
      );
      expect(PlayerState.idle.repeatUnlimited, isFalse);
      expect(PlayerState.idle.repeatCount, isNull);
      final counted = PlayerState(
        plan: plan(RepeatMode(RepeatUnit.ayah, 3)),
        repeat: 2,
      );
      expect((counted.repeatCount, counted.repeat), (3, 2));
      expect(counted.repeatUnlimited, isFalse);
      final unlimited = PlayerState(
        plan: plan(const RepeatMode.unlimited(RepeatUnit.ayah)),
      );
      expect(unlimited.repeatUnlimited, isTrue);
      expect(unlimited.repeatCount, isNull);
    });
  });
}
