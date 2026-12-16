import 'dart:async';

import 'package:flutter/material.dart' hide Stepper;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:holyquran/domain/models/quran_address.dart';
import 'package:holyquran/domain/models/reading_theme.dart';
import 'package:holyquran/l10n/app_localizations.dart';
import 'package:holyquran/ui/core/share/ayah_copy_text.dart';
import 'package:holyquran/ui/core/share/copy_sheet_view.dart';
import 'package:holyquran/ui/core/share/copy_sheet_view_model.dart';
import 'package:holyquran/ui/core/widgets/button.dart';
import 'package:holyquran/ui/core/widgets/copy_sheet.dart';
import 'package:holyquran/ui/core/widgets/sheet_route.dart';
import 'package:holyquran/ui/core/widgets/stepper.dart';
import 'package:holyquran/utils/result.dart';

import '../../../../testing/golden.dart';
import '../../../integrity/pack_integrity_suite.dart';
import 'share_test_pack.dart';

// SH-01: the sheet that copies several ayat keeps its action in reach however
// long the range is, and announces what was copied.

final _l10n = lookupAppLocalizations(const Locale('ar'));

bool _showBody = false;

class _Probe extends StatefulWidget {
  const _Probe();

  @override
  State<_Probe> createState() => _ProbeState();
}

class _ProbeState extends State<_Probe> {
  @override
  Widget build(BuildContext context) => const SizedBox(height: 48);
}

