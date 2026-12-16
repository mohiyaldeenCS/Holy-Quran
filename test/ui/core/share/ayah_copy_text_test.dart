import 'dart:convert';
import 'dart:io';

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/data/repositories/pack_quran_text_repository.dart';
import 'package:holyquran/domain/models/copy_form.dart';
import 'package:holyquran/domain/models/pack_failure.dart';
import 'package:holyquran/domain/models/quran_address.dart';
import 'package:holyquran/domain/models/reading_theme.dart';
import 'package:holyquran/l10n/app_localizations.dart';
import 'package:holyquran/ui/core/l10n/arabic_digits.dart';
import 'package:holyquran/ui/core/share/ayah_copy_text.dart';
import 'package:holyquran/ui/core/widgets/copy_sheet.dart';
import 'package:holyquran/ui/core/widgets/quran_text.dart';
import 'package:holyquran/utils/result.dart';

import '../../../../testing/golden.dart';
import '../../../integrity/installed_packs.dart';
import '../../../integrity/pack_integrity_suite.dart';
import 'share_test_pack.dart';

// SH-01 and SH-05: the copied text is the pack's bytes in the ARB format,
// for every ayah of the synthetic pack, of each text pack under assets/packs/
// and of a pack given with HOLYQURAN_PACK_DIR, and the copy sheet's preview, laid out, is that text.
// The format is read from the ARB file, so no template is typed here;
// nothing of the text is ever printed.

final _l10n = lookupAppLocalizations(const Locale('ar'));

final _templates = jsonDecode(
  File('lib/l10n/app_ar.arb').readAsStringSync(),
) as Map<String, Object?>;

final _placeholder = RegExp(r'\{(\w+)\}');

/// The ARB key of each form's format.
const _formatKeys = {
  CopyForm.ayahOnly: 'copyFormatAyahOnly',
  CopyForm.withSurah: 'copyFormatWithSurah',
  CopyForm.withSurahAndNumber: 'copyFormatFull',
};

/// The bytes of [form]'s ARB format filled with the stored [ayah] and
/// [surah] and the number [ayahNumber] in Arabic-Indic digits.
List<int> _expected(
  CopyForm form,
  List<int> ayah,
  List<int> surah,
  int ayahNumber,
) {
  final key = _formatKeys[form]!;
  final template = _templates[key]! as String;
  final bytes = <int>[];
  var at = 0;
  for (final match in _placeholder.allMatches(template)) {
    bytes
      ..addAll(utf8.encode(template.substring(at, match.start)))
      ..addAll(switch (match[1]) {
        'ayah' => ayah,
        'surah' => surah,
        'number' => utf8.encode(arabicDigits(ayahNumber)),
        final other => fail('$key has the placeholder $other'),
      });
    at = match.end;
  }
  return bytes..addAll(utf8.encode(template.substring(at)));
}

/// The bytes of the ARB template [key] with each placeholder filled by the
/// bytes [parts] gives it.
List<int> _fill(String key, Map<String, List<int>> parts) {
  final template = _templates[key]! as String;
  final bytes = <int>[];
  var at = 0;
  for (final match in _placeholder.allMatches(template)) {
    bytes
      ..addAll(utf8.encode(template.substring(at, match.start)))
      ..addAll(parts[match[1]] ?? fail('$key has the placeholder ${match[1]}'));
    at = match.end;
  }
  return bytes..addAll(utf8.encode(template.substring(at)));
}

const _rangeFormatKeys = {
  CopyForm.ayahOnly: 'copyFormatRangeAyahOnly',
  CopyForm.withSurah: 'copyFormatRangeWithSurah',
  CopyForm.withSurahAndNumber: 'copyFormatRangeFull',
};

/// The ayat of a range as the copy holds them: each stored ayah, then its
/// number, the ayat one space apart.
List<int> _expectedAyat(List<PackAyah> range) => [
  for (final (index, ayah) in range.indexed) ...[
    if (index > 0) 0x20,
    ...ayah.stored,
    ..._fill('copyRangeAyahNumber', {
      'number': utf8.encode(arabicDigits(ayah.address.ayah)),
    }),
  ],
];

/// The stored bytes of [range], consecutive ayat of one surah, in [form]'s
/// ARB format.
List<int> _expectedRange(CopyForm form, List<PackAyah> range) =>
    _fill(_rangeFormatKeys[form]!, {
      'ayat': _expectedAyat(range),
      'surah': range.first.storedName,
      'first': utf8.encode(arabicDigits(range.first.address.ayah)),
      'last': utf8.encode(arabicDigits(range.last.address.ayah)),
    });

