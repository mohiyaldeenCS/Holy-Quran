import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:holyquran/data/repositories/app_settings_repository.dart';
import 'package:holyquran/data/repositories/quran_text_repository.dart';
import 'package:holyquran/data/services/clipboard_service.dart';
import 'package:holyquran/data/services/share_service.dart';
import 'package:holyquran/domain/models/copy_form.dart';
import 'package:holyquran/domain/models/quran_address.dart';
import 'package:holyquran/l10n/app_localizations.dart';
import 'package:holyquran/routing/router.dart';
import 'package:holyquran/routing/routes.dart';
import 'package:holyquran/ui/core/app.dart';
import 'package:holyquran/ui/core/l10n/arabic_digits.dart';
import 'package:holyquran/ui/core/share/ayah_copy_text.dart';
import 'package:holyquran/ui/core/share/share_card_sheet.dart';
import 'package:holyquran/ui/core/share/share_card_sheet_view.dart';
import 'package:holyquran/ui/core/tab_shell.dart';
import 'package:holyquran/ui/core/widgets/button.dart';
import 'package:holyquran/ui/core/widgets/copy_sheet.dart';
import 'package:holyquran/ui/core/widgets/quran_text.dart';
import 'package:holyquran/ui/core/widgets/share_card.dart';
import 'package:holyquran/utils/result.dart';
import 'package:provider/provider.dart';

import '../../../../testing/fakes/fake_app_settings_repository.dart';
import '../../../../testing/fakes/fake_share_service.dart';
import '../../../integrity/pack_integrity_suite.dart';
import 'share_test_pack.dart';

// The two sheets reached by their routes (lib/routing/routes/share_routes.dart).

final _l10n = lookupAppLocalizations(const Locale('ar'));

final class _Clipboard implements ClipboardService {
  final copied = <String>[];

  @override
  Future<Result<void>> copyText(String text) async {
    copied.add(text);
    return const Ok(null);
  }
}

