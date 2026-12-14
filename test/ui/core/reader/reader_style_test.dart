import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/ui/core/reader/reader_style.dart';
import 'package:holyquran/ui/core/theme/tokens.g.dart';
import 'package:holyquran/ui/core/widgets/quran_font.dart';

import '../../../../testing/packs/synthetic_pack_font.dart';

void main() {
  setUpAll(registerSyntheticPackFont);

  const pack = QuranFont.pack(syntheticPackFontFamily);

  test('the app font keeps quran-page exactly', () {
    expect(
      ReaderStyle(TextScaler.noScaling, QuranFont.app).text,
      AppTextStyles.quranPage,
    );
  });

  test('a given line height replaces quran-page\'s and nothing else', () {
    final compact = ReaderStyle(
      TextScaler.noScaling,
      QuranFont.app,
      lineHeight: 2.2,
    );

    expect(compact.text.height, 2.2);
    expect(compact.text.fontSize, AppTextStyles.quranPage.fontSize);
    expect(compact, isNot(ReaderStyle(TextScaler.noScaling, QuranFont.app)));
    expect(
      compact,
      ReaderStyle(TextScaler.noScaling, QuranFont.app, lineHeight: 2.2),
    );
  });

  test('a pack font takes quran-page\'s size and line height', () {
    final text = ReaderStyle(TextScaler.noScaling, pack).text;
    expect(text.fontFamily, syntheticPackFontFamily);
    expect(text.fontFamilyFallback, isNull);
    expect(text.fontSize, AppTextStyles.quranPage.fontSize);
    expect(text.height, AppTextStyles.quranPage.height);
    expect(
      text.leadingDistribution,
      AppTextStyles.quranPage.leadingDistribution,
    );
  });

  test('Amiri\'s measured x-height places the marker only in Amiri', () {
    final amiri = ReaderStyle(TextScaler.noScaling, QuranFont.app);
    final other = ReaderStyle(TextScaler.noScaling, pack);
    final size = AppTextStyles.quranPage.fontSize!;
    // AmiriQuran-Regular.ttf's sxHeight (S1 finding 5), and the 0.5em CSS
    // assumes for a font it cannot measure.
    expect(amiri.slotBaseline, amiri.slot.height / 2 + size * 0.433 / 2);
    expect(other.slotBaseline, other.slot.height / 2 + size * 0.5 / 2);
  });

  test('is equal only in the same scaler and font', () {
    expect(
      ReaderStyle(TextScaler.noScaling, pack),
      ReaderStyle(TextScaler.noScaling, pack),
    );
    expect(
      ReaderStyle(TextScaler.noScaling, pack),
      isNot(ReaderStyle(TextScaler.noScaling, QuranFont.app)),
    );
  });
}
