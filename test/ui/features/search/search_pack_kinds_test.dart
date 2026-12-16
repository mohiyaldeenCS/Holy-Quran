import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:holyquran/data/models/pack_manifest_json.dart';
import 'package:holyquran/data/repositories/quran_index_repository.dart';
import 'package:holyquran/data/repositories/search_repository.dart';
import 'package:holyquran/data/services/pack_database.dart';
import 'package:holyquran/data/services/search_index_service.dart';
import 'package:holyquran/domain/models/edition_map.dart';
import 'package:holyquran/domain/models/quran_address.dart';
import 'package:holyquran/domain/models/search_form_kinds.dart';
import 'package:holyquran/ui/features/search/view_models/search_view_model.dart';
import 'package:holyquran/utils/result.dart';

import '../../../../testing/packs/synthetic_files.dart' show syntheticArabic;
import '../../../../testing/packs/synthetic_pack.dart';
import '../../../integrity/pack_integrity_suite.dart';
import '../index/index_fixture.dart';
import 'search_fixture.dart';

// The search path, from the pack's own form kinds to a found ayah, through
// the production index, repository and view model: on a synthetic pack
// shaped like the real base pack, whose only kind is `emlaey` (D-216), and
// on the real pack given with `--dart-define=HOLYQURAN_PACK_DIR=<dir>`.

const _givenPack = String.fromEnvironment('HOLYQURAN_PACK_DIR');

T _ok<T>(Result<T> result) => switch (result) {
  Ok(:final value) => value,
  Failure(:final error) => fail('$error'),
};

Future<SearchViewModel> _viewModelOver(PackUnderTest pack) async {
  final verified = pack.verified;
  final text = pack.openRepository();
  final index = _ok(
    PackQuranIndexRepository.build(
      riwaya: text.riwaya,
      surahs: _ok(await text.surahs()),
      map: _ok<EditionMap>(await text.editionMap()),
      serving: () => true,
    ),
  );
  final viewModel = SearchViewModel(
    search: PackSearchRepository(
      pack: verified.manifest.id,
      build: SearchIndexService(verified).build,
      structure: index,
      serving: () => true,
      onFailed: (error) => fail('The index build failed: $error'),
    ),
    text: text,
    index: index,
    words: jumpWords,
  );
  addTearDown(viewModel.dispose);
  return viewModel;
}

void main() {
  test(
    'a pack whose only form kind is emlaey can be searched with «كلمة»',
    () async {
      final root = await Directory.systemTemp.createTemp('search_pack_kinds');
      addTearDown(() => root.delete(recursive: true));
      final built = await buildSyntheticPack(
        root,
        surahs: indexSurahs,
        divisions: indexDivisions,
        sajdas: const [],
        formatVersion: presentedPackFormatVersion,
        searchFormKinds: const [SearchFormKinds.emlaey],
      );
      final pack = await PackUnderTest.load(built.directory.path);
      addTearDown(pack.close);
      final viewModel = await _viewModelOver(pack);

      await viewModel.load();
      expect(viewModel.kindsFailed, isFalse);
      expect(viewModel.kinds, [SearchKinds.word]);
      expect(viewModel.canSearch, isTrue);

      // The synthetic form of word 2 of 2:3 (synthetic_search_forms.dart).
      await viewModel.submit(
        '$syntheticArabic ${SearchFormKinds.emlaey} 2:3:2',
      );
      expect(viewModel.failed, isFalse);
      expect(viewModel.ayat, 1);
      expect(viewModel.ayahAt(0), QuranAddress('hafs', 2, 3));
    },
  );

  test(
    'the real base pack given with HOLYQURAN_PACK_DIR can be searched',
    skip: _givenPack.isEmpty
        ? 'no --dart-define=HOLYQURAN_PACK_DIR=<pack-id/version> was given'
        : null,
    timeout: const Timeout(Duration(minutes: 2)),
    () async {
      final pack = await PackUnderTest.load(_givenPack);
      addTearDown(pack.close);
      final viewModel = await _viewModelOver(pack);

      await viewModel.load();
      expect(viewModel.kindsFailed, isFalse);
      expect(viewModel.kinds, contains(SearchKinds.word));
      expect(viewModel.canSearch, isTrue);

      // A form read from the pack, never typed: the search finds its ayah.
      final database = PackDatabase.open(
        '$_givenPack/$textPackFileName',
        formatVersion: pack.manifest.formatVersion,
      );
      addTearDown(database.close);
      final form = database
          .searchForms(1, riwaya: pack.manifest.riwaya!)
          .firstWhere((form) => form.kind == SearchKinds.word);
      await viewModel.submit(form.form.verbatim);
      expect(viewModel.failed, isFalse);
      expect([
        for (var i = 0; i < viewModel.cardCount; i++) viewModel.ayahAt(i),
      ], contains(form.word.ayahAddress));
    },
  );
}
