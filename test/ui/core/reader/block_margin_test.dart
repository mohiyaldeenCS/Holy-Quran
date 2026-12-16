import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:holyquran/domain/models/category.dart';
import 'package:holyquran/domain/models/quran_address.dart';
import 'package:holyquran/domain/models/reading_theme.dart';
import 'package:holyquran/l10n/app_localizations.dart';
import 'package:holyquran/ui/core/l10n/arabic_digits.dart';
import 'package:holyquran/ui/core/metrics/reader_metrics.dart';
import 'package:holyquran/ui/core/metrics/reader_screen_metrics.dart';
import 'package:holyquran/ui/core/reader/block_layout.dart';
import 'package:holyquran/ui/core/reader/block_margin.dart';
import 'package:holyquran/ui/core/reader/interactive_surah_sliver.dart';
import 'package:holyquran/ui/core/reader/margin_mark.dart';
import 'package:holyquran/ui/core/reader/margin_row.dart';
import 'package:holyquran/ui/core/reader/note_mark.dart';
import 'package:holyquran/ui/core/reader/reader_block.dart';
import 'package:holyquran/ui/core/reader/reader_text_scale.dart';
import 'package:holyquran/ui/core/reader/ribbon_category.dart';
import 'package:holyquran/ui/core/reader/surah_layout.dart';
import 'package:holyquran/ui/core/reader/surah_text.dart';
import 'package:holyquran/ui/core/theme/tokens.g.dart';
import 'package:holyquran/ui/core/widgets/bookmark_ribbon.dart';

import '../../../../testing/golden.dart';
import 'reader_fixture.dart';

const _width = 360.0;
const _height = 640.0;

/// The surah's text as the reader screen lays it out: the column inset by
/// [ReaderMetrics.textInset] on both sides, a row left above each line its
/// margin marks belong to (D-181); with [margin] false, the same layout with
/// no margin layer drawn over it.
Widget _reader(
  SurahText text,
  Map<QuranAddress, BuiltinCategory?> bookmarks, {
  ReadingTheme theme = ReadingTheme.paper,
  Size size = const Size(_width, _height),
  ScrollController? controller,
  bool margin = true,
  Key? surface,
  MarginRowMeasure? rows,
  double step = 1,
  Set<QuranAddress> notes = const {},
}) => goldenApp(
  theme,
  SizedBox.fromSize(
    size: size,
    child: Builder(
      builder: (context) => CustomScrollView(
        controller: controller,
        slivers: [
          SliverPadding(
            padding: ReaderScreenMetrics.blockPadding,
            sliver: InteractiveSurahSliver(
              text: text,
              step: step,
              marginRows: rows ?? MarginRowMeasure.of(context),
              blockOverlayBuilder: margin
                  ? (context, layout) => BlockMargin(
                      layout: layout,
                      bookmarks: bookmarks,
                      notes: notes,
                    )
                  : null,
            ),
          ),
        ],
      ),
    ),
  ),
  key: surface,
);

/// The labels a screen reader meets, in its order.
List<String> _labels(WidgetTester tester) {
  final labels = <String>[];
  void visit(SemanticsNode node) {
    if (node.label.isNotEmpty) {
      labels.add(
        node.value.isEmpty ? node.label : '${node.label}|${node.value}',
      );
    }
    node
        .debugListChildrenInOrder(DebugSemanticsDumpOrder.traversalOrder)
        .forEach(visit);
  }

  visit(
    tester
        .renderObject(find.byType(CustomScrollView))
        .owner!
        .semanticsOwner!
        .rootSemanticsNode!,
  );
  return labels;
}

