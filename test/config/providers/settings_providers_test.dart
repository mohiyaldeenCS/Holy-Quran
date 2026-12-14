import 'dart:io';

import 'package:drift/drift.dart'
    show ApplyInterceptor, QueryExecutor, QueryInterceptor, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:holyquran/config/dependencies.dart';
import 'package:holyquran/config/providers/settings_providers.dart';
import 'package:holyquran/config/providers/user_database_providers.dart';
import 'package:holyquran/data/repositories/app_settings_repository.dart';
import 'package:holyquran/data/repositories/download_settings_repository.dart';
import 'package:holyquran/data/repositories/in_memory_app_settings_repository.dart';
import 'package:holyquran/data/services/user_database.dart';
import 'package:holyquran/domain/models/reading_theme.dart';
import 'package:holyquran/domain/models/ui_level.dart';
import 'package:holyquran/l10n/app_localizations.dart';
import 'package:holyquran/routing/router.dart';
import 'package:holyquran/routing/routes.dart';
import 'package:holyquran/ui/core/app.dart';
import 'package:holyquran/ui/core/theme/theme_context.dart';
import 'package:holyquran/ui/core/theme/tokens.g.dart';
import 'package:holyquran/ui/core/widgets/level_switch.dart';
import 'package:holyquran/ui/features/home/views/home_screen.dart';
import 'package:holyquran/ui/features/settings/views/settings_screen.dart';
import 'package:holyquran/utils/result.dart';
import 'package:provider/provider.dart';
import 'package:sqlite3/sqlite3.dart';

import '../../../testing/application_support.dart';

final _l10n = lookupAppLocalizations(const Locale('ar'));

const _pathProvider = MethodChannel('plugins.flutter.io/path_provider');

/// Fails the first read of the settings table, as a file that is damaged for
/// the settings and for nothing else would.
final class _FailsFirstRead extends QueryInterceptor {
  bool failed = false;

  @override
  Future<List<Map<String, Object?>>> runSelect(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) {
    if (!failed && statement.contains('"settings"')) {
      failed = true;
      throw Exception('synthetic');
    }
    return super.runSelect(executor, statement, args);
  }
}

