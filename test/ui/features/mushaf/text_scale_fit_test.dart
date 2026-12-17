import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/ui/features/mushaf/views/text_scale_fit.dart';

// `TextScaleFit` alone (D-297, D-299), around a child whose height is its
// number of lines times 20 times the text scale it is given: Ahem draws a line
// as tall as the font size.
void main() {
  const system = 3.0;
  const key = ValueKey('child');

  late ValueNotifier<double> room;
  late ValueNotifier<int> content;
  late ValueNotifier<bool> held;
  late ValueNotifier<double> wide;

  Future<void> open(
    WidgetTester tester, {
    required double budget,
    int lines = 3,
    bool hold = false,
    double width = 400,
    String? text,
  }) async {
    room = ValueNotifier(budget);
    content = ValueNotifier(lines);
    held = ValueNotifier(hold);
    wide = ValueNotifier(width);
    addTearDown(wide.dispose);
    addTearDown(room.dispose);
    addTearDown(content.dispose);
    addTearDown(held.dispose);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.rtl,
        child: ListenableBuilder(
          listenable: Listenable.merge([room, content, held, wide]),
          builder: (context, _) => MediaQuery(
            data: MediaQueryData(
              size: Size(wide.value, 800),
              textScaler: const TextScaler.linear(system),
            ),
            child: Align(
              alignment: Alignment.topCenter,
              child: SizedBox(
                width: wide.value,
                child: TextScaleFit(
                  maxHeight: 800,
                  budget: room.value,
                  hold: held.value,
                  child: Text(
                    text ?? List.filled(content.value, 'x').join('\n'),
                    key: key,
                    style: const TextStyle(fontSize: 20, height: 1),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  double factor(WidgetTester tester) =>
      MediaQuery.textScalerOf(tester.element(find.byKey(key))).scale(1);

  Future<double> fresh(
    WidgetTester tester, {
    required double budget,
    int lines = 3,
  }) async {
    // A tree of its own, not the same state given other inputs.
    await tester.pumpWidget(const SizedBox());
    await open(tester, budget: budget, lines: lines);
    await tester.pumpAndSettle();
    final found = factor(tester);
    await tester.pumpWidget(const SizedBox());
    return found;
  }

  testWidgets('finds the largest step that fits, off screen', (tester) async {
    await open(tester, budget: 100);
    await tester.pumpAndSettle();

    // 3 lines of 20: 60 a factor, so 1.65 is the last step under 100.
    expect(factor(tester), closeTo(1.65, 1e-9));
    expect(find.byKey(key, skipOffstage: false), findsOneWidget);
  });

  testWidgets('content that grows with the inputs unchanged ends at the '
      'factor a fresh open would choose', (tester) async {
    await open(tester, budget: 100);
    await tester.pumpAndSettle();
    final before = factor(tester);

    content.value = 5;
    await tester.pumpAndSettle();

    expect(factor(tester), lessThan(before));
    expect(
      factor(tester),
      closeTo(await fresh(tester, budget: 100, lines: 5), 1e-9),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('content that grows past what even the least scale takes ends '
      'at 1', (tester) async {
    await open(tester, budget: 100);
    await tester.pumpAndSettle();

    content.value = 9;
    await tester.pumpAndSettle();

    expect(factor(tester), 1);
  });

  for (final (name, from, to) in [
    ('grows', 100.0, 155.0),
    ('shrinks', 155.0, 100.0),
  ]) {
    testWidgets('a budget that $name after the search has narrowed once '
        'restarts it with valid bounds: the end is the fresh factor', (
      tester,
    ) async {
      await open(tester, budget: from);
      await tester.pump();

      room.value = to;
      await tester.pumpAndSettle();

      expect(factor(tester), closeTo(await fresh(tester, budget: to), 1e-9));
    });
  }

  testWidgets('held, a budget that changes alone is not searched', (
    tester,
  ) async {
    await open(tester, budget: 100);
    await tester.pumpAndSettle();
    final capped = factor(tester);

    held.value = true;
    await tester.pump();
    room.value = 155;
    await tester.pumpAndSettle();
    expect(factor(tester), capped);
    expect(find.byKey(key, skipOffstage: false), findsOneWidget);

    held.value = false;
    await tester.pumpAndSettle();
    expect(factor(tester), closeTo(await fresh(tester, budget: 155), 1e-9));
  });

  // Words of two letters of 20: a line holds as many as the width allows at the
  // factor, so the height depends on the width.
  const wraps = 'xx xx xx xx xx';

  testWidgets('held, a change of width is searched: nothing is left clipped, '
      'and it ends at the factor a fresh open at that width would choose', (
    tester,
  ) async {
    await open(tester, budget: 100, text: wraps);
    await tester.pumpAndSettle();
    final wideFactor = factor(tester);
    held.value = true;
    await tester.pumpAndSettle();

    wide.value = 200;
    await tester.pumpAndSettle();
    expect(
      tester.getRect(find.byKey(key)).height,
      lessThanOrEqualTo(tester.getRect(find.byType(TextScaleFit)).height),
    );

    await tester.pumpWidget(const SizedBox());
    await open(tester, budget: 100, text: wraps, width: 200);
    await tester.pumpAndSettle();
    final narrow = factor(tester);
    expect(narrow, isNot(closeTo(wideFactor, 1e-9)));
    await tester.pumpWidget(const SizedBox());

    await open(tester, budget: 100, text: wraps, hold: true);
    await tester.pumpAndSettle();
    wide.value = 200;
    await tester.pumpAndSettle();
    expect(factor(tester), closeTo(narrow, 1e-9));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a cap at 1.7 survives a rise of the system scale to 2: the '
      'factor in view never drops below it during the search', (tester) async {
    final scale = ValueNotifier(1.7);
    addTearDown(scale.dispose);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.rtl,
        child: ValueListenableBuilder(
          valueListenable: scale,
          builder: (context, value, _) => MediaQuery(
            data: MediaQueryData(
              size: const Size(400, 800),
              textScaler: TextScaler.linear(value),
            ),
            child: const Align(
              alignment: Alignment.topCenter,
              child: TextScaleFit(
                maxHeight: 800,
                budget: 110,
                child: Text(
                  'x\nx\nx',
                  key: key,
                  style: TextStyle(fontSize: 20, height: 1),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    // 1 + 14 * 0.05 is 1.7000000000000002, the first step off its decimal.
    expect(factor(tester), closeTo(1.7, 1e-9));

    scale.value = 2.0;
    await tester.pump();
    final seen = <double>[];
    for (var i = 0; i < 20; i++) {
      seen.add(factor(tester));
      if (!tester.binding.hasScheduledFrame) break;
      await tester.pump(const Duration(milliseconds: 16));
    }
    seen.add(factor(tester));
    expect(seen.reduce((a, b) => a < b ? a : b), greaterThanOrEqualTo(1.7));
    // 3 lines of 60 a factor: 1.8 is the last step under 110.
    expect(seen.last, closeTo(1.8, 1e-9));
  });
}
