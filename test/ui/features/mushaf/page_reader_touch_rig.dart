import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:holyquran/domain/models/ayah_span.dart';
import 'package:holyquran/domain/models/quran_address.dart';
import 'package:holyquran/routing/routes.dart';
import 'package:holyquran/routing/routes/sheet_page.dart';
import 'package:holyquran/ui/features/mushaf/view_models/page_reader_view_model.dart';
import 'package:holyquran/ui/features/mushaf/views/page_reader_screen.dart';
import 'package:holyquran/utils/result.dart';

import 'mushaf_harness.dart';
import 'page_reader_fakes.dart';
import 'page_reader_rig.dart';

/// The page of the fake layout, in points.
const fakePageSize = Size(382.677, 547.086);

QuranAddress ayah(int number) => QuranAddress('hafs', 1, number);

/// Two made-up ayat on a page of the fake pack: the first on one line, the
/// second on two.
const firstAyahBox = PageBox(
  left: 100000,
  right: 300000,
  top: 500000,
  bottom: 470000,
);
const secondAyahBoxes = [
  PageBox(left: 20000, right: 300000, top: 470000, bottom: 440000),
  PageBox(left: 20000, right: 150000, top: 440000, bottom: 410000),
];

/// A third, at the middle of the page, where a magnification about the middle
/// of the box leaves it.
const middleAyahBox = PageBox(
  left: 150000,
  right: 230000,
  top: 290000,
  bottom: 260000,
);

/// A repository whose pages 1 and 5 have those three ayat; the others have
/// none.
FakeMushafPageRepository fakeWithAyat() {
  final spans = Ok([
    AyahSpan(address: ayah(1), boxes: [firstAyahBox]),
    AyahSpan(address: ayah(2), boxes: secondAyahBoxes),
    AyahSpan(address: ayah(3), boxes: [middleAyahBox]),
  ]);
  return FakeMushafPageRepository()
    ..spanResults[1] = spans
    ..spanResults[5] = spans;
}

/// The reader in a router, with the ayah sheet and «اذهب إلى» as stub routes
/// that record where they were opened; [withSheet] false leaves out both.
/// [around] puts the reader in what the shell puts it in, as the tab bar
/// under it.
final class PageReaderTouch {
  PageReaderTouch(
    this.model, {
    bool withSheet = true,
    Widget Function(BuildContext context, Widget reader)? around,
  }) {
    router = GoRouter(
      routes: [
        // The reader sits in a navigator of its own, as the tab's reader
        // does, and the sheets lie over it on the root's, as bottom sheets
        // that leave it on stage: the reader stays shown while a sheet is
        // open.
        ShellRoute(
          builder: (context, state, child) =>
              around == null ? child : around(context, child),
          routes: [
            GoRoute(
              path: '/',
              builder: (context, state) =>
                  PageReaderScreen(key: ObjectKey(model), viewModel: model),
            ),
            // Another screen of the same tab, which a push puts over the
            // reader.
            GoRoute(path: '/other', builder: (_, _) => const SizedBox()),
          ],
        ),
        if (withSheet)
          for (final path in [RoutePaths.ayahSheet, RoutePaths.goToSheet])
            GoRoute(
              path: path,
              pageBuilder: (context, state) {
                opened.add(state.uri.toString());
                return SheetPage<Object?>(
                  key: state.pageKey,
                  child: const SizedBox(),
                );
              },
            ),
      ],
    );
  }

  final PageReaderViewModel model;
  late final GoRouter router;
  final opened = <String>[];

  /// Shows the reader at [size], at system text scale [textScale], and waits
  /// for its pages.
  Future<void> pump(
    WidgetTester tester,
    Size size, {
    double textScale = 1,
  }) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    addTearDown(router.dispose);
    await tester.pumpWidget(readerRouterApp(router, textScale: textScale));
    await loaded(tester, model);
  }
}

/// A router that only knows every sheet the ayah toolbar opens, for a reader
/// drawn without a screen of its own: the toolbar then has all its buttons.
GoRouter sheetRoutes() => GoRouter(
  routes: [
    GoRoute(path: '/', builder: (context, state) => const SizedBox()),
    for (final path in [
      RoutePaths.playOptionsSheet,
      RoutePaths.copySheet,
      RoutePaths.shareSheet,
      RoutePaths.ayahSheet,
    ])
      GoRoute(path: path, builder: (context, state) => const SizedBox()),
  ],
);

/// Where the point ([x], [y]) of the page's own units is on screen, with the
/// page fitted at 1x in a box taller than wide, worked out from the box alone:
/// it is the largest that fits, centred.
Offset pointOfUnits(WidgetTester tester, int x, int y) {
  final slot = tester.getRect(pages.first);
  final scale = [
    slot.width / fakePageSize.width,
    slot.height / fakePageSize.height,
  ].reduce((a, b) => a < b ? a : b);
  final left = slot.left + (slot.width - fakePageSize.width * scale) / 2;
  final top = slot.top + (slot.height - fakePageSize.height * scale) / 2;
  return Offset(
    left + x / 1000 * scale,
    top + (fakePageSize.height - y / 1000) * scale,
  );
}

/// The middle of [box] on screen at 1x.
Offset middleOf(WidgetTester tester, PageBox box) => pointOfUnits(
  tester,
  (box.left + box.right) ~/ 2,
  (box.top + box.bottom) ~/ 2,
);

/// Two fingers about [center], [from] pixels apart, brought to [to] apart.
Future<void> pinch(
  WidgetTester tester, {
  required Offset center,
  required double from,
  required double to,
}) async {
  final left = await tester.startGesture(center - Offset(from / 2, 0));
  final right = await tester.startGesture(center + Offset(from / 2, 0));
  await tester.pump();
  const steps = 10;
  for (var step = 1; step <= steps; step++) {
    final apart = from + (to - from) * step / steps;
    await left.moveTo(center - Offset(apart / 2, 0));
    await right.moveTo(center + Offset(apart / 2, 0));
    await tester.pump();
  }
  await left.up();
  await right.up();
  await tester.pump();
}

/// Drags a finger from the middle of [where] by [total] as a finger does, in
/// small steps: a recogniser takes the drag only after its slop, and what lies
/// before it is not part of the drag.
Future<void> dragInSteps(
  WidgetTester tester,
  Finder where,
  Offset total, {
  double step = 20,
}) async {
  final finger = await tester.startGesture(tester.getCenter(where));
  final count = (total.distance / step).ceil();
  for (var i = 0; i < count; i++) {
    await finger.moveBy(total / count.toDouble());
    await tester.pump();
  }
  await finger.up();
  await tester.pump();
}
