import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:holyquran/data/models/pack_manifest_json.dart';
import 'package:holyquran/data/repositories/local_pack_repository.dart';
import 'package:holyquran/data/repositories/mushaf_page_repository.dart';
import 'package:holyquran/data/services/manifest_signature.dart';
import 'package:holyquran/data/services/pack_file_service.dart';
import 'package:holyquran/domain/models/edition_map.dart';
import 'package:holyquran/domain/models/installed_pack.dart';
import 'package:holyquran/domain/models/pack_manifest.dart';
import 'package:holyquran/domain/models/pack_text.dart';
import 'package:holyquran/domain/models/quran_address.dart';
import 'package:holyquran/domain/models/reading_theme.dart';
import 'package:holyquran/domain/models/surah_info.dart';
import 'package:holyquran/ui/core/pages/page_camera.dart';
import 'package:holyquran/ui/core/pages/page_painter.dart';
import 'package:holyquran/ui/core/shell_chrome.dart';
import 'package:holyquran/ui/features/mushaf/view_models/page_reader_view_model.dart';
import 'package:holyquran/ui/features/mushaf/views/page_reader_screen.dart';
import 'package:holyquran/utils/result.dart';
import 'package:provider/provider.dart';

import '../../../../testing/fakes/fake_pack_integrity_repository.dart';
import '../../../../testing/fakes/fake_quran_index_repository.dart';
import '../../../../testing/golden.dart';
import '../../../../testing/packs/synthetic_pages_manifest.dart';
import '../../../../testing/packs/synthetic_pages_pack.dart';

/// The pages being drawn on screen.
final pages = find.byWidgetPredicate(
  (widget) => widget is CustomPaint && widget.painter is PagePainter,
);

/// Where the page shown is placed, which the painter draws by.
PageCamera camera(WidgetTester tester) =>
    (tester.widget<CustomPaint>(pages.first).painter! as PagePainter).camera;

/// The phone of the reader boards.
const pageReaderPhone = Size(390, 844);

/// The same phone turned on its side.
const pageReaderLandscape = Size(844, 390);

/// A synthetic pages pack of 604 made-up pages, installed, with the
/// repository over it and an index that knows its made-up ayat. No page
/// data and no text is in it.
final class PagesRig {
  PagesRig._(this.pack, this.integrity, this.index);

  final SyntheticPagesPack pack;
  final FakePackIntegrityRepository integrity;
  final FakeQuranIndexRepository index;
  final _repositories = <PackMushafPageRepository>[];
  final changes = ChangeNotifier();

  static Future<PagesRig> load(Directory root) async => PagesRig._(
    await buildSyntheticPagesPack(root),
    FakePackIntegrityRepository(),
    _index(),
  );

  Future<PackMushafPageRepository> repository({
    List<PackManifest>? texts,
  }) async {
    final manifest = switch (parsePackManifest(
      await pack.manifestFile.readAsBytes(),
      pack: pack.directory.path,
    )) {
      Ok(:final value) => value,
      Failure(:final error) => throw error,
    };
    final installed = InstalledPack(
      manifest: manifest,
      directory: pack.directory.path,
      previousVersion: null,
    );
    final repository = PackMushafPageRepository(
      installed: () => [installed],
      textPacks: () => texts ?? [syntheticBoundTextManifest()],
      changes: changes,
      verifySizes: const LocalPackRepository(
        files: PackFileService(),
        signatures: SignatureNotConfigured(),
      ).verifySizes,
      files: const PackFileService(),
      integrityOf: integrity.stateOf,
      report: (id, state, version) =>
          integrity.report(id, state, version: version),
    );
    _repositories.add(repository);
    return repository;
  }

  /// A part still being opened when its test ended started in that test's
  /// fake clock and never finishes, so closing does not wait for it long.
  Future<void> close() async {
    await Future.wait([
      for (final repository in _repositories) repository.close(),
    ]).timeout(const Duration(seconds: 1), onTimeout: () => const []);
    changes.dispose();
    integrity.dispose();
  }

  // The synthetic pack's ayat run over 61 surahs of 20 ayat.
  static FakeQuranIndexRepository _index() {
    QuranAddress at(int surah) => QuranAddress('hafs', surah, 1);
    return FakeQuranIndexRepository(
      surahs: [
        for (var surah = 1; surah <= 61; surah++)
          SurahInfo(
            number: surah,
            name: PackText.fromPack('Synthetic surah $surah'),
            ayahCount: 20,
          ),
      ],
      map: EditionMap(
        edition: 'synthetic-edition',
        starts: {
          Division.juz: [at(1), at(31)],
          Division.hizb: [at(1), at(11), at(21)],
          Division.rub: [at(1)],
          Division.page: [at(1)],
        },
        sajdas: const {},
      ),
    );
  }
}

/// Waits, in real time, until [model] has drawn the page it shows and the
/// pages either side, then lets the frames that follow run. The pack's files
/// and decoding isolates answer in real time, and what waits on them runs
/// on a frame.
Future<void> loaded(WidgetTester tester, PageReaderViewModel model) async {
  bool done() =>
      model.status != PageReaderStatus.loading &&
      model.retained.every((page) => model.contentOf(page) is! PageLoading);
  for (var i = 0; i < 500 && !done(); i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump();
  }
  await tester.pumpAndSettle();
}

/// The reader on the phone, in [theme], with the system asking for reduced
/// motion or not. With a [router] the reader sits under it, as the toolbar's
/// sheets are found through it.
Widget pageReaderApp(
  PageReaderViewModel model, {
  ReadingTheme theme = ReadingTheme.paper,
  double textScale = 1,
  bool reduceMotion = false,
  Size size = pageReaderPhone,
  ShellChrome? chrome,
  GoRouter? router,
}) => goldenApp(
  theme,
  Builder(
    builder: (context) {
      Widget screen = SizedBox.fromSize(
        size: size,
        child: PageReaderScreen(key: ObjectKey(model), viewModel: model),
      );
      if (chrome != null) {
        screen = ChangeNotifierProvider.value(value: chrome, child: screen);
      }
      if (router != null) {
        screen = InheritedGoRouter(goRouter: router, child: screen);
      }
      return MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(textScale),
          disableAnimations: reduceMotion,
        ),
        child: screen,
      );
    },
  ),
);