Future<Dependencies> _settingsOver(UserDatabase database) async {
  late Dependencies provided;
  await buildDependencies(
    areas: [
      (dependencies) async => dependencies.provide(database),
      settingsProviders,
      (dependencies) async => provided = dependencies,
    ],
  );
  return provided;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  group('the area', () {
    late UserDatabase db;

    setUp(() => db = UserDatabase(NativeDatabase.memory()));
    tearDown(() => db.close());

    test('settings that cannot be read give the areas after them a database '
        'in memory, and the file is closed', () async {
      final directory = await Directory.systemTemp.createTemp('settings_area');
      addTearDown(() => directory.delete(recursive: true));
      final file = File('${directory.path}/${UserDatabase.fileName}');
      final created = UserDatabase(NativeDatabase(file));
      await created.customSelect('SELECT 1').get();
      await created.close();
      sqlite3.open(file.path)
        ..execute('DROP TABLE settings')
        ..close();
      final suspect = UserDatabase(NativeDatabase(file));
      addTearDown(suspect.close);

      final provided = await _settingsOver(suspect);

      expect(
        provided.read<AppSettingsRepository>(),
        isA<InMemoryAppSettingsRepository>(),
      );
      expect(provided.read<UserDatabase>(), isNot(same(suspect)));
      await expectLater(
        suspect.customSelect('SELECT 1').get(),
        throwsStateError,
      );
    });

    test('settings that cannot be read from a file opened in the background '
        'start on the defaults', () async {
      final directory = await Directory.systemTemp.createTemp('settings_area');
      addTearDown(() => directory.delete(recursive: true));
      final file = File('${directory.path}/${UserDatabase.fileName}');
      final created = UserDatabase(NativeDatabase(file));
      await created.customSelect('SELECT 1').get();
      await created.close();
      sqlite3.open(file.path)
        ..execute('DROP TABLE settings')
        ..close();
      final suspect = UserDatabase.openFile(file);
      addTearDown(suspect.close);

      final provided = await _settingsOver(suspect);

      expect(
        provided.read<AppSettingsRepository>(),
        isA<InMemoryAppSettingsRepository>(),
      );
    });

    test(
      'never closes the database in memory it already fell back to',
      () async {
        late UserDatabase memory;
        late Dependencies provided;
        await buildDependencies(
          areas: [
            (dependencies) => provideUserDatabase(
              dependencies,
              locate: () async {
                final directory = Directory.systemTemp.createTempSync(
                  'settings',
                );
                addTearDown(() => directory.deleteSync(recursive: true));
                return File('${directory.path}/${UserDatabase.fileName}')
                  ..writeAsStringSync('synthetic, not a database' * 100);
              },
            ),
            (dependencies) async {
              memory = dependencies.read<UserDatabase>();
              await memory.customStatement('DROP TABLE settings');
            },
            settingsProviders,
            (dependencies) async => provided = dependencies,
          ],
        );
        addTearDown(memory.close);

        expect(
          provided.read<AppSettingsRepository>(),
          isA<InMemoryAppSettingsRepository>(),
        );
        expect(provided.read<UserDatabase>(), same(memory));
        await memory.customSelect('SELECT 1').get();
      },
    );

    test('provides the settings stored in the user database', () async {
      final first = (await _settingsOver(db)).read<AppSettingsRepository>();
      expect(first, isA<LocalAppSettingsRepository>());
      expect(first.themePreference, const ThemePreference());
      expect(first.level, UiLevel.initial);

      await first.setTheme(ReadingTheme.sepia);
      await first.setLevel(UiLevel.study);
      final second = (await _settingsOver(db)).read<AppSettingsRepository>();

      expect(second.themePreference.theme, ReadingTheme.sepia);
      expect(second.level, UiLevel.study);
    });

    test('starts on the defaults in memory when the settings file is '
        'unreadable, and leaves the file as it is', () async {
      final directory = await Directory.systemTemp.createTemp('settings_test');
      addTearDown(() => directory.delete(recursive: true));
      final file = File('${directory.path}/${UserDatabase.fileName}')
        ..writeAsStringSync('synthetic text that is not a database file' * 100);
      final bytes = file.readAsBytesSync();
      final unreadable = UserDatabase(NativeDatabase(file));
      addTearDown(unreadable.close);

      final settings = (await _settingsOver(unreadable))
          .read<AppSettingsRepository>();

      expect(settings, isA<InMemoryAppSettingsRepository>());
      expect(settings.themePreference, const ThemePreference());
      expect(settings.level, UiLevel.initial);

      var notified = 0;
      settings.addListener(() => notified++);
      expect(await settings.setTheme(ReadingTheme.night), isA<Ok<void>>());
      expect(settings.themePreference.theme, ReadingTheme.night);
      expect(notified, 1);
      expect(file.readAsBytesSync(), bytes);
    });

    test(
      'reads no download setting from a file whose settings failed',
      () async {
        final unreadable = UserDatabase(
          NativeDatabase.memory().interceptWith(_FailsFirstRead()),
        );
        addTearDown(unreadable.close);

        final provided = await _settingsOver(unreadable);

        expect(
          provided.read<AppSettingsRepository>(),
          isA<InMemoryAppSettingsRepository>(),
        );
        final downloads = provided.read<DownloadSettingsRepository>();
        expect(downloads, isA<InMemoryDownloadSettingsRepository>());
        expect(downloads.wifiOnly, DownloadSettingsRepository.wifiOnlyDefault);
      },
    );

    test(
      'provides the download settings stored in the user database',
      () async {
        final first = (await _settingsOver(db))
            .read<DownloadSettingsRepository>();
        expect(first, isA<LocalDownloadSettingsRepository>());

        await first.setWifiOnly(false);
        final second = (await _settingsOver(db))
            .read<DownloadSettingsRepository>();

        expect(second.wifiOnly, isFalse);
      },
    );

    test('starts on the defaults, writing nothing to disk, when application '
        'support cannot be found', () async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        _pathProvider,
        (call) async => throw PlatformException(code: 'synthetic'),
      );
      addTearDown(
        () => messenger.setMockMethodCallHandler(_pathProvider, null),
      );
      late Dependencies provided;

      await buildDependencies(
        areas: [
          userDatabaseProviders,
          settingsProviders,
          (dependencies) async => provided = dependencies,
        ],
      );
      addTearDown(provided.read<UserDatabase>().close);
      final settings = provided.read<AppSettingsRepository>();

      expect(settings.themePreference, const ThemePreference());
      expect(settings.level, UiLevel.initial);
      expect(await settings.setTheme(ReadingTheme.night), isA<Ok<void>>());
      expect(settings.themePreference.theme, ReadingTheme.night);
    });

    test('needs the user database from the area before it', () async {
      await expectLater(
        buildDependencies(areas: [settingsProviders]),
        throwsStateError,
      );
    });
  });

  group('the app built from the composition root', () {
    Future<UserDatabase> pumpApp(
      WidgetTester tester,
      String location,
      Directory support,
    ) async {
      await finishFirstRunSetup(tester, support);
      final providers = (await tester.runAsync(buildDependencies))!;
      final router = createRouter();
      addTearDown(router.dispose);
      await tester.pumpWidget(
        MultiProvider(
          providers: providers,
          child: QuranApp(router: router),
        ),
      );
      router.go(location);
      await tester.pumpAndSettle();
      final db = tester.element(find.byType(QuranApp)).read<UserDatabase>();
      addTearDown(db.close);
      return db;
    }

    Finder segment(String label) => find.descendant(
      of: find.byType(LevelSwitch),
      matching: find.text(label),
    );

    testWidgets('opens the settings screen at its route', (tester) async {
      final support = useTemporaryApplicationSupport();
      await pumpApp(tester, Routes.settings, support);

      expect(find.byType(SettingsScreen), findsOneWidget);
      expect(find.byType(HomeScreen), findsNothing);
    });

    testWidgets('keeps a chosen theme across a restart', (tester) async {
      final support = useTemporaryApplicationSupport();
      final first = await pumpApp(tester, Routes.settings, support);
      final settings = tester
          .element(find.byType(SettingsScreen))
          .read<AppSettingsRepository>();

      await tester.tap(segment(_l10n.themeNight));
      await pumpUntil(
        tester,
        () => settings.themePreference.theme == ReadingTheme.night,
      );
      await tester.pump();
      expect(
        tester.element(find.byType(SettingsScreen)).colors,
        same(AppColors.night),
      );
      await tester.runAsync(first.close);

      await tester.pumpWidget(const SizedBox());
      await pumpApp(tester, Routes.settings, support);

      expect(
        tester
            .element(find.byType(SettingsScreen))
            .read<AppSettingsRepository>(),
        isNot(same(settings)),
      );
      expect(
        tester.element(find.byType(SettingsScreen)).colors,
        same(AppColors.night),
      );
    });
  });
}