/// The counts to try from the ayah at [index] of a surah of [length] ayat:
/// 2, 3 and everything to the end of the surah.
Set<int> _counts(int index, int length) => {
  for (final count in [2, 3, length - index])
    if (count > 1 && index + count <= length) count,
};

Future<void> _copiesRanges(
  PackUnderTest pack,
  PackQuranTextRepository repository, {
  required bool everyStart,
}) async {
  final copyText = AyahCopyText(repository, _l10n);
  final ayat = await packAyat(pack, repository);
  final bySurah = <int, List<PackAyah>>{};
  for (final ayah in ayat) {
    (bySurah[ayah.address.surah] ??= []).add(ayah);
  }
  final problems = <String>[];
  var copies = 0;
  for (final surah in bySurah.values) {
    // A real pack is read from the first ayah and from the last two, so every
    // surah is copied whole and ends on its last ayah.
    final starts = everyStart
        ? [for (var i = 0; i < surah.length - 1; i++) i]
        : {0, surah.length - 2}.where((i) => i >= 0);
    for (final index in starts) {
      for (final count
          in everyStart
              ? _counts(index, surah.length)
              : {surah.length - index}) {
        final range = surah.sublist(index, index + count);
        for (final form in CopyForm.values) {
          final where = '${range.first.address} x$count ${form.name}';
          switch (await copyText.compose(
            range.first.address,
            form,
            count: count,
          )) {
            case Ok(:final value):
              copies++;
              final mismatch = byteMismatch(
                utf8.encode(value),
                _expectedRange(form, range),
              );
              if (mismatch != null) problems.add('$where: $mismatch');
            case Failure(:final error):
              problems.add('$where: $error');
          }
        }
      }
    }
  }
  expect(copies, isPositive);
  expectNoProblems(problems);
}

void _copiesEveryAyah(String description, Future<String> Function() directory) {
  test('$description: every ayah is copied as its stored bytes in each '
      'form', () async {
    final pack = await PackUnderTest.load(await directory());
    addTearDown(pack.close);
    final repository = pack.openRepository();
    final copyText = AyahCopyText(repository, _l10n);
    final ayat = await packAyat(pack, repository);
    expect(ayat, hasLength(pack.manifest.counts.ayat));
    final problems = <String>[];
    for (final ayah in ayat) {
      for (final form in CopyForm.values) {
        final where = '${ayah.address} ${form.name}';
        switch (await copyText.compose(ayah.address, form)) {
          case Ok(:final value):
            final mismatch = byteMismatch(
              utf8.encode(value),
              _expected(form, ayah.stored, ayah.storedName, ayah.address.ayah),
            );
            if (mismatch != null) problems.add('$where: $mismatch');
          case Failure(:final error):
            problems.add('$where: $error');
        }
      }
    }
    expectNoProblems(problems);
  });

  test('$description: a range of ayat is copied as each stored ayah, whole, '
      'then its number, in each form, to the last ayah of its surah', () async {
    final pack = await PackUnderTest.load(await directory());
    addTearDown(pack.close);
    await _copiesRanges(
      pack,
      pack.openRepository(),
      everyStart: pack.manifest.counts.ayat < 1000,
    );
  });
}

