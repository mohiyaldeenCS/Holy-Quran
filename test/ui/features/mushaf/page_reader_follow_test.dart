import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/domain/models/ayah_span.dart';
import 'package:holyquran/domain/models/pages_failure.dart';
import 'package:holyquran/domain/models/quran_address.dart';
import 'package:holyquran/ui/features/mushaf/view_models/page_reader_view_model.dart';
import 'package:holyquran/utils/result.dart';

import '../../../../testing/fakes/fake_player_repository.dart';
import 'page_reader_fakes.dart';
import 'recitation_fixture.dart';

QuranAddress _ayah(int number) => ayahAt(1, number);

const _boxes = {
  1: [PageBox(left: 0, right: 10, top: 90, bottom: 80)],
  2: [
    PageBox(left: 0, right: 10, top: 70, bottom: 60),
    PageBox(left: 0, right: 5, top: 60, bottom: 50),
  ],
  3: [PageBox(left: 0, right: 10, top: 40, bottom: 30)],
};

// Ayat 1 and 2 are on page 5, ayah 3 starts page 6, ayah 4 is on page 9.
const _pageOf = {1: 5, 2: 5, 3: 6, 4: 9};

FakeMushafPageRepository _pack() {
  final pack = FakeMushafPageRepository();
  final onPage = <int, List<AyahSpan>>{};
  for (final MapEntry(key: ayah, value: page) in _pageOf.entries) {
    pack.pages[_ayah(ayah)] = Ok(page);
    (onPage[page] ??= []).add(
      AyahSpan(address: _ayah(ayah), boxes: _boxes[ayah] ?? _boxes[1]!),
    );
  }
  for (final MapEntry(key: page, value: spans) in onPage.entries) {
    pack.spanResults[page] = Ok(spans);
  }
  return pack;
}

Future<void> _settle() => Future<void>.delayed(Duration.zero);

