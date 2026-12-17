import 'package:flutter/material.dart' hide Icon;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:holyquran/domain/models/reading_theme.dart';
import 'package:holyquran/l10n/app_localizations.dart';
import 'package:holyquran/ui/core/theme/tokens.g.dart';
import 'package:holyquran/ui/core/widgets/focus_ring.dart';
import 'package:holyquran/ui/core/widgets/icon.dart';
import 'package:holyquran/ui/core/widgets/icon_paths.g.dart';
import 'package:holyquran/ui/core/widgets/mode_chips.dart';

import '../../../../testing/golden.dart';

final _l10n = lookupAppLocalizations(const Locale('ar'));
const _colors = AppColors.paper;
final _options = [
  _l10n.searchModeWord,
  _l10n.searchModeRoot,
  _l10n.searchModeBare,
  _l10n.searchModeDerived,
  _l10n.searchModeTafsir,
];

Future<void> _pump(
  WidgetTester tester,
  Widget child, {
  double textScale = 1,
  double width = 360,
  bool disableAnimations = false,
  bool boldText = false,
}) async {
  tester.view
    ..physicalSize = Size(width, 800)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    goldenApp(
      ReadingTheme.paper,
      Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(textScale),
            disableAnimations: disableAnimations,
            boldText: boldText,
          ),
          child: child,
        ),
      ),
    ),
  );
}

Widget _live({int initial = 1, ValueChanged<int>? onChanged, String? label}) {
  var selected = initial;
  return StatefulBuilder(
    builder: (context, setState) => ModeChips(
      label: label ?? _l10n.searchModesLabel,
      options: _options,
      selectedIndex: selected,
      onChanged: (index) {
        onChanged?.call(index);
        setState(() => selected = index);
      },
    ),
  );
}

Finder _face(String option) => find
    .ancestor(of: find.text(option), matching: find.byType(Container))
    .first;

BoxDecoration _decoration(WidgetTester tester, String option) =>
    tester.widget<Container>(_face(option)).decoration! as BoxDecoration;

TextStyle _style(WidgetTester tester, String option) =>
    tester.widget<Text>(find.text(option)).style!;

/// Whether the focus ring of the chip labelled [option] is drawn.
bool _ringOn(WidgetTester tester, String option) =>
    tester
        .widget<CustomPaint>(
          find
              .descendant(
                of: find.ancestor(
                  of: find.text(option),
                  matching: find.byType(FocusRing),
                ),
                matching: find.byType(CustomPaint),
              )
              .first,
        )
        .foregroundPainter !=
    null;

ScrollPosition _scroll(WidgetTester tester) => tester
    .state<ScrollableState>(
      find.descendant(
        of: find.byType(ModeChips),
        matching: find.byType(Scrollable),
      ),
    )
    .position;

Future<void> _shiftTab(WidgetTester tester) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  await tester.sendKeyEvent(LogicalKeyboardKey.tab);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
}

bool _ringDrawn(WidgetTester tester) => tester
    .widgetList<CustomPaint>(
      find.descendant(
        of: find.byType(FocusRing),
        matching: find.byType(CustomPaint),
      ),
    )
    .any((paint) => paint.foregroundPainter != null);

