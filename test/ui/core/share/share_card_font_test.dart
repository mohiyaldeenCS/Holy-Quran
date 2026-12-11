import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/domain/models/pack_text.dart';
import 'package:holyquran/domain/models/reading_theme.dart';
import 'package:holyquran/ui/core/share/share_card_renderer.dart';
import 'package:holyquran/ui/core/theme/tokens.g.dart';
import 'package:holyquran/ui/core/widgets/quran_font.dart';
import 'package:holyquran/ui/core/widgets/quran_text.dart';
import 'package:holyquran/ui/core/widgets/share_card.dart';

import '../../../../testing/golden.dart';
import '../../../../testing/packs/synthetic_pack_font.dart';

// The share card draws its ayah in the font of the scope it is built under,
// on the screen and in the tree the renderer builds away from it. Synthetic
// text, never Quran text.

const _card = ShareCard(
  ayah: PackText.fromPack('نص تجريبي'),
  surahName: PackText.fromPack('نص تجريبي'),
  ayahNumber: 1,
  ayahFontSize: 34,
);

// A bundled family other than the app's Quran font, loaded by the test
// configuration, stands for a pack font whose glyphs differ.
const _other = QuranFont.pack(AppFonts.kufi);

Future<void> _pump(WidgetTester tester, QuranFont? font) => tester.pumpWidget(
  goldenApp(ReadingTheme.paper, QuranFontScope(font: font, child: _card)),
);

Iterable<String?> _families(WidgetTester tester) => [
  for (final text in tester.widgetList<QuranText>(find.byType(QuranText)))
    for (final paragraph in tester.renderObjectList<RenderParagraph>(
      find.descendant(of: find.byWidget(text), matching: find.byType(RichText)),
    ))
      paragraph.text.style?.fontFamily,
];

void main() {
  testWidgets('draws the ayah in the family of a pack font scope', (
    tester,
  ) async {
    await _pump(tester, const QuranFont.pack(syntheticPackFontFamily));
    expect(_families(tester), [syntheticPackFontFamily]);
  });

  testWidgets('draws it in the app font under the app scope', (tester) async {
    await _pump(tester, QuranFont.app);
    expect(_families(tester), [AppFonts.quran]);
  });

  testWidgets('draws no ayah while no font may', (tester) async {
    await _pump(tester, null);
    expect(_families(tester), isEmpty);
  });

  testWidgets('the shared image is drawn in the pack font the renderer '
      'is under', (tester) async {
    Future<List<int>> image(QuranFont font) async {
      await tester.pumpWidget(
        goldenApp(
          ReadingTheme.paper,
          QuranFontScope(
            font: font,
            child: const SizedBox(key: Key('host')),
          ),
        ),
      );
      final renderer = ShareCardRenderer(
        tester.element(find.byKey(const Key('host'))),
      );
      return (await tester.runAsync(() => renderer.png(_card)))!;
    }

    final app = await image(QuranFont.app);
    final other = await image(_other);
    expect(other, isNot(app));
    expect(await image(QuranFont.app), app);
  });
}
