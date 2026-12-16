import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/domain/models/pages_failure.dart';
import 'package:holyquran/domain/models/quran_address.dart';
import 'package:holyquran/ui/features/mushaf/view_models/page_reader_view_model.dart';
import 'package:holyquran/ui/features/mushaf/view_models/page_reading_position.dart';
import 'package:holyquran/utils/result.dart';

import '../../../../testing/fakes/fake_player_repository.dart';
import '../../../../testing/fakes/fake_reading_position_repository.dart';
import 'page_reader_fakes.dart';
import 'recitation_fixture.dart';

QuranAddress _at(int surah, int ayah) => QuranAddress('hafs', surah, ayah);

Future<void> _settle() => Future<void>.delayed(Duration.zero);

void main() {
  late FakeMushafPageRepository pages;
  late FakeReadingPositionRepository positions;
  late PageReadingPosition position;

  setUp(() {
    pages = FakeMushafPageRepository()
      ..spanResults[5] = Ok([spanOf(_at(2, 10)), spanOf(_at(2, 11))])
      ..spanResults[6] = Ok([spanOf(_at(2, 11)), spanOf(_at(2, 12))])
      ..spanResults[7] = const Failure(PagesPackNotInstalled());
    positions = FakeReadingPositionRepository();
    position = PageReadingPosition(pages: pages, positions: positions);
  });
  tearDown(() {
    positions.dispose();
    pages.dispose();
  });

  test('saves the first ayah of the page turned to', () async {
    await position.turned(5);

    expect(positions.saved, [_at(2, 10)]);
    expect(positions.last, _at(2, 10));
  });

  test('saves the ayah, not the word, when the pack names a word', () async {
    pages.spanResults[8] = Ok([spanOf(QuranAddress('hafs', 3, 4, 2))]);

    await position.turned(8);

    expect(positions.saved, [_at(3, 4)]);
  });

  test('leaves the position as it was for a page with no ayat', () async {
    positions.last = _at(1, 1);

    await position.turned(9);
    await position.turned(7);

    expect(positions.saved, isEmpty);
    expect(positions.last, _at(1, 1));
  });

  test('of several quick turns saves only the last', () async {
    final first = position.turned(5);
    await position.turned(6);
    await first;

    expect(positions.saved, [_at(2, 11)]);
  });

  group('an ayah the user went to', () {
    test('is saved as it is, not as the first ayah of its page', () async {
      await position.reached(_at(2, 11));

      expect(positions.saved, [_at(2, 11)]);
      expect(positions.last, _at(2, 11));
    });

    test('is saved as an ayah when the address names a word', () async {
      await position.reached(QuranAddress('hafs', 3, 4, 2));

      expect(positions.saved, [_at(3, 4)]);
    });

    test('is not saved again when it is the position already', () async {
      positions.last = _at(2, 11);

      await position.reached(_at(2, 11));

      expect(positions.saved, isEmpty);
    });
  });

  group('the page reader', () {
    late PageReaderViewModel model;
    var disposed = false;

    Future<void> openAsked(
      int page, {
      QuranAddress? address,
      bool savesOpening = true,
    }) async {
      disposed = false;
      model = PageReaderViewModel(
        pages: pages,
        page: page,
        address: address,
        position: position,
        savesOpening: savesOpening,
      );
      await model.open();
      await _settle();
    }

    Future<void> open(int page) async {
      disposed = false;
      model = PageReaderViewModel(pages: pages, page: page, position: position);
      await model.open();
      await _settle();
    }

    tearDown(() {
      if (!disposed) model.dispose();
    });

    test('saves nothing for a page it was only opened at', () async {
      await open(5);

      expect(positions.saved, isEmpty);
    });

    test('saves the first ayah of the page the user asked to go to', () async {
      await openAsked(5);

      expect(positions.saved, [_at(2, 10)]);
    });

    test('saves its opening place once: a pack that is updated before the '
        'user turns the page does not save it again', () async {
      await openAsked(5);
      expect(positions.saved, [_at(2, 10)]);
      // The repository would not write the same ayah twice; forgetting it
      // makes a second save of the opening place show.
      positions.last = null;

      pages.layoutResult = Ok(fakeLayout(digest: 'b'));
      pages.changed();
      await _settle();
      await _settle();

      expect(model.status, PageReaderStatus.ready);
      expect(model.page, 5);
      expect(positions.saved, [_at(2, 10)]);
    });

    test(
      'saves the ayah the user asked to go to, not its page\'s first',
      () async {
        pages.pages[_at(2, 11)] = const Ok(5);

        await openAsked(1, address: _at(2, 11));

        expect(model.page, 5);
        expect(positions.saved, [_at(2, 11)]);
      },
    );

    test('saves nothing for an ayah the pack has no page for', () async {
      await openAsked(1, address: _at(2, 11));

      expect(model.unplacedAddress, _at(2, 11));
      expect(positions.saved, isEmpty);
    });

    test('saves nothing when it was not asked to go anywhere', () async {
      pages.pages[_at(2, 11)] = const Ok(5);

      await openAsked(5, address: _at(2, 11), savesOpening: false);

      expect(positions.saved, isEmpty);
    });

    test(
      'saves nothing when the page shown is not the one the ayah is on, '
      'as when a recitation in stand mode takes the reader elsewhere',
      () async {
        pages.pages[_at(2, 11)] = const Ok(5);
        pages.pages[_at(1, 1)] = const Ok(6);
        final player = FakePlayerRepository();
        player.reach(recitationPlan(), ayahSegment(1, 1));
        disposed = false;
        model = PageReaderViewModel(
          pages: pages,
          address: _at(2, 11),
          position: position,
          savesOpening: true,
          player: player,
        );
        model.follow.stand = true;
        await model.open();
        await _settle();

        expect(model.page, 6);
        expect(positions.saved, isEmpty);
      },
    );

    test('saves the page the user turns to', () async {
      await open(5);

      model.turnTo(6);
      await _settle();

      expect(positions.saved, [_at(2, 11)]);
    });

    test('keeps the save of a turn made as the reader closes', () async {
      await open(5);

      model.turnTo(6);
      model.dispose();
      disposed = true;
      await _settle();

      expect(positions.saved, [_at(2, 11)]);
    });

    test('saves nothing for a turn to the page it is on', () async {
      await open(5);

      model.turnTo(5);
      await _settle();

      expect(positions.saved, isEmpty);
    });
  });
}
