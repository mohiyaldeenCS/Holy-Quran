import 'package:flutter/foundation.dart';

import 'package:holyquran/data/repositories/quran_index_repository.dart';
import 'package:holyquran/data/repositories/tafsir_repository.dart';
import 'package:holyquran/data/repositories/tafsir_search_repository.dart';
import 'package:holyquran/domain/models/pack_text.dart';
import 'package:holyquran/domain/models/search_hit.dart';
import 'package:holyquran/ui/features/search/view_models/tafsir_search_card.dart';
import 'package:holyquran/utils/result.dart';

/// The search of the tafsir books' passages (`TF-07`) behind the search
/// screen's tafsir mode: what was searched, the passages found with the book
/// each is from, and whether the search failed. Every installed book is
/// searched, in the installer's order; matching is the repository's, and
/// this touches no text.
final class TafsirSearchViewModel extends ChangeNotifier {
  TafsirSearchViewModel({
    required this._search,
    required this._tafsirs,
    required this._index,
  }) : _books = _bookIds(_tafsirs) {
    _tafsirs.addListener(_booksChanged);
  }

  final TafsirSearchRepository _search;
  final TafsirRepository _tafsirs;
  final QuranIndexRepository _index;

  List<String> _books;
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

  /// Searches the installed books for [text].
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
    final found = await _search.search(query, _books);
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
    final surahs = _index.surahs;
    PackText? nameOf(int surah) =>
        surah >= 1 && surah <= surahs.length ? surahs[surah - 1].name : null;
    return [
      for (final hit in hits)
        if (hit.passage case final passage?)
          TafsirSearchCard(
            ayah: hit.ayah,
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
            firstAyah: null,
            lastAyah: null,
            surahName: nameOf(whole.surah),
            bookTitle: titles[hit.book],
            text: whole.text,
            matches: hit.matches,
          ),
    ];
  }

  /// A book installed or removed makes the passages found stale.
  void _booksChanged() {
    final books = _bookIds(_tafsirs);
    if (listEquals(books, _books)) return;
    _books = books;
    _forget();
    _notify();
  }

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
