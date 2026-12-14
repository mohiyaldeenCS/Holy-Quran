import 'package:holyquran/config/dependencies.dart';
import 'package:holyquran/config/providers/base_pack_guard.dart';
import 'package:holyquran/data/repositories/search_repository.dart';
import 'package:holyquran/data/repositories/tafsir_repository.dart';
import 'package:holyquran/data/repositories/tafsir_search_repository.dart';
import 'package:holyquran/data/services/search_index_service.dart';
import 'package:holyquran/domain/models/pack_failure.dart';
import 'package:holyquran/domain/models/quran_structure.dart';
import 'package:holyquran/domain/models/verified_pack.dart';

/// Provides the [SearchRepository] of the verified base pack, which fails
/// once the pack stops serving and disables the pack when its index cannot
/// be built, through the [BasePackGuard] the Quran area provides with the
/// [VerifiedPack]. Without a base pack that verified and whose text and index
/// opened, there is nothing to search.
///
/// The [TafsirSearchRepository] is provided too (`TF-07`, D-145), over the
/// books the tafsir area's [VerifiedTafsirBooks] serves, when that area
/// provided them; a book that fails to read is disabled there and reported.
/// With no tafsir installed it finds nothing and does not fail.
Future<void> searchProviders(Dependencies dependencies) async {
  if (dependencies.tryRead<QuranStructure>() == null) return;
  final books = dependencies.tryRead<VerifiedTafsirBooks>();
  if (books != null) {
    provideTafsirSearch(
      dependencies,
      installed: books.verifiedBooks,
      failed: (error) {
        if (error is PackFailure) books.disable(error);
      },
    );
  }
  final pack = dependencies.tryRead<VerifiedPack>();
  if (pack == null) return;
  final guard = dependencies.read<BasePackGuard>();
  provideSearch(
    dependencies,
    pack: pack,
    serving: guard.serving,
    failed: guard.failed,
  );
}

/// Provides the [SearchRepository] of the verified base pack [pack], over
/// the [QuranStructure] an earlier area provided. It fails while [serving]
/// is false; a failed index build is passed to [failed].
void provideSearch(
  Dependencies dependencies, {
  required VerifiedPack pack,
  required bool Function() serving,
  required void Function(Exception error) failed,
}) => dependencies.provide<SearchRepository>(
  PackSearchRepository(
    pack: pack.manifest.id,
    build: SearchIndexService(pack).build,
    structure: dependencies.read<QuranStructure>(),
    serving: serving,
    onFailed: failed,
  ),
);

/// Provides the [TafsirSearchRepository] over the tafsir books [installed]
/// lists, every surah of the [QuranStructure] an earlier area provided. A
/// book that fails to read is passed to [failed].
void provideTafsirSearch(
  Dependencies dependencies, {
  required Future<List<VerifiedPack>> Function() installed,
  required void Function(Exception error) failed,
}) => dependencies.provide<TafsirSearchRepository>(
  PackTafsirSearchRepository(
    installed: installed,
    surahCount: dependencies.read<QuranStructure>().surahCount,
    onFailed: failed,
  ),
);
