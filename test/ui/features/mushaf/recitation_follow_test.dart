import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/data/repositories/spoken_range_repository.dart';

import 'package:holyquran/domain/models/playback_rules.dart';
import 'package:holyquran/domain/models/player_state.dart';
import 'package:holyquran/domain/models/spoken_range.dart';
import 'package:holyquran/ui/features/mushaf/view_models/recitation_follow.dart';

import '../../../../testing/fakes/fake_player_repository.dart';
import 'recitation_fixture.dart';

void main() {
  late FakePlayerRepository player;
  late RecitationFollow follow;
  var notified = 0;

  setUp(() {
    notified = 0;
    player = FakePlayerRepository();
    follow = RecitationFollow(player)..addListener(() => notified++);
    addTearDown(follow.dispose);
  });

  test('nothing is recited before a recitation', () {
    expect(follow.recited, isNull);
    expect(follow.showReturn, isFalse);
    expect(follow.request, isNull);
    expect(follow.following, isTrue);
  });

  test('without a player nothing is recited or asked', () {
    final alone = RecitationFollow(null);
    addTearDown(alone.dispose);
    alone
      ..userScrolled()
      ..resume();

    expect(alone.recited, isNull);
    expect(alone.showReturn, isFalse);
    expect(alone.request, isNull);
  });

  test('gives the words spoken, apart from its own notices (SY-02)', () {
    expect(follow.spokenRange.value, isNull);

    final spoken = _Spoken();
    final withWords = RecitationFollow(player, spokenRange: spoken);
    addTearDown(withWords.dispose);
    var own = 0;
    withWords.addListener(() => own++);
    var words = 0;
    withWords.spokenRange.addListener(() => words++);

    final range = SpokenRange(ayah: ayahAt(2, 1), firstWord: 2, lastWord: 3);
    spoken.value = range;

    expect(withWords.spokenRange.value, range);
    expect((own, words), (0, 1));
  });

  test('the recited ayah moves with the ayah events and asks to be shown', () {
    final plan = recitationPlan();
    player.reach(plan, ayahSegment(2, 5));

    expect(follow.recited, ayahAt(2, 5));
    expect(follow.request!.address, ayahAt(2, 5));

    final first = follow.request;
    player.reach(plan, ayahSegment(2, 6), index: 1);

    expect(follow.recited, ayahAt(2, 6));
    expect(follow.request!.address, ayahAt(2, 6));
    expect(follow.request, isNot(same(first)));
  });

  test('a repeated ayah asks once', () {
    final plan = recitationPlan();
    player.reach(plan, ayahSegment(2, 5));
    final request = follow.request;
    player.reach(plan, ayahSegment(2, 5), index: 1);

    expect(follow.request, same(request));
  });

  test('a basmala keeps the ayah before it and names none of its own', () {
    final plan = recitationPlan();
    player.reach(plan, ayahSegment(2, 40));
    player.reach(plan, basmalaSegment(3), index: 1);

    expect(follow.recited, ayahAt(2, 40));
    player.reach(plan, ayahSegment(3, 1), index: 2);
    expect(follow.recited, ayahAt(3, 1));
  });

  for (final speed in PlaybackSpeed.all) {
    test('at ${speed.factor}x the highlight follows the events alone', () async {
      final plan = recitationPlan();
      player.reach(plan, ayahSegment(2, 1));
      await player.setSpeed(speed);
      final request = follow.request;
      final heard = notified;

      // A change of speed changes no ayah: nothing moves and nothing is asked.
      expect(player.state.speed, speed);
      expect(follow.recited, ayahAt(2, 1));
      expect(follow.request, same(request));
      expect(notified, heard);

      player.reach(plan, ayahSegment(2, 2), index: 1);
      expect(player.state.speed, speed);
      expect(follow.recited, ayahAt(2, 2));
      expect(follow.request!.address, ayahAt(2, 2));
    });
  }

  test('pausing keeps the ayah and stopping clears it', () async {
    final plan = recitationPlan();
    player.reach(plan, ayahSegment(2, 5));
    await player.pause();

    expect(follow.recited, ayahAt(2, 5));
    expect(follow.playing, isFalse);

    await player.resume();
    expect(follow.playing, isTrue);

    await player.stop();
    expect(follow.recited, isNull);
    expect(follow.showReturn, isFalse);
    expect(follow.playing, isFalse);
  });

  test('a scroll of the user stops following and offers the way back', () {
    final plan = recitationPlan();
    player.reach(plan, ayahSegment(2, 5));
    follow.userScrolled();

    expect(follow.following, isFalse);
    expect(follow.showReturn, isTrue);

    final request = follow.request;
    player.reach(plan, ayahSegment(2, 6), index: 1);

    expect(follow.recited, ayahAt(2, 6));
    expect(follow.request, same(request));
    expect(follow.showReturn, isTrue);
  });

  test('returning follows again and asks for the ayah being recited', () {
    final plan = recitationPlan();
    player.reach(plan, ayahSegment(2, 5));
    follow.userScrolled();
    player.reach(plan, ayahSegment(2, 9), index: 1);

    follow.resume();

    expect(follow.following, isTrue);
    expect(follow.showReturn, isFalse);
    expect(follow.request!.address, ayahAt(2, 9));
    player.reach(plan, ayahSegment(2, 10), index: 2);
    expect(follow.request!.address, ayahAt(2, 10));
  });

  test('a scroll with nothing recited stops nothing', () {
    follow.userScrolled();
    player.reach(recitationPlan(), ayahSegment(2, 5));

    expect(follow.following, isTrue);
    expect(follow.request!.address, ayahAt(2, 5));
  });

  test('a plan that reaches another ayah follows again', () async {
    final plan = recitationPlan();
    player.reach(plan, ayahSegment(2, 5));
    follow.userScrolled();

    final next = recitationPlan();
    await player.play(next);
    expect(follow.following, isFalse);
    player.reach(next, ayahSegment(2, 30));

    expect(follow.following, isTrue);
    expect(follow.showReturn, isFalse);
    expect(follow.request!.address, ayahAt(2, 30));
  });

  test('a plan rebuilt at the ayah being recited goes on as it was', () async {
    player.reach(recitationPlan(), ayahSegment(2, 5));
    follow.userScrolled();
    final request = follow.request;

    final rebuilt = recitationPlan();
    await player.play(rebuilt);
    player.reach(rebuilt, ayahSegment(2, 5));

    expect(follow.following, isFalse);
    expect(follow.showReturn, isTrue);
    expect(follow.recited, ayahAt(2, 5));
    expect(follow.request, same(request));
  });

  test('the way back is not offered while no ayah is recited', () async {
    player.reach(recitationPlan(), ayahSegment(2, 5));
    follow.userScrolled();
    expect(follow.showReturn, isTrue);

    await player.play(recitationPlan());

    expect(follow.following, isFalse);
    expect(follow.recited, isNull);
    expect(follow.showReturn, isFalse);
  });

  test('a plan after playback stopped follows again', () async {
    player.reach(recitationPlan(), ayahSegment(2, 5));
    follow.userScrolled();
    await player.stop();

    final next = recitationPlan();
    await player.play(next);
    player.reach(next, ayahSegment(2, 5));

    expect(follow.following, isTrue);
    expect(follow.request!.address, ayahAt(2, 5));
  });

  test('the ayah of the plan before is not recited under the new plan', () {
    final old = recitationPlan();
    player.reach(old, ayahSegment(2, 40));
    final next = recitationPlan();

    // The player gives the new plan before its first segment.
    player.state = PlayerState(
      plan: next,
      segment: player.state.segment,
      segmentIndex: 0,
      ayah: player.state.ayah,
    );
    expect(follow.recited, isNull);
    expect(follow.heard, ayahAt(2, 40));

    player.reach(next, basmalaSegment(3));
    expect(follow.recited, isNull);
    expect(follow.heard, ayahAt(3, 1));

    player.reach(next, ayahSegment(3, 1), index: 1);
    expect(follow.recited, ayahAt(3, 1));
  });

  test('a plan rebuilt at a basmala goes on as it was', () async {
    final plan = recitationPlan();
    player.reach(plan, ayahSegment(2, 40));
    player.reach(plan, basmalaSegment(3), index: 1);
    follow.userScrolled();

    final rebuilt = recitationPlan();
    await player.play(rebuilt);
    player.reach(rebuilt, basmalaSegment(3));
    expect(follow.recited, isNull);
    player.reach(rebuilt, ayahSegment(3, 1), index: 1);

    expect(follow.following, isFalse);
    expect(follow.showReturn, isTrue);
    expect(follow.recited, ayahAt(3, 1));
  });

  test(
    'a plan played again after it stopped has no ayah of the last run',
    () async {
      final plan = recitationPlan();
      player.reach(plan, ayahSegment(2, 40));
      await player.stop();
      expect(follow.recited, isNull);

      // The very same plan, with the segment the stopped run left behind.
      await player.play(plan);
      expect(follow.recited, isNull);
      expect(follow.heard, isNull);

      player.reach(plan, ayahSegment(2, 1));
      expect(follow.recited, ayahAt(2, 1));
      expect(follow.request!.address, ayahAt(2, 1));
    },
  );

  test('a plan after none starts with no ayah of the one before', () {
    final next = recitationPlan();
    player.state = PlayerState(plan: next, segment: basmalaSegment(3));

    expect(follow.recited, isNull);
    expect(follow.heard, ayahAt(3, 1));
  });

  test('a recitation served as whole surahs shows nothing', () {
    final plan = recitationPlan(boundaries: false);
    player.reach(plan, surahSegment(2));

    expect(follow.recited, isNull);
    expect(follow.request, isNull);
    expect(follow.showReturn, isFalse);
    expect(follow.playing, isTrue);

    follow.userScrolled();
    expect(follow.showReturn, isFalse);
  });

  test('a recitation served as whole surahs does not inherit an ayah', () {
    player.reach(recitationPlan(), ayahSegment(2, 40));
    player.reach(recitationPlan(boundaries: false), surahSegment(3));

    expect(follow.recited, isNull);
  });

  test('a reader opened during a basmala offers the way to the first ayah', () {
    final plan = recitationPlan();
    player.reach(plan, basmalaSegment(3));
    final late = RecitationFollow(player);
    addTearDown(late.dispose);
    expect(late.following, isFalse);

    player.reach(plan, ayahSegment(3, 1), index: 1);
    expect(late.showReturn, isTrue);
  });

  test('a reader opened during a recitation offers the way to it', () {
    player.reach(recitationPlan(), ayahSegment(2, 5));
    final late = RecitationFollow(player);
    addTearDown(late.dispose);

    expect(late.recited, ayahAt(2, 5));
    expect(late.following, isFalse);
    expect(late.showReturn, isTrue);
    expect(late.request, isNull);

    late.resume();
    expect(late.request!.address, ayahAt(2, 5));
  });

  test('a reader placed away from the recitation stops following it, '
      'without a scroll', () {
    final plan = recitationPlan();
    player.reach(plan, basmalaSegment(1));

    expect(follow.stopFollowing(), isTrue);
    expect(follow.following, isFalse);

    player.reach(plan, ayahSegment(1, 1));
    expect(follow.showReturn, isTrue);
  });

  test('nothing heard, or stand mode, is not stopped', () {
    expect(follow.stopFollowing(), isFalse);
    expect(follow.following, isTrue);

    player.reach(recitationPlan(), ayahSegment(1, 1));
    follow.stand = true;

    expect(follow.stopFollowing(), isFalse);
    expect(follow.following, isTrue);
  });

  test('stand mode follows whatever the user does', () {
    final plan = recitationPlan();
    player.reach(plan, ayahSegment(2, 5));
    follow.stand = true;

    expect(follow.request!.address, ayahAt(2, 5));
    follow.userScrolled();

    expect(follow.following, isTrue);
    expect(follow.showReturn, isFalse);
    player.reach(plan, ayahSegment(2, 6), index: 1);
    expect(follow.request!.address, ayahAt(2, 6));

    follow.stand = false;
    follow.userScrolled();
    expect(follow.showReturn, isTrue);
  });

  group('running (D-296)', () {
    test('is false before a plan and with none', () {
      expect(follow.running, isFalse);
      expect(RecitationFollow(null).running, isFalse);
    });

    test('is true from the plan\'s publication while the old segment is held, '
        'through its first segment', () {
      final old = recitationPlan();
      player.reach(old, ayahSegment(2, 40));
      final next = recitationPlan();

      player.publish(next);
      expect(follow.running, isTrue);
      expect(follow.heard, ayahAt(2, 40));
      expect(follow.recited, isNull);

      player.reach(next, basmalaSegment(3));
      expect(follow.running, isTrue);
      player.reach(next, ayahSegment(3, 1), index: 1);
      expect(follow.running, isTrue);
      expect(follow.recited, ayahAt(3, 1));
    });

    test('is true between a first plan and its first segment, and notifies '
        'when it changes', () async {
      final plan = recitationPlan();

      await player.play(plan);
      expect(follow.running, isTrue);
      expect(follow.heard, isNull);
      expect(notified, 1);

      player.reach(plan, ayahSegment(2, 1));
      await player.stop();
      expect(follow.running, isFalse);
      expect(notified, greaterThan(1));
    });

    test('is true through a hand-over to a queued plan', () async {
      player.reach(recitationPlan(), ayahSegment(2, 2));
      final seen = <bool>[];
      follow.addListener(() => seen.add(follow.running));

      await player.handOver(
        recitationPlan(),
        ayahSegment(2, 3),
        between: () async => seen.add(follow.running),
      );

      expect(seen, everyElement(isTrue));
      expect(follow.running, isTrue);
    });

    test('is false after a stop, a user stop with a plan queued included', () {
      player.reach(recitationPlan(), ayahSegment(2, 2));
      player.enqueue(recitationPlan());
      player.state = player.state.copyWith(
        playing: false,
        stopReason: () => StopReason.user,
      );

      expect(follow.running, isFalse);
    });

    test('is false when a plan ends with nothing queued, and true again for '
        'a plan after it', () async {
      final plan = recitationPlan();
      player.reach(plan, ayahSegment(2, 2));
      player.state = player.state.copyWith(
        playing: false,
        stopReason: () => StopReason.endOfPlan,
      );
      expect(follow.running, isFalse);

      player.publish(recitationPlan());
      expect(follow.running, isTrue);
    });

    test('is false for a plan without ayah boundaries, whatever it holds', () {
      final plan = recitationPlan(boundaries: false);
      player.publish(plan);
      expect(follow.running, isFalse);

      player.reach(plan, surahSegment(2));
      expect(follow.running, isFalse);
    });

    test('is true for a reader opened while a recitation runs', () {
      player.reach(recitationPlan(), ayahSegment(2, 2));
      final late = RecitationFollow(player);
      addTearDown(late.dispose);

      expect(late.running, isTrue);
    });
  });

  group('a plan that ends with another queued behind it', () {
    test('hands over without a moment in which nothing is heard', () async {
      player.reach(recitationPlan(), ayahSegment(2, 2));
      final heard = <Object?>[];
      follow.addListener(() => heard.add(follow.heard));

      await player.handOver(
        recitationPlan(),
        ayahSegment(2, 3),
        between: () async => heard.add(follow.heard),
      );

      expect(heard, isNot(contains(null)));
      expect(follow.heard, ayahAt(2, 3));
      expect(follow.recited, ayahAt(2, 3));
    });

    test(
      'follows again from the next plan when it reaches another ayah',
      () async {
        player.reach(recitationPlan(), ayahSegment(2, 2));
        follow.userScrolled();
        expect(follow.following, isFalse);

        await player.handOver(recitationPlan(), ayahSegment(2, 3));

        expect(follow.following, isTrue);
        expect(follow.request?.address, ayahAt(2, 3));
      },
    );

    test('is not a stop once the queue is taken: the plan left is held', () {
      player.reach(recitationPlan(), ayahSegment(2, 2));
      player.enqueue(recitationPlan());
      player.state = player.state.copyWith(
        playing: false,
        stopReason: () => StopReason.endOfPlan,
      );
      player.state = player.state.copyWith(queue: const []);

      expect(follow.heard, ayahAt(2, 2));
    });

    test('ending with nothing queued is a stop', () {
      player.reach(recitationPlan(), ayahSegment(2, 2));

      player.state = player.state.copyWith(
        playing: false,
        stopReason: () => StopReason.endOfPlan,
      );

      expect(follow.heard, isNull);
      expect(follow.recited, isNull);
    });

    test('a user stop with another queued is a stop', () {
      player.reach(recitationPlan(), ayahSegment(2, 2));
      player.enqueue(recitationPlan());

      player.state = player.state.copyWith(
        playing: false,
        stopReason: () => StopReason.user,
      );

      expect(follow.heard, isNull);
    });
  });

  test('it stops listening to the player once disposed', () {
    final alone = RecitationFollow(player)..dispose();
    player.reach(recitationPlan(), ayahSegment(2, 5));

    expect(alone.recited, isNull);
  });
}

final class _Spoken extends ValueNotifier<SpokenRange?>
    implements SpokenRangeRepository {
  _Spoken() : super(null);
}
