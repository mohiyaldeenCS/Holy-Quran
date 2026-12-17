import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/ui/features/mushaf/views/text_scale_fit.dart';

// When `TextScaleFit` (D-297) has nothing to search for it builds no copy and
// asks for no frame: a budget at or below zero leaves the cap at 1 at once.
// The child is as in text_scale_fit_test.dart: three lines of Ahem at 20, 60
// a factor.
void main() {
  const system = 3.0;
  const key = ValueKey('child');

  late ValueNotifier<double> room;
  final navigator = GlobalKey<NavigatorState>();

  Widget fit() => ValueListenableBuilder(
    valueListenable: room,
    builder: (context, budget, _) => Align(
      alignment: Alignment.topCenter,
      child: TextScaleFit(
        maxHeight: 800,
        budget: budget,
        child: const Text(
          'x\nx\nx',
          key: key,
          style: TextStyle(fontSize: 20, height: 1),
        ),
      ),
    ),
  );

  Future<void> open(WidgetTester tester, {required double budget}) async {
    room = ValueNotifier(budget);
    addTearDown(room.dispose);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.rtl,
        child: MediaQuery(
          data: const MediaQueryData(
            size: Size(400, 800),
            textScaler: TextScaler.linear(system),
          ),
          child: Navigator(
            key: navigator,
            onGenerateRoute: (_) => PageRouteBuilder<void>(
              pageBuilder: (_, _, _) => fit(),
              transitionDuration: Duration.zero,
            ),
          ),
        ),
      ),
    );
  }

  double factor(WidgetTester tester) =>
      MediaQuery.textScalerOf(tester.element(find.byKey(key))).scale(1);

  int copies() => find.byKey(key, skipOffstage: false).evaluate().length;

  for (final budget in [0.0, -40.0]) {
    testWidgets('a budget of ${budget.toInt()} leaves the cap at 1 at once, '
        'with no copy searched off screen', (tester) async {
      await open(tester, budget: budget);
      for (var i = 0; i < 20; i++) {
        expect(copies(), 1, reason: 'frame $i');
        expect(factor(tester), 1);
        if (!tester.binding.hasScheduledFrame) break;
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(tester.binding.hasScheduledFrame, isFalse);

      room.value = 100;
      await tester.pumpAndSettle();
      expect(factor(tester), closeTo(1.65, 1e-9));

      room.value = 0;
      await tester.pump();
      for (var i = 0; i < 20 && tester.binding.hasScheduledFrame; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        expect(copies(), 1, reason: 'frame $i');
      }
      expect(factor(tester), 1);
    });
  }
}
