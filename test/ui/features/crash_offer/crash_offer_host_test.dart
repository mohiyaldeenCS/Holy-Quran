import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:holyquran/data/repositories/app_settings_repository.dart';
import 'package:holyquran/data/repositories/crash_record_repository.dart';
import 'package:holyquran/data/services/crash_record_store.dart';
import 'package:holyquran/data/services/mail_service.dart';
import 'package:holyquran/domain/models/reading_theme.dart';
import 'package:holyquran/l10n/app_localizations.dart';
import 'package:holyquran/routing/router.dart';
import 'package:holyquran/routing/routes/home_routes.dart';
import 'package:holyquran/routing/routes/listen_routes.dart';
import 'package:holyquran/routing/routes/more_routes.dart';
import 'package:holyquran/routing/routes/mushaf_routes.dart';
import 'package:holyquran/routing/routes/study_routes.dart';
import 'package:holyquran/ui/core/app.dart';
import 'package:holyquran/ui/core/widgets/copy_sheet.dart';
import 'package:holyquran/ui/features/crash_offer/views/crash_offer_host.dart';
import 'package:holyquran/ui/features/crash_offer/views/crash_offer_sheet.dart';
import 'package:provider/provider.dart';

import '../../../../testing/fakes/fake_app_settings_repository.dart';
import '../../../../testing/fakes/fake_mail_service.dart';

final _l10n = lookupAppLocalizations(const Locale('ar'));

