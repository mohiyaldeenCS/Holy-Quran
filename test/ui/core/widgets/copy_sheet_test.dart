import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart' hide Stepper;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:holyquran/domain/models/copy_form.dart';
import 'package:holyquran/domain/models/pack_text.dart';
import 'package:holyquran/domain/models/reading_theme.dart';
import 'package:holyquran/l10n/app_localizations.dart';
import 'package:holyquran/ui/core/l10n/arabic_digits.dart';
import 'package:holyquran/ui/core/theme/app_theme.dart';
import 'package:holyquran/ui/core/theme/tokens.g.dart';
import 'package:holyquran/ui/core/widgets/button.dart';
import 'package:holyquran/ui/core/widgets/copy_sheet.dart';
import 'package:holyquran/ui/core/widgets/quran_text.dart';
import 'package:holyquran/ui/core/widgets/stepper.dart';
import 'package:holyquran/ui/core/widgets/surah_name.dart';

import '../../../../testing/golden.dart';

final _l10n = lookupAppLocalizations(const Locale('ar'));

// Synthetic, never Quran text. Spaces at both ends and a double space inside
// would be lost to any trimming or normalising.
const _ayah = PackText.fromPack(' نص تجريبي  للاختبار ');
final _longAyah = PackText.fromPack(
  List.filled(12, 'نص تجريبي للاختبار').join(' '),
);

// A synthetic surah name, as uncommon as the ayah, and an ayah number.
const _name = PackText.fromPack(' اسم  تجريبي ');
const _ayahNumber = 5;

final _templates = jsonDecode(
  File('lib/l10n/app_ar.arb').readAsStringSync(),
) as Map<String, Object?>;

/// The reference of each form that has one: its ARB template, read from the
/// file so that no template is typed here, filled with [_name] and, in the
/// full form, [_ayahNumber].
final _references = {
  CopyForm.withSurah: (_templates['copyReferenceSurah']! as String)
      .replaceFirst('{surah}', _name.verbatim),
  CopyForm.withSurahAndNumber: (_templates['copyReferenceFull']! as String)
      .replaceFirst('{surah}', _name.verbatim)
      .replaceFirst('{number}', arabicDigits(_ayahNumber)),
};

/// The reference of the full form.
final _reference = _references[CopyForm.withSurahAndNumber]!;

final _labels = {
  CopyForm.ayahOnly: _l10n.copyAyahOnly,
  CopyForm.withSurah: _l10n.copyWithSurah,
  CopyForm.withSurahAndNumber: _l10n.copyWithSurahAndNumber,
};

Future<void> _pump(
  WidgetTester tester,
  Widget sheet, {
  ReadingTheme theme = ReadingTheme.paper,
  double textScale = 1,
}) async {
  tester.view
    ..physicalSize = const Size(360, 800)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    goldenApp(
      theme,
      Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: Align(alignment: Alignment.bottomCenter, child: sheet),
        ),
      ),
    ),
  );
}

/// A sheet whose selection follows taps, previewing [ayah] with the selected
/// form's reference, if it has one; [copies] counts the copy taps.
Widget _live({
  List<CopyForm> forms = CopyForm.values,
  List<CopyForm>? selections,
  List<int>? copies,
  bool enabled = true,
  PackText? ayah = _ayah,
}) {
  var selected = CopyForm.withSurahAndNumber;
  return StatefulBuilder(
    builder: (context, setState) {
      return CopySheet(
        forms: forms,
        selected: selected,
        onSelected: (form) {
          selections?.add(form);
          setState(() => selected = form);
        },
        onCopy: enabled ? () => copies?.add(1) : null,
        ayah: ayah,
        surahName: selected == CopyForm.ayahOnly ? null : _name,
        ayahNumber: selected == CopyForm.withSurahAndNumber
            ? _ayahNumber
            : null,
      );
    },
  );
}

List<InlineSpan> _previewSpans(WidgetTester tester) =>
    (tester
                .renderObject<RenderParagraph>(
                  find.descendant(
                    of: find.byType(QuranText),
                    matching: find.byType(RichText),
                  ),
                )
                .text
            as TextSpan)
        .children!;

