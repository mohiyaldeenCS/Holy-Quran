import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:holyquran/config/dependencies.dart';
import 'package:holyquran/config/providers/user_database_providers.dart';
import 'package:holyquran/data/repositories/app_settings_repository.dart';
import 'package:holyquran/data/services/user_database.dart';
import 'package:holyquran/domain/models/reading_theme.dart';
import 'package:holyquran/l10n/app_localizations.dart';
import 'package:holyquran/main.dart' as app;
import 'package:holyquran/ui/core/theme/theme_context.dart';
import 'package:holyquran/ui/core/theme/tokens.g.dart';
import 'package:holyquran/ui/core/widgets/integrity_alert.dart';
import 'package:holyquran/ui/core/widgets/splash.dart';
import 'package:holyquran/ui/core/widgets/unapproved_copy_banner.dart';
import 'package:holyquran/ui/features/home/views/home_screen.dart';
import 'package:holyquran/ui/features/onboarding/views/onboarding_screen.dart';
import 'package:holyquran/ui/features/start/view_models/app_start_view_model.dart';
import 'package:holyquran/ui/features/start/views/start_failed_screen.dart';
import 'package:provider/provider.dart';
import 'package:provider/single_child_widget.dart';

import '../../testing/application_support.dart';
import '../../testing/fakes/fake_app_settings_repository.dart';
import '../../testing/fakes/memory_task_storage.dart';

