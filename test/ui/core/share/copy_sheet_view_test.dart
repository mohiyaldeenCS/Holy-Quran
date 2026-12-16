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

  testWidgets('a short range looks as it does without the scrolling', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(360, 800)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    late CopySheetViewModel model;
    await openSheet(
      tester,
      create((_) async => const Ok(null), created: (m) => model = m),
    );
    model.setCount(2);
    await tester.pumpAndSettle();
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