// The nearest bordered box around the preview's text; the sheet is the next.
Finder _previewBox() => find
    .ancestor(
      of: find.byType(QuranText),
      matching: find.byWidgetPredicate(
        (widget) =>
            widget is DecoratedBox &&
            widget.decoration is BoxDecoration &&
            (widget.decoration as BoxDecoration).border != null,
      ),
    )
    .first;

Finder _row(CopyForm form) => find.ancestor(
  of: find.text(_labels[form]!),
  matching: find.byType(GestureDetector),
);

void main() {
  testWidgets('shows the title, the given forms and the copy button', (
    tester,
  ) async {
    await _pump(tester, _live(forms: [CopyForm.withSurahAndNumber]));
    expect(find.text(_l10n.copySheetTitle), findsOneWidget);
    expect(find.text(_l10n.copyWithSurahAndNumber), findsOneWidget);
    expect(find.text(_l10n.copyAyahOnly), findsNothing);
    expect(find.text(_l10n.copyWithSurah), findsNothing);
    expect(tester.widget<Button>(find.byType(Button)).label, _l10n.copyAction);
  });

  testWidgets('a form is chosen by tap and by keyboard; copy runs on tap', (
    tester,
  ) async {
    final selections = <CopyForm>[];
    final copies = <int>[];
    await _pump(tester, _live(selections: selections, copies: copies));
    await tester.tap(find.text(_l10n.copyAyahOnly));
    await tester.pump();
    expect(selections, [CopyForm.ayahOnly]);

    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect(selections, [CopyForm.ayahOnly, CopyForm.withSurah]);

    await tester.tap(find.byType(Button));
    expect(copies, [1]);
  });

  testWidgets('the forms are a labelled radio group; the button is disabled '
      'without onCopy', (tester) async {
    final semantics = tester.ensureSemantics();
    await _pump(tester, _live(enabled: false));
    expect(
      tester.getSemantics(find.text(_l10n.copySheetTitle)),
      matchesSemantics(label: _l10n.copySheetTitle, isHeader: true),
    );
    for (final form in CopyForm.values) {
      final selected = form == CopyForm.withSurahAndNumber;
      expect(
        tester.getSemantics(_row(form).first),
        matchesSemantics(
          label: _labels[form],
          hasCheckedState: true,
          isChecked: selected,
          isInMutuallyExclusiveGroup: true,
          hasTapAction: true,
          hasFocusAction: true,
          isFocusable: true,
        ),
      );
    }
    expect(
      tester.getSemantics(find.byType(Button)),
      matchesSemantics(
        label: _l10n.copyAction,
        isButton: true,
        hasEnabledState: true,
      ),
    );
    semantics.dispose();
  });

  testWidgets('the selected radio is primary with its dot; the others '
      'line-strong rings', (tester) async {
    await _pump(tester, _live());
    final colors = buildAppTheme(ReadingTheme.paper).extension<AppColors>()!;
    for (final form in CopyForm.values) {
      final rings = find.descendant(
        of: _row(form).first,
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is Container &&
              widget.decoration is BoxDecoration &&
              (widget.decoration! as BoxDecoration).shape == BoxShape.circle,
        ),
      );
      final selected = form == CopyForm.withSurahAndNumber;
      expect(rings, findsNWidgets(selected ? 2 : 1));
      final ring =
          tester.widget<Container>(rings.first).decoration! as BoxDecoration;
      expect(
        (ring.border! as Border).top.color,
        selected ? colors.primary : colors.lineStrong,
      );
      expect(tester.getSize(rings.first), const Size(22, 22));
    }
  });

  testWidgets('every row and the button are at least 48 high', (tester) async {
    await _pump(tester, _live());
    for (final form in CopyForm.values) {
      expect(
        tester.getSize(_row(form).first).height,
        greaterThanOrEqualTo(AppSizes.targetMin),
      );
    }
    expect(
      tester.getSize(find.byType(Button)).height,
      greaterThanOrEqualTo(AppSizes.targetMin),
    );
  });

  for (final form in CopyForm.values) {
    testWidgets('the preview of ${form.name} is the ayah unchanged, quoted, '
        "with that form's reference", (tester) async {
      await _pump(tester, _live());
      await tester.tap(find.text(_labels[form]!));
      await tester.pump();
      expect(tester.widget<QuranText>(find.byType(QuranText)).text, _ayah);
      final spans = _previewSpans(tester);
      final text = (spans[1] as TextSpan).text!;
      expect(identical(text, _ayah.verbatim), isTrue);
      expect(utf8.encode(text), utf8.encode(_ayah.verbatim));
      expect((spans[0] as TextSpan).text, _l10n.ayahQuoteOpen);
      expect((spans[2] as TextSpan).text, _l10n.ayahQuoteClose);
      switch (_references[form]) {
        case null:
          expect(spans, hasLength(3));
        case final expected:
          expect(spans, hasLength(4));
          final reference = spans[3] as SurahNameSpan;
          expect(utf8.encode(reference.text!), utf8.encode(expected));
          expect(reference.style!.inherit, isFalse);
      }
    });
  }

  testWidgets("the preview's surah name is the one given, unchanged", (
    tester,
  ) async {
    final name = PackText.fromPack(
      String.fromCharCodes(_name.verbatim.codeUnits),
    );
    await _pump(
      tester,
      CopySheet(
        forms: const [CopyForm.withSurahAndNumber],
        selected: CopyForm.withSurahAndNumber,
        onSelected: (_) {},
        onCopy: null,
        ayah: _ayah,
        surahName: name,
        ayahNumber: _ayahNumber,
      ),
    );
    final sheet = tester.widget<CopySheet>(find.byType(CopySheet));
    expect(identical(sheet.surahName!.verbatim, name.verbatim), isTrue);
    final reference = (_previewSpans(tester)[3] as TextSpan).text!;
    expect(utf8.encode(reference), utf8.encode(_reference));
    expect(reference, contains(name.verbatim));
  });

  test('takes an ayah number only with a surah name', () {
    expect(
      () => CopySheet(
        forms: const [CopyForm.withSurahAndNumber],
        selected: CopyForm.withSurahAndNumber,
        onSelected: (_) {},
        onCopy: null,
        ayahNumber: 1,
      ),
      throwsAssertionError,
    );
  });

  testWidgets('no preview without an ayah', (tester) async {
    await _pump(tester, _live(ayah: null));
    expect(find.byType(QuranText), findsNothing);
    expect(find.text(_l10n.copyAction), findsOneWidget);
  });

  testWidgets('the preview sits between the forms and the button, on ground '
      'with a line border, its reference in ink-muted', (tester) async {
    await _pump(tester, _live());
    final colors = buildAppTheme(ReadingTheme.paper).extension<AppColors>()!;
    final box =
        tester.widget<DecoratedBox>(_previewBox()).decoration as BoxDecoration;
    expect(box.color, colors.ground);
    expect((box.border! as Border).top.color, colors.line);
    expect(box.borderRadius, BorderRadius.circular(AppRadius.radiusButton));
    final reference = (_previewSpans(tester)[3] as TextSpan).style!;
    expect(reference.color, colors.inkMuted);
    expect(reference.fontSize, 15);
    expect(reference.fontFamily, AppFonts.sans);
    final top = tester.getTopLeft(_previewBox()).dy;
    expect(
      top,
      greaterThan(tester.getBottomLeft(_row(CopyForm.values.last).first).dy),
    );
    expect(
      tester.getBottomLeft(_previewBox()).dy,
      lessThan(tester.getTopLeft(find.byType(Button)).dy),
    );
  });

  for (final theme in ReadingTheme.values) {
    for (final scale in [1.0, 2.0]) {
      testWidgets('lays out without overflow in ${theme.name} at '
          '${(scale * 100).round()}% on 360 wide, with a long preview', (
        tester,
      ) async {
        await _pump(
          tester,
          _live(ayah: _longAyah),
          theme: theme,
          textScale: scale,
        );
        expect(tester.takeException(), isNull);
        expect(find.byType(QuranText), findsOneWidget);
        expect(tester.getSize(_previewBox()).width, lessThanOrEqualTo(360));
      });
    }
  }

  for (final theme in ReadingTheme.values) {
    for (final scale in [1.0, 2.0]) {
      testWidgets('lays out the range and its stepper without overflow in '
          '${theme.name} at ${(scale * 100).round()}% on 360 wide', (
        tester,
      ) async {
        await _pump(
          tester,
          CopySheet(
            forms: CopyForm.values,
            selected: CopyForm.withSurahAndNumber,
            onSelected: (_) {},
            onCopy: () {},
            count: 3,
            maxCount: 40,
            onCountChanged: (_) {},
            ayat: [_longAyah, _ayah, _longAyah],
            firstAyah: 255,
            surahName: _name,
          ),
          theme: theme,
          textScale: scale,
        );
        expect(tester.takeException(), isNull);
        expect(find.byType(Stepper), findsOneWidget);
        for (final target in [
          find.bySemanticsLabel(_l10n.stepperIncrease(_l10n.copyRangeCount)),
          find.bySemanticsLabel(_l10n.stepperDecrease(_l10n.copyRangeCount)),
        ]) {
          expect(tester.getSize(target).shortestSide, greaterThanOrEqualTo(48));
        }
      });
    }
  }

  group('the number of ayat', () {
    // Synthetic ayat, as uncommon as the one above.
    final ayat = [
      const PackText.fromPack(' نص تجريبي  أول '),
      const PackText.fromPack('نص تجريبي ثان'),
      const PackText.fromPack('نص تجريبي ثالث '),
    ];

    Widget sheet({
      int count = 1,
      int maxCount = 3,
      ValueChanged<int>? onCountChanged,
      bool range = false,
      CopyForm selected = CopyForm.withSurahAndNumber,
    }) => CopySheet(
      forms: CopyForm.values,
      selected: selected,
      onSelected: (_) {},
      onCopy: () {},
      count: count,
      maxCount: maxCount,
      onCountChanged: onCountChanged,
      ayah: range ? null : _ayah,
      ayat: range ? ayat : null,
      firstAyah: range ? 7 : null,
      surahName: selected == CopyForm.ayahOnly ? null : _name,
      ayahNumber: !range && selected == CopyForm.withSurahAndNumber
          ? _ayahNumber
          : null,
    );

    testWidgets('a stepper sits after the forms, labelled «عدد الآيات», and '
        'steps the count', (tester) async {
      final counts = <int>[];
      await _pump(tester, sheet(onCountChanged: counts.add));
      expect(find.text(_l10n.copyRangeCount), findsOneWidget);
      expect(find.text(arabicDigits(1)), findsOneWidget);
      expect(find.byType(Stepper), findsOneWidget);
      expect(
        tester.getTopLeft(find.byType(Stepper)).dy,
        greaterThan(tester.getBottomLeft(_row(CopyForm.withSurahAndNumber)).dy),
      );
      await tester.tap(
        find.bySemanticsLabel(_l10n.stepperIncrease(_l10n.copyRangeCount)),
      );
      expect(counts, [2]);
    });

    testWidgets('the stepper is bounded by 1 and the ayat left', (
      tester,
    ) async {
      await _pump(tester, sheet(onCountChanged: (_) {}));
      var stepper = tester.widget<Stepper>(find.byType(Stepper));
      expect((stepper.min, stepper.max, stepper.value), (1, 3, 1));
      await _pump(tester, sheet(count: 3, onCountChanged: (_) {}));
      stepper = tester.widget<Stepper>(find.byType(Stepper));
      expect(stepper.value, 3);
    });

    testWidgets('no stepper when one ayah is all there is, or while no '
        'change is wanted', (tester) async {
      await _pump(tester, sheet(maxCount: 1, onCountChanged: (_) {}));
      expect(find.byType(Stepper), findsNothing);
      await _pump(tester, sheet());
      expect(find.byType(Stepper), findsNothing);
    });

    testWidgets('the title and the radio group are «نسخ الآيات» above 1, '
        '«نسخ الآية» at 1', (tester) async {
      await _pump(tester, sheet(onCountChanged: (_) {}));
      expect(find.text(_l10n.copySheetTitle), findsOneWidget);
      expect(find.text(_l10n.copySheetTitleRange), findsNothing);
      await _pump(tester, sheet(count: 2, onCountChanged: (_) {}, range: true));
      expect(find.text(_l10n.copySheetTitleRange), findsOneWidget);
      expect(find.text(_l10n.copySheetTitle), findsNothing);
    });

    testWidgets('the preview of a range holds every ayah whole, its number '
        'after it, one space between, and the reference of each form', (
      tester,
    ) async {
      String number(int n) => _l10n.copyRangeAyahNumber(arabicDigits(n));
      final joined = [
        for (final (index, ayah) in ayat.indexed)
          ayah.verbatim + number(7 + index),
      ].join(' ');
      final surah = _name.verbatim;
      for (final (form, expected) in [
        (CopyForm.ayahOnly, _l10n.copyFormatRangeAyahOnly(joined)),
        (CopyForm.withSurah, _l10n.copyFormatRangeWithSurah(joined, surah)),
        (
          CopyForm.withSurahAndNumber,
          _l10n.copyFormatRangeFull(
            joined,
            surah,
            arabicDigits(7),
            arabicDigits(9),
          ),
        ),
      ]) {
        await _pump(
          tester,
          sheet(count: 3, onCountChanged: (_) {}, range: true, selected: form),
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
        expect(utf8.encode(laidOut), utf8.encode(expected), reason: form.name);
      }
    });

    testWidgets('the numbers of the preview are not in the Quran style; the '
        'ayat are, in quran-ink', (tester) async {
      await _pump(tester, sheet(count: 3, onCountChanged: (_) {}, range: true));
      final spans = _previewSpans(tester).cast<TextSpan>();
      const colors = AppColors.paper;
      for (final span in spans) {
        final text = span.text;
        if (text == null) continue;
        if (ayat.any((ayah) => ayah.verbatim == text)) {
          expect(span.style, isNull);
        } else if (text.startsWith(' (')) {
          expect(span.style!.fontFamily, AppFonts.sans);
          expect(span.style!.color, colors.inkMuted);
        }
      }
      final root = tester
          .renderObject<RenderParagraph>(
            find.descendant(
              of: find.byType(QuranText),
              matching: find.byType(RichText),
            ),
          )
          .text;
      expect(root.style!.color, colors.quranInk);
    });
  });

  group('CopySheetTitle', () {
    Future<void> pumpTitle(WidgetTester tester, Widget title) =>
        _pump(tester, CopySheetFrame(children: [title]));

    testWidgets('the surah form has the style and padding of the text form, '
        'and is a heading', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpTitle(tester, const CopySheetTitle('عنوان'));
      final textStyle = tester.widget<Text>(find.text('عنوان')).style!;
      final textPadding = tester.widget<Padding>(
        find
            .ancestor(of: find.text('عنوان'), matching: find.byType(Padding))
            .first,
      );

      await pumpTitle(
        tester,
        const CopySheetTitle.surahWithAyah(_name, ayah: _ayahNumber),
      );

      final written = _l10n.surahTitleAyahReference(
        _name.verbatim,
        arabicDigits(_ayahNumber),
      );
      final style = tester.widget<Text>(find.text(written)).style!;
      expect(style.fontSize, 19);
      expect(style.fontWeight, FontWeight.w600);
      expect(style.color, AppColors.paper.ink);
      expect(style, textStyle);
      expect(
        tester
            .widget<Padding>(
              find
                  .ancestor(
                    of: find.text(written),
                    matching: find.byType(Padding),
                  )
                  .first,
            )
            .padding,
        textPadding.padding,
      );
      expect(
        tester.getSemantics(find.text(written)),
        matchesSemantics(label: written, isHeader: true),
      );
      handle.dispose();
    });
  });
}
