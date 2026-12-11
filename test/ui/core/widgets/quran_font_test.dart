import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:holyquran/domain/models/pack_failure.dart';
import 'package:holyquran/domain/models/pack_font_state.dart';
import 'package:holyquran/domain/models/pack_text.dart';
import 'package:holyquran/domain/models/reading_theme.dart';
import 'package:holyquran/domain/models/word_span.dart';
import 'package:holyquran/ui/core/theme/tokens.g.dart';
import 'package:holyquran/ui/core/widgets/quran_font.dart';
import 'package:holyquran/ui/core/widgets/quran_text.dart';

import '../../../../testing/golden.dart';

// Synthetic, never Quran text.
const _sample = PackText.fromPack('نص تجريبي');
const _family = 'Synthetic Pack Font';

Future<void> _pump(WidgetTester tester, Widget child, {QuranFont? font}) =>
    tester.pumpWidget(
      goldenApp(ReadingTheme.paper, QuranFontScope(font: font, child: child)),
    );

TextStyle _style(WidgetTester tester) =>
    tester.renderObject<RenderParagraph>(find.byType(RichText)).text.style!;

void main() {
  testWidgets('without a scope above it there is no font: the text is not '
      'drawn in another', (tester) async {
    QuranFont? found = QuranFont.app;
    await tester.pumpWidget(
      Builder(
        builder: (context) {
          found = QuranFontScope.of(context);
          return const SizedBox();
        },
      ),
    );
    expect(found, isNull);
  });

  group('quranFontOf', () {
    test('is the app font for a pack that carries none', () {
      expect(quranFontOf(null), QuranFont.app);
      expect(QuranFont.app.family, AppFonts.quran);
      expect(QuranFont.app.bundled, isTrue);
    });

    test('is the pack font once it is registered', () {
      final font = quranFontOf(const PackFontLoaded(_family));
      expect(font, const QuranFont.pack(_family));
      expect(font!.bundled, isFalse);
    });

    test('is none while the pack font loads or after it failed', () {
      expect(quranFontOf(const PackFontLoading()), isNull);
      expect(
        quranFontOf(
          const PackFontFailed(FileHashMismatch('synthetic', 'font.ttf')),
        ),
        isNull,
      );
    });

    test('a pack font under the app font\'s name is still the pack\'s', () {
      expect(const QuranFont.pack(AppFonts.quran), isNot(QuranFont.app));
    });
  });

  group('QuranText in a pack font', () {
    final forms = <String, Widget>{
      'sized': const QuranText(_sample),
      'card': const QuranText.card(_sample, fontSize: 26),
      'quoted': const QuranText.quoted(_sample),
      'word': const QuranText.word(
        _sample,
        WordSpan(number: 1, start: 0, end: 2),
      ),
    };

    for (final MapEntry(key: name, value: widget) in forms.entries) {
      testWidgets('the $name form draws in the pack\'s family alone', (
        tester,
      ) async {
        await _pump(tester, widget, font: const QuranFont.pack(_family));

        final style = _style(tester);
        expect(style.fontFamily, _family);
        expect(style.fontFamilyFallback, isNull);
      });

      testWidgets('the $name form paints nothing before the font is '
          'registered', (tester) async {
        await _pump(tester, widget);

        expect(find.byType(QuranText), findsOneWidget);
        expect(find.byType(RichText), findsNothing);
      });
    }

    testWidgets('keeps the identity\'s size and line height', (tester) async {
      await _pump(
        tester,
        const QuranText(_sample, size: QuranTextSize.ayah),
        font: const QuranFont.pack(_family),
      );

      final style = _style(tester);
      expect(style.fontSize, AppTextStyles.quranAyah.fontSize);
      expect(style.height, AppTextStyles.quranAyah.height);
    });

    testWidgets('draws once the font comes, in it', (tester) async {
      await _pump(tester, const QuranText(_sample));
      expect(find.byType(RichText), findsNothing);

      await _pump(
        tester,
        const QuranText(_sample),
        font: const QuranFont.pack(_family),
      );
      expect(_style(tester).fontFamily, _family);
    });
  });

  testWidgets('under the app scope, as for a format 1 or 2 pack, it is the app '
      'font', (tester) async {
    await tester.pumpWidget(
      goldenApp(ReadingTheme.paper, const QuranText(_sample)),
    );

    expect(_style(tester).fontFamily, AppFonts.quran);
  });

  testWidgets('a tree built away from the screen carries the scope', (
    tester,
  ) async {
    late BuildContext inside;
    await _pump(
      tester,
      Builder(
        builder: (context) {
          inside = context;
          return const SizedBox();
        },
      ),
      font: const QuranFont.pack(_family),
    );
    QuranFont? captured;
    await tester.pumpWidget(
      InheritedTheme.captureAll(
        inside,
        Builder(
          builder: (context) {
            captured = QuranFontScope.of(context);
            return const SizedBox();
          },
        ),
      ),
    );

    expect(captured, const QuranFont.pack(_family));
  });
}