void main() {
  late Directory support;
  late FakeMailService mail;

  CrashRecordRepository repository() => CrashRecordRepository(
    store: CrashRecordStore(supportDirectory: () async => support),
  );

  setUp(() async {
    support = await Directory.systemTemp.createTemp('crash_offer_host_test');
    mail = FakeMailService();
  });

  tearDown(() => support.delete(recursive: true));

  // Real files do not answer under fake time, so every step that reaches
  // them is given real time before the frames are pumped.
  Future<void> io(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pumpAndSettle();
    }
  }

  /// The repository of the start after an earlier run recorded an error.
  Future<CrashRecordRepository> crashed(WidgetTester tester) async {
    await tester.runAsync(
      () => repository().record(StateError('x'), StackTrace.fromString('#0 a')),
    );
    return repository();
  }

  Future<void> start(
    WidgetTester tester,
    CrashRecordRepository records, {
    ReadingTheme theme = ReadingTheme.paper,
    double textScale = 1,
  }) async {
    tester.view
      ..physicalSize = const Size(390, 844)
      ..devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final router = createRouter(
      features: [
        homeRoutes,
        mushafRoutes,
        listenRoutes,
        studyRoutes,
        moreRoutes,
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AppSettingsRepository>.value(
            value: FakeAppSettingsRepository(
              themePreference: ThemePreference(theme: theme),
            ),
          ),
          Provider<CrashRecordRepository>.value(value: records),
          Provider<MailService?>.value(value: mail),
        ],
        child: QuranApp(router: router),
      ),
    );
    await io(tester);
  }

  Future<List<Object>> pending(
    WidgetTester tester,
    CrashRecordRepository records,
  ) async => (await tester.runAsync(records.pending))!;

  Finder sheet() => find.byType(CrashOfferSheet);

  testWidgets('shows no sheet when nothing is pending', (tester) async {
    await start(tester, repository());

    expect(sheet(), findsNothing);
  });

  testWidgets('shows no sheet for an error of this run', (tester) async {
    final records = repository();
    await tester.runAsync(
      () => records.record(StateError('x'), StackTrace.fromString('#0 a')),
    );

    await start(tester, records);

    expect(sheet(), findsNothing);
  });

  testWidgets('shows the sheet over home once, with its words', (tester) async {
    await start(tester, await crashed(tester));

    expect(sheet(), findsOneWidget);
    expect(find.text(_l10n.crashOfferTitle), findsOneWidget);
    expect(find.text(_l10n.crashOfferBody), findsOneWidget);
    expect(find.text(_l10n.crashOfferSend), findsOneWidget);
    expect(find.text(_l10n.crashOfferDecline), findsOneWidget);
    expect(find.text(_l10n.reportMailNotOpened), findsNothing);
    expect(find.byType(CopySheetFrame), findsOneWidget);
  });

  testWidgets('send opens the mail with the subject and the message body, '
      'then deletes the records and closes the sheet', (tester) async {
    final records = await crashed(tester);
    final body = await tester.runAsync(
      () => records.messageBody(_l10n.dataSeparator),
    );
    await start(tester, records);

    await tester.tap(find.text(_l10n.crashOfferSend));
    await io(tester);

    expect(mail.composed, hasLength(1));
    expect(mail.composed.single.subject, _l10n.crashReportSubject);
    expect(mail.composed.single.body, body);
    expect(await pending(tester, records), isEmpty);
    expect(
      File('${support.path}/${CrashRecordStore.fileName}').existsSync(),
      isFalse,
    );
    expect(sheet(), findsNothing);
  });

  testWidgets('a mail app that does not open keeps the records and says so', (
    tester,
  ) async {
    final records = await crashed(tester);
    mail.fails = true;
    await start(tester, records);

    await tester.tap(find.text(_l10n.crashOfferSend));
    await io(tester);

    expect(sheet(), findsOneWidget);
    expect(find.text(_l10n.reportMailNotOpened), findsOneWidget);
    expect(await pending(tester, records), hasLength(1));

    mail.fails = false;
    await tester.tap(find.text(_l10n.crashOfferSend));
    await io(tester);

    expect(sheet(), findsNothing);
    expect(await pending(tester, records), isEmpty);
  });

  testWidgets('decline deletes the records without opening the mail', (
    tester,
  ) async {
    final records = await crashed(tester);
    await start(tester, records);

    await tester.tap(find.text(_l10n.crashOfferDecline));
    await io(tester);

    expect(mail.composed, isEmpty);
    expect(await pending(tester, records), isEmpty);
    expect(
      File('${support.path}/${CrashRecordStore.fileName}').existsSync(),
      isFalse,
    );
    expect(sheet(), findsNothing);
  });

  testWidgets('a double tap on decline closes the sheet once and leaves home '
      'on screen', (tester) async {
    final records = await crashed(tester);
    await start(tester, records);

    await tester.tap(find.text(_l10n.crashOfferDecline));
    await tester.pump();
    await tester.tap(find.text(_l10n.crashOfferDecline), warnIfMissed: false);
    await io(tester);

    expect(tester.takeException(), isNull);
    expect(sheet(), findsNothing);
    expect(find.byType(CrashOfferHost), findsOneWidget);
    expect(find.byType(QuranApp), findsOneWidget);
    expect(await pending(tester, records), isEmpty);
  });

  testWidgets('a double tap on send opens the mail once and closes the sheet '
      'once', (tester) async {
    await start(tester, await crashed(tester));

    await tester.tap(find.text(_l10n.crashOfferSend));
    await tester.pump();
    await tester.tap(find.text(_l10n.crashOfferSend), warnIfMissed: false);
    await io(tester);

    expect(tester.takeException(), isNull);
    expect(mail.composed, hasLength(1));
    expect(sheet(), findsNothing);
    expect(find.byType(CrashOfferHost), findsOneWidget);
  });

  testWidgets('decline during a send does nothing: the sheet stays and the '
      'send then deletes the records', (tester) async {
    final records = await crashed(tester);
    mail.gate = Completer<void>();
    await start(tester, records);

    await tester.tap(find.text(_l10n.crashOfferSend));
    await io(tester);
    await tester.tap(find.text(_l10n.crashOfferDecline), warnIfMissed: false);
    await io(tester);

    expect(sheet(), findsOneWidget);
    expect(mail.composed, hasLength(1));
    expect(await pending(tester, records), hasLength(1));

    mail.gate!.complete();
    await io(tester);

    expect(tester.takeException(), isNull);
    expect(sheet(), findsNothing);
    expect(find.byType(CrashOfferHost), findsOneWidget);
    expect(await pending(tester, records), isEmpty);
    expect(
      File('${support.path}/${CrashRecordStore.fileName}').existsSync(),
      isFalse,
    );
  });

  void expectHomeOnScreen(WidgetTester tester) {
    expect(tester.takeException(), isNull);
    expect(find.byType(CrashOfferHost), findsOneWidget);
    expect(find.byType(QuranApp), findsOneWidget);
  }

  group('leaving while an action runs does not close home under the sheet', () {
    final leavings = <String, Future<void> Function(WidgetTester)>{
      'the scrim': (tester) => tester.tapAt(const Offset(195, 40)),
      'Back': (tester) => tester.binding.handlePopRoute(),
    };

    for (final MapEntry(key: name, value: leave) in leavings.entries) {
      testWidgets('decline then $name', (tester) async {
        final records = await crashed(tester);
        await start(tester, records);

        await tester.tap(find.text(_l10n.crashOfferDecline));
        await tester.pump();
        await leave(tester);
        await io(tester);

        expectHomeOnScreen(tester);
        expect(sheet(), findsNothing);
        expect(await pending(tester, records), isEmpty);
      });

      testWidgets('send then $name, the sheet staying until it ends', (
        tester,
      ) async {
        final records = await crashed(tester);
        mail.gate = Completer<void>();
        await start(tester, records);

        await tester.tap(find.text(_l10n.crashOfferSend));
        await io(tester);
        await leave(tester);
        await io(tester);

        expect(sheet(), findsOneWidget);
        expect(await pending(tester, records), hasLength(1));

        mail.gate!.complete();
        await io(tester);

        expectHomeOnScreen(tester);
        expect(sheet(), findsNothing);
        expect(mail.composed, hasLength(1));
        expect(await pending(tester, records), isEmpty);
      });
    }

    testWidgets('a sheet closed by other means while a send runs is not '
        'closed again', (tester) async {
      final records = await crashed(tester);
      mail.gate = Completer<void>();
      await start(tester, records);

      await tester.tap(find.text(_l10n.crashOfferSend));
      await io(tester);
      Navigator.of(tester.element(sheet()), rootNavigator: true).pop();
      await io(tester);
      expect(sheet(), findsNothing);

      mail.gate!.complete();
      await io(tester);

      expectHomeOnScreen(tester);
    });

    testWidgets('a sheet closed by other means while a decline runs is not '
        'closed again', (tester) async {
      final records = await crashed(tester);
      await start(tester, records);
      final context = tester.element(sheet());

      await tester.tap(find.text(_l10n.crashOfferDecline));
      Navigator.of(context, rootNavigator: true).pop();
      await io(tester);

      expectHomeOnScreen(tester);
    });
  });

  testWidgets('both buttons are disabled while a send runs', (tester) async {
    final semantics = tester.ensureSemantics();
    mail.gate = Completer<void>();
    await start(tester, await crashed(tester));

    await tester.tap(find.text(_l10n.crashOfferSend));
    await io(tester);

    for (final label in [_l10n.crashOfferSend, _l10n.crashOfferDecline]) {
      expect(
        tester.getSemantics(find.bySemanticsLabel(label)),
        isSemantics(label: label, isButton: true, hasTapAction: false),
      );
    }
    mail.gate!.complete();
    await io(tester);
    semantics.dispose();
  });

  testWidgets('leaving by the scrim marks the records offered, and the next '
      'start does not offer them again', (tester) async {
    final records = await crashed(tester);
    await start(tester, records);

    await tester.tapAt(const Offset(195, 40));
    await io(tester);

    expect(sheet(), findsNothing);
    expect(mail.composed, isEmpty);
    expect(await pending(tester, records), isEmpty);
    expect(
      File('${support.path}/${CrashRecordStore.fileName}').existsSync(),
      isTrue,
    );

    await tester.pumpWidget(const SizedBox.shrink());
    await start(tester, repository());

    expect(sheet(), findsNothing);
  });

  testWidgets('leaving by Back marks the records offered', (tester) async {
    final records = await crashed(tester);
    await start(tester, records);

    await tester.binding.handlePopRoute();
    await io(tester);

    expect(sheet(), findsNothing);
    expect(await pending(tester, records), isEmpty);
  });

  testWidgets('announces the title as a heading and both actions as buttons', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await start(tester, await crashed(tester));

    expect(
      tester.getSemantics(find.text(_l10n.crashOfferTitle)),
      isSemantics(label: _l10n.crashOfferTitle, isHeader: true),
    );
    for (final label in [_l10n.crashOfferSend, _l10n.crashOfferDecline]) {
      expect(
        tester.getSemantics(find.bySemanticsLabel(label)),
        isSemantics(label: label, isButton: true, hasTapAction: true),
      );
    }
    expect(find.bySemanticsLabel(_l10n.crashOfferBody), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('announces the mail failure as a live region', (tester) async {
    final semantics = tester.ensureSemantics();
    mail.fails = true;
    await start(tester, await crashed(tester));

    await tester.tap(find.text(_l10n.crashOfferSend));
    await io(tester);

    expect(
      tester.getSemantics(find.text(_l10n.reportMailNotOpened)),
      isSemantics(label: _l10n.reportMailNotOpened, isLiveRegion: true),
    );
    semantics.dispose();
  });

  for (final theme in ReadingTheme.values) {
    testWidgets('fits at 200% text scale in ${theme.name}', (tester) async {
      mail.fails = true;
      await start(tester, await crashed(tester), theme: theme, textScale: 2);
      await tester.tap(find.text(_l10n.crashOfferSend));
      await io(tester);

      expect(tester.takeException(), isNull);
      for (final label in [_l10n.crashOfferSend, _l10n.crashOfferDecline]) {
        expect(
          tester.getSize(find.bySemanticsLabel(label)).height,
          greaterThanOrEqualTo(48),
        );
      }
    });
  }
}
