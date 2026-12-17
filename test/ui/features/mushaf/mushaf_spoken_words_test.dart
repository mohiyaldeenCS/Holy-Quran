import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/data/repositories/spoken_range_repository.dart';
import 'package:holyquran/domain/models/reading_theme.dart';
import 'package:holyquran/domain/models/spoken_range.dart';
import 'package:holyquran/ui/core/reader/block_layout.dart';
import 'package:holyquran/ui/core/reader/highlight_painter.dart';
import 'package:holyquran/ui/core/reader/highlight_shapes.dart';
import 'package:holyquran/ui/core/reader/reader_block.dart';
import 'package:holyquran/ui/core/reader/spoken_words_layer.dart';
import 'package:holyquran/ui/core/theme/app_theme.dart';
import 'package:holyquran/ui/core/theme/tokens.g.dart';
import 'package:holyquran/ui/core/widgets/ayah_marker.dart';
import 'package:holyquran/ui/features/mushaf/view_models/mushaf_view_model.dart';
import 'package:holyquran/utils/result.dart';

import '../../../../testing/fakes/fake_player_repository.dart';
import '../../../../testing/open_files.dart';
import '../../core/reader/reader_fixture.dart';
import 'mushaf_harness.dart';
import 'recitation_fixture.dart';

final class _Spoken extends ValueNotifier<SpokenRange?>
    implements SpokenRangeRepository {
  _Spoken() : super(null);
}

