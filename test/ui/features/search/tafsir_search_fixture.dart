import 'package:holyquran/data/repositories/tafsir_repository.dart';
import 'package:holyquran/domain/models/installed_pack.dart';
import 'package:holyquran/domain/models/pack_manifest.dart';
import 'package:holyquran/domain/models/pack_text.dart';
import 'package:holyquran/domain/models/quran_address.dart';
import 'package:holyquran/domain/models/quran_range.dart';
import 'package:holyquran/domain/models/search_hit.dart';
import 'package:holyquran/domain/models/search_match.dart';
import 'package:holyquran/domain/models/tafsir_book.dart';
import 'package:holyquran/domain/models/tafsir_passage.dart';
import 'package:holyquran/domain/models/tafsir_surah_passage.dart';
import 'package:holyquran/utils/result.dart';

import '../../../../testing/fakes/fake_tafsir_repository.dart';
import '../../../../testing/fakes/fake_tafsir_search_repository.dart';

/// The query the fake tafsir search answers.
const tafsirQuery = 'beta';

const tafsirBookId = 'synthetic-tafsir';
const secondBookId = 'synthetic-tafsir-two';

const secondBookTitle = PackText.fromPack('Second synthetic book title');

// Synthetic passages, with the query at known offsets.
const rangePassage = 'synthetic alpha beta gamma passage';
const singlePassage = 'another synthetic passage with beta inside';
const surahPassage = 'a synthetic note on the surah, beta';

const bookTitle = PackText.fromPack('Synthetic book title');

InstalledPack installedBook([String id = tafsirBookId]) => InstalledPack(
  manifest: PackManifest(
    formatVersion: 2,
    id: id,
    kind: PackKind.tafsir,
    version: 1,
    changelog: const [],
    riwaya: 'hafs',
    sources: const [],
    files: const [],
    counts: const TafsirCounts(passages: 0),
    reviews: const [],
  ),
  directory: '/synthetic/packs/$id/1',
  previousVersion: null,
);

/// A fake tafsir repository with the synthetic book installed, or with none.
FakeTafsirRepository tafsirsWith({bool installed = true}) =>
    FakeTafsirRepository(
      installed: installed ? [installedBook()] : const [],
      books: {
        tafsirBookId: const TafsirBook(
          title: bookTitle,
          author: PackText.fromPack('Synthetic author'),
          publisher: null,
          edition: null,
          editor: null,
        ),
      },
    )..positions = (packId, _) => Failure(TafsirNotInstalled(packId));

/// A fake tafsir repository with two synthetic books installed.
FakeTafsirRepository tafsirsWithTwo() => FakeTafsirRepository(
  installed: [installedBook(), installedBook(secondBookId)],
  books: {
    for (final (id, title) in [
      (tafsirBookId, bookTitle),
      (secondBookId, secondBookTitle),
    ])
      id: TafsirBook(
        title: title,
        author: const PackText.fromPack('Synthetic author'),
        publisher: null,
        edition: null,
        editor: null,
      ),
  },
)..positions = (packId, _) => Failure(TafsirNotInstalled(packId));

SearchMatch matchOf(String text, String word) {
  final start = text.indexOf(word);
  return SearchMatch(start: start, end: start + word.length);
}

/// Three hits: a passage over surah 2 ayat 1 to 3, one over the single ayah
/// 3:1, and a passage on surah 2 as a whole.
List<TafsirHit> tafsirHits(String riwaya) {
  QuranAddress at(int surah, int ayah) => QuranAddress(riwaya, surah, ayah);
  return [
    TafsirHit(
      book: tafsirBookId,
      passage: TafsirPassage(
        number: 2,
        range: QuranRange(at(2, 1), at(2, 3)),
        text: const PackText.fromPack(rangePassage),
      ),
      matches: [matchOf(rangePassage, 'beta')],
    ),
    TafsirHit(
      book: tafsirBookId,
      passage: TafsirPassage(
        number: 3,
        range: QuranRange(at(3, 1), at(3, 1)),
        text: const PackText.fromPack(singlePassage),
      ),
      matches: [matchOf(singlePassage, 'beta')],
    ),
    TafsirHit.surahLevel(
      book: tafsirBookId,
      surahPassage: TafsirSurahPassage(
        number: 1,
        surah: 2,
        text: const PackText.fromPack(surahPassage),
      ),
      riwaya: riwaya,
      matches: [matchOf(surahPassage, 'beta')],
    ),
  ];
}

FakeTafsirSearchRepository tafsirSearchFinding(String riwaya) =>
    FakeTafsirSearchRepository(hits: {tafsirQuery: tafsirHits(riwaya)});
