import 'dart:io';

import 'package:flutter/material.dart' hide Icon, IconButton;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:holyquran/domain/models/pack_text.dart';
import 'package:holyquran/domain/models/quran_address.dart';
import 'package:holyquran/domain/models/reading_theme.dart';
import 'package:holyquran/l10n/app_localizations.dart';
import 'package:holyquran/routing/routes.dart';
import 'package:holyquran/ui/core/l10n/arabic_digits.dart';
import 'package:holyquran/ui/core/tafsir/source_details_sheet.dart';
import 'package:holyquran/ui/core/theme/theme_context.dart';
import 'package:holyquran/ui/core/widgets/button.dart';
import 'package:holyquran/ui/core/widgets/match_highlight.dart';
import 'package:holyquran/ui/core/widgets/mode_chips.dart';
import 'package:holyquran/ui/core/widgets/radio_row.dart';
import 'package:holyquran/ui/core/widgets/search_result.dart';
import 'package:holyquran/ui/core/widgets/source_badge.dart';
import 'package:holyquran/ui/core/widgets/tafsir_search_result.dart';
import 'package:holyquran/ui/core/widgets/tafsir_text.dart';
import 'package:holyquran/ui/features/search/view_models/tafsir_search_view_model.dart';

import '../../../../testing/fakes/fake_quran_index_repository.dart';
import '../../../../testing/fakes/fake_tafsir_search_repository.dart';
import '../../../../testing/golden.dart';
import '../index/index_fixture.dart';
import 'search_harness.dart';
import 'tafsir_search_fixture.dart';

final _l10n = lookupAppLocalizations(const Locale('ar'));