void main() {
  late Directory root;
  late ReaderFixture fixture;
  final strings = lookupAppLocalizations(const Locale('ar'));

  setUpAll(() async {
    root = await Directory.systemTemp.createTemp('block_margin');
    fixture = await ReaderFixture.load(root);
  });
  tearDownAll(() async {
    fixture.close();
    await root.delete(recursive: true);
  });

  void setView(WidgetTester tester, [Size size = const Size(_width, _height)]) {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  testWidgets('a margin mark stands in a row above the line its ayah begins '
      'in, from the start edge of the full text column', (tester) async {
    setView(tester);
    await tester.pumpWidget(_reader(fixture.surahs[longSurah]!, const {}));
    final first = find.byType(MarginMarkView).first;
    final mark = tester.widget<MarginMarkView>(first).mark;
    final block = find.byType(ReaderBlock).first;
    final layout = tester.widget<ReaderBlock>(block).layout;
    expect(layout.plan.width, _width - 2 * ReaderMetrics.textInset);
    final origin = tester.getTopLeft(block);
    expect(origin.dx, ReaderMetrics.textInset);
    // RTL: the start edge is the right one.
    expect(
      tester.getTopRight(first).dx,
      closeTo(_width - ReaderMetrics.textInset, 0.5),
    );
    final line = layout.lineBand(
      layout.plan.lineOfAyahText(mark.ayah) - layout.block.firstLine,
    );
    expect(
      tester.getBottomLeft(first).dy,
      lessThanOrEqualTo(
        origin.dy + line.top - ReaderScreenMetrics.marginRowGap,
      ),
    );
    final (marks, row) = layout.marginRows.first;
    expect(marks.first, mark);
    expect(row.bottom, line.top - ReaderScreenMetrics.marginRowGap);
  });

  testWidgets('a row is as tall as its marks are drawn, at 1.0x and 2.0x, '
      'bold or not', (tester) async {
    for (final (scale, bold) in [
      (1.0, false),
      (2.0, false),
      (1.0, true),
      (2.0, true),
    ]) {
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          FakeAccessibilityFeatures(boldText: bold);
      final scaler = TextScaler.linear(scale);
      for (final mark in const [
        MarginMark(MarginMarkKind.juz, 1, juz: 28),
        MarginMark(MarginMarkKind.hizb, 1, hizb: 58),
        MarginMark(MarginMarkKind.rub, 1, hizb: 58, quarter: 1),
        MarginMark(MarginMarkKind.rub, 1, hizb: 58, quarter: 3),
        MarginMark(MarginMarkKind.sajda, 1),
      ]) {
        await tester.pumpWidget(
          goldenApp(
            ReadingTheme.paper,
            Align(alignment: Alignment.topRight, child: MarginMarkView(mark)),
          ),
        );
        final name = '${mark.kind.name} ${mark.quarter ?? ''} $scale $bold';
        expect(
          tester.getSize(find.byType(MarginMarkView)).height,
          closeTo(
            MarginMarkView.sizeOf(mark, strings, scaler, bold: bold).height,
            0.5,
          ),
          reason: name,
        );
        expect(
          MarginRowMeasure(
            strings,
            scaler,
            bold: bold,
          ).heightOf([mark, const MarginMark(MarginMarkKind.sajda, 1)]),
          greaterThanOrEqualTo(
            MarginMarkView.sizeOf(mark, strings, scaler, bold: bold).height,
          ),
        );
      }
    }
    tester.platformDispatcher.clearTextScaleFactorTestValue();
    tester.platformDispatcher.clearAccessibilityFeaturesTestValue();
  });

  testWidgets('the rows are planned again when their measure changes', (
    tester,
  ) async {
    setView(tester);
    final surah = fixture.surahs[longSurah]!;
    SurahLayout planOf() =>
        tester.widget<ReaderBlock>(find.byType(ReaderBlock).first).layout.plan;
    for (final measure in [
      MarginRowMeasure(strings, TextScaler.noScaling),
      MarginRowMeasure(strings, const TextScaler.linear(2)),
      MarginRowMeasure(strings, const TextScaler.linear(2), bold: true),
    ]) {
      await tester.pumpWidget(_reader(surah, const {}, rows: measure));
      final plan = planOf();
      final line = plan.lineOfAyahText(surah.marginMarks.first.ayah);
      expect(
        plan.rowExtent(line),
        measure.heightOf(plan.marksAbove(line)) +
            ReaderScreenMetrics.marginRowGap,
      );
    }
    final before = planOf();
    await tester.pumpWidget(
      _reader(
        surah,
        const {},
        rows: MarginRowMeasure(strings, const TextScaler.linear(2), bold: true),
      ),
    );
    expect(identical(planOf(), before), isTrue);
  });

  testWidgets('a screen reader meets a margin mark before its ayah, and '
      'cannot focus or activate it', (tester) async {
    final handle = tester.ensureSemantics();
    setView(tester);
    final surah = fixture.surahs[longSurah]!;
    final mark = surah.marginMarks.firstWhere(
      (m) => m.kind == MarginMarkKind.rub && m.quarter == 1,
    );
    await tester.pumpWidget(_reader(surah, const {}));
    final labels = _labels(tester);
    final label =
        '${strings.rubLabel}\n${strings.hizbLabel(arabicDigits(mark.hizb!))}';
    final at = labels.indexOf(label);
    expect(at, isNonNegative);
    expect(
      labels.indexOf(strings.ayahMarkerLabel(arabicDigits(mark.ayah - 1))),
      lessThan(at),
    );
    expect(
      labels.indexOf(surah.ayat[mark.ayah - 1].text.verbatim),
      greaterThan(at),
    );
    expect(
      labels.indexOf(strings.ayahMarkerLabel(arabicDigits(mark.ayah))),
      greaterThan(at),
    );
    final view = find.byWidgetPredicate(
      (w) => w is MarginMarkView && w.mark == mark,
    );
    expect(tester.getSemantics(view).getSemanticsData().actions, 0);
    expect(
      find.descendant(
        of: find.byType(BlockMargin),
        matching: find.byType(Focus),
      ),
      findsNothing,
    );
    handle.dispose();
  });

  testWidgets('a bookmarked ayah gets its ribbon on the end side, once', (
    tester,
  ) async {
    setView(tester);
    final ayah = fixture.surahs[longSurah]!.addressOf(3);
    await tester.pumpWidget(
      _reader(fixture.surahs[longSurah]!, {ayah: BuiltinCategory.review}),
    );
    final ribbon = find.byType(BookmarkRibbon);
    expect(ribbon, findsOneWidget);
    expect(tester.getTopLeft(ribbon).dx, closeTo(0, 0.5));
    expect(tester.getSize(ribbon), BookmarkRibbon.size);
  });

  testWidgets('the ribbon of an ayah below a row stays level with its line', (
    tester,
  ) async {
    setView(tester);
    final surah = fixture.surahs[longSurah]!;
    final ayah = surah.marginMarks.first.ayah;
    await tester.pumpWidget(_reader(surah, {surah.addressOf(ayah): null}));
    final block = find.byType(ReaderBlock).first;
    final layout = tester.widget<ReaderBlock>(block).layout;
    final line = layout.lineBand(
      layout.plan.lineOfAyahText(ayah) - layout.block.firstLine,
    );
    expect(
      tester.getCenter(find.byType(BookmarkRibbon)).dy,
      closeTo(tester.getTopLeft(block).dy + line.center.dy, 0.5),
    );
  });

  testWidgets('an ayah of another surah gets none', (tester) async {
    setView(tester);
    await tester.pumpWidget(
      _reader(fixture.surahs[longSurah]!, {
        fixture.surahs[1]!.addressOf(1): BuiltinCategory.study,
      }),
    );
    expect(find.byType(BookmarkRibbon), findsNothing);
  });

  testWidgets('a screen reader meets the ribbon after its ayah, with the '
      'category', (tester) async {
    final handle = tester.ensureSemantics();
    setView(tester);
    final ayah = fixture.surahs[longSurah]!.addressOf(3);
    await tester.pumpWidget(
      _reader(fixture.surahs[longSurah]!, {ayah: BuiltinCategory.memorise}),
    );
    final labels = _labels(tester);
    final ribbon = labels.indexOf(
      '${strings.ayahRowBookmark}|${strings.tagMemorise}',
    );
    expect(ribbon, isNonNegative);
    final marker = labels.indexOf(strings.ayahMarkerLabel('٣'));
    final next = labels.indexOf(strings.ayahMarkerLabel('٤'));
    expect(ribbon, greaterThan(marker));
    expect(ribbon, lessThan(next));
    handle.dispose();
  });

  testWidgets('a bookmark with no known category has a bare ribbon, announced '
      'as a bookmark with no category', (tester) async {
    final handle = tester.ensureSemantics();
    setView(tester);
    final ayah = fixture.surahs[longSurah]!.addressOf(3);
    await tester.pumpWidget(_reader(fixture.surahs[longSurah]!, {ayah: null}));
    expect(find.byType(BookmarkRibbon), findsOneWidget);
    final ribbon = tester.widget<BookmarkRibbon>(find.byType(BookmarkRibbon));
    expect(ribbon.shape, isNull);
    expect(ribbon.category, isNull);
    final node = tester.getSemantics(find.byType(BookmarkRibbon));
    expect(node.label, strings.ayahRowBookmark);
    expect(node.value, isEmpty);
    handle.dispose();
  });

  group('the mark of a note (UD-05, D-250 4)', () {
    testWidgets('an ayah with a note gets its mark on the end side, once', (
      tester,
    ) async {
      setView(tester);
      final surah = fixture.surahs[longSurah]!;
      await tester.pumpWidget(
        _reader(surah, const {}, notes: {surah.addressOf(3)}),
      );
      final mark = find.byType(NoteMark);
      expect(mark, findsOneWidget);
      expect(find.byType(BookmarkRibbon), findsNothing);
      expect(tester.getSize(mark), NoteMark.size);
      // RTL: the end edge is the left one, the screen's edge.
      expect(
        tester.getCenter(mark).dx,
        closeTo(BookmarkRibbon.size.width / 2, 0.5),
      );
    });

    testWidgets('an ayah without a note has none', (tester) async {
      setView(tester);
      final surah = fixture.surahs[longSurah]!;
      await tester.pumpWidget(
        _reader(surah, {surah.addressOf(3): BuiltinCategory.study}),
      );
      expect(find.byType(NoteMark), findsNothing);
      expect(find.byType(BookmarkRibbon), findsOneWidget);
    });

    testWidgets('an ayah of another surah gets none', (tester) async {
      setView(tester);
      await tester.pumpWidget(
        _reader(
          fixture.surahs[longSurah]!,
          const {},
          notes: {fixture.surahs[1]!.addressOf(1)},
        ),
      );
      expect(find.byType(NoteMark), findsNothing);
    });

    testWidgets('beside a ribbon it stands after it, a token gap below', (
      tester,
    ) async {
      setView(tester);
      final surah = fixture.surahs[longSurah]!;
      final ayah = surah.addressOf(3);
      await tester.pumpWidget(
        _reader(surah, {ayah: BuiltinCategory.review}, notes: {ayah}),
      );
      final ribbon = tester.getRect(find.byType(BookmarkRibbon));
      final mark = tester.getRect(find.byType(NoteMark));
      expect(mark.top - ribbon.bottom, ReaderScreenMetrics.noteMarkGap);
      expect(mark.center.dx, closeTo(ribbon.center.dx, 0.5));
    });

    testWidgets('alone it is level with the first line of its ayah', (
      tester,
    ) async {
      setView(tester);
      final surah = fixture.surahs[longSurah]!;
      final ayah = surah.marginMarks.first.ayah;
      await tester.pumpWidget(
        _reader(surah, const {}, notes: {surah.addressOf(ayah)}),
      );
      final block = find.byType(ReaderBlock).first;
      final layout = tester.widget<ReaderBlock>(block).layout;
      final line = layout.lineBand(
        layout.plan.lineOfAyahText(ayah) - layout.block.firstLine,
      );
      expect(
        tester.getCenter(find.byType(NoteMark)).dy,
        closeTo(tester.getTopLeft(block).dy + line.center.dy, 0.5),
      );
    });

    testWidgets('a screen reader hears «ملاحظة» after the ribbon, before the '
        'next ayah, and it is not a tap target', (tester) async {
      final handle = tester.ensureSemantics();
      setView(tester);
      final surah = fixture.surahs[longSurah]!;
      final ayah = surah.addressOf(3);
      await tester.pumpWidget(
        _reader(surah, {ayah: BuiltinCategory.memorise}, notes: {ayah}),
      );
      final labels = _labels(tester);
      final note = labels.indexOf(strings.noteLabel);
      final ribbon = labels.indexOf(
        '${strings.ayahRowBookmark}|${strings.tagMemorise}',
      );
      expect(note, greaterThan(ribbon));
      expect(note, lessThan(labels.indexOf(strings.ayahMarkerLabel('٤'))));
      final node = tester.getSemantics(find.byType(NoteMark));
      expect(node.label, strings.noteLabel);
      expect(node, isNot(matchesSemantics(hasTapAction: true)));
      handle.dispose();
    });
  });

  // D-287: one column of marks per line, no mark pushed. "Painted" is a mark
  // not wrapped in the hidden Visibility that keeps only its semantics.
  group('the end side holds one column per line, no mark pushed '
      '(UD-05, D-287)', () {
    const tall = Size(_width, 40000);
    const gap = ReaderScreenMetrics.noteMarkGap;

    Finder painted(Type type) => find.descendant(
      of: find.byWidgetPredicate((w) => w is Visibility && w.visible),
      matching: find.byType(type),
    );

    List<Rect> rectsOf(WidgetTester tester, Finder finder) => [
      for (var k = 0; k < finder.evaluate().length; k++)
        tester.getRect(finder.at(k)),
    ]..sort((a, b) => a.top.compareTo(b.top));

    // The plan a step gives, read off the reader laid out without marks.
    Future<SurahLayout> planAt(
      WidgetTester tester,
      SurahText text,
      double step,
    ) async {
      setView(tester, tall);
      await tester.pumpWidget(
        _reader(text, const {}, size: tall, step: step, margin: false),
      );
      return tester
          .widget<ReaderBlock>(find.byType(ReaderBlock).first)
          .layout
          .plan;
    }

    Future<void> show(
      WidgetTester tester,
      SurahText text,
      double step, {
      Map<int, BuiltinCategory> bookmarks = const {},
      Set<int> notes = const {},
    }) => tester.pumpWidget(
      _reader(
        text,
        {for (final e in bookmarks.entries) text.addressOf(e.key): e.value},
        size: tall,
        step: step,
        notes: {for (final a in notes) text.addressOf(a)},
      ),
    );

    // The top of the surah's sliver on the screen.
    double originOf(WidgetTester tester, SurahLayout plan) =>
        tester.getTopLeft(find.byType(ReaderBlock).first).dy - plan.blockTop(0);

    double centreOf(WidgetTester tester, SurahLayout plan, int ayah) =>
        originOf(tester, plan) +
        plan.lineTop(plan.lineOfAyahText(ayah)) +
        plan.lineHeight / 2;

    // The synthetic ayat of the long surah's own, all marked.
    final all = {for (var a = 1; a <= longSurahAyat; a++) a};

    SurahText truncated(SurahText base, int count) => SurahText(
      riwaya: base.riwaya,
      surah: base.surah,
      ayat: base.ayat.sublist(0, count),
      basmala: base.basmala,
    );

    for (final step in readerTextSteps) {
      testWidgets('every ayah bookmarked and noted: one painted ribbon per '
          'line, centred, none below the text, all heard, at text step '
          '$step', (tester) async {
        final handle = tester.ensureSemantics();
        final surah = fixture.surahs[longSurah]!;
        final plan = await planAt(tester, surah, step);
        await show(
          tester,
          surah,
          step,
          bookmarks: {for (final a in all) a: BuiltinCategory.study},
          notes: all,
        );
        final origin = originOf(tester, plan);
        final lines = {for (final a in all) plan.lineOfAyahText(a)}.toList()
          ..sort();
        final ribbons = rectsOf(tester, painted(BookmarkRibbon));
        expect(ribbons, hasLength(lines.length));
        for (final (k, line) in lines.indexed) {
          expect(
            ribbons[k].center.dy,
            closeTo(origin + plan.lineTop(line) + plan.lineHeight / 2, 0.5),
            reason: 'ribbon of line $line',
          );
        }
        final notes = rectsOf(tester, painted(NoteMark));
        final marks = [...ribbons, ...notes]
          ..sort((a, b) => a.top.compareTo(b.top));
        for (var k = 1; k < marks.length; k++) {
          expect(
            marks[k].top - marks[k - 1].bottom,
            greaterThanOrEqualTo(gap - 0.01),
            reason: '${marks[k - 1]} meets ${marks[k]}',
          );
        }
        final end = origin + plan.lineBottom(plan.lines.length - 1);
        for (final mark in marks) {
          expect(mark.bottom, lessThanOrEqualTo(end + 0.01));
        }
        for (final note in notes) {
          expect(
            ribbons.any((r) => (note.top - (r.bottom + gap)).abs() < 0.01),
            isTrue,
            reason: 'a painted note stands a gap under its ribbon: $note',
          );
        }
        final heard = [
          for (final label in _labels(tester))
            if (label == '${strings.ayahRowBookmark}|${strings.tagStudy}' ||
                label == strings.noteLabel)
              label,
        ];
        expect(heard, [
          for (var a = 0; a < longSurahAyat; a++) ...[
            '${strings.ayahRowBookmark}|${strings.tagStudy}',
            strings.noteLabel,
          ],
        ]);
        handle.dispose();
      });
    }

    for (final step in const [0.8, 0.9, 1.0, 2.0]) {
      testWidgets('two ayat beginning on one line, of two categories: one '
          'painted ribbon with the first one\'s shape, both heard, at text '
          'step $step', (tester) async {
        final handle = tester.ensureSemantics();
        final surah = fixture.surahs[longSurah]!;
        final plan = await planAt(tester, surah, step);
        final first = [
          for (var a = 1; a < longSurahAyat; a++)
            if (plan.lineOfAyahText(a) == plan.lineOfAyahText(a + 1)) a,
        ].first;
        await show(
          tester,
          surah,
          step,
          bookmarks: {
            first: BuiltinCategory.study,
            first + 1: BuiltinCategory.review,
          },
        );
        final ribbon = painted(BookmarkRibbon);
        expect(ribbon, findsOneWidget);
        expect(
          tester.widget<BookmarkRibbon>(ribbon).shape,
          ribbonShapeOf(BuiltinCategory.study),
        );
        expect(
          tester.getCenter(ribbon).dy,
          closeTo(centreOf(tester, plan, first), 0.5),
        );
        expect(find.byType(BookmarkRibbon), findsNWidgets(2));
        for (var k = 0; k < 2; k++) {
          // The one not painted keeps the size and place of its semantics.
          final kept = find.byType(BookmarkRibbon).at(k);
          expect(tester.getSize(kept), BookmarkRibbon.size);
          expect(
            tester.getCenter(kept).dy,
            closeTo(centreOf(tester, plan, first), 0.5),
          );
        }
        expect(
          [
            for (final label in _labels(tester))
              if (label.startsWith(strings.ayahRowBookmark)) label,
          ],
          [
            '${strings.ayahRowBookmark}|${strings.tagStudy}',
            '${strings.ayahRowBookmark}|${strings.tagReview}',
          ],
        );
        handle.dispose();
      });
    }

    for (final (step, fits) in const [
      (0.8, false),
      (0.9, false),
      (1.0, false),
      (2.0, true),
    ]) {
      testWidgets('a ribbon and a note, then a ribbon on the next line: both '
          'ribbons painted and centred, the note painted '
          '${fits ? '' : 'not '}at text step $step', (tester) async {
        final handle = tester.ensureSemantics();
        final surah = fixture.surahs[longSurah]!;
        final plan = await planAt(tester, surah, step);
        final first = [
          for (var a = 1; a < longSurahAyat; a++)
            if (plan.lineOfAyahText(a + 1) == plan.lineOfAyahText(a) + 1) a,
        ].first;
        final both = {
          first: BuiltinCategory.study,
          first + 1: BuiltinCategory.review,
        };
        await show(tester, surah, step, bookmarks: both, notes: {first});
        final ribbons = rectsOf(tester, painted(BookmarkRibbon));
        expect(ribbons, hasLength(2));
        for (final (k, ayah) in [first, first + 1].indexed) {
          expect(
            ribbons[k].center.dy,
            closeTo(centreOf(tester, plan, ayah), 0.5),
          );
        }
        final bottom = ribbons[0].bottom + gap + NoteMark.size.height;
        expect(
          bottom + gap <= ribbons[1].top,
          fits,
          reason: 'the rule\'s own geometry',
        );
        expect(painted(NoteMark), fits ? findsOneWidget : findsNothing);
        if (fits) {
          expect(
            tester.getRect(painted(NoteMark)).top,
            ribbons[0].bottom + gap,
          );
        }
        expect(
          _labels(tester).where((l) => l == strings.noteLabel),
          hasLength(1),
        );
        await show(tester, surah, step, bookmarks: both);
        expect(rectsOf(tester, painted(BookmarkRibbon)), ribbons);
        handle.dispose();
      });
    }

    testWidgets('a ribbon does not move when a note is added to its ayah', (
      tester,
    ) async {
      final surah = fixture.surahs[longSurah]!;
      final plan = await planAt(tester, surah, 1);
      await show(tester, surah, 1, bookmarks: {3: BuiltinCategory.study});
      final bare = tester.getRect(painted(BookmarkRibbon));
      await show(
        tester,
        surah,
        1,
        bookmarks: {3: BuiltinCategory.study},
        notes: {3},
      );
      expect(tester.getRect(painted(BookmarkRibbon)), bare);
      expect(bare.center.dy, closeTo(centreOf(tester, plan, 3), 0.5));
    });

    testWidgets('a lone bookmarked and noted ayah has its note a gap under '
        'its ribbon', (tester) async {
      final surah = fixture.surahs[longSurah]!;
      await planAt(tester, surah, 1);
      await show(
        tester,
        surah,
        1,
        bookmarks: {3: BuiltinCategory.review},
        notes: {3},
      );
      final ribbon = tester.getRect(painted(BookmarkRibbon));
      final note = tester.getRect(painted(NoteMark));
      expect(note.top - ribbon.bottom, gap);
      expect(note.center.dx, closeTo(ribbon.center.dx, 0.5));
    });

    testWidgets('on the surah\'s last line the ribbon is painted and the note '
        'is not, but it is heard', (tester) async {
      final handle = tester.ensureSemantics();
      final surah = truncated(fixture.surahs[longSurah]!, 35);
      final plan = await planAt(tester, surah, 1);
      expect(plan.lineOfAyahText(35), plan.lines.length - 1);
      await show(
        tester,
        surah,
        1,
        bookmarks: {35: BuiltinCategory.study},
        notes: {35},
      );
      final ribbon = painted(BookmarkRibbon);
      expect(ribbon, findsOneWidget);
      expect(
        tester.getCenter(ribbon).dy,
        closeTo(centreOf(tester, plan, 35), 0.5),
      );
      expect(painted(NoteMark), findsNothing);
      expect(find.byType(NoteMark), findsOneWidget);
      expect(tester.getSize(find.byType(NoteMark)), NoteMark.size);
      expect(
        _labels(tester).where((l) => l == strings.noteLabel),
        hasLength(1),
      );
      handle.dispose();
    });

    testWidgets('short ayat, two to four to a line at the smallest step, '
        'with notes only: one painted note per line, centred, all heard', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final base = fixture.surahs[longSurah]!;
      // The shortest ayat of the long surah, repeated.
      final shortAyat = [
        for (final a in const [7, 11, 14, 22]) base.ayat[a - 1],
      ];
      final surah = SurahText(
        riwaya: base.riwaya,
        surah: base.surah,
        ayat: [for (var k = 0; k < 60; k++) shortAyat[k % shortAyat.length]],
        basmala: base.basmala,
      );
      final plan = await planAt(tester, surah, 0.8);
      final perLine = <int, int>{};
      for (var a = 1; a <= surah.ayat.length; a++) {
        perLine.update(plan.lineOfAyahText(a), (n) => n + 1, ifAbsent: () => 1);
      }
      expect(
        perLine.values.reduce(math.min),
        greaterThanOrEqualTo(2),
        reason: 'the lines: $perLine',
      );
      expect(
        perLine.values.reduce(math.max),
        lessThanOrEqualTo(4),
        reason: '$perLine',
      );
      final noted = {for (var a = 1; a <= surah.ayat.length; a++) a};
      await show(tester, surah, 0.8, notes: noted);
      final lines = perLine.keys.toList()..sort();
      final notes = rectsOf(tester, painted(NoteMark));
      expect(notes, hasLength(lines.length));
      for (final (k, line) in lines.indexed) {
        expect(
          notes[k].center.dy,
          closeTo(
            originOf(tester, plan) + plan.lineTop(line) + plan.lineHeight / 2,
            0.5,
          ),
        );
      }
      expect(find.byType(NoteMark), findsNWidgets(surah.ayat.length));
      expect(
        _labels(tester).where((l) => l == strings.noteLabel),
        hasLength(surah.ayat.length),
      );
      handle.dispose();
    });
  });

  // D-181: a margin mark never touches the text. Each kind of mark, and two
  // marks at one ayah, is set at an ayah whose first line the text fills from
  // edge to edge; the reader is drawn with and without its margin layer at
  // the same scroll offset, and no pixel of text ink may change, nor may a
  // mark's box meet any line's laid box. The column keeps main's width.
  for (final screen in const [Size(412, 915), Size(320, 640)]) {
    for (final theme in ReadingTheme.values) {
      for (final scale in [1.0, 2.0]) {
        final name =
            '${theme.name} at ${scale}x on '
            '${screen.width.toInt()}x${screen.height.toInt()}';
        testWidgets('margin marks touch no text in $name', (tester) async {
          setView(tester, screen);
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
          final base = fixture.surahs[longSurah]!;
          const surface = ValueKey('margin-surface');
          final controller = ScrollController();
          addTearDown(controller.dispose);

          // The lines the reader breaks at this width and scale; rows never
          // change them.
          SurahText withMarks(List<MarginMark> marks) => SurahText(
            riwaya: base.riwaya,
            surah: base.surah,
            ayat: base.ayat,
            basmala: base.basmala,
            pageStarts: base.pageStarts,
            marginMarks: marks,
          );
          await tester.pumpWidget(
            _reader(
              withMarks(const []),
              const {},
              theme: theme,
              size: screen,
              margin: false,
            ),
          );
          final plain = tester
              .widget<ReaderBlock>(find.byType(ReaderBlock).first)
              .layout
              .plan;
          expect(plain.width, screen.width - 2 * ReaderMetrics.textInset);
          final extents = <(double, double)>[];
          for (var b = 0; b < plain.blocks.length; b++) {
            final block = BlockLayout(plain, b, ink: AppColors.paper.quranInk);
            extents.addAll(block.laidLineExtents);
            block.dispose();
          }
          bool full(int line) =>
              extents[line].$1 <= 1 && extents[line].$2 >= plain.width - 1;

          final ayat = <int>[];
          final used = <int>{};
          for (var a = 2; a <= base.ayat.length && ayat.length < 6; a++) {
            final line = plain.lineOfAyahText(a);
            if (!full(line) || used.contains(line)) continue;
            used.add(line);
            ayat.add(a);
          }
          expect(ayat, hasLength(6), reason: 'a full-width line for each');
          final cases = <List<MarginMark>>[
            [MarginMark(MarginMarkKind.juz, ayat[0], juz: 28)],
            [MarginMark(MarginMarkKind.hizb, ayat[1], hizb: 58)],
            [MarginMark(MarginMarkKind.rub, ayat[2], hizb: 58, quarter: 1)],
            [MarginMark(MarginMarkKind.rub, ayat[3], hizb: 58, quarter: 2)],
            [MarginMark(MarginMarkKind.sajda, ayat[4])],
            [
              MarginMark(MarginMarkKind.rub, ayat[5], hizb: 59, quarter: 1),
              MarginMark(MarginMarkKind.sajda, ayat[5]),
            ],
          ];
          final text = withMarks([
            for (final marks in cases)
              ...marks.where((m) => m.kind != MarginMarkKind.sajda),
            for (final marks in cases)
              ...marks.where((m) => m.kind == MarginMarkKind.sajda),
          ]);

          Future<Uint8List> render({required bool margin}) async {
            await tester.pumpWidget(
              _reader(
                text,
                const {},
                theme: theme,
                size: screen,
                controller: controller,
                margin: margin,
                surface: surface,
              ),
            );
            final boundary = tester.renderObject<RenderRepaintBoundary>(
              find.byKey(surface),
            );
            return (await tester.runAsync(() async {
              final image = await boundary.toImage();
              final bytes = await image.toByteData();
              image.dispose();
              return bytes!.buffer.asUint8List();
            }))!;
          }

          int pixel(Uint8List bytes, int at) =>
              (0xFF << 24) |
              (bytes[at] << 16) |
              (bytes[at + 1] << 8) |
              bytes[at + 2];

          final ink = AppColors.byId[theme.name]!.quranInk.toARGB32();
          for (final marks in cases) {
            final label = marks.map((m) => m.kind.name).join('+');
            await render(margin: false);
            final plan = tester
                .widget<ReaderBlock>(find.byType(ReaderBlock).first)
                .layout
                .plan;
            expect(plan.width, plain.width);
            final line = plan.lineOfAyahText(marks.first.ayah);
            controller.jumpTo(
              (plan.slotTop(line) - screen.height / 3).clamp(
                0,
                controller.position.maxScrollExtent,
              ),
            );
            final withMarks = await render(margin: true);
            final offset = controller.offset;

            final blocks = [
              for (final element in find.byType(ReaderBlock).evaluate())
                (
                  (element.widget as ReaderBlock).layout,
                  tester.getTopLeft(find.byWidget(element.widget)),
                ),
            ];
            for (final (layout, origin) in blocks) {
              expect(origin.dx, ReaderMetrics.textInset);
              expect(layout.width, screen.width - 2 * ReaderMetrics.textInset);
            }
            final lineBoxes = [
              for (final (layout, origin) in blocks)
                for (final (k, (left, right)) in layout.laidLineExtents.indexed)
                  Rect.fromLTRB(
                    left,
                    layout.lineBand(k).top,
                    right,
                    layout.lineBand(k).bottom,
                  ).shift(origin),
            ];
            final (layout, origin) = blocks.firstWhere(
              (b) => line >= b.$1.block.firstLine && line < b.$1.block.endLine,
            );
            final band = layout
                .lineBand(line - layout.block.firstLine)
                .shift(origin);
            var start = screen.width - ReaderMetrics.textInset;
            for (final mark in marks) {
              final view = find.byWidgetPredicate(
                (w) => w is MarginMarkView && w.mark == mark,
              );
              expect(view, findsOneWidget, reason: label);
              final box = tester.getRect(view);
              for (final lineBox in lineBoxes) {
                expect(
                  box.overlaps(lineBox),
                  isFalse,
                  reason: '$label: its box $box meets a line at $lineBox',
                );
              }
              expect(
                box.bottom,
                lessThanOrEqualTo(
                  band.top - ReaderScreenMetrics.marginRowGap + 0.01,
                ),
                reason: label,
              );
              // In the margin's order from the column's start edge.
              expect(box.right, closeTo(start, 0.5), reason: label);
              start = box.left - ReaderScreenMetrics.marginRowGap;
            }

            final without = await render(margin: false);
            expect(controller.offset, offset);
            var drawn = 0;
            var inkPixels = 0;
            var onInk = 0;
            for (var at = 0; at < without.length; at += 4) {
              final before = pixel(without, at);
              final changed = pixel(withMarks, at) != before;
              if (changed) drawn++;
              if (before != ink) continue;
              inkPixels++;
              if (changed) onInk++;
            }
            expect(onInk, 0, reason: '$label: $onInk mark pixels on text ink');
            expect(drawn, greaterThan(100), reason: '$label was drawn');
            expect(inkPixels, greaterThan(1000), reason: 'the text was drawn');
          }
        });
      }
    }
  }

  SurahLayout planOf(WidgetTester tester) =>
      tester.widget<ReaderBlock>(find.byType(ReaderBlock).first).layout.plan;

  Finder viewOf(MarginMark mark) =>
      find.byWidgetPredicate((w) => w is MarginMarkView && w.mark == mark);

  testWidgets('a mark is as wide as it is drawn, at 1.0x, 2.0x and 3.1x, '
      'bold or not', (tester) async {
    for (final scale in [1.0, 2.0, 3.1]) {
      for (final bold in [false, true]) {
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        tester.platformDispatcher.accessibilityFeaturesTestValue =
            FakeAccessibilityFeatures(boldText: bold);
        final measure = MarginRowMeasure(
          strings,
          TextScaler.linear(scale),
          bold: bold,
        );
        for (final mark in const [
          MarginMark(MarginMarkKind.juz, 1, juz: 28),
          MarginMark(MarginMarkKind.hizb, 1, hizb: 58),
          MarginMark(MarginMarkKind.rub, 1, hizb: 58, quarter: 1),
          MarginMark(MarginMarkKind.rub, 1, hizb: 58, quarter: 3),
          MarginMark(MarginMarkKind.sajda, 1),
        ]) {
          await tester.pumpWidget(
            goldenApp(
              ReadingTheme.paper,
              Align(alignment: Alignment.topRight, child: MarginMarkView(mark)),
            ),
          );
          expect(
            tester.getSize(find.byType(MarginMarkView)),
            within(distance: 0.5, from: measure.sizeOf(mark)),
            reason: '${mark.kind.name} ${mark.quarter ?? ''} $scale $bold',
          );
        }
      }
    }
    tester.platformDispatcher.clearTextScaleFactorTestValue();
    tester.platformDispatcher.clearAccessibilityFeaturesTestValue();
  });

  testWidgets('a mark is measured once, and marks drawn alike once', (
    tester,
  ) async {
    final measure = MarginRowMeasure(strings, const TextScaler.linear(2));
    const marks = [
      MarginMark(MarginMarkKind.sajda, 3),
      MarginMark(MarginMarkKind.sajda, 9),
      MarginMark(MarginMarkKind.rub, 5, hizb: 2, quarter: 1),
    ];
    final height = measure.heightOf(marks);
    expect(measure.measured, 2);
    for (final mark in marks) {
      expect(
        measure.sizeOf(mark),
        MarginMarkView.sizeOf(mark, strings, const TextScaler.linear(2)),
      );
    }
    expect(measure.heightOf(marks), height);
    expect(measure.measured, 2);
  });

  testWidgets('a pinch step plans again without measuring the marks again', (
    tester,
  ) async {
    setView(tester);
    final surah = fixture.surahs[longSurah]!;
    final first = MarginRowMeasure(strings, TextScaler.noScaling);
    await tester.pumpWidget(_reader(surah, const {}, rows: first));
    final before = planOf(tester);
    final measured = first.measured;
    expect(measured, greaterThan(0));
    final second = MarginRowMeasure(strings, TextScaler.noScaling);
    await tester.pumpWidget(_reader(surah, const {}, rows: second, step: 1.25));
    expect(identical(planOf(tester), before), isFalse);
    expect(planOf(tester).style, isNot(before.style));
    expect(second.measured, 0);
    expect(first.measured, measured);
  });

  testWidgets('up to 2.0x, bold or not, a division mark and a sajda at one '
      'ayah fit one row on a 320 dp screen', (tester) async {
    const column = 320 - 2 * ReaderMetrics.textInset;
    const sajda = MarginMark(MarginMarkKind.sajda, 1);
    for (final scale in [1.0, 2.0]) {
      for (final bold in [false, true]) {
        final measure = MarginRowMeasure(
          strings,
          TextScaler.linear(scale),
          bold: bold,
        );
        for (final mark in const [
          MarginMark(MarginMarkKind.juz, 1, juz: 28),
          MarginMark(MarginMarkKind.hizb, 1, hizb: 58),
          MarginMark(MarginMarkKind.rub, 1, hizb: 58, quarter: 1),
        ]) {
          expect(
            measure.widthOf(mark) +
                ReaderScreenMetrics.marginRowGap +
                measure.widthOf(sajda),
            lessThanOrEqualTo(column),
            reason: '${mark.kind.name} $scale $bold',
          );
        }
      }
    }
  });

  testWidgets('the marks of a row stand in reading order: a sajda before a '
      'quarter at the next ayah of its line', (tester) async {
    final handle = tester.ensureSemantics();
    setView(tester);
    final base = fixture.surahs[longSurah]!;
    await tester.pumpWidget(
      _reader(_withMarks(base, const []), const {}, margin: false),
    );
    final plain = planOf(tester);
    final k = [
      for (var a = 2; a < base.ayat.length; a++)
        if (plain.lineOfAyahText(a) == plain.lineOfAyahText(a + 1)) a,
    ].first;
    final rub = MarginMark(MarginMarkKind.rub, k + 1, hizb: 2, quarter: 1);
    final sajda = MarginMark(MarginMarkKind.sajda, k);
    // In the margin's order, as marginMarksIn gives it: sajdas last.
    await tester.pumpWidget(_reader(_withMarks(base, [rub, sajda]), const {}));
    final layouts = [
      for (final element in find.byType(ReaderBlock).evaluate())
        (element.widget as ReaderBlock).layout,
    ];
    expect(
      [for (final layout in layouts) ...layout.marginRows.map((r) => r.$1)],
      [
        [sajda, rub],
      ],
    );
    final sajdaBox = tester.getRect(viewOf(sajda));
    final rubBox = tester.getRect(viewOf(rub));
    expect(sajdaBox.right, closeTo(_width - ReaderMetrics.textInset, 0.5));
    expect(
      rubBox.right,
      closeTo(sajdaBox.left - ReaderScreenMetrics.marginRowGap, 0.5),
    );
    final labels = _labels(tester);
    final rubLabel =
        '${strings.rubLabel}\n${strings.hizbLabel(arabicDigits(2))}';
    expect(labels.indexOf(strings.sajdaLabel), isNonNegative);
    expect(
      labels.indexOf(strings.sajdaLabel),
      lessThan(labels.indexOf(rubLabel)),
    );
    handle.dispose();
  });

  // D-183: at about 310 % text on a 320 dp screen, a quarter mark with words
  // and «سجدة» at one ayah are wider than the column together; the sajda
  // goes on to a second row above the same line. Neither leaves the column,
  // meets a line or changes a pixel of text ink, and no line breaks anew.
  for (final theme in ReadingTheme.values) {
    testWidgets('marks too wide for one row take a second row and touch no '
        'text, in ${theme.name} at 3.1x on 320x640', (tester) async {
      const screen = Size(320, 640);
      const scale = 3.1;
      setView(tester, screen);
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final base = fixture.surahs[longSurah]!;
      const surface = ValueKey('margin-surface');
      final controller = ScrollController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        _reader(
          _withMarks(base, const []),
          const {},
          theme: theme,
          size: screen,
          margin: false,
        ),
      );
      final plain = planOf(tester);
      final column = screen.width - 2 * ReaderMetrics.textInset;
      expect(plain.width, column);
      final extents = <(double, double)>[];
      for (var b = 0; b < plain.blocks.length; b++) {
        final block = BlockLayout(plain, b, ink: AppColors.paper.quranInk);
        extents.addAll(block.laidLineExtents);
        block.dispose();
      }
      final ayah = [
        for (var a = 2; a <= base.ayat.length; a++)
          if (extents[plain.lineOfAyahText(a)] case (final l, final r)
              when l <= 1 && r >= column - 1)
            a,
      ].first;
      final rub = MarginMark(MarginMarkKind.rub, ayah, hizb: 59, quarter: 1);
      final sajda = MarginMark(MarginMarkKind.sajda, ayah);
      final measure = MarginRowMeasure(strings, const TextScaler.linear(scale));
      expect(
        measure.widthOf(rub) +
            ReaderScreenMetrics.marginRowGap +
            measure.widthOf(sajda),
        greaterThan(column),
        reason: 'the two do not fit one row',
      );
      final text = _withMarks(base, [rub, sajda]);

      Future<Uint8List> render({required bool margin}) async {
        await tester.pumpWidget(
          _reader(
            text,
            const {},
            theme: theme,
            size: screen,
            controller: controller,
            margin: margin,
            surface: surface,
          ),
        );
        final boundary = tester.renderObject<RenderRepaintBoundary>(
          find.byKey(surface),
        );
        return (await tester.runAsync(() async {
          final image = await boundary.toImage();
          final bytes = await image.toByteData();
          image.dispose();
          return bytes!.buffer.asUint8List();
        }))!;
      }

      int pixel(Uint8List bytes, int at) =>
          (0xFF << 24) |
          (bytes[at] << 16) |
          (bytes[at + 1] << 8) |
          bytes[at + 2];

      await render(margin: false);
      final plan = planOf(tester);
      expect(
        [for (final l in plan.lines) (l.start, l.end, l.stretch)],
        [for (final l in plain.lines) (l.start, l.end, l.stretch)],
      );
      final line = plan.lineOfAyahText(ayah);
      expect(
        [for (final row in plan.rowsAbove(line)) row.marks],
        [
          [rub],
          [sajda],
        ],
      );
      expect(
        plan.rowExtent(line),
        closeTo(
          measure.heightOf([rub]) +
              measure.heightOf([sajda]) +
              2 * ReaderScreenMetrics.marginRowGap,
          1e-6,
        ),
      );
      controller.jumpTo(
        (plan.slotTop(line) - screen.height / 3).clamp(
          0,
          controller.position.maxScrollExtent,
        ),
      );
      final drawnWith = await render(margin: true);
      final offset = controller.offset;

      final blocks = [
        for (final element in find.byType(ReaderBlock).evaluate())
          (
            (element.widget as ReaderBlock).layout,
            tester.getTopLeft(find.byWidget(element.widget)),
          ),
      ];
      final lineBoxes = [
        for (final (layout, origin) in blocks)
          for (final (k, (left, right)) in layout.laidLineExtents.indexed)
            Rect.fromLTRB(
              left,
              layout.lineBand(k).top,
              right,
              layout.lineBand(k).bottom,
            ).shift(origin),
      ];
      final (layout, origin) = blocks.firstWhere(
        (b) => line >= b.$1.block.firstLine && line < b.$1.block.endLine,
      );
      final band = layout.lineBand(line - layout.block.firstLine).shift(origin);
      final boxes = [
        for (final mark in [rub, sajda]) tester.getRect(viewOf(mark)),
      ];
      for (final (k, box) in boxes.indexed) {
        expect(box.left, greaterThanOrEqualTo(ReaderMetrics.textInset - 0.5));
        expect(
          box.right,
          closeTo(screen.width - ReaderMetrics.textInset, 0.5),
          reason: 'mark $k from the start edge',
        );
        for (final lineBox in lineBoxes) {
          expect(
            box.overlaps(lineBox),
            isFalse,
            reason: 'mark $k: its box $box meets a line at $lineBox',
          );
        }
      }
      expect(
        boxes[1].top,
        greaterThanOrEqualTo(
          boxes[0].bottom + ReaderScreenMetrics.marginRowGap - 0.01,
        ),
      );
      expect(
        boxes[1].bottom,
        lessThanOrEqualTo(band.top - ReaderScreenMetrics.marginRowGap + 0.01),
      );

      final without = await render(margin: false);
      expect(controller.offset, offset);
      final ink = AppColors.byId[theme.name]!.quranInk.toARGB32();
      var drawn = 0;
      var inkPixels = 0;
      var onInk = 0;
      for (var at = 0; at < without.length; at += 4) {
        final before = pixel(without, at);
        final changed = pixel(drawnWith, at) != before;
        if (changed) drawn++;
        if (before != ink) continue;
        inkPixels++;
        if (changed) onInk++;
      }
      expect(onInk, 0, reason: '$onInk mark pixels on text ink');
      expect(drawn, greaterThan(100), reason: 'the marks were drawn');
      expect(inkPixels, greaterThan(1000), reason: 'the text was drawn');
    });
  }
}

SurahText _withMarks(SurahText base, List<MarginMark> marks) => SurahText(
  riwaya: base.riwaya,
  surah: base.surah,
  ayat: base.ayat,
  basmala: base.basmala,
  pageStarts: base.pageStarts,
  marginMarks: marks,
);
