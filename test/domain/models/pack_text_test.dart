import 'package:flutter_test/flutter_test.dart';

import 'package:holyquran/domain/models/pack_text.dart';

/// Built at run time, so that equal values are not one canonical constant.
PackText _text(String value) => PackText.fromPack(value);

void main() {
  const samples = [
    '',
    'synthetic sample',
    '  leading, trailing  and double spaces  ',
    'e\u0301 and \u00E9 stay apart',
    'ab \u{1F600} cd',
    '\uFEFFsynthetic after a BOM',
  ];

  test('verbatim returns exactly the value it was given', () {
    for (final sample in samples) {
      final text = _text(sample);
      expect(identical(text.verbatim, sample), isTrue);
      expect(text.verbatim.codeUnits, sample.codeUnits);
    }
  });

  test('equality and hash code are by exact value', () {
    expect(_text('synthetic sample'), _text('synthetic sample'));
    expect(
      _text('synthetic sample').hashCode,
      _text('synthetic sample').hashCode,
    );
    expect(
      _text('e\u0301'),
      isNot(_text('\u00E9')),
      reason: 'canonically equivalent forms are different pack values',
    );
    expect(_text('a '), isNot(_text('a')));
    expect(_text('synthetic sample'), isNot('synthetic sample'));
  });

  test('toString gives the length in code units, never the value', () {
    expect(_text('ab \u{1F600} cd').toString(), 'PackText(8 code units)');
    expect(_text('').toString(), 'PackText(0 code units)');
    for (final sample in samples.where((s) => s.trim().isNotEmpty)) {
      expect(_text(sample).toString(), isNot(contains(sample)));
      expect('${_text(sample)}', isNot(contains('synthetic')));
    }
  });

  test('isSliceBoundary holds within the text, between characters', () {
    final text = _text('ab \u{1F600} cd');
    expect(
      [
        for (var offset = -1; offset <= 9; offset++)
          text.isSliceBoundary(offset),
      ],
      [false, true, true, true, true, false, true, true, true, true, false],
    );
    expect(_text('').isSliceBoundary(0), isTrue);
    expect(_text('').isSliceBoundary(1), isFalse);
    expect(_text('\u{1F600}').isSliceBoundary(1), isFalse);
    expect(_text('\u{1F600}').isSliceBoundary(2), isTrue);
  });

  test('isSliceBoundary allows a lone surrogate to be cut around', () {
    final text = _text('a\uD83Db');
    expect(
      [for (var i = 0; i <= 3; i++) text.isSliceBoundary(i)],
      [true, true, true, true],
    );
  });

  test('length counts UTF-16 code units, and is not the text', () {
    expect(_text('').length, 0);
    expect(_text('synthetic sample').length, 16);
    expect(_text('ab \u{1F600} cd').length, 8);
    expect(_text('e\u0301').length, 2);
    expect(_text('\u00E9').length, 1);
  });

  group('slice', () {
    test('gives the text between two offsets, unchanged', () {
      final text = _text('  ab \u{1F600}  e\u0301 \uFEFF cd ');
      for (final (start, end) in [(0, 0), (0, 2), (2, 4), (5, 7), (0, 17)]) {
        expect(
          text.slice(start, end).verbatim.codeUnits,
          text.verbatim.codeUnits.sublist(start, end),
        );
      }
    });

    test('the whole text is an equal text', () {
      for (final sample in samples) {
        final text = _text(sample);
        expect(text.slice(0, text.length), text);
        expect(text.slice(0, text.length).verbatim.codeUnits, sample.codeUnits);
      }
    });

    test('keeps edge spaces, a decomposed letter and a leading U+FEFF', () {
      final text = _text('\uFEFF e\u0301 ');
      expect(text.slice(1, 5).verbatim, ' e\u0301 ');
      expect(text.slice(0, 2).verbatim, '\uFEFF ');
    });

    test('refuses an offset outside the text', () {
      final text = _text('synthetic');
      expect(() => text.slice(-1, 3), throwsRangeError);
      expect(() => text.slice(0, 10), throwsRangeError);
      expect(() => text.slice(10, 10), throwsRangeError);
    });

    test('refuses a reversed range', () {
      expect(() => _text('synthetic').slice(4, 3), throwsRangeError);
    });

    test('refuses an offset between the two halves of a surrogate pair', () {
      final text = _text('ab \u{1F600} cd');
      expect(() => text.slice(0, 4), throwsRangeError);
      expect(() => text.slice(4, 6), throwsRangeError);
      expect(text.slice(3, 5).verbatim, '\u{1F600}');
    });
  });

  group('hasSpace', () {
    test('finds a U+0020 in range only', () {
      final text = _text('ab cd\u00A0');
      expect(text.hasSpace(0, 5), isTrue);
      expect(text.hasSpace(0, 2), isFalse);
      expect(text.hasSpace(3, 6), isFalse);
      expect(text.hasSpace(2, 2), isFalse);
      expect(text.hasSpace(0, 9), isFalse);
    });
  });

  group('isSpaces', () {
    test('holds for a run of U+0020 and for an empty range', () {
      final text = _text('ab   cd');
      expect(text.isSpaces(2, 5), isTrue);
      expect(text.isSpaces(3, 4), isTrue);
      expect(text.isSpaces(0, 0), isTrue);
      expect(text.isSpaces(7, 7), isTrue);
    });

    test('fails on any other code unit, U+00A0 and U+3000 included', () {
      final text = _text(' \u00A0\u3000\u200B\t a');
      expect(text.isSpaces(0, 1), isTrue);
      for (var offset = 1; offset < 5; offset++) {
        expect(text.isSpaces(offset, offset + 1), isFalse, reason: '$offset');
      }
      expect(text.isSpaces(0, 2), isFalse);
      expect(text.isSpaces(5, 6), isTrue);
    });

    test('fails outside the text and for a reversed range', () {
      final text = _text('   ');
      expect(text.isSpaces(-1, 2), isFalse);
      expect(text.isSpaces(0, 4), isFalse);
      expect(text.isSpaces(3, 2), isFalse);
    });
  });
}