void main() {
  late PackUnderTest pack;

  setUpAll(() async {
    pack = await loadShareTestPack();
  });

  CopySheetViewModel Function() create(
    Future<Result<void>> Function(String text) copyToClipboard, {
    void Function(CopySheetViewModel model)? created,
  }) => () {
    final repository = pack.openRepository();
    final model = CopySheetViewModel(
      address: QuranAddress(repository.riwaya, 1, 1),
      copyText: AyahCopyText(repository, _l10n),
      copyToClipboard: copyToClipboard,
    );
    created?.call(model);
    return model;
  };

  Future<void> openSheet(
    WidgetTester tester,
    CopySheetViewModel Function() create,
  ) async {
    await tester.pumpWidget(
      goldenApp(
        ReadingTheme.paper,
        Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(context).push<void>(
              sheetRoute<void>(
                context,
                builder: (_) => CopySheetView(create: create),
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  // The preview is either fully visible or has a window as tall as the
  // action row and more (the sheet's rule), and then the sheet as a whole does
  // not scroll; otherwise the sheet scrolls as a whole.
  void expectPreviewReadable(WidgetTester tester) {
    final scrollables = find.descendant(
      of: find.byType(CopySheet),
      matching: find.byType(Scrollable),
    );
    final outer = tester.state<ScrollableState>(scrollables.first);
    final inner = tester.state<ScrollableState>(scrollables.last);
    final window = inner.position.viewportDimension;
    final action = tester.getRect(
      find.widgetWithText(Button, _l10n.copyAction),
    );
    final whole = inner.position.maxScrollExtent == 0;
    expect(
      whole || window >= action.height,
      isTrue,
      reason: 'preview window $window, preview scrolls inside it',
    );
    if (!whole) {
      expect(outer.position.maxScrollExtent, 0);
    }
  }

  group('a long range on a small phone', () {
    for (final scale in [1.0, 2.0]) {
      testWidgets('keeps «انسخ» in view and tappable at '
          '${(scale * 100).round()}% text scale', (tester) async {
        tester.view
          ..physicalSize = const Size(360, 640)
          ..devicePixelRatio = 1;
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearAllTestValues);
        final copied = <String>[];
        late CopySheetViewModel model;
        await openSheet(
          tester,
          create((text) async {
            copied.add(text);
            return const Ok(null);
          }, created: (created) => model = created),
        );
        model.setCount(model.maxCount);
        await tester.pumpAndSettle();
        expect(model.count, greaterThan(30));
        expect(tester.takeException(), isNull);

        final sheet = tester.widget<CopySheet>(find.byType(CopySheet));
        expect(sheet.ayat, hasLength(model.count));
        expect(find.byType(Stepper), findsOneWidget);
        final action = find.widgetWithText(Button, _l10n.copyAction);
        final rect = tester.getRect(action);
        expect(rect.bottom, lessThanOrEqualTo(640));
        expect(rect.height, greaterThanOrEqualTo(48));
        final title = find.text(_l10n.copySheetTitleRange);
        expect(tester.getRect(title).top, greaterThanOrEqualTo(0));

        expectPreviewReadable(tester);
        // The preview is the part that scrolls.
        final scrollable = tester.state<ScrollableState>(
          find
              .descendant(
                of: find.byType(CopySheet),
                matching: find.byType(Scrollable),
              )
              .last,
        );
        expect(scrollable.position.maxScrollExtent, greaterThan(0));

        await tester.tap(action);
        await tester.pumpAndSettle();
        expect(copied, hasLength(1));
        expect(find.byType(CopySheet), findsNothing);
      });
    }
  });

  group('a phone held sideways', () {
    // (size, top inset, bottom inset): the inset is the system bar the sheet
    // sits under or above.
    final screens = [
      (const Size(640, 360), 24.0, 0.0),
      (const Size(740, 360), 24.0, 0.0),
      (const Size(844, 390), 0.0, 21.0),
      (const Size(915, 412), 24.0, 0.0),
    ];
    for (final (size, top, bottom) in screens) {
      for (final scale in [1.0, 1.3, 2.0]) {
        for (final long in [false, true]) {
          testWidgets('reaches and taps «انسخ» on ${size.width.round()}×'
              '${size.height.round()} at ${(scale * 100).round()}% text, '
              '${long ? 'a long range' : 'one ayah'}', (tester) async {
            tester.view
              ..physicalSize = size
              ..devicePixelRatio = 1
              ..padding = FakeViewPadding(top: top, bottom: bottom)
              ..viewPadding = FakeViewPadding(top: top, bottom: bottom);
            tester.platformDispatcher.textScaleFactorTestValue = scale;
            addTearDown(tester.view.reset);
            addTearDown(tester.platformDispatcher.clearAllTestValues);
            final copied = <String>[];
            late CopySheetViewModel model;
            await openSheet(
              tester,
              create((text) async {
                copied.add(text);
                return const Ok(null);
              }, created: (created) => model = created),
            );
            if (long) {
              model.setCount(model.maxCount);
              await tester.pumpAndSettle();
              expect(model.count, greaterThan(30));
            }
            expect(tester.takeException(), isNull);
            expectPreviewReadable(tester);

            final action = find.widgetWithText(Button, _l10n.copyAction);
            await tester.ensureVisible(action);
            await tester.pumpAndSettle();
            final rect = tester.getRect(action);
            expect(rect.top, greaterThanOrEqualTo(0));
            expect(rect.bottom, lessThanOrEqualTo(size.height - bottom));
            expect(tester.takeException(), isNull);

            await tester.tap(action);
            await tester.pumpAndSettle();
            expect(copied, hasLength(1));
            expect(find.byType(CopySheet), findsNothing);
          });
        }
      }
    }
  });

  group('a range on a screen of any height', () {
    for (final scale in [1.0, 1.3]) {
      testWidgets('shows a readable preview or scrolls as a whole, and '
          'reaches «انسخ», at ${(scale * 100).round()}% text', (tester) async {
        for (var height = 360.0; height <= 700; height += 20) {
          tester.view
            ..physicalSize = Size(360, height)
            ..devicePixelRatio = 1;
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(tester.view.reset);
          addTearDown(tester.platformDispatcher.clearAllTestValues);
          late CopySheetViewModel model;
          final copied = <String>[];
          await openSheet(
            tester,
            create((text) async {
              copied.add(text);
              return const Ok(null);
            }, created: (created) => model = created),
          );
          model.setCount(model.maxCount);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: 'height $height');
          expectPreviewReadable(tester);

          final action = find.widgetWithText(Button, _l10n.copyAction);
          await tester.ensureVisible(action);
          await tester.pumpAndSettle();
          final rect = tester.getRect(action);
          expect(rect.top, greaterThanOrEqualTo(0), reason: 'height $height');
          expect(rect.bottom, lessThanOrEqualTo(height));
          await tester.tap(action);
          await tester.pumpAndSettle();
          expect(copied, hasLength(1), reason: 'height $height');
          expect(find.byType(CopySheet), findsNothing);
        }
      });
    }
  });

  group('a short range looks as it did before the preview scrolled', () {
    // Rects of the sheet, its title, the Stepper and «انسخ» at 360×800 and
    // 100% text, taken from the sheet when its preview was among its
    // children, a plain column in a scroll view.
    final expected = {
      1: (
        const Rect.fromLTRB(0, 314, 360, 800),
        const Rect.fromLTRB(22, 352, 338, 381),
        const Rect.fromLTRB(22, 541, 338, 597),
        const Rect.fromLTRB(22, 726, 338, 778),
      ),
      2: (
        const Rect.fromLTRB(0, 269, 360, 800),
        const Rect.fromLTRB(22, 307, 338, 336),
        const Rect.fromLTRB(22, 496, 338, 552),
        const Rect.fromLTRB(22, 726, 338, 778),
      ),
      3: (
        const Rect.fromLTRB(0, 254, 360, 800),
        const Rect.fromLTRB(22, 292, 338, 321),
        const Rect.fromLTRB(22, 481, 338, 537),
        const Rect.fromLTRB(22, 726, 338, 778),
      ),
    };
    for (final MapEntry(key: count, value: rects) in expected.entries) {
      testWidgets('$count ayat', (tester) async {
        tester.view
          ..physicalSize = const Size(360, 800)
          ..devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        late CopySheetViewModel model;
        await openSheet(
          tester,
          create((_) async => const Ok(null), created: (m) => model = m),
        );
        model.setCount(count);
        await tester.pumpAndSettle();
        final (frame, title, stepper, action) = rects;
        expect(tester.getRect(find.byType(CopySheet)), frame);
        expect(
          tester.getRect(
            find.text(
              count > 1 ? _l10n.copySheetTitleRange : _l10n.copySheetTitle,
            ),
          ),
          title,
        );
        expect(tester.getRect(find.byType(Stepper)), stepper);
        expect(
          tester.getRect(find.widgetWithText(Button, _l10n.copyAction)),
          action,
        );
        final scrollables = find.descendant(
          of: find.byType(CopySheet),
          matching: find.byType(Scrollable),
        );
        for (final element in scrollables.evaluate()) {
          final scrollable = tester.state<ScrollableState>(
            find.byElementPredicate((e) => e == element),
          );
          expect(scrollable.position.maxScrollExtent, 0);
        }
      });
    }
  });

  testWidgets('the stepper keeps its focus when the preview appears', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(360, 800)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      goldenApp(
        ReadingTheme.paper,
        StatefulBuilder(
          builder: (context, setState) => CopySheetFrame(
            scrolling: _showBody ? const Text('نص تجريبي') : null,
            footer: [
              CopySheetFrame.action(
                Button(
                  label: 'a',
                  onPressed: () => setState(() => _showBody = !_showBody),
                ),
              ),
            ],
            children: const [_Probe()],
          ),
        ),
      ),
    );
    final state = tester.state(find.byType(_Probe));
    await tester.tap(find.byType(Button));
    await tester.pump();
    expect(tester.state(find.byType(_Probe)), same(state));
    expect(find.text('نص تجريبي'), findsOneWidget);
  });

  testWidgets('announces the one ayah copied, though + was tapped while it '
      'was being copied', (tester) async {
    final announced = <String>[];
    tester.binding.defaultBinaryMessenger.setMockDecodedMessageHandler<dynamic>(
      SystemChannels.accessibility,
      (message) async {
        if (message case {
          'type': 'announce',
          'data': {'message': final text},
        }) {
          announced.add(text as String);
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger
          .setMockDecodedMessageHandler<dynamic>(
            SystemChannels.accessibility,
            null,
          ),
    );
    tester.view
      ..physicalSize = const Size(360, 800)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final release = Completer<void>();
    final copied = <String>[];
    late CopySheetViewModel model;
    await openSheet(
      tester,
      create((text) async {
        await release.future;
        copied.add(text);
        return const Ok(null);
      }, created: (created) => model = created),
    );

    await tester.tap(find.widgetWithText(Button, _l10n.copyAction));
    await tester.pump();
    expect(model.copy.running, isTrue);
    await tester.tap(
      find.bySemanticsLabel(_l10n.stepperIncrease(_l10n.copyRangeCount)),
    );
    await tester.pump();
    expect(model.count, 2);

    release.complete();
    await tester.pumpAndSettle();
    expect(copied, hasLength(1));
    expect(announced, [_l10n.copyConfirmed]);
    expect(find.byType(CopySheet), findsNothing);
  });
}