void main() {
  late PackUnderTest pack;
  late List<PackAyah> ayat;

  setUpAll(() async {
    pack = await loadShareTestPack();
    ayat = await packAyat(pack, pack.openRepository());
  });

  Future<(GoRouter, _Clipboard)> pumpApp(WidgetTester tester) async {
    final router = createRouter();
    final clipboard = _Clipboard();
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AppSettingsRepository>.value(
            value: FakeAppSettingsRepository(),
          ),
          Provider<QuranTextRepository>.value(value: pack.openRepository()),
          Provider<ClipboardService>.value(value: clipboard),
          Provider<ShareService>.value(value: FakeShareService()),
        ],
        child: QuranApp(router: router),
      ),
    );
    await tester.pumpAndSettle();
    return (router, clipboard);
  }

  testWidgets('the copy sheet copies the ayah of its address and closes', (
    tester,
  ) async {
    final (router, clipboard) = await pumpApp(tester);
    final address = ayat[5].address;
    unawaited(router.push(Routes.copySheet(address)));
    await tester.pumpAndSettle();
    expect(find.byType(CopySheet), findsOneWidget);
    final preview = tester.widget<QuranText>(find.byType(QuranText));
    expect(preview.text, ayat[5].text);
    final spans =
        (tester
                    .renderObject<RenderParagraph>(
                      find.descendant(
                        of: find.byType(QuranText),
                        matching: find.byType(RichText),
                      ),
                    )
                    .text
                as TextSpan)
            .children!;
    expect(utf8.encode((spans[1] as TextSpan).text!), ayat[5].stored);

    await tester.tap(find.widgetWithText(Button, _l10n.copyAction));
    await tester.pumpAndSettle();
    final expected = await AyahCopyText(
      pack.openRepository(),
      _l10n,
    ).compose(address, CopyForm.withSurahAndNumber);
    expect(clipboard.copied.map(utf8.encode), [
      utf8.encode((expected as Ok<String>).value),
    ]);
    expect(find.byType(CopySheet), findsNothing);
  });

  testWidgets('the copy sheet copies several ayat once the stepper is '
      'raised, announces them, and closes', (tester) async {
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
    final (router, clipboard) = await pumpApp(tester);
    final address = ayat.firstWhere((a) => a.address.surah == 2).address;
    unawaited(router.push(Routes.copySheet(address)));
    await tester.pumpAndSettle();
    expect(find.text(_l10n.copySheetTitle), findsOneWidget);
    expect(find.text(_l10n.copyRangeCount), findsOneWidget);

    final plus = find.bySemanticsLabel(
      _l10n.stepperIncrease(_l10n.copyRangeCount),
    );
    await tester.tap(plus);
    await tester.pumpAndSettle();
    await tester.tap(plus);
    await tester.pumpAndSettle();
    expect(find.text(_l10n.copySheetTitleRange), findsOneWidget);
    expect(find.text(arabicDigits(3)), findsOneWidget);
    final range = tester.widget<CopySheet>(find.byType(CopySheet));
    expect(range.ayat, hasLength(3));
    expect(range.firstAyah, address.ayah);

    final copy = find.widgetWithText(Button, _l10n.copyAction);
    await tester.ensureVisible(copy);
    await tester.pumpAndSettle();
    await tester.tap(copy);
    await tester.pumpAndSettle();
    final expected = await AyahCopyText(
      pack.openRepository(),
      _l10n,
    ).compose(address, CopyForm.withSurahAndNumber, count: 3);
    expect(clipboard.copied.map(utf8.encode), [
      utf8.encode((expected as Ok<String>).value),
    ]);
    expect(announced, [_l10n.copyConfirmedRange]);
    expect(find.byType(CopySheet), findsNothing);
  });

  testWidgets('a copied ayah is announced to the screen reader only (D-168)', (
    tester,
  ) async {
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
    final (router, _) = await pumpApp(tester);
    unawaited(router.push(Routes.copySheet(ayat[5].address)));
    await tester.pumpAndSettle();
    expect(announced, isEmpty);

    await tester.tap(find.widgetWithText(Button, _l10n.copyAction));
    await tester.pumpAndSettle();

    expect(announced, [_l10n.copyConfirmed]);
    expect(find.text(_l10n.copyConfirmed), findsNothing);
  });

  testWidgets('the share sheet shows the card of its address', (tester) async {
    final (router, _) = await pumpApp(tester);
    final ayah = shortestAndLongest(ayat, 1).first;
    unawaited(router.push(Routes.shareSheet(ayah.address)));
    await tester.pumpAndSettle();
    final card = tester.widget<ShareCard>(find.byType(ShareCard));
    expect(card.ayah, ayah.text);
    expect(card.ayahNumber, ayah.address.ayah);
  });

  testWidgets('the share sheet of a too long ayah opens the copy sheet in '
      'its place', (tester) async {
    final (router, clipboard) = await pumpApp(tester);
    final address = shortestAndLongest(ayat, 1).last.address;
    unawaited(router.push(Routes.shareSheet(address)));
    await tester.pumpAndSettle();
    expect(find.text(_l10n.shareTooLong), findsOneWidget);

    await tester.tap(find.widgetWithText(Button, _l10n.copyAction));
    await tester.pumpAndSettle();
    expect(find.byType(ShareCardSheet), findsNothing);
    expect(find.byType(CopySheet), findsOneWidget);

    // The whole ayah is previewed, so the sheet scrolls to its button.
    final copy = find.widgetWithText(Button, _l10n.copyAction);
    await tester.ensureVisible(copy);
    await tester.pumpAndSettle();
    await tester.tap(copy);
    await tester.pumpAndSettle();
    final expected = await AyahCopyText(
      pack.openRepository(),
      _l10n,
    ).compose(address, CopyForm.withSurahAndNumber);
    expect(clipboard.copied.map(utf8.encode), [
      utf8.encode((expected as Ok<String>).value),
    ]);
  });

  testWidgets('the share sheet closes when its ayah cannot be read', (
    tester,
  ) async {
    final (router, _) = await pumpApp(tester);
    final address = ayat.first.address;
    unawaited(
      router.push(
        Routes.shareSheet(QuranAddress(address.riwaya, address.surah, 999)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(ShareCardSheetView), findsNothing);
    // Only the sheet closed: the shell under it stays.
    expect(find.byType(TabShell), findsOneWidget);
  });

  testWidgets('a sheet location opened cold does not show the sheet', (
    tester,
  ) async {
    final (router, _) = await pumpApp(tester);
    router.go(Routes.copySheet(QuranAddress(ayat.first.address.riwaya, 1, 1)));
    await tester.pumpAndSettle();
    expect(find.byType(CopySheet), findsNothing);
  });
}
