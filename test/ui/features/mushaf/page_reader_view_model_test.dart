import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/domain/models/ayah_span.dart';
import 'package:holyquran/domain/models/pack_failure.dart';
import 'package:holyquran/domain/models/pages_failure.dart';
import 'package:holyquran/domain/models/quran_address.dart';
import 'package:holyquran/ui/features/mushaf/view_models/page_reader_view_model.dart';
import 'package:holyquran/utils/result.dart';

import '../../../../testing/fakes/fake_quran_index_repository.dart';
import 'page_reader_fakes.dart';

QuranAddress _at(int surah, int ayah) => QuranAddress('hafs', surah, ayah);

// Let the repository's answers and the chain of neighbours finish.
Future<void> _settle() => Future<void>.delayed(Duration.zero);

void main() {
  late FakeMushafPageRepository pages;
  var models = <PageReaderViewModel>[];

  setUp(() {
    pages = FakeMushafPageRepository();
    models = [];
  });
  tearDown(() {
    for (final model in models) {
      model.dispose();
    }
    pages.dispose();
  });

  PageReaderViewModel create({
    int page = 1,
    QuranAddress? address,
    bool index = false,
    bool noPages = false,
  }) {
    final model = PageReaderViewModel(
      pages: noPages ? null : pages,
      index: index ? FakeQuranIndexRepository.synthetic() : null,
      page: page,
      address: address,
    );
    models.add(model);
    return model;
  }

  Future<PageReaderViewModel> opened({int page = 1, bool index = false}) async {
    final model = create(page: page, index: index);
    await model.open();
    await _settle();
    return model;
  }

  group('opening', () {
    test('is loading until the layout is read, then shows the page asked '
        'for', () async {
      final model = create(page: 12);
      expect(model.status, PageReaderStatus.loading);

      final opening = model.open();
      await opening;

      expect(model.status, PageReaderStatus.ready);
      expect(model.page, 12);
      expect(model.pageCount, 604);
      expect(model.pageSize!.width, closeTo(382.677, 1e-9));
      expect(model.pageSize!.height, closeTo(547.086, 1e-9));
    });

    test('decodes the page shown first, then the one after it, then the one '
        'before', () async {
      await opened(page: 5);

      expect(pages.drawingCalls, [5, 6, 4]);
    });

    test('has no page before the first and none after the last', () async {
      await opened();
      expect(pages.drawingCalls, [1, 2]);

      pages.drawingCalls.clear();
      final last = create(page: 604);
      await last.open();
      await _settle();

      expect(pages.drawingCalls, [604, 603]);
    });

    test('opens at the page of an ayah, by the pack', () async {
      pages.pages[_at(2, 255)] = const Ok(48);
      final model = create(address: _at(2, 255));

      await model.open();

      expect(model.page, 48);
    });

    test(
      'opens at the page asked for when the pack has not the ayah',
      () async {
        final model = create(page: 3, address: _at(2, 255));

        await model.open();

        expect(model.page, 3);
        expect(model.unplacedAddress, _at(2, 255));
      },
    );

    test('has no unplaced ayah when the pack places it', () async {
      pages.pages[_at(2, 255)] = const Ok(48);
      final model = create(address: _at(2, 255));

      await model.open();

      expect(model.unplacedAddress, isNull);
    });

    test('keeps a page past the last inside the pack', () async {
      final model = create(page: 9999);

      await model.open();

      expect(model.page, 604);
    });

    test('is opened once', () async {
      final model = await opened();

      await model.open();

      expect(pages.layoutCalls, 1);
    });
  });

  group('without pages', () {
    test('is unavailable when the build provides no repository', () async {
      final model = create(noPages: true);

      await model.open();

      expect(model.status, PageReaderStatus.unavailable);
      expect(model.pageCount, 0);
    });

    for (final (name, error) in [
      ('no pack installed', const PagesPackNotInstalled()),
      ('a pack not bound to the text in use', const PagesPackNotBound()),
    ]) {
      test('is unavailable with $name, and draws nothing', () async {
        pages.layoutResult = Failure(error);
        final model = create();

        await model.open();

        expect(model.status, PageReaderStatus.unavailable);
        expect(pages.drawingCalls, isEmpty);
      });
    }

    test('has failed when the pack fails its checks', () async {
      pages.layoutResult = const Failure(SignatureRejected('pack'));
      final model = create();

      await model.open();

      expect(model.status, PageReaderStatus.failed);
      expect(model.failure, isA<SignatureRejected>());
    });

    test(
      'becomes unavailable when the pack goes while a page is read',
      () async {
        pages.drawings[1] = const Failure(PagesPackNotInstalled());

        final model = await opened();

        expect(model.status, PageReaderStatus.unavailable);
      },
    );

    test('follows the pack being installed', () async {
      pages.layoutResult = const Failure(PagesPackNotInstalled());
      final model = await opened(page: 7);
      var notified = 0;
      model.addListener(() => notified++);

      pages.layoutResult = Ok(fakeLayout());
      pages.changed();
      await _settle();
      await _settle();

      expect(model.status, PageReaderStatus.ready);
      expect(model.page, 7);
      expect(model.contentOf(7), isA<PageDrawn>());
      expect(notified, greaterThan(0));
    });

    test('lets a notification that leaves the pack as it was pass: the pages '
        'stay and nothing is decoded again', () async {
      final model = await opened(page: 5);
      final before = model.contentOf(5);
      pages.drawingCalls.clear();
      var notified = 0;
      model.addListener(() => notified++);

      pages.changed();
      await _settle();
      await _settle();

      expect(model.status, PageReaderStatus.ready);
      expect(identical(model.contentOf(5), before), isTrue);
      expect(model.contentOf(4), isA<PageDrawn>());
      expect(pages.drawingCalls, isEmpty);
      expect(notified, 0);
    });

    test('reads the pages again when the pack is another', () async {
      final model = await opened(page: 5);
      final before = model.contentOf(5);
      pages.drawingCalls.clear();

      pages.layoutResult = Ok(fakeLayout(digest: 'b'));
      pages.changed();
      await _settle();
      await _settle();

      expect(pages.drawingCalls, [5, 6, 4]);
      expect(identical(model.contentOf(5), before), isFalse);
      expect(model.contentOf(5), isA<PageDrawn>());
    });

    test('keeps the ayah it opens at through a notification while the pack '
        'looks it up', () async {
      pages.pages[_at(2, 255)] = const Ok(48);
      pages.heldPageOf = Completer<void>();
      final model = create(address: _at(2, 255));
      final opening = model.open();
      await _settle();

      pages.changed();
      await _settle();
      pages.heldPageOf!.complete();
      await opening;
      await _settle();
      await _settle();

      expect(model.status, PageReaderStatus.ready);
      expect(model.page, 48);
    });

    test('follows the pack being removed', () async {
      final model = await opened();

      pages.layoutResult = const Failure(PagesPackNotInstalled());
      pages.changed();
      await _settle();

      expect(model.status, PageReaderStatus.unavailable);
      expect(model.contentOf(1), isA<PageLoading>());
    });
  });

  group('the pages kept', () {
    test('are the page shown and one either side', () async {
      final model = await opened(page: 5);

      expect(model.retained, {4, 5, 6});
      for (final page in [4, 5, 6]) {
        expect(model.contentOf(page), isA<PageDrawn>());
      }
    });

    test('are let go of when the reader turns away', () async {
      final model = await opened(page: 5);

      model.turnTo(10);
      await _settle();

      expect(model.page, 10);
      expect(model.retained, {9, 10, 11});
      expect(model.contentOf(5), isA<PageLoading>());
      expect(model.contentOf(10), isA<PageDrawn>());
      expect(model.contentOf(11), isA<PageDrawn>());
    });

    test('turning one page keeps the page it leaves, and decodes one '
        'more', () async {
      final model = await opened(page: 5);
      pages.drawingCalls.clear();

      model.turnTo(6);
      await _settle();

      expect(pages.drawingCalls, [7]);
      expect(model.contentOf(5), isA<PageDrawn>());
    });

    test(
      'are the same drawing when the reader returns inside the window',
      () async {
        final model = await opened(page: 5);
        final before = switch (model.contentOf(5)) {
          PageDrawn(:final drawing) => drawing,
          _ => fail('not drawn'),
        };

        model.turnTo(6);
        model.turnTo(5);
        await _settle();

        expect(
          identical(before, switch (model.contentOf(5)) {
            PageDrawn(:final drawing) => drawing,
            _ => null,
          }),
          isTrue,
        );
      },
    );

    test('keep the page shown inside 1 to the last', () async {
      final model = await opened();

      model.turnTo(0);
      expect(model.page, 1);
      model.turnTo(9999);
      expect(model.page, 604);
    });

    test('drop a drawing that arrives after the reader has gone', () async {
      pages.hold(5);
      final model = create(page: 5);
      final opening = model.open();
      await _settle();
      model.turnTo(100);
      await _settle();

      pages.release(5);
      await opening;
      await _settle();

      expect(model.contentOf(5), isA<PageLoading>());
      expect(model.contentOf(100), isA<PageDrawn>());
    });

    test('stay out of the way of a page that is slow: the page shown is '
        'asked for first', () async {
      pages.hold(5);
      final model = create(page: 5);
      unawaited(model.open());
      await _settle();

      expect(pages.drawingCalls, [5]);
      pages.release(5);
      await _settle();
      expect(pages.drawingCalls, [5, 6, 4]);
    });
  });

  group('a part that fails', () {
    test('shows as failed, the other pages still draw', () async {
      pages.drawings[5] = const Failure(FileHashMismatch('pack', 'pages-01'));

      final model = await opened(page: 5);

      expect(model.contentOf(5), isA<PageFailed>());
      expect(model.contentOf(4), isA<PageDrawn>());
      expect(model.contentOf(6), isA<PageDrawn>());
      expect(model.status, PageReaderStatus.ready);
    });

    test('a page whose spans fail still draws, without a bar', () async {
      pages.spanResults[1] = const Failure(PackInconsistent('pack', 'x'));

      final model = await opened(index: true);

      expect(model.contentOf(1), isA<PageDrawn>());
      expect(model.bar, isNull);
    });
  });

  group('the position bar', () {
    test('names the surah, juz and hizb of the first ayah of the page, and '
        'the page is the reader\'s own', () async {
      pages.spanResults[1] = Ok([spanOf(_at(2, 1)), spanOf(_at(2, 2))]);

      final model = await opened(index: true);
      final bar = model.bar!;

      expect(bar.surah.verbatim, 'Synthetic surah 2');
      expect((bar.juz, bar.hizb), (2, 3));
      expect(model.page, 1);
    });

    test('follows the page shown', () async {
      pages.spanResults[1] = Ok([spanOf(_at(1, 1))]);
      pages.spanResults[2] = Ok([spanOf(_at(3, 1))]);
      final model = await opened(index: true);
      expect(model.bar!.surah.verbatim, 'Synthetic surah 1');

      model.turnTo(2);

      expect(model.bar!.surah.verbatim, 'Synthetic surah 3');
    });

    test('is left out with no index', () async {
      pages.spanResults[1] = Ok([spanOf(_at(1, 1))]);

      final model = await opened();

      expect(model.bar, isNull);
    });

    test('is left out for a page with no ayat', () async {
      final model = await opened(index: true);

      expect(model.bar, isNull);
    });

    test('is left out for an ayah the text in use does not have', () async {
      pages.spanResults[1] = Ok([spanOf(_at(40, 1))]);

      final model = await opened(index: true);

      expect(model.bar, isNull);
    });

    test('is left out while the page is loading', () async {
      pages.spanResults[1] = Ok([spanOf(_at(1, 1))]);
      pages.hold(1);
      final model = create(index: true);
      unawaited(model.open());
      await _settle();

      expect(model.bar, isNull);
      pages.release(1);
    });
  });

  group('distraction-free mode', () {
    test('toggles and tells its listeners once for each change', () async {
      final model = await opened();
      var notified = 0;
      model.addListener(() => notified++);

      model.toggleInterface();
      model.setDistractionFree(true);
      model.toggleInterface();

      expect(model.distractionFree, isFalse);
      expect(notified, 2);
    });
  });

  group('a tap', () {
    // Two made-up ayat on page 1: the second on two lines.
    const first = PageBox(left: 100, right: 300, top: 500, bottom: 400);
    const secondTop = PageBox(left: 0, right: 300, top: 400, bottom: 300);
    const secondBottom = PageBox(left: 0, right: 150, top: 300, bottom: 200);

    Future<PageReaderViewModel> withAyat() async {
      pages.spanResults[1] = Ok([
        AyahSpan(address: _at(1, 1), boxes: const [first]),
        AyahSpan(address: _at(1, 2), boxes: const [secondTop, secondBottom]),
      ]);
      return opened();
    }

    test('on an ayah selects it, leaving the interface as it is', () async {
      final model = await withAyat();

      model.tap(1, (x: 200, y: 450));

      expect(model.selectedAyah, _at(1, 1));
      expect(model.distractionFree, isFalse);
    });

    test('finds the ayah by any of its lines, and by the edges the box '
        'holds: left and top in, right and bottom out', () async {
      final model = await withAyat();

      expect(model.ayahAt(1, 100, 450), _at(1, 1));
      expect(model.ayahAt(1, 99, 450), isNull);
      expect(model.ayahAt(1, 299, 450), _at(1, 1));
      expect(model.ayahAt(1, 300, 450), isNull);
      expect(model.ayahAt(1, 200, 500), _at(1, 1));
      expect(model.ayahAt(1, 200, 501), isNull);
      // Touching lines: the point on the shared edge is the lower line's.
      expect(model.ayahAt(1, 200, 401), _at(1, 1));
      expect(model.ayahAt(1, 200, 400), _at(1, 2));
      expect(model.ayahAt(1, 50, 250), _at(1, 2));
      expect(model.ayahAt(1, 200, 250), isNull);
    });

    test('off every ayah, or off the page, toggles the interface', () async {
      final model = await withAyat();

      model.tap(1, (x: 900, y: 900));
      expect(model.distractionFree, isTrue);
      model.tap(1, null);
      expect(model.distractionFree, isFalse);
      expect(model.selectedAyah, isNull);
    });

    test(
      'on a page with no geometry, or none yet, toggles the interface',
      () async {
        pages.spanResults[1] = Failure(Exception('geometry'));
        final model = await opened();

        model.tap(1, (x: 200, y: 450));
        expect(model.distractionFree, isTrue);
        expect(model.ayahAt(2, 200, 450), isNull);
      },
    );

    test('while an ayah is selected only clears it', () async {
      final model = await withAyat();
      model.tap(1, (x: 200, y: 450));

      model.tap(1, (x: 50, y: 250));

      expect(model.selectedAyah, isNull);
      expect(model.distractionFree, isFalse);
    });

    test('select chooses an ayah as a tap does, and keeps one already '
        'chosen', () async {
      final model = await withAyat();
      var notified = 0;
      model.addListener(() => notified++);

      model.select(_at(1, 2));
      model.select(_at(1, 2));

      expect(model.selectedAyah, _at(1, 2));
      expect(notified, 1);
      expect(model.distractionFree, isFalse);
    });

    test('says which rectangles of a page the selection has', () async {
      final model = await withAyat();
      expect(model.selectionOn(1), isEmpty);

      model.tap(1, (x: 50, y: 250));

      expect(model.selectionOn(1), [secondTop, secondBottom]);
      expect(model.selectionOn(2), isEmpty);
    });

    test('is let go of by clearing, by turning the page and by a new '
        'pack', () async {
      final model = await withAyat();
      var notified = 0;
      model.addListener(() => notified++);

      model.tap(1, (x: 200, y: 450));
      model.clearSelection();
      model.clearSelection();
      expect(model.selectedAyah, isNull);
      expect(notified, 2);

      model.tap(1, (x: 200, y: 450));
      model.turnTo(2);
      expect(model.selectedAyah, isNull);

      model.turnTo(1);
      await _settle();
      model.tap(1, (x: 200, y: 450));
      pages.layoutResult = Ok(fakeLayout(digest: 'b'));
      pages.changed();
      await _settle();
      expect(model.selectedAyah, isNull);
    });
  });

  test('says nothing after it is disposed, and stops listening to the '
      'pack', () async {
    pages.hold(1);
    final model = PageReaderViewModel(pages: pages);
    final opening = model.open();
    await _settle();
    model.dispose();

    pages.release(1);
    await opening;
    await _settle();
    pages.changed();
    await _settle();

    expect(pages.layoutCalls, 1);
  });
}
