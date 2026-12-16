@Tags(['golden'])
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:holyquran/domain/models/copy_form.dart';
import 'package:holyquran/domain/models/pack_text.dart';
import 'package:holyquran/ui/core/share/share_card_fit.dart';
import 'package:holyquran/ui/core/share/share_card_sheet.dart';
import 'package:holyquran/ui/core/theme/tokens.g.dart';
import 'package:holyquran/ui/core/widgets/copy_sheet.dart';
import 'package:holyquran/ui/core/widgets/share_card.dart';

import '../../../../testing/golden.dart';

// Synthetic ayah and surah name; the reference is the copy format's.
const _text = PackText.fromPack('نص تجريبي للاختبار وليس آية');
const _name = PackText.fromPack('اسم تجريبي');

const _width = 360.0;

Widget _sized(Widget sheet) => SizedBox(width: _width, child: sheet);

void main() {
  testWidgets('the copy sheet with the full form alone and with all three, '
      'the full form selected, each with its preview, in each theme', (
    tester,
  ) async {
    await expectGoldensInThemes(
      tester,
      'copy_sheet',
      (context) => goldenColumn([
        for (final forms in [
          [CopyForm.withSurahAndNumber],
          CopyForm.values,
        ])
          _sized(
            CopySheet(
              forms: forms,
              selected: CopyForm.withSurahAndNumber,
              onSelected: (_) {},
              onCopy: () {},
              ayah: _text,
              surahName: _name,
              ayahNumber: 5,
            ),
          ),
      ]),
      // Measured with the app's fonts: 328 and 424 high, 16 apart.
      surfaceSize: const Size(400, 800),
    );
  });

  testWidgets('the copy sheet with the ayah alone and with the surah name '
      'selected, each with its preview, in each theme', (tester) async {
    await expectGoldensInThemes(
      tester,
      'copy_sheet_forms',
      (context) => goldenColumn([
        _sized(
          CopySheet(
            forms: CopyForm.values,
            selected: CopyForm.ayahOnly,
            onSelected: (_) {},
            onCopy: () {},
            ayah: _text,
          ),
        ),
        _sized(
          CopySheet(
            forms: CopyForm.values,
            selected: CopyForm.withSurah,
            onSelected: (_) {},
            onCopy: () {},
            ayah: _text,
            surahName: _name,
          ),
        ),
      ]),
      // Two sheets of three forms, about 424 high each, 16 apart.
      surfaceSize: const Size(400, 900),
    );
  });

  testWidgets('the copy sheet of a range with its stepper, the full form '
      'and the surah name alone selected, each with its preview, in each '
      'theme', (tester) async {
    await expectGoldensInThemes(
      tester,
      'copy_sheet_range',
      (context) => goldenColumn([
        for (final form in [CopyForm.withSurahAndNumber, CopyForm.withSurah])
          _sized(
            CopySheet(
              forms: CopyForm.values,
              selected: form,
              onSelected: (_) {},
              onCopy: () {},
              count: 3,
              maxCount: 12,
              onCountChanged: (_) {},
              ayat: const [_text, _text, _text],
              firstAyah: 5,
              surahName: _name,
            ),
          ),
      ]),
      surfaceSize: const Size(400, 1300),
    );
  });

  testWidgets('the share sheet with a card and too long, in each theme', (
    tester,
  ) async {
    await expectGoldensInThemes(
      tester,
      'share_card_sheet',
      (context) => Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        spacing: AppSpacing.space4,
        children: [
          for (final card in [
            const ShareCard(
              ayah: _text,
              surahName: _name,
              ayahNumber: 5,
              ayahFontSize: shareCardFontSize,
            ),
            null,
          ])
            _sized(
              ShareCardSheet(
                design: ShareCardDesign.emerald,
                onDesignSelected: (_) {},
                card: card,
                onShare: () {},
                onCopy: () {},
              ),
            ),
        ],
      ),
      surfaceSize: const Size(780, 620),
    );
  });
}