void main() {
  group('the view model', () {
    late FakeQuranIndexRepository index;

    setUp(() => index = FakeQuranIndexRepository.synthetic());

    TafsirSearchViewModel open(
      FakeTafsirSearchRepository search, {
      bool installed = true,
    }) {
      final model = TafsirSearchViewModel(
        search: search,
        tafsirs: tafsirsWith(installed: installed),
        index: index,
      );
      addTearDown(model.dispose);
      return model;
    }

    test('searches the installed books and keeps each passage as stored, '
        'with its book and surah', () async {
      final search = tafsirSearchFinding(index.riwaya);
      final model = open(search);

      await model.submit(' $tafsirQuery ');

      expect(search.searches, hasLength(1));
      expect(search.searches.single.$1, tafsirQuery);
      expect(search.searches.single.$2, [tafsirBookId]);
      expect(model.searched, isTrue);
      expect(model.cards, hasLength(3));
      final first = model.cards.first;
      expect(first.text, const PackText.fromPack(rangePassage));
      expect(first.text.verbatim, rangePassage);
      expect(first.bookTitle, bookTitle);
      expect(first.bookId, tafsirBookId);
      expect(first.bookVersion, 1);
      expect(first.surahNumber, 2);
      expect(first.surahName, index.surahs[1].name);
      expect(first.firstAyah, 1);
      expect(first.lastAyah, 3);
      expect(first.ayah, QuranAddress(index.riwaya, 2, 1));
      expect(model.cards.last.surahLevel, isTrue);
      expect(model.cards.last.ayah, QuranAddress(index.riwaya, 2, 1));
      expect(model.occurrences, 3);
    });

    test('searches every installed book until one is chosen, then that one '
        'alone, and back', () async {
      final search = tafsirSearchFinding(index.riwaya);
      final model = TafsirSearchViewModel(
        search: search,
        tafsirs: tafsirsWithTwo(),
        index: index,
      );
      addTearDown(model.dispose);
      await pumpEventQueue();
      expect(model.books.map((book) => book.packId), [
        tafsirBookId,
        secondBookId,
      ]);
      expect(model.allBooks, isTrue);

      await model.submit(tafsirQuery);
      await model.chooseBook(secondBookId);
      await model.chooseBook(null);

      expect(search.searches.map((s) => s.$2), [
        [tafsirBookId, secondBookId],
        [secondBookId],
        [tafsirBookId, secondBookId],
      ]);
      expect(model.allBooks, isTrue);
    });

    test('a chosen book that is removed falls back to all', () async {
      final tafsirs = tafsirsWithTwo();
      final model = TafsirSearchViewModel(
        search: tafsirSearchFinding(index.riwaya),
        tafsirs: tafsirs,
        index: index,
      );
      addTearDown(model.dispose);
      await pumpEventQueue();
      await model.chooseBook(secondBookId);
      expect(model.allBooks, isFalse);
      expect(model.books.last.chosen, isTrue);

      tafsirs.installed = [installedBook()];
      await pumpEventQueue();

      expect(model.allBooks, isTrue);
      expect(model.books, isEmpty);
    });

    test('offers no choice of book with fewer than two', () async {
      final model = open(tafsirSearchFinding(index.riwaya));
      await pumpEventQueue();

      expect(model.books, isEmpty);
    });

    test('finds nothing without asking the repository for an empty '
        'query', () async {
      final search = tafsirSearchFinding(index.riwaya);
      final model = open(search);

      await model.submit('   ');

      expect(search.searches, isEmpty);
      expect(model.searched, isFalse);
    });

    test('has nothing to search while no book is installed', () async {
      final search = tafsirSearchFinding(index.riwaya);
      final model = open(search, installed: false);

      await model.submit(tafsirQuery);

      expect(model.hasTafsirs, isFalse);
      expect(search.searches, isEmpty);
      expect(model.searched, isFalse);
    });

    test('a failed search is a failure, with no passages', () async {
      final search = FakeTafsirSearchRepository(failure: Exception('x'));
      final model = open(search);

      await model.submit(tafsirQuery);

      expect(model.failed, isTrue);
      expect(model.searched, isFalse);
      expect(model.cards, isEmpty);
    });

    test('emptying the field ends the search', () async {
      final model = open(tafsirSearchFinding(index.riwaya));
      await model.submit(tafsirQuery);

      model.edit('');

      expect(model.searched, isFalse);
      expect(model.query, isNull);
    });

    test('a book installed or removed ends the search', () async {
      final tafsirs = tafsirsWith();
      final model = TafsirSearchViewModel(
        search: tafsirSearchFinding(index.riwaya),
        tafsirs: tafsirs,
        index: index,
      );
      addTearDown(model.dispose);
      await model.submit(tafsirQuery);
      expect(model.searched, isTrue);

      tafsirs.installed = const [];

      expect(model.hasTafsirs, isFalse);
      expect(model.searched, isFalse);
    });

    test('a book without readable facts leaves its title out', () async {
      final tafsirs = tafsirsWith()..books.clear();
      final model = TafsirSearchViewModel(
        search: tafsirSearchFinding(index.riwaya),
        tafsirs: tafsirs,
        index: index,
      );
      addTearDown(model.dispose);

      await model.submit(tafsirQuery);

      expect(model.cards, hasLength(3));
      expect(model.cards.every((card) => card.bookTitle == null), isTrue);
    });
  });

  group('the screen', () {
    late Directory root;
    late IndexFixture fixture;

    setUpAll(() async {
      root = await Directory.systemTemp.createTemp('tafsir_search_test');
      fixture = await IndexFixture.load(root);
    });
    tearDownAll(() async {
      fixture.close();
      await root.delete(recursive: true);
    });

    Future<void> search(WidgetTester tester, String text) async {
      await tester.enterText(find.byType(TextField).first, text);
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
    }

    Future<GoRouter> openTafsirMode(
      WidgetTester tester, {
      bool installed = true,
      double textScale = 1,
      FakeTafsirSearchRepository? tafsirSearch,
    }) async {
      final router = await pumpSearchApp(
        tester,
        fixture,
        search: searchFinding(const []),
        tafsirSearch: tafsirSearch ?? tafsirSearchFinding(fixture.index.riwaya),
        tafsirs: tafsirsWith(installed: installed),
        textScale: textScale,
      );
      await tester.tap(find.text(_l10n.searchModeTafsir));
      await tester.pumpAndSettle();
      return router;
    }

    testWidgets('offers the tafsir mode only where tafsir search is '
        'provided', (tester) async {
      await pumpSearchApp(tester, fixture, search: searchFinding(const []));
      expect(find.text(_l10n.searchModeTafsir), findsNothing);

      await pumpSearchApp(
        tester,
        fixture,
        search: searchFinding(const []),
        tafsirSearch: tafsirSearchFinding(fixture.index.riwaya),
        tafsirs: tafsirsWith(),
      );
      final chips = tester.widgetList<ModeChips>(find.byType(ModeChips)).first;
      expect(chips.options, [
        _l10n.searchModeWord,
        _l10n.searchModeBare,
        _l10n.searchModeTafsir,
      ]);
    });

    testWidgets('the field asks for the tafsirs in the tafsir mode, and for '
        'the Quran otherwise', (tester) async {
      await openTafsirMode(tester);
      expect(find.text(_l10n.searchFieldHintTafsir), findsOneWidget);
      expect(find.text(_l10n.searchFieldHint), findsNothing);

      await tester.tap(find.text(_l10n.searchModeWord));
      await tester.pumpAndSettle();

      expect(find.text(_l10n.searchFieldHint), findsOneWidget);
      expect(find.text(_l10n.searchFieldHintTafsir), findsNothing);
    });

    testWidgets('the all-books row label is drawn in the theme ink', (
      tester,
    ) async {
      await pumpSearchApp(
        tester,
        fixture,
        search: searchFinding(const []),
        tafsirSearch: tafsirSearchFinding(fixture.index.riwaya),
        tafsirs: tafsirsWithTwo(),
      );
      await tester.tap(find.text(_l10n.searchModeTafsir));
      await tester.pumpAndSettle();

      final label = find.descendant(
        of: find.byType(RadioRow).first,
        matching: find.text(_l10n.searchModeTafsir),
      );
      expect(
        tester.widget<Text>(label).style?.color,
        tester.element(label).colors.ink,
      );
    });

    testWidgets('a book can be chosen to search alone', (tester) async {
      final repository = tafsirSearchFinding(fixture.index.riwaya);
      await pumpSearchApp(
        tester,
        fixture,
        search: searchFinding(const []),
        tafsirSearch: repository,
        tafsirs: tafsirsWithTwo(),
      );
      await tester.tap(find.text(_l10n.searchModeTafsir));
      await tester.pumpAndSettle();
      expect(find.byType(RadioRow), findsNWidgets(3));

      await tester.tap(find.byKey(const ValueKey(secondBookId)));
      await tester.pumpAndSettle();
      await search(tester, tafsirQuery);

      expect(repository.searches.last.$2, [secondBookId]);
    });

    testWidgets('a passage sits on the Quran result\'s card frame', (
      tester,
    ) async {
      await openTafsirMode(tester);
      await search(tester, tafsirQuery);

      final card = tester.widget<Container>(
        find
            .descendant(
              of: find.byType(TafsirSearchResult).first,
              matching: find.byType(Container),
            )
            .first,
      );
      final decoration = card.decoration! as BoxDecoration;
      final padding = card.padding! as EdgeInsets;
      expect(decoration.borderRadius, SearchResult.radius);
      expect(padding.bottom, SearchResult.bottomInset);
    });

    testWidgets('no choice of book is shown with one book', (tester) async {
      await openTafsirMode(tester);

      expect(find.byType(RadioRow), findsNothing);
    });

    testWidgets('shows the passages whole with their book and the count, '
        'and no scope', (tester) async {
      await openTafsirMode(tester);
      expect(find.text(_l10n.searchScopeAll), findsNothing);

      await search(tester, tafsirQuery);

      expect(find.byType(TafsirSearchResult), findsNWidgets(3));
      expect(find.byType(SearchResult), findsNothing);
      for (final passage in [rangePassage, singlePassage, surahPassage]) {
        final text = find.byWidgetPredicate(
          (widget) =>
              widget is TafsirText &&
              widget.text == PackText.fromPack(passage) &&
              widget.matches.isNotEmpty,
        );
        expect(text, findsOneWidget);
      }
      expect(find.byType(MatchHighlight), findsNWidgets(3));
      expect(find.byType(SourceBadge), findsNWidgets(3));
      expect(
        find.textContaining(
          '${bookTitle.verbatim}${_l10n.dataSeparator}'
          '${_l10n.sourceVersion(arabicDigits(1))}',
        ),
        findsNWidgets(3),
      );
      expect(find.byType(Button), findsNothing);
      expect(find.byType(SearchResultLink), findsNWidgets(3));
      expect(find.text(_l10n.tafsirAboutSurah), findsOneWidget);
      expect(
        find.text(_l10n.tafsirRange(arabicDigits(1), arabicDigits(3))),
        findsOneWidget,
      );
      expect(find.text(_l10n.searchPlaces(3, arabicDigits(3))), findsOneWidget);
    });

    testWidgets('says that nothing was found, and when the search failed', (
      tester,
    ) async {
      await openTafsirMode(tester);
      await search(tester, 'gamma');
      expect(find.text(_l10n.noSearchResults), findsOneWidget);
      expect(find.byType(TafsirSearchResult), findsNothing);

      await openTafsirMode(
        tester,
        tafsirSearch: FakeTafsirSearchRepository(failure: Exception('x')),
      );
      await search(tester, tafsirQuery);
      expect(find.text(_l10n.noSearchResults), findsOneWidget);
    });

    testWidgets('with no tafsir downloaded says so and leads to the '
        'resources', (tester) async {
      final router = await openTafsirMode(tester, installed: false);

      expect(find.text(_l10n.noTafsirsYet), findsOneWidget);
      await tester.tap(
        find.byWidgetPredicate(
          (widget) =>
              widget is Button && widget.label == _l10n.resourceManagerTitle,
        ),
      );
      await tester.pumpAndSettle();

      expect(router.state.uri.path, Routes.resources);
    });

    testWidgets('leaving the mode shows the Quran search again', (
      tester,
    ) async {
      await openTafsirMode(tester);
      await tester.tap(find.text(_l10n.searchModeWord));
      await tester.pumpAndSettle();

      expect(find.text(_l10n.searchScopeAll), findsOneWidget);
      expect(find.byType(TafsirSearchResult), findsNothing);
    });

    testWidgets('its buttons lead to the ayah, its tafsir and its '
        'context', (tester) async {
      final router = await openTafsirMode(tester);
      await search(tester, tafsirQuery);
      final first = QuranAddress(fixture.index.riwaya, 2, 1);

      await tester.tap(find.bySemanticsLabel(_l10n.tafsirReaderTitle).first);
      await tester.pumpAndSettle();

      expect(router.state.uri.path, Routes.studyTafsir(first));
    });

    testWidgets('a card whose surah has no name gives the numbers, as the '
        'bookmarks card does', (tester) async {
      Future<void> pumpCard(int? first) => tester.pumpWidget(
        goldenApp(
          ReadingTheme.paper,
          TafsirSearchResult(
            passage: const PackText.fromPack(singlePassage),
            surahNumber: 3,
            firstAyah: first,
            lastAyah: first,
            surahName: null,
            bookTitle: null,
            bookVersion: 1,
            matches: const [],
            onContext: () {},
            onOpen: () {},
            onSource: () {},
            onReader: () {},
          ),
        ),
      );

      await pumpCard(4);
      expect(
        find.text(
          _l10n.surahTitleAyahReference(arabicDigits(3), arabicDigits(4)),
        ),
        findsOneWidget,
      );
      expect(find.byType(SourceBadge), findsNothing);

      await pumpCard(null);
      expect(find.text(_l10n.surahTitle(arabicDigits(3))), findsOneWidget);
    });

    testWidgets('the door is the card\'s own link, 14 at weight 600 in '
        'primary, with a 48 hit area', (tester) async {
      await openTafsirMode(tester);
      await search(tester, tafsirQuery);

      final link = find.byType(SearchResultLink).first;
      final text = tester.widget<Text>(
        find.descendant(of: link, matching: find.text(_l10n.tafsirReaderTitle)),
      );
      expect(text.style!.fontSize, 14);
      expect(text.style!.fontWeight, FontWeight.w600);
      expect(tester.getSize(link).height, 48);
    });

    testWidgets('the source badge of a passage opens no sheet when its book '
        'cannot be read', (tester) async {
      await openTafsirMode(tester);
      await search(tester, tafsirQuery);

      await tester.tap(find.byType(SourceBadge).first);
      await tester.pumpAndSettle();

      expect(find.byType(SourceDetailsSheet), findsNothing);
    });

    testWidgets('meets the tap target and label guidelines at 200% text', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await openTafsirMode(tester, textScale: 2);
      await search(tester, tafsirQuery);

      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      expect(tester.takeException(), isNull);
      handle.dispose();
    });
  });
}
