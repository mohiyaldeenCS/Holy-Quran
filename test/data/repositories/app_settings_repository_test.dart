import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:holyquran/data/repositories/app_settings_repository.dart';
import 'package:holyquran/data/repositories/in_memory_app_settings_repository.dart';
import 'package:holyquran/data/services/daos/settings_dao.dart';
import 'package:holyquran/data/services/user_database.dart';
import 'package:holyquran/domain/models/reader_mode.dart';
import 'package:holyquran/domain/models/reading_theme.dart';
import 'package:holyquran/domain/models/ui_level.dart';
import 'package:holyquran/utils/result.dart';

final class _FailingDao extends SettingsDao {
  _FailingDao(super.attachedDatabase);

  @override
  Future<void> write(
    String key,
    StoredSetting value, {
    required int updatedAt,
  }) async => throw const FormatException('synthetic failure');
}

final class _FailingReadDao extends SettingsDao {
  _FailingReadDao(super.attachedDatabase);

  @override
  Future<Map<String, StoredSetting>> readAll() async =>
      throw const FormatException('synthetic failure');
}

Future<LocalAppSettingsRepository> _repository(SettingsDao dao) =>
    LocalAppSettingsRepository.load(dao);

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late UserDatabase db;

  test('the settings kept in memory say so', () {
    expect(InMemoryAppSettingsRepository().isInMemory, isTrue);
  });

  setUp(() => db = UserDatabase(NativeDatabase.memory()));
  tearDown(() => db.close());

  test('defaults before anything is stored', () async {
    final settings = await _repository(SettingsDao(db));

    expect(settings.themePreference, const ThemePreference());
    expect(settings.level, UiLevel.simple);
    expect(settings.levelChosen, isFalse);
    expect(settings.isInMemory, isFalse);
    expect(settings.openAtLastPosition, isFalse);
    expect(settings.keepScreenAwake, isTrue);
    expect(settings.surahTextScale, 1.0);
    expect(settings.readerMode, ReaderMode.surah);
  });

  test('every setter stores its value and notifies once', () async {
    final settings = await _repository(SettingsDao(db));
    var notified = 0;
    settings.addListener(() => notified++);

    final results = [
      await settings.setTheme(ReadingTheme.sepia),
      await settings.setFollowSystemDark(true),
      await settings.setLevel(UiLevel.study),
      await settings.setLevelChosen(true),
      await settings.setOpenAtLastPosition(true),
      await settings.setKeepScreenAwake(false),
      await settings.setSurahTextScale(1.5),
      await settings.setReaderMode(ReaderMode.page),
    ];

    expect(results, everyElement(isA<Ok<void>>()));
    expect(notified, 8);
    final reloaded = await _repository(SettingsDao(db));
    for (final read in [settings, reloaded]) {
      expect(
        read.themePreference,
        const ThemePreference(
          theme: ReadingTheme.sepia,
          followSystemDark: true,
        ),
      );
      expect(read.level, UiLevel.study);
      expect(read.levelChosen, isTrue);
      expect(read.openAtLastPosition, isTrue);
      expect(read.keepScreenAwake, isFalse);
      expect(read.surahTextScale, 1.5);
      expect(read.readerMode, ReaderMode.page);
    }
  });

  test('a failed write returns a Failure and does not notify', () async {
    final settings = await _repository(_FailingDao(db));
    var notified = 0;
    settings.addListener(() => notified++);

    final result = await settings.setLevel(UiLevel.medium);

    expect(result, isA<Failure<void>>());
    expect(notified, 0);
    expect(settings.level, UiLevel.simple);
  });

  group('the reader mode of this run', () {
    test('is the stored one while none was chosen', () async {
      final settings = await _repository(SettingsDao(db));
      await settings.setReaderMode(ReaderMode.page);

      expect(settings.readerModeChoice.value, isNull);
      expect(settings.readerModeInForce, ReaderMode.page);
    });

    test('the choice wins over the stored mode, and is stored', () async {
      final settings = await _repository(SettingsDao(db));
      await settings.setReaderMode(ReaderMode.page);

      final result = await settings.chooseReaderMode(ReaderMode.surah);

      expect(result, isA<Ok<void>>());
      expect(settings.readerModeChoice.value, ReaderMode.surah);
      expect(settings.readerModeInForce, ReaderMode.surah);
      expect(settings.readerMode, ReaderMode.surah);
    });

    test('is in force before the write is done', () async {
      final settings = await _repository(SettingsDao(db));

      final pending = settings.chooseReaderMode(ReaderMode.page);

      expect(settings.readerModeInForce, ReaderMode.page);
      await pending;
    });

    test('stays in force when the write failed, and is not stored', () async {
      final settings = await _repository(_FailingDao(db));

      final result = await settings.chooseReaderMode(ReaderMode.page);

      expect(result, isA<Failure<void>>());
      expect(settings.readerModeInForce, ReaderMode.page);
      expect(settings.readerMode, ReaderMode.surah);
      final fresh = await _repository(SettingsDao(db));
      expect(fresh.readerModeInForce, ReaderMode.surah);
    });

    test('a fresh repository reads the stored mode, not the choice', () async {
      final settings = await _repository(SettingsDao(db));
      await settings.chooseReaderMode(ReaderMode.page);

      final restarted = await _repository(SettingsDao(db));

      expect(restarted.readerModeChoice.value, isNull);
      expect(restarted.readerModeInForce, ReaderMode.page);
    });

    test('listeners hear of every choice, failed or not', () async {
      final settings = await _repository(_FailingDao(db));
      final heard = <ReaderMode?>[];
      settings.readerModeChoice.addListener(
        () => heard.add(settings.readerModeChoice.value),
      );

      await settings.chooseReaderMode(ReaderMode.page);
      await settings.chooseReaderMode(ReaderMode.surah);

      expect(heard, [ReaderMode.page, ReaderMode.surah]);
    });

    test('the settings kept in memory hold it as well', () async {
      final settings = InMemoryAppSettingsRepository();
      final heard = <ReaderMode?>[];
      settings.readerModeChoice.addListener(
        () => heard.add(settings.readerModeChoice.value),
      );

      await settings.chooseReaderMode(ReaderMode.page);

      expect(settings.readerModeInForce, ReaderMode.page);
      expect(heard, [ReaderMode.page]);
    });
  });

  test('a failed read throws the error of the database', () async {
    await expectLater(
      LocalAppSettingsRepository.load(_FailingReadDao(db)),
      throwsFormatException,
    );
  });

  test('settings survive closing and reopening a file database', () async {
    final directory = await Directory.systemTemp.createTemp('settings_test');
    addTearDown(() => directory.delete(recursive: true));
    final file = File('${directory.path}/${UserDatabase.fileName}');

    final first = UserDatabase(NativeDatabase(file));
    final settings = await _repository(SettingsDao(first));
    await settings.setTheme(ReadingTheme.contrast);
    await settings.setLevel(UiLevel.medium);
    await first.close();

    final second = UserDatabase(NativeDatabase(file));
    addTearDown(second.close);
    final reopened = await _repository(SettingsDao(second));
    expect(reopened.themePreference.theme, ReadingTheme.contrast);
    expect(reopened.level, UiLevel.medium);
  });
}