void main() {
  tearDown(
    () => FocusManager.instance.highlightStrategy =
        FocusHighlightStrategy.automatic,
  );

  testWidgets('a 48 strip of 40 high chips, 8 apart, flush at rest', (
    tester,
  ) async {
    await _pump(tester, _live());
    final strip = tester.getRect(find.byType(ModeChips));
    expect(strip.height, AppSizes.targetMin);
    final first = tester.getRect(_face(_options[0]));
    final second = tester.getRect(_face(_options[1]));
    expect(first.height, 40);
    expect(first.top - strip.top, 4);
    // Right to left: the first chip is on the right, flush with the strip's
    // edge, as .qk-chips' padding and margin net out.
    expect(first.right, strip.right);
    expect(first.left - second.right, AppSpacing.space2);

    final position = _scroll(tester);
    position.jumpTo(position.maxScrollExtent);
    await tester.pump();
    expect(tester.getRect(_face(_options.last)).left, strip.left);
  });

  testWidgets('the chips are cut 2 px past each end, where the '
      "reference's margin puts its scroll edge", (tester) async {
    await _pump(tester, _live());
    final strip = tester.getSize(find.byType(ModeChips));
    expect(
      find.byType(ModeChips),
      paints..clipRect(rect: Rect.fromLTRB(-2, 0, strip.width + 2, 48)),
    );
    expect(find.byType(ModeChips), paintsExactlyCountTimes(#clipRect, 1));
  });

  testWidgets('an unselected chip: surface, line border, 15/500 ink', (
    tester,
  ) async {
    await _pump(tester, _live());
    final face = _decoration(tester, _options[0]);
    expect(face.color, _colors.surface);
    expect(face.border, Border.all(color: _colors.line));
    expect(face.borderRadius, BorderRadius.circular(20));
    final style = _style(tester, _options[0]);
    expect(style.fontSize, 15);
    expect(style.fontWeight, FontWeight.w500);
    expect(style.color, _colors.ink);
    expect(style.height, isNull);
    // The 1 px border, then the 16 padding.
    final rect = tester.getRect(_face(_options[0]));
    final label = tester.getRect(find.text(_options[0]));
    expect(rect.right - label.right, 1 + AppSpacing.space4);
    expect(label.left - rect.left, 1 + AppSpacing.space4);
  });

  testWidgets('the selected chip: primary-soft, 600, a 16 check before it', (
    tester,
  ) async {
    await _pump(tester, _live());
    final face = _decoration(tester, _options[1]);
    expect(face.color, _colors.primarySoft);
    final border = face.border! as Border;
    expect(border.top.style, BorderStyle.none);
    expect(border.top.width, 1);
    final style = _style(tester, _options[1]);
    expect(style.fontWeight, FontWeight.w600);
    expect(style.color, _colors.onPrimarySoft);
    final check = tester.widget<Icon>(find.byType(Icon));
    expect(check.name, IconName.check);
    expect(check.size, 16);
    expect(check.color, _colors.onPrimarySoft);
    expect(find.byType(Icon), findsOneWidget);
    final checkRect = tester.getRect(find.byType(Icon));
    final label = tester.getRect(find.text(_options[1]));
    expect(checkRect.left - label.right, 6);
  });

  testWidgets('selects by tap, across the 48 target, and by Enter and Space', (
    tester,
  ) async {
    final chosen = <int>[];
    await _pump(tester, _live(onChanged: chosen.add));
    await tester.tap(find.text(_options[2]));
    await tester.pump();
    final strip = tester.getRect(find.byType(ModeChips));
    final first = tester.getRect(_face(_options[0]));
    await tester.tapAt(Offset(first.center.dx, strip.top + 1));
    await tester.pump();
    expect(chosen, [2, 0]);
    expect(_decoration(tester, _options[0]).color, _colors.primarySoft);

    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect(chosen, [2, 0, 1, 2]);
  });

  testWidgets('a labelled radio group; each chip is one radio node', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    // Wide enough that no chip is scrolled out of view, and so hidden.
    await _pump(tester, _live(initial: 3), width: 600);
    final group = tester.getSemantics(find.byType(ModeChips));
    expect(group.label, _l10n.searchModesLabel);
    expect(group.role, SemanticsRole.radioGroup);
    for (final (index, option) in _options.indexed) {
      expect(
        tester.getSemantics(find.text(option)),
        matchesSemantics(
          label: option,
          hasCheckedState: true,
          isChecked: index == 3,
          isInMutuallyExclusiveGroup: true,
          isFocusable: true,
          hasTapAction: true,
          hasFocusAction: true,
        ),
        reason: option,
      );
    }
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    handle.dispose();
  });

  testWidgets('the group is named by the label it is given', (tester) async {
    final handle = tester.ensureSemantics();
    await _pump(tester, _live(label: _l10n.rangeSelectorTitle), width: 600);
    final group = tester.getSemantics(find.byType(ModeChips));
    expect(group.label, _l10n.rangeSelectorTitle);
    expect(group.role, SemanticsRole.radioGroup);
    handle.dispose();
  });

  testWidgets('draws the focus ring in keyboard mode only', (tester) async {
    await _pump(tester, _live());
    expect(_ringDrawn(tester), isFalse);

    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(_ringDrawn(tester), isTrue);
    expect(
      tester.widget<FocusRing>(find.byType(FocusRing).first).radius,
      BorderRadius.circular(20),
    );

    FocusManager.instance.highlightStrategy =
        FocusHighlightStrategy.alwaysTouch;
    await tester.pump();
    expect(_ringDrawn(tester), isFalse);
  });

  testWidgets('scrolls sideways instead of clipping at 200% on 360 wide', (
    tester,
  ) async {
    await _pump(tester, _live(), textScale: 2);
    expect(tester.takeException(), isNull);
    final strip = tester.getRect(find.byType(ModeChips));
    expect(strip.width, 360);
    expect(strip.height, greaterThanOrEqualTo(AppSizes.targetMin));
    // The last chip lies past the left edge until the strip is scrolled.
    expect(tester.getRect(_face(_options.last)).right, lessThan(strip.left));
    await tester.dragUntilVisible(
      find.text(_options.last),
      find.byType(ModeChips),
      const Offset(300, 0),
    );
    expect(
      tester.getRect(_face(_options.last)).left,
      greaterThanOrEqualTo(strip.left),
    );
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets('keyboard focus scrolls each chip into view, at '
        '${(scale * 100).round()}% on 360 wide', (tester) async {
      await _pump(tester, _live(), textScale: scale);
      final strip = tester.getRect(find.byType(ModeChips));
      expect(tester.getRect(_face(_options.last)).left, lessThan(strip.left));

      for (final option in _options) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pumpAndSettle();
        expect(_ringOn(tester, option), isTrue, reason: option);
        final face = tester.getRect(_face(option));
        expect(face.left, greaterThanOrEqualTo(strip.left), reason: option);
        expect(face.right, lessThanOrEqualTo(strip.right), reason: option);
      }
      for (final option in _options.reversed.skip(1)) {
        await _shiftTab(tester);
        await tester.pumpAndSettle();
        expect(_ringOn(tester, option), isTrue, reason: option);
        final face = tester.getRect(_face(option));
        expect(face.left, greaterThanOrEqualTo(strip.left), reason: option);
        expect(face.right, lessThanOrEqualTo(strip.right), reason: option);
      }
    });
  }

  testWidgets('with reduced motion the strip jumps to the focused chip', (
    tester,
  ) async {
    await _pump(tester, _live(), disableAnimations: true);
    final strip = tester.getRect(find.byType(ModeChips));
    for (var i = 0; i < _options.length; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    }
    await tester.pump();
    expect(
      tester.getRect(_face(_options.last)).left,
      greaterThanOrEqualTo(strip.left),
    );
    expect(tester.hasRunningAnimations, isFalse);
  });

  group('the selected chip is scrolled into view (AX-06, D-254)', () {
    void expectInside(WidgetTester tester, String option) {
      final strip = tester.getRect(find.byType(ModeChips));
      final face = tester.getRect(_face(option));
      expect(face.left, greaterThanOrEqualTo(strip.left), reason: option);
      expect(face.right, lessThanOrEqualTo(strip.right), reason: option);
    }

    for (final disableAnimations in [false, true]) {
      testWidgets('after the first frame, with animations '
          '${disableAnimations ? 'off' : 'on'}', (tester) async {
        await _pump(
          tester,
          _live(initial: _options.length - 1),
          textScale: 2,
          disableAnimations: disableAnimations,
        );
        await tester.pumpAndSettle();

        expectInside(tester, _options.last);
      });

      testWidgets('when the selection moves, with animations '
          '${disableAnimations ? 'off' : 'on'}', (tester) async {
        var selected = 0;
        late StateSetter rebuild;
        await _pump(
          tester,
          StatefulBuilder(
            builder: (context, setState) {
              rebuild = setState;
              return ModeChips(
                label: _l10n.searchModesLabel,
                options: _options,
                selectedIndex: selected,
                onChanged: (_) {},
              );
            },
          ),
          textScale: 2,
          disableAnimations: disableAnimations,
        );
        await tester.pumpAndSettle();
        expectInside(tester, _options.first);

        rebuild(() => selected = _options.length - 1);
        await tester.pump();
        await tester.pump();
        if (disableAnimations) {
          expect(tester.hasRunningAnimations, isFalse);
          expectInside(tester, _options.last);
        }
        await tester.pumpAndSettle();
        expectInside(tester, _options.last);
      });
    }

    testWidgets('a chip already inside leaves the strip where it is', (
      tester,
    ) async {
      await _pump(tester, _live(), textScale: 2);
      await tester.pumpAndSettle();

      expect(_scroll(tester).pixels, 0);
    });
  });

  group('fitWidth caps the text scale so the chips stand in the width '
      '(D-300)', () {
    Widget two({bool fit = true}) => ModeChips(
      label: 'نص تجريبي',
      options: const ['نص تجريبي أول', 'نص تجريبي ثان'],
      selectedIndex: 0,
      onChanged: (_) {},
      fitWidth: fit,
    );

    double extent(WidgetTester tester) => tester
        .state<ScrollableState>(find.byType(Scrollable))
        .position
        .maxScrollExtent;

    double scaleOf(WidgetTester tester) =>
        MediaQuery.textScalerOf(tester.element(find.byType(Text).first))
            .scale(1);

    testWidgets('without it the strip scrolls at 200% text', (tester) async {
      await _pump(tester, two(fit: false), textScale: 2);
      expect(extent(tester), greaterThan(0));
      expect(scaleOf(tester), 2);
    });

    for (final width in [390.0, 360.0]) {
      for (final scale in [2.0, 3.0]) {
        testWidgets('${width.toInt()} wide at x$scale: nothing scrolls, the '
            'scale is capped between 1 and the system one', (tester) async {
          await _pump(tester, two(), textScale: scale, width: width);
          expect(extent(tester), lessThanOrEqualTo(0.01));
          // The cap is the largest that fits, not a smaller one.
          expect(
            tester.getSize(find.byType(Row).first).width,
            greaterThan(width - 2),
          );
          expect(scaleOf(tester), inExclusiveRange(1, scale));
          expect(tester.takeException(), isNull);
        });
      }
    }

    for (final width in [390.0, 360.0]) {
      for (final scale in [2.0, 3.0]) {
        testWidgets('${width.toInt()} wide at x$scale with bold text: the '
            'bold words are what is measured, nothing scrolls and the '
            'labels are whole', (tester) async {
          await _pump(
            tester,
            two(),
            textScale: scale,
            width: width,
            boldText: true,
          );
          expect(extent(tester), lessThanOrEqualTo(0.01));
          for (final label in ['نص تجريبي أول', 'نص تجريبي ثان']) {
            final paragraph = tester.renderObject<RenderParagraph>(
              find.text(label),
            );
            expect(paragraph.didExceedMaxLines, isFalse);
            expect(paragraph.size.width, lessThanOrEqualTo(width));
          }
          expect(scaleOf(tester), inExclusiveRange(1, scale));
          expect(tester.takeException(), isNull);
        });
      }
    }

    testWidgets('at the least scale nothing changes', (tester) async {
      await _pump(tester, two());
      expect(extent(tester), 0);
      expect(scaleOf(tester), 1);
    });

    testWidgets('never goes below 1: where even that does not fit, the strip '
        'scrolls as before', (tester) async {
      await _pump(tester, two(), textScale: 3, width: 150);
      expect(scaleOf(tester), 1);
      expect(extent(tester), greaterThan(0));
    });
  });
}