void main() {
  _copiesEveryAyah('the synthetic pack', () async {
    final pack = await loadShareTestPack();
    return pack.directory;
  });

  final packs = {
    ...installedTextPackDirectories(),
    if (givenPackDirectory.isNotEmpty) givenPackDirectory,
  };
  if (packs.isEmpty) {
    test(
      'a pack under $installedPacksRoot/ or the one given with '
      'HOLYQURAN_PACK_DIR',
      () {},
      skip:
          '$installedPacksRoot/ holds no text pack and no '
          '--dart-define=HOLYQURAN_PACK_DIR=<pack-id/version> was given',
    );
  }
  for (final directory in packs) {
    _copiesEveryAyah('the pack $directory', () async => directory);
  }

  group('with the synthetic pack', () {
    late PackUnderTest pack;
    late PackQuranTextRepository repository;
    late AyahCopyText copyText;

    setUpAll(() async {
      pack = await loadShareTestPack();
    });
    setUp(() {
      repository = pack.openRepository();
      copyText = AyahCopyText(repository, _l10n);
    });

    test('in the unapproved test copy ends with the marking line on its own '
        'line, after the copy of an approved build, byte for byte', () async {
      final marked = AyahCopyText(repository, _l10n, unapprovedCopy: true);
      final ayat = await packAyat(pack, repository);
      expect(ayat, isNotEmpty);
      for (final ayah in ayat) {
        for (final form in CopyForm.values) {
          final approved = await copyText.compose(ayah.address, form);
          final copy = await marked.compose(ayah.address, form);
          expect(utf8.encode((copy as Ok<String>).value), [
            ...utf8.encode((approved as Ok<String>).value),
            0x0A,
            ...utf8.encode(_l10n.unapprovedTestCopy),
          ], reason: '${ayah.address} ${form.name}');
        }
      }
    });

    test('an approved build adds no line', () async {
      final copy = await copyText.compose(
        QuranAddress(repository.riwaya, 1, 1),
        CopyForm.withSurahAndNumber,
      );
      expect(
        (copy as Ok<String>).value,
        isNot(contains(_l10n.unapprovedTestCopy)),
      );
    });

    testWidgets('previews every ayah and its surah name as the pack holds '
        'them, and the preview laid out is the copied text', (tester) async {
      final problems = <String>[];
      for (final ayah in await packAyat(pack, repository)) {
        for (final form in CopyForm.values) {
          final where = '${ayah.address} ${form.name}';
          final preview = await copyText.preview(ayah.address, form);
          final copied = await copyText.compose(ayah.address, form);
          if ((preview, copied) case (
            Ok(value: (ayah: final shown, :final surahName, :final ayahNumber)),
            Ok(value: final text),
          )) {
            if (shown != ayah.text) problems.add('$where: the ayah not read');
            // The repository reads the surah list once, so the preview holds
            // the very string it gave.
            if (surahName != null &&
                !identical(surahName.verbatim, ayah.surahName.verbatim)) {
              problems.add('$where: the surah name is not the one read');
            }
            if ((surahName == null) != (form == CopyForm.ayahOnly)) {
              problems.add('$where: the surah name is $surahName');
            }
            for (final (what, value, stored) in [
              ('ayah', shown, ayah.stored),
              if (surahName != null) ('surah name', surahName, ayah.storedName),
            ]) {
              final mismatch = byteMismatch(
                utf8.encode(value.verbatim),
                stored,
              );
              if (mismatch != null) problems.add('$where $what: $mismatch');
            }
            final number = form == CopyForm.withSurahAndNumber
                ? ayah.address.ayah
                : null;
            if (ayahNumber != number) {
              problems.add('$where: the ayah number is $ayahNumber');
            }
            await tester.pumpWidget(
              goldenApp(
                ReadingTheme.paper,
                CopySheet(
                  forms: CopyForm.values,
                  selected: form,
                  onSelected: (_) {},
                  onCopy: null,
                  ayah: shown,
                  surahName: surahName,
                  ayahNumber: ayahNumber,
                ),
              ),
            );
            final laidOut = tester
                .renderObject<RenderParagraph>(
                  find.descendant(
                    of: find.byType(QuranText),
                    matching: find.byType(RichText),
                  ),
                )
                .text
                .toPlainText();
            final mismatch = byteMismatch(
              utf8.encode(laidOut),
              utf8.encode(text),
            );
            if (mismatch != null) problems.add('$where: $mismatch');
          } else {
            problems.add('$where: not composed');
          }
        }
      }
      expectNoProblems(problems);
    });

    test('copies a range as the ayat, each followed by its number, joined by '
        'one space, in the three forms', () async {
      final ayat = await packAyat(pack, repository);
      final range = ayat.where((a) => a.address.surah == 2).take(3).toList();
      expect(range, hasLength(3));
      String number(PackAyah ayah) =>
          _l10n.copyRangeAyahNumber(arabicDigits(ayah.address.ayah));
      final joined = [
        for (final ayah in range) ayah.text.verbatim + number(ayah),
      ].join(' ');
      final surah = range.first.surahName.verbatim;
      final first = arabicDigits(range.first.address.ayah);
      final last = arabicDigits(range.last.address.ayah);
      for (final (form, expected) in [
        (CopyForm.ayahOnly, _l10n.copyFormatRangeAyahOnly(joined)),
        (CopyForm.withSurah, _l10n.copyFormatRangeWithSurah(joined, surah)),
        (
          CopyForm.withSurahAndNumber,
          _l10n.copyFormatRangeFull(joined, surah, first, last),
        ),
      ]) {
        final copy = await copyText.compose(
          range.first.address,
          form,
          count: 3,
        );
        expect((copy as Ok<String>).value, expected, reason: form.name);
      }
    });

    test(
      'a range in the unapproved test copy ends with the marking line',
      () async {
        final marked = AyahCopyText(repository, _l10n, unapprovedCopy: true);
        final address = QuranAddress(repository.riwaya, 1, 1);
        final approved = await copyText.compose(
          address,
          CopyForm.withSurah,
          count: 2,
        );
        final copy = await marked.compose(
          address,
          CopyForm.withSurah,
          count: 2,
        );
        expect(
          (copy as Ok<String>).value,
          '${(approved as Ok<String>).value}\n${_l10n.unapprovedTestCopy}',
        );
      },
    );

    test('a range of a word address starts at its ayah', () async {
      final ayah = QuranAddress(repository.riwaya, 2, 2);
      final word = QuranAddress(repository.riwaya, 2, 2, 1);
      final ofAyah = await copyText.compose(
        ayah,
        CopyForm.withSurahAndNumber,
        count: 2,
      );
      final ofWord = await copyText.compose(
        word,
        CopyForm.withSurahAndNumber,
        count: 2,
      );
      expect((ofWord as Ok<String>).value, (ofAyah as Ok<String>).value);
    });

    test('no range crosses a surah: ayatFrom counts to its last ayah, and a '
        'longer range fails', () async {
      final ayat = await packAyat(pack, repository);
      final inFirst = ayat.where((a) => a.address.surah == 1).toList();
      for (final (index, ayah) in inFirst.indexed) {
        final left = await copyText.ayatFrom(ayah.address);
        expect((left as Ok<int>).value, inFirst.length - index);
      }
      final last = inFirst.last.address;
      expect(
        await copyText.compose(last, CopyForm.ayahOnly, count: 2),
        isA<Failure<String>>().having(
          (failure) => failure.error,
          'error',
          isA<AddressNotInPack>(),
        ),
      );
      expect(
        await copyText.ayatFrom(
          QuranAddress(repository.riwaya, 1, inFirst.length + 1),
        ),
        isA<Failure<int>>(),
      );
      expect(
        await copyText.ayatFrom(QuranAddress(repository.riwaya, 99, 1)),
        isA<Failure<int>>(),
      );
    });

    testWidgets('previews a range as the pack holds it, and the preview laid '
        'out is the copied text', (tester) async {
      final ayat = await packAyat(pack, repository);
      final range = ayat.where((a) => a.address.surah == 2).take(3).toList();
      final previews = await copyText.previewRange(range.first.address, 3);
      final byForm = (previews as Ok<Map<CopyForm, CopyRangePreview>>).value;
      final problems = <String>[];
      for (final form in CopyForm.values) {
        final preview = byForm[form]!;
        final where = form.name;
        expect(preview.first, range.first.address.ayah);
        expect(preview.ayat, hasLength(3));
        for (final (index, ayah) in preview.ayat.indexed) {
          final mismatch = byteMismatch(
            utf8.encode(ayah.verbatim),
            range[index].stored,
          );
          if (mismatch != null) problems.add('$where $index: $mismatch');
        }
        expect(preview.surahName == null, form == CopyForm.ayahOnly);
        await tester.pumpWidget(
          goldenApp(
            ReadingTheme.paper,
            CopySheet(
              forms: CopyForm.values,
              selected: form,
              onSelected: (_) {},
              onCopy: null,
              count: 3,
              maxCount: 5,
              onCountChanged: (_) {},
              ayat: preview.ayat,
              firstAyah: preview.first,
              surahName: preview.surahName,
            ),
          ),
        );
        final laidOut = tester
            .renderObject<RenderParagraph>(
              find.descendant(
                of: find.byType(QuranText),
                matching: find.byType(RichText),
              ),
            )
            .text
            .toPlainText();
        final copied = await copyText.compose(
          range.first.address,
          form,
          count: 3,
        );
        final mismatch = byteMismatch(
          utf8.encode(laidOut),
          utf8.encode((copied as Ok<String>).value),
        );
        if (mismatch != null) problems.add('$where: $mismatch');
      }
      expectNoProblems(problems);
    });

    test('copies the ayah of a word address', () async {
      final ayah = QuranAddress(repository.riwaya, 2, 1);
      final word = QuranAddress(repository.riwaya, 2, 1, 2);
      final ofAyah = await copyText.compose(ayah, CopyForm.withSurahAndNumber);
      final ofWord = await copyText.compose(word, CopyForm.withSurahAndNumber);
      expect((ofWord as Ok<String>).value, (ofAyah as Ok<String>).value);
    });

    test('fails for an address the pack does not hold', () async {
      for (final address in [
        QuranAddress(repository.riwaya, 1, 999),
        QuranAddress(repository.riwaya, 99, 1),
        QuranAddress('other', 1, 1),
      ]) {
        expect(
          await copyText.compose(address, CopyForm.withSurahAndNumber),
          isA<Failure<String>>().having(
            (failure) => failure.error,
            'error',
            isA<AddressNotInPack>(),
          ),
          reason: '$address',
        );
      }
    });
  });
}