void main() {
  late Directory root;
  late MushafRig rig;

  setUpAll(() async {
    root = await Directory.systemTemp.createTemp('mushaf_spoken_words');
    rig = await MushafRig.load(root);
  });
  tearDownAll(() async {
    rig.close();
    expectNoOpenFilesUnder(root);
    await root.delete(recursive: true);
  });

  late FakePlayerRepository player;
  late _Spoken spoken;
  late MushafViewModel viewModel;

  Future<void> pumpReader(
    WidgetTester tester, {
    ReadingTheme theme = ReadingTheme.paper,
    double textScale = 1,
    int opensAt = 1,
  }) async {
    setReaderView(tester);
    player = FakePlayerRepository();
    spoken = _Spoken();
    addTearDown(spoken.dispose);
    viewModel = rig.viewModel(
      address: ayahAt(longSurah, opensAt),
      player: player,
      spokenRange: spoken,
    );
    addTearDown(viewModel.dispose);
    await tester.pumpWidget(
      readerApp(viewModel, theme: theme, textScale: textScale),
    );
    await tester.pumpAndSettle();
  }

  SpokenRange range(int ayah, int first, [int? last]) => SpokenRange(
    ayah: ayahAt(longSurah, ayah),
    firstWord: first,
    lastWord: last ?? first,
  );

  /// The spoken-word shapes painted on screen, by the block they are in.
  Map<BlockLayout, List<HighlightShape>> painted(WidgetTester tester) => {
    for (final layer in tester.widgetList<SpokenWordsLayer>(
      find.byType(SpokenWordsLayer),
    ))
      for (final paint in tester.widgetList<CustomPaint>(
        find.descendant(
          of: find.byWidget(layer),
          matching: find.byType(CustomPaint),
        ),
      ))
        if (paint.painter case final HighlightPainter painter)
          layer.layout: painter.shapes,
  };

  BlockLayout blockOf(WidgetTester tester, int ayah) => tester
      .widgetList<ReaderBlock>(find.byType(ReaderBlock))
      .map((block) => block.layout)
      .firstWhere((layout) => layout.holdsAyah(ayah));

  void expectSpoken(WidgetTester tester, SpokenRange spoken) {
    final layout = blockOf(tester, spoken.ayah.ayah);
    final boxes = layout.wordRangeBoxes(
      spoken.ayah.ayah,
      spoken.firstWord,
      spoken.lastWord,
    );
    expect(boxes, isNotEmpty);
    final shapes = painted(tester);
    expect(shapes.keys, [layout]);
    expect(shapes[layout]!.map((s) => s.kind).toSet(), {
      HighlightKind.spokenWord,
    });
    expect(
      [for (final s in shapes[layout]!) (s.rect.left, s.rect.right)],
      [for (final box in boxes) (box.left, box.right)],
    );
  }

  List<int> filled(WidgetTester tester) => [
    for (final marker in tester.widgetList<AyahMarker>(find.byType(AyahMarker)))
      if (marker.playing) marker.number,
  ];

  testWidgets('paints the spoken words and moves with them (SY-02)', (
    tester,
  ) async {
    await pumpReader(tester);
    expect(painted(tester), isEmpty);

    spoken.value = range(2, 1);
    await tester.pump();
    expectSpoken(tester, range(2, 1));

    spoken.value = range(2, 2, 4);
    await tester.pump();
    expectSpoken(tester, range(2, 2, 4));

    spoken.value = range(3, 1);
    await tester.pump();
    expectSpoken(tester, range(3, 1));
  });

  testWidgets('a range over a line break is one rect per line', (tester) async {
    await pumpReader(tester);
    // Ayah 3 of the long surah runs over more than one line.
    final count = switch (await rig.text.words(ayahAt(longSurah, 3))) {
      Ok(:final value) => value.length,
      Failure(:final error) => throw StateError('$error'),
    };
    spoken.value = range(3, 1, count);
    await tester.pump();
    expectSpoken(tester, range(3, 1, count));
    final layout = blockOf(tester, 3);
    expect(layout.ayahBoxes(3).length, greaterThan(1));
    expect(painted(tester)[layout]!.length, layout.ayahBoxes(3).length);
  });

  testWidgets('paints nothing when no word is spoken', (tester) async {
    await pumpReader(tester);
    spoken.value = range(2, 3);
    await tester.pump();
    expect(painted(tester), isNotEmpty);

    spoken.value = null;
    await tester.pump();
    expect(painted(tester), isEmpty);
  });

  testWidgets('in the tokens of every theme, with its 2 px line', (
    tester,
  ) async {
    for (final theme in ReadingTheme.values) {
      await pumpReader(tester, theme: theme);
      spoken.value = range(2, 2);
      await tester.pump();
      final colors = buildAppTheme(theme).extension<AppColors>()!;
      final layer = find.descendant(
        of: find.byType(SpokenWordsLayer),
        matching: find.byType(CustomPaint),
      );
      expect(
        tester.renderObject(layer),
        paints
          ..rect(color: colors.highlightWord)
          ..rect(color: colors.highlightWordLine),
        reason: theme.name,
      );
    }
  });

  testWidgets('leaves the recited ayah as it was', (tester) async {
    await pumpReader(tester);
    final plan = recitationPlan();
    player.reach(plan, ayahSegment(longSurah, 2));
    await tester.pumpAndSettle();
    expect(filled(tester), [2]);

    spoken.value = range(2, 2);
    await tester.pump();
    expect(filled(tester), [2]);
    spoken.value = null;
    await tester.pump();
    expect(filled(tester), [2]);
  });

  testWidgets('a new word rebuilds no block and no text', (tester) async {
    await pumpReader(tester);
    List<ReaderBlock> blocks() =>
        tester.widgetList<ReaderBlock>(find.byType(ReaderBlock)).toList();
    final before = blocks();
    expect(before, isNotEmpty);

    for (final next in [range(2, 1), range(2, 2), range(3, 1), null]) {
      spoken.value = next;
      await tester.pump();
      final after = blocks();
      expect(after, hasLength(before.length));
      for (final (k, block) in after.indexed) {
        expect(block, same(before[k]));
      }
    }
  });

  testWidgets('the text read is the pack text, unchanged', (tester) async {
    final semantics = tester.ensureSemantics();
    await pumpReader(tester);
    final plain = semanticLabelList(tester);

    spoken.value = range(2, 2, 4);
    await tester.pump();
    expect(semanticLabelList(tester), plain);

    final stored = [
      for (final (_, bytes) in rig.pack.raw.ayat(longSurah).take(3))
        utf8.decode(bytes),
    ];
    for (final text in stored) {
      expect(semanticLabelList(tester), contains(text));
    }
    semantics.dispose();
  });

  testWidgets('at 200% text', (tester) async {
    // The header and basmala fill the view at 200%: open on the ayah.
    await pumpReader(tester, textScale: 2, opensAt: 3);
    spoken.value = range(3, 2);
    await tester.pump();
    expectSpoken(tester, range(3, 2));
  });
}
