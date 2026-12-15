import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/data/repositories/quran_text_repository.dart';
import 'package:holyquran/domain/models/pack_text.dart';
import 'package:holyquran/domain/models/quran_address.dart';
import 'package:holyquran/ui/features/mushaf/view_models/page_reader_view_model.dart';
import 'package:holyquran/utils/result.dart';

import 'page_reader_fakes.dart';

QuranAddress _at(int ayah) => QuranAddress('hafs', 1, ayah);

/// Synthetic ayat texts; an ayah in [held] answers only once the test says.
final class _SyntheticText implements QuranTextRepository {
  final held = <QuranAddress, Completer<void>>{};
  final asked = <QuranAddress>[];
  final _given = <QuranAddress, PackText>{};

  /// The text [ayahText] answers for [address], the same one every time.
  PackText given(QuranAddress address) => _given.putIfAbsent(
    address,
    () => PackText.fromPack('synthetic ayah ${address.ayah}'),
  );

  void hold(QuranAddress address) => held[address] = Completer<void>();

  void release(QuranAddress address) => held.remove(address)!.complete();

  @override
  Future<Result<PackText>> ayahText(QuranAddress address) async {
    asked.add(address);
    await held[address]?.future;
    return Ok(given(address));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

// Let the repositories' answers and the chain of neighbours finish.
Future<void> _settle() => Future<void>.delayed(Duration.zero);

// The stored text of the ayat of the page shown, which a screen reader reads
// (AX-01): only the page shown has it, and an answer that comes after the
// reader has moved on is not kept.
void main() {
  late FakeMushafPageRepository pages;
  late _SyntheticText text;
  late PageReaderViewModel model;
  var disposed = false;

  setUp(() {
    disposed = false;
    // Ayat 1 and 2 are on page 1, 3 and 4 on page 2, 5 on page 3.
    pages = FakeMushafPageRepository()
      ..spanResults[1] = Ok([spanOf(_at(1)), spanOf(_at(2))])
      ..spanResults[2] = Ok([spanOf(_at(3)), spanOf(_at(4))])
      ..spanResults[3] = Ok([spanOf(_at(5))]);
    text = _SyntheticText();
  });
  tearDown(() {
    if (!disposed) model.dispose();
    pages.dispose();
  });

  Future<void> open({int page = 1}) async {
    model = PageReaderViewModel(pages: pages, text: text, page: page);
    await model.open();
    await _settle();
  }

  test(
    'reads the text of the ayat of the page shown, and of no other',
    () async {
      await open();

      expect(model.textOf(_at(1)), same(text.given(_at(1))));
      expect(model.textOf(_at(2)), same(text.given(_at(2))));
      expect(model.textOf(_at(3)), isNull);
      expect(text.asked, unorderedEquals([_at(1), _at(2)]));
    },
  );

  group('turning to another page', () {
    test(
      'clears the texts of the old page and loads those of the new',
      () async {
        await open();

        model.turnTo(2);
        expect(model.textOf(_at(1)), isNull);
        expect(model.textOf(_at(2)), isNull);
        await _settle();

        expect(model.textOf(_at(1)), isNull);
        expect(model.textOf(_at(2)), isNull);
        expect(model.textOf(_at(3)), same(text.given(_at(3))));
        expect(model.textOf(_at(4)), same(text.given(_at(4))));
      },
    );

    test('tells its listeners when the new texts are there', () async {
      await open();
      model.turnTo(2);
      var told = false;
      model.addListener(() => told |= model.textOf(_at(3)) != null);

      await _settle();

      expect(told, isTrue);
    });

    test('to a page whose drawing is not there yet loads its texts once it '
        'is', () async {
      pages.hold(3);
      await open(page: 2);
      expect(model.contentOf(3), isA<PageLoading>());

      model.turnTo(3);
      await _settle();
      expect(model.textOf(_at(5)), isNull);

      pages.release(3);
      await _settle();

      expect(model.textOf(_at(5)), same(text.given(_at(5))));
      expect(model.textOf(_at(3)), isNull);
    });
  });

  group('an answer for a page the reader has left', () {
    test('is dropped, and tells no one', () async {
      text
        ..hold(_at(1))
        ..hold(_at(2));
      await open();
      model.turnTo(2);
      await _settle();
      var heard = 0;
      model.addListener(() => heard++);

      text
        ..release(_at(1))
        ..release(_at(2));
      await _settle();

      expect(model.textOf(_at(1)), isNull);
      expect(model.textOf(_at(2)), isNull);
      expect(model.textOf(_at(3)), same(text.given(_at(3))));
      expect(heard, 0);
    });

    test('is dropped when it comes after the reader is disposed', () async {
      text.hold(_at(1));
      await open();
      var heard = 0;
      model.addListener(() => heard++);

      model.dispose();
      disposed = true;
      text.release(_at(1));
      await _settle();

      expect(heard, 0);
    });
  });
}
