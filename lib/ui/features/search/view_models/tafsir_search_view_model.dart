import 'dart:async';

import 'package:flutter/foundation.dart';

import 'package:holyquran/data/repositories/quran_index_repository.dart';
import 'package:holyquran/data/repositories/tafsir_repository.dart';
import 'package:holyquran/data/repositories/tafsir_search_repository.dart';
import 'package:holyquran/domain/models/pack_text.dart';
import 'package:holyquran/domain/models/search_hit.dart';
import 'package:holyquran/ui/core/tafsir/read_tafsir_page.dart';
import 'package:holyquran/ui/core/tafsir/tafsir_page.dart';
import 'package:holyquran/ui/features/search/view_models/tafsir_search_book.dart';
import 'package:holyquran/ui/features/search/view_models/tafsir_search_card.dart';
import 'package:holyquran/utils/result.dart';

/// The search of the tafsir books' passages (`TF-07`) behind the search
/// screen's tafsir mode: what was searched, the passages found with the book
/// each is from, and whether the search failed. Every installed book is
/// searched by default, in the installer's order; matching is the repository's, and
/// this touches no text. One book can be chosen to search alone, and none
/// chosen means all.
final class TafsirSearchViewModel extends ChangeNotifier {
  TafsirSearchViewModel({
    required this._search,
    required this._tafsirs,
    required this._index,
  }) : _books = _bookIds(_tafsirs) {
    _tafsirs.addListener(_booksChanged);
    unawaited(_readTitles());
  }

  final TafsirSearchRepository _search;
  final TafsirRepository _tafsirs;
  final QuranIndexRepository _index;

  List<String> _books;
  String? _book;
  List<TafsirSearchBook> _choices = const [];
  int _titlesRead = 0;
  String _typed = '';
  String? _query;
  List<TafsirSearchCard>? _cards;
  bool _failed = false;
  int _generation = 0;
  bool _disposed = false;

  static List<String> _bookIds(TafsirRepository tafsirs) => [
    for (final pack in tafsirs.installed) pack.id,
  ];

  /// Whether any tafsir book is installed. Without one there is nothing to
  /// search.
  bool get hasTafsirs => _books.isNotEmpty;

  /// The books one can be chosen from, with the one chosen marked, in the
  /// installer's order; empty while there is no choice to make, which is
  /// with fewer than two books whose title is readable.
  List<TafsirSearchBook> get books =>
      _choices.skip(1).isEmpty ? const [] : _choices;

  /// Whether every installed book is searched.
  bool get allBooks => _book == null;

  /// The text of the field, as last reported by [edit].
  String get typed => _typed;

  /// What the last search was for; null before one, and after the field was
  /// emptied.
  String? get query => _query;

  /// Whether a search was answered.
  bool get searched => _cards != null;

  /// Whether the last search failed.
  bool get failed => _failed;

  List<TafsirSearchCard> get cards => _cards ?? const [];

  /// The places (مواضع) the query occurs in, over every passage found.
  int get occurrences =>
      cards.fold(0, (sum, card) => sum + card.matches.length);

  /// The field's text changed. Emptying it ends the search.
  void edit(String text) {
    _typed = text;
    if (text.trim().isEmpty) _forget();
    _notify();
  }

  /// Searches [book], a pack id, alone from now on, or every installed book
  /// when it is null, and repeats the search that was made.
  Future<void> chooseBook(String? book) async {
    if (book == _book || (book != null && !_books.contains(book))) return;
    _book = book;
    _choices = _marked(_choices);
    final query = _query;
    if (query == null) {
      _notify();
      return;
    }
    await submit(query);
  }

  /// Searches the chosen book, or the installed books, for [text].
  Future<void> submit(String text) async {
    _typed = text;
    final query = text.trim();
    if (query.isEmpty) {
      _forget();
      _notify();
      return;
    }
    final generation = ++_generation;
    _query = query;
    _failed = false;
    if (_books.isEmpty) {
      _cards = null;
      _notify();
      return;
    }
    final found = await _search.search(
      query,
      _book == null ? _books : [_book!],
    );
    if (generation != _generation) return;
    switch (found) {
      case Ok(:final value):
        final cards = await _cardsOf(value);
        if (generation != _generation) return;
        _cards = cards;
      case Failure():
        _cards = null;
        _failed = true;
    }
    _notify();
  }

  Future<List<TafsirSearchCard>> _cardsOf(List<TafsirHit> hits) async {
    final titles = <String, PackText?>{};
    for (final book in {for (final hit in hits) hit.book}) {
      titles[book] = switch (await _tafsirs.book(book)) {
        Ok(:final value) => value.title,
        Failure() => null,
      };
    }
    final versions = {
      for (final pack in _tafsirs.installed) pack.id: pack.version,
    };
    final surahs = _index.surahs;
    PackText? nameOf(int surah) =>
        surah >= 1 && surah <= surahs.length ? surahs[surah - 1].name : null;
    return [
      for (final hit in hits)
        if (hit.passage case final passage?)
          TafsirSearchCard(
            ayah: hit.ayah,
            bookId: hit.book,
            bookVersion: versions[hit.book] ?? 0,
            surahNumber: passage.range.start.surah,
            firstAyah: passage.range.start.ayah,
            lastAyah: passage.range.end.ayah,
            surahName: nameOf(passage.range.start.surah),
            bookTitle: titles[hit.book],
            text: passage.text,
            matches: hit.matches,
          )
        else if (hit.surahPassage case final whole?)
          TafsirSearchCard(
            ayah: hit.ayah,
            bookId: hit.book,
            bookVersion: versions[hit.book] ?? 0,
            surahNumber: whole.surah,
            firstAyah: null,
            lastAyah: null,
            surahName: nameOf(whole.surah),
            bookTitle: titles[hit.book],
            text: whole.text,
            matches: hit.matches,
          ),
    ];
  }

  /// The page of [card]'s book on its ayah, with the facts of the source
  /// badge (`TF-05`); null when the book cannot be read.
  Future<TafsirPage?> sourceOf(TafsirSearchCard card) async =>
      switch (await readTafsirPage(_tafsirs, card.bookId, card.ayah)) {
        Ok(:final value) => value,
        Failure() => null,
      };

  /// A book installed or removed makes the passages found stale.
  void _booksChanged() {
    final books = _bookIds(_tafsirs);
    if (listEquals(books, _books)) return;
    _books = books;
    if (!books.contains(_book)) _book = null;
    _forget();
    unawaited(_readTitles());
    _notify();
  }

  /// The title of each book, for the choice; a book whose pack cannot be
  /// read has none and is not offered.
  Future<void> _readTitles() async {
    final read = ++_titlesRead;
    final choices = <TafsirSearchBook>[];
    for (final id in _books) {
      final title = switch (await _tafsirs.book(id)) {
        Ok(:final value) => value.title,
        Failure() => null,
      };
      if (read != _titlesRead || _disposed) return;
      if (title != null) {
        choices.add(
          TafsirSearchBook(packId: id, title: title, chosen: id == _book),
        );
      }
    }
    _choices = choices;
    _notify();
  }

  List<TafsirSearchBook> _marked(List<TafsirSearchBook> choices) => [
    for (final choice in choices)
      TafsirSearchBook(
        packId: choice.packId,
        title: choice.title,
        chosen: choice.packId == _book,
      ),
  ];

  void _forget() {
    _generation++;
    _query = null;
    _cards = null;
    _failed = false;
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _tafsirs.removeListener(_booksChanged);
    super.dispose();
  }
}