// Follows the recitation the player holds (SY-01, SY-03, D-262): shows the
// recited ayah's rectangles on its page, turns to the page the recitation
// reaches, stops when the user turns a page, and goes back on request.
void main() {
  late FakeMushafPageRepository pack;
  late FakePlayerRepository player;
  late PageReaderViewModel model;
  final plan = recitationPlan();
  var notified = 0;

  Future<void> open({int page = 5}) async {
    model = PageReaderViewModel(pages: pack, player: player, page: page)
      ..addListener(() => notified++);
    addTearDown(model.dispose);
    await model.open();
    await _settle();
  }

  Future<void> reach(int ayah) async {
    player.reach(plan, ayahSegment(1, ayah));
    await _settle();
  }

  setUp(() {
    pack = _pack();
    player = FakePlayerRepository();
    notified = 0;
  });
  tearDown(() => pack.dispose());

  group('the recited ayah (SY-01)', () {
    test('is none before a recitation, and has no rectangles', () async {
      await open();

      expect(model.recitedAyah, isNull);
      expect(model.recitedOn(5), isEmpty);
      expect(model.showReturn, isFalse);
    });

    test(
      'has the rectangles of its span on its page and none elsewhere',
      () async {
        await open();

        await reach(2);

        expect(model.recitedAyah, _ayah(2));
        expect(model.recitedOn(5), _boxes[2]);
        expect(model.recitedOn(6), isEmpty);
        expect(model.recitedOn(4), isEmpty);
      },
    );

    test('moves with the recitation and is told to the screen once', () async {
      await open();
      await reach(1);
      final before = notified;

      await reach(2);

      expect(model.recitedOn(5), _boxes[2]);
      expect(notified, before + 1);
    });

    test('stays while paused and goes when playback stops', () async {
      await open();
      await reach(1);

      await player.pause();
      await _settle();
      expect(model.recitedOn(5), _boxes[1]);

      await player.stop();
      await _settle();
      expect(model.recitedAyah, isNull);
      expect(model.recitedOn(5), isEmpty);
    });

    test('is not the selected ayah', () async {
      await open();
      await reach(1);

      model.select(_ayah(2));

      expect(model.recitedOn(5), _boxes[1]);
      expect(model.selectionOn(5), _boxes[2]);
    });

    test(
      'is none without a player or for a plan without ayah events',
      () async {
        model = PageReaderViewModel(pages: pack, page: 5);
        addTearDown(model.dispose);
        await model.open();
        expect(model.recitedAyah, isNull);

        player.reach(recitationPlan(boundaries: false), surahSegment(1));
        await open();
        expect(model.recitedAyah, isNull);
        expect(model.showReturn, isFalse);
      },
    );
  });

  group('turning to the recitation (SY-03)', () {
    test('turns to the page of the ayah the recitation reaches', () async {
      await open();
      await reach(1);
      expect(model.page, 5);

      await reach(3);

      expect(model.page, 6);
      expect(model.follow.following, isTrue);
      expect(model.showReturn, isFalse);
    });

    test('does not turn while the ayah stays on the page', () async {
      await open();
      await reach(1);
      final before = notified;

      await reach(2);

      expect(model.page, 5);
      expect(notified, before + 1);
    });

    test(
      'is not stopped by the deck reporting the page it turned to',
      () async {
        await open();
        await reach(3);

        model.turnTo(6);

        expect(model.follow.following, isTrue);
      },
    );

    test('is stopped by a page the user turns to', () async {
      await open();
      await reach(1);

      model.turnTo(4);
      await reach(3);

      expect(model.page, 4);
      expect(model.follow.following, isFalse);
      expect(model.showReturn, isTrue);
    });

    test(
      'stays stopped when the user turns back to the recited ayah\'s page',
      () async {
        await open();
        await reach(1);
        model.turnTo(4);
        model.turnTo(5);

        await reach(3);

        expect(model.page, 5);
        expect(model.showReturn, isTrue);
      },
    );

    test('is resumed by going back to the recited ayah\'s page', () async {
      await open();
      await reach(3);
      model.turnTo(1);
      expect(model.showReturn, isTrue);

      model.follow.resume();
      await _settle();

      expect(model.page, 6);
      expect(model.showReturn, isFalse);
      await reach(4);
      expect(model.page, 9);
    });

    test('is not shown the way back when nothing is recited', () async {
      await open();

      model.turnTo(7);

      expect(model.showReturn, isFalse);
      expect(model.page, 7);
    });

    test('drops a turn the user answered before the pack did', () async {
      await open();
      await reach(1);
      pack.heldPageOf = Completer<void>();

      unawaited(reach(3));
      await _settle();
      model.turnTo(2);
      pack.heldPageOf!.complete();
      await _settle();

      expect(model.page, 2);
    });

    test('leaves a pack that has not the ayah where it is', () async {
      await open();
      await reach(1);

      player.reach(plan, ayahSegment(1, 20));
      await _settle();

      expect(model.page, 5);
      expect(model.recitedAyah, _ayah(20));
      expect(model.follow.following, isTrue);
    });

    test('is not asked of a reader that has no pack to show', () async {
      model = PageReaderViewModel(pages: null, player: player);
      addTearDown(model.dispose);
      await model.open();

      await reach(3);

      expect(model.status, PageReaderStatus.unavailable);
      expect(model.page, 1);
    });
  });

  group('opening during a recitation (SY-03, D-275)', () {
    test('opens on the page asked for and offers the way back when the '
        'recited ayah is on another', () async {
      await reach(3);

      await open();

      expect(model.page, 5);
      expect(model.follow.following, isFalse);
      expect(model.showReturn, isTrue);
      expect(model.recitedAyah, _ayah(3));
    });

    test('does not move when the recitation goes on elsewhere', () async {
      await reach(3);
      await open();

      await reach(4);

      expect(model.page, 5);
      expect(model.showReturn, isTrue);
    });

    test(
      'the way back goes to the recited ayah\'s page and follows again',
      () async {
        await reach(3);
        await open();

        model.follow.resume();
        await _settle();

        expect(model.page, 6);
        expect(model.showReturn, isFalse);

        await reach(4);

        expect(model.page, 9);
      },
    );

    test('opens on the recited page and follows from there', () async {
      await reach(1);

      await open();

      expect(model.page, 5);
      expect(model.follow.following, isTrue);
      expect(model.showReturn, isFalse);

      await reach(3);

      expect(model.page, 6);
    });

    test('follows from a page it was asked for by address, when the recited '
        'ayah is on it', () async {
      await reach(3);
      model = PageReaderViewModel(
        pages: pack,
        player: player,
        address: _ayah(3),
      );
      addTearDown(model.dispose);
      await model.open();
      await _settle();

      expect(model.page, 6);
      expect(model.follow.following, isTrue);
      expect(model.showReturn, isFalse);
    });

    test('opens at the address asked for, and not the recited page, when '
        'they differ', () async {
      await reach(3);
      model = PageReaderViewModel(
        pages: pack,
        player: player,
        address: _ayah(4),
      );
      addTearDown(model.dispose);
      await model.open();
      await _settle();

      expect(model.page, 9);
      expect(model.showReturn, isTrue);
    });

    test('a basmala that comes before an ayah on the page is followed from '
        'there', () async {
      player.reach(plan, basmalaSegment(1));

      await open();

      expect(model.page, 5);
      expect(model.follow.following, isTrue);

      await reach(3);

      expect(model.page, 6);
    });

    test('a basmala before an ayah on another page is not followed', () async {
      player.reach(plan, basmalaSegment(1));

      await open(page: 7);

      expect(model.page, 7);
      expect(model.follow.following, isFalse);
    });

    test('opens on the page asked for when nothing is recited', () async {
      await open(page: 7);

      expect(model.page, 7);
      expect(model.showReturn, isFalse);
    });

    test('opens at the address asked for when nothing is recited', () async {
      pack.pages[_ayah(4)] = const Ok(9);
      model = PageReaderViewModel(
        pages: pack,
        player: player,
        address: _ayah(4),
      );
      addTearDown(model.dispose);
      await model.open();

      expect(model.page, 9);
    });
  });

  group(
    'a pack that becomes ready after the recitation moved (SY-03, D-275)',
    () {
      Future<void> openWhileLoading({int page = 5}) async {
        pack.heldLayout = Completer<void>();
        model = PageReaderViewModel(pages: pack, player: player, page: page)
          ..addListener(() => notified++);
        addTearDown(model.dispose);
        unawaited(model.open());
        await _settle();
      }

      Future<void> ready() async {
        pack.heldLayout!.complete();
        await _settle();
      }

      test('a recitation that starts elsewhere while the layout is read is not '
          'followed, and the way back is offered', () async {
        await openWhileLoading();

        await reach(3);
        await ready();

        expect(model.status, PageReaderStatus.ready);
        expect(model.page, 5);
        expect(model.follow.following, isFalse);
        expect(model.showReturn, isTrue);

        await reach(4);
        expect(model.page, 5);
      });

      test('a recitation that moves elsewhere while the layout is read is not '
          'followed', () async {
        await openWhileLoading();
        await reach(1);

        await reach(3);
        await ready();

        expect(model.page, 5);
        expect(model.showReturn, isTrue);
      });

      test('a recitation that starts on the page while the layout is read is '
          'followed from there', () async {
        await openWhileLoading();

        await reach(2);
        await ready();

        expect(model.page, 5);
        expect(model.follow.following, isTrue);
        expect(model.showReturn, isFalse);

        await reach(3);
        expect(model.page, 6);
      });

      test('a basmala before an ayah elsewhere, while the layout is read, is '
          'not followed to it', () async {
        pack.pages[ayahAt(2, 1)] = const Ok(9);
        await openWhileLoading();

        player.reach(plan, basmalaSegment(2));
        await _settle();
        await ready();
        player.reach(plan, ayahSegment(2, 1));
        await _settle();

        expect(model.page, 5);
        expect(model.showReturn, isTrue);
      });

      test('way back goes to the recited page and follows again', () async {
        await openWhileLoading();
        await reach(3);
        await ready();

        model.follow.resume();
        await _settle();

        expect(model.page, 6);
        expect(model.showReturn, isFalse);
      });

      test('a recitation that moves while the page is looked up is the one '
          'the reader is set against', () async {
        pack.heldLayout = null;
        await reach(1);
        pack.heldPageOf = Completer<void>();
        model = PageReaderViewModel(pages: pack, player: player, page: 5);
        addTearDown(model.dispose);
        unawaited(model.open());
        await _settle();

        await reach(3);
        pack.heldPageOf!.complete();
        await _settle();

        expect(model.status, PageReaderStatus.ready);
        expect(model.page, 5);
        expect(model.showReturn, isTrue);
      });
    },
  );

  group('a pack removed and installed again (SY-03, D-275)', () {
    Future<void> remove() async {
      pack.layoutResult = const Failure(PagesPackNotInstalled());
      pack.changed();
      await _settle();
    }

    Future<void> install() async {
      pack.layoutResult = Ok(fakeLayout(digest: 'b'));
      pack.changed();
      await _settle();
    }

    test('a reader that follows turns to the page the recitation reached '
        'while the pack was missing', () async {
      await open();
      await reach(1);
      await remove();
      expect(model.status, PageReaderStatus.unavailable);

      await reach(3);
      await install();

      expect(model.status, PageReaderStatus.ready);
      expect(model.page, 6);
      expect(model.follow.following, isTrue);
      expect(model.showReturn, isFalse);

      await reach(4);
      expect(model.page, 9);
    });

    test('a reader that follows stays when the recitation is on its '
        'page', () async {
      await open();
      await reach(1);
      await remove();

      await reach(2);
      await install();

      expect(model.page, 5);
      expect(model.follow.following, isTrue);
    });

    test('a reader that does not follow keeps its page and the way back, '
        'and does not resume on the recited page', () async {
      await open();
      await reach(1);
      model.turnTo(4);
      await remove();

      await reach(3);
      await install();

      expect(model.page, 4);
      expect(model.showReturn, isTrue);

      model.turnTo(6);
      expect(model.showReturn, isTrue);
    });

    test('turns by the recitation\'s own path, which does not stop '
        'following', () async {
      await open();
      await reach(1);
      await remove();
      await reach(3);

      await install();

      expect(model.follow.following, isTrue);
    });
  });
}
