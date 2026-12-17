import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:holyquran/domain/models/quran_address.dart';
import 'package:holyquran/ui/core/widgets/ayah_toolbar.dart';
import 'package:holyquran/ui/features/mushaf/view_models/mushaf_view_model.dart';
import 'package:holyquran/ui/features/mushaf/views/mushaf_screen.dart';

import '../../../../testing/open_files.dart';
import 'mushaf_harness.dart';

// The selected ayah of the surah reader ends with the reader being shown: when
// another screen of the tab lies over it, or another tab is shown, it is not
// there when the user comes back.
void main() {
  late Directory root;
  late MushafRig rig;

  setUpAll(() async {
    root = await Directory.systemTemp.createTemp('mushaf_selection');
    rig = await MushafRig.load(root);
  });
  tearDownAll(() async {
    rig.close();
    expectNoOpenFilesUnder(root);
    await root.delete(recursive: true);
  });

  final ayah = QuranAddress('hafs', 2, 2);
  late MushafViewModel viewModel;
  late GoRouter router;

  Future<void> pumpReader(
    WidgetTester tester, {
    Widget Function(Widget)? wrap,
  }) async {
    setReaderView(tester);
    viewModel = rig.viewModel(
      address: QuranAddress('hafs', 2, 1),
      tools: const AyahTools(play: true, copy: true, share: true),
    );
    addTearDown(viewModel.dispose);
    router = GoRouter(
      routes: [
        ShellRoute(
          builder: (context, state, child) => child,
          routes: [
            GoRoute(
              path: '/',
              builder: (context, state) => SizedBox.fromSize(
                size: const Size(readerWidth, readerHeight),
                child: MushafScreen(
                  key: ObjectKey(viewModel),
                  viewModel: viewModel,
                ),
              ),
            ),
            GoRoute(path: '/other', builder: (_, _) => const SizedBox()),
          ],
        ),
      ],
    );
    addTearDown(router.dispose);
    final app = readerRouterApp(router);
    await tester.pumpWidget(wrap == null ? app : wrap(app));
    await tester.pumpAndSettle();
    viewModel.select(ayah);
    await tester.pumpAndSettle();
    expect(viewModel.selectedAyah, ayah);
    expect(find.byType(AyahToolbar), findsOneWidget);
  }

  testWidgets('another screen of the tab over the reader ends the selection, '
      'and it is not there when Back returns', (tester) async {
    await pumpReader(tester);

    unawaited(router.push('/other'));
    await tester.pumpAndSettle();
    expect(viewModel.selectedAyah, isNull);

    router.pop();
    await tester.pumpAndSettle();
    expect(viewModel.selectedAyah, isNull);
    expect(find.byType(AyahToolbar), findsNothing);
  });

  testWidgets('another tab ends the selection, and it is not there when the '
      'tab is shown again', (tester) async {
    final shown = ValueNotifier(true);
    addTearDown(shown.dispose);
    await pumpReader(
      tester,
      wrap: (app) => ValueListenableBuilder<bool>(
        valueListenable: shown,
        builder: (_, enabled, _) => TickerMode(enabled: enabled, child: app),
      ),
    );

    shown.value = false;
    await tester.pump();
    await tester.pump();
    expect(viewModel.selectedAyah, isNull);

    shown.value = true;
    await tester.pumpAndSettle();
    expect(viewModel.selectedAyah, isNull);
    expect(find.byType(AyahToolbar), findsNothing);
  });
}