void main() {
  // The app starts the pack installer, which creates the downloader plugin.
  // Its own storage runs an isolate that outlives the test and makes the
  // engine report a callback into the Dart VM as it shuts down.
  setUpAll(memoryFileDownloader);

  testWidgets('shows the splash until the dependencies are built', (
    tester,
  ) async {
    final dependencies = Completer<List<SingleChildWidget>>();
    await tester.pumpWidget(
      app.AppStart(start: AppStartViewModel(dependencies.future)),
    );

    expect(find.byType(Splash), findsOneWidget);
    expect(find.byType(HomeScreen), findsNothing);

    dependencies.complete([
      ChangeNotifierProvider<AppSettingsRepository>.value(
        value: FakeAppSettingsRepository(),
      ),
    ]);
    await tester.pumpAndSettle();

    expect(find.byType(Splash), findsNothing);
    expect(find.byType(HomeScreen), findsOneWidget);
    final context = tester.element(find.byType(HomeScreen));
    expect(Localizations.localeOf(context), const Locale('ar'));
    expect(Directionality.of(context), TextDirection.rtl);
  });

  for (final unapproved in [true, false]) {
    testWidgets('the unapproved-copy banner shows only when told '
        '(unapprovedCopy: $unapproved)', (tester) async {
      await tester.pumpWidget(
        app.AppStart(
          start: AppStartViewModel(
            Future.value([
              ChangeNotifierProvider<AppSettingsRepository>.value(
                value: FakeAppSettingsRepository(),
              ),
            ]),
          ),
          unapprovedCopy: unapproved,
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byType(UnapprovedCopyBanner),
        unapproved ? findsOneWidget : findsNothing,
      );
    });
  }

  testWidgets('the splash is in Arabic, right to left', (tester) async {
    await tester.pumpWidget(
      app.AppStart(
        start: AppStartViewModel(Completer<List<SingleChildWidget>>().future),
      ),
    );

    final context = tester.element(find.byType(Splash));
    expect(Localizations.localeOf(context), const Locale('ar'));
    expect(Directionality.of(context), TextDirection.rtl);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a failed start is reported and leaves the splash for the '
      'failed-start alert', (tester) async {
    final dependencies = Completer<List<SingleChildWidget>>();
    await tester.pumpWidget(
      app.AppStart(start: AppStartViewModel(dependencies.future)),
    );

    dependencies.completeError(StateError('synthetic'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isStateError);
    expect(find.byType(Splash), findsNothing);
    expect(find.byType(StartFailedScreen), findsOneWidget);
    expect(find.byType(IntegrityAlert), findsOneWidget);
    final context = tester.element(find.byType(IntegrityAlert));
    expect(Directionality.of(context), TextDirection.rtl);
    expect(context.colors, same(AppColors.paper));
    final l10n = AppLocalizations.of(context);
    expect(find.text(l10n.integrityStartFailedTitle), findsOneWidget);
    expect(find.text(l10n.integrityStartFailedBody), findsOneWidget);
    final bars = tester
        .widget<AnnotatedRegion<SystemUiOverlayStyle>>(
          find.byType(AnnotatedRegion<SystemUiOverlayStyle>),
        )
        .value;
    expect(bars.statusBarIconBrightness, Brightness.dark);
    expect(bars.systemNavigationBarColor, AppColors.paper.ground);
  });

  final failingSteps = <String, AreaSetup>{
    'opening the user database file throws': (dependencies) =>
        provideUserDatabase(
          dependencies,
          locate: () async =>
              File('${Directory.systemTemp.path}/synthetic-absent.sqlite'),
          open: (_) => throw StateError('synthetic'),
        ),
    'a later start step throws': (_) async =>
        throw const FormatException('synthetic'),
  };
  for (final MapEntry(key: step, value: area) in failingSteps.entries) {
    testWidgets('the start leaves the splash when $step', (tester) async {
      await tester.pumpWidget(
        app.AppStart(
          start: AppStartViewModel(startDependencies(areas: [area])),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNotNull);
      expect(find.byType(Splash), findsNothing);
      expect(find.byType(StartFailedScreen), findsOneWidget);
    });
  }

  for (final (shownIn, saved, colors) in [
    (
      'the saved theme when the settings were read',
      const ThemePreference(theme: ReadingTheme.sepia),
      AppColors.sepia,
    ),
    (
      'the saved theme, which follows the dark system',
      const ThemePreference(followSystemDark: true),
      AppColors.night,
    ),
    (
      'paper, dark system or not, when no settings were read',
      null,
      AppColors.paper,
    ),
  ]) {
    testWidgets('a failed start is shown in $shownIn', (tester) async {
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
      await tester.pumpWidget(
        app.AppStart(
          start: AppStartViewModel(
            startDependencies(
              areas: [
                if (saved case final preference?)
                  (dependencies) async =>
                      dependencies.provideListenable<AppSettingsRepository>(
                        FakeAppSettingsRepository(themePreference: preference),
                      ),
                (_) async => throw const FormatException('synthetic'),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isFormatException);
      expect(tester.element(find.byType(IntegrityAlert)).colors, same(colors));
    });
  }

  testWidgets('an unreadable user database no longer stops the start: the '
      'app runs on the defaults in memory and leaves the file as it is', (
    tester,
  ) async {
    final support = useTemporaryApplicationSupport();
    final file = File('${support.path}/${UserDatabase.fileName}')
      ..writeAsStringSync('synthetic text that is not a database file' * 100);
    final bytes = file.readAsBytesSync();
    app.main();
    await pumpUntil(
      tester,
      () => find.byType(OnboardingScreen).evaluate().isNotEmpty,
    );
    await tester.pumpAndSettle();

    // The settings are the defaults, so the user is new and meets the setup.
    expect(find.byType(Splash), findsNothing);
    final home = tester.element(find.byType(OnboardingScreen));
    final settings = home.read<AppSettingsRepository>();
    expect(settings, isA<LocalAppSettingsRepository>());
    expect(home.colors, same(AppColors.paper));

    await settings.setTheme(ReadingTheme.night);
    await tester.pump();

    expect(
      tester.element(find.byType(OnboardingScreen)).colors,
      same(AppColors.night),
    );
    await tester.runAsync(home.read<UserDatabase>().close);
    expect(file.readAsBytesSync(), bytes);
  });

  testWidgets('main starts a fresh install on the first-run setup (LV-01)', (
    tester,
  ) async {
    useTemporaryApplicationSupport();
    app.main();
    await pumpUntil(
      tester,
      () => find.byType(OnboardingScreen).evaluate().isNotEmpty,
    );
    await tester.pumpAndSettle();

    expect(find.byType(HomeScreen), findsNothing);
    await tester.runAsync(
      tester.element(find.byType(OnboardingScreen)).read<UserDatabase>().close,
    );
  });

  testWidgets('main starts the app on the home tab once the setup is '
      'finished', (tester) async {
    final support = useTemporaryApplicationSupport();
    await finishFirstRunSetup(tester, support);
    app.main();
    await pumpUntil(
      tester,
      () => find.byType(HomeScreen).evaluate().isNotEmpty,
    );
    await tester.pumpAndSettle();

    expect(find.byType(HomeScreen), findsOneWidget);
    await tester.runAsync(
      tester.element(find.byType(HomeScreen)).read<UserDatabase>().close,
    );
  });
}
