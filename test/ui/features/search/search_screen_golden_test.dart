@Tags(['golden'])
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:holyquran/domain/models/reading_theme.dart';
import 'package:holyquran/l10n/app_localizations.dart';

import '../../../../testing/fakes/fake_search_history_repository.dart';
import '../index/index_fixture.dart';
import 'search_fixture.dart';
import 'search_harness.dart';
import 'tafsir_search_fixture.dart';

void main() {
  late Directory root;
  late IndexFixture fixture;

  setUpAll(() async {
    root = await Directory.systemTemp.createTemp('search_screen_golden_test');
    fixture = await IndexFixture.load(root);
  });
  tearDownAll(() async {
    fixture.close();
    await root.delete(recursive: true);
  });

  for (final theme in ReadingTheme.values) {
    testWidgets('the results, one with two matches and a long one, in '
        '${theme.name}', (tester) async {
      await pumpSearchApp(
        tester,
        fixture,
        theme: theme,
        search: searchFinding([
          hit(fixture, 2, 3, ranges: [(2, 3), (5, 5)]),
          hit(fixture, 2, 12),
          hit(fixture, 3, 1),
        ]),
      );
      await tester.enterText(find.byType(TextField).first, query);
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();

      await expectLater(
        find.byType(WidgetsApp),
        matchesGoldenFile('goldens/search_results_${theme.name}.png'),
      );
    });

    testWidgets('the history under the empty field in ${theme.name}', (
      tester,
    ) async {
      await pumpSearchApp(
        tester,
        fixture,
        theme: theme,
        search: searchFinding(const []),
        history: FakeSearchHistoryRepository(['one', 'two']),
      );

      await expectLater(
        find.byType(WidgetsApp),
        matchesGoldenFile('goldens/search_history_${theme.name}.png'),
      );
    });

    testWidgets('the tafsir mode with a choice of book in ${theme.name}', (
      tester,
    ) async {
      await pumpSearchApp(
        tester,
        fixture,
        theme: theme,
        search: searchFinding(const []),
        tafsirSearch: tafsirSearchFinding(fixture.index.riwaya),
        tafsirs: tafsirsWithTwo(),
      );
      await tester.tap(
        find.text(lookupAppLocalizations(const Locale('ar')).searchModeTafsir),
      );
      await tester.pumpAndSettle();

      await expectLater(
        find.byType(WidgetsApp),
        matchesGoldenFile('goldens/search_tafsir_books_${theme.name}.png'),
      );
    });

    for (final installed in [true, false]) {
      testWidgets('the tafsir mode ${installed ? 'results' : 'without a book'}'
          ' in ${theme.name}', (tester) async {
        await pumpSearchApp(
          tester,
          fixture,
          theme: theme,
          search: searchFinding(const []),
          tafsirSearch: tafsirSearchFinding(fixture.index.riwaya),
          tafsirs: tafsirsWith(installed: installed),
        );
        await tester.tap(
          find.text(
            lookupAppLocalizations(const Locale('ar')).searchModeTafsir,
          ),
        );
        await tester.pumpAndSettle();
        if (installed) {
          await tester.enterText(find.byType(TextField).first, tafsirQuery);
          await tester.testTextInput.receiveAction(TextInputAction.search);
          await tester.pumpAndSettle();
        }

        await expectLater(
          find.byType(WidgetsApp),
          matchesGoldenFile(
            'goldens/search_tafsir_${installed ? 'results' : 'empty'}_${theme.name}.png',
          ),
        );
      });
    }
  }
}
