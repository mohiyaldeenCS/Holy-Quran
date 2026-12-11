import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:holyquran/config/dependencies.dart';
import 'package:holyquran/config/providers/quran_providers.dart';
import 'package:holyquran/data/repositories/app_settings_repository.dart';
import 'package:holyquran/data/repositories/pack_font_repository.dart';
import 'package:holyquran/data/repositories/pack_quran_text_repository.dart';
import 'package:holyquran/data/repositories/quran_text_repository.dart';
import 'package:holyquran/data/services/base_pack_service.dart';
import 'package:holyquran/data/services/manifest_signature.dart';
import 'package:holyquran/domain/models/pack_failure.dart';
import 'package:holyquran/domain/models/pack_font_state.dart';
import 'package:holyquran/domain/models/pack_text.dart';
import 'package:holyquran/domain/models/quran_address.dart';
import 'package:holyquran/l10n/app_localizations.dart';
import 'package:holyquran/routing/router.dart';
import 'package:holyquran/routing/routes.dart';
import 'package:holyquran/routing/routes/home_routes.dart';
import 'package:holyquran/routing/routes/index_routes.dart';
import 'package:holyquran/routing/routes/listen_routes.dart';
import 'package:holyquran/routing/routes/more_routes.dart';
import 'package:holyquran/routing/routes/mushaf_routes.dart';
import 'package:holyquran/routing/routes/search_routes.dart';
import 'package:holyquran/routing/routes/study_routes.dart';
import 'package:holyquran/routing/routes/tafsir_routes.dart';
import 'package:holyquran/ui/core/app.dart';
import 'package:holyquran/ui/core/theme/tokens.g.dart';
import 'package:holyquran/ui/core/widgets/integrity_alert.dart';
import 'package:holyquran/ui/core/widgets/quran_font.dart';
import 'package:holyquran/ui/core/widgets/quran_text.dart';
import 'package:holyquran/ui/features/mushaf/views/mushaf_screen.dart';
import 'package:holyquran/utils/result.dart';
import 'package:provider/provider.dart';
import 'package:provider/single_child_widget.dart';

import '../../../testing/fakes/fake_app_settings_repository.dart';
import '../../../testing/packs/raw_pack.dart'
    show aspectPackFormatVersion, packFormatVersion, presentedPackFormatVersion;
import '../../../testing/packs/synthetic_pack.dart';
import '../../../testing/packs/synthetic_pack_font.dart';

// D-206: the app draws a format 3 pack's text in the font the pack carries,
// registered under the manifest's family, and nothing before that font is
// registered; a format 1 or 2 pack keeps the app's font.
const _id = 'synthetic-text';
const _pack = (id: _id, version: 1);
final _l10n = lookupAppLocalizations(const Locale('ar'));

/// Serves the files of [directory] as the bundled pack synthetic-text/1.
final class _DirectoryBundle extends CachingAssetBundle {
  _DirectoryBundle(this.directory);

  final Directory directory;

  @override
  Future<ByteData> load(String key) async {
    const prefix = 'assets/packs/$_id/1/';
    final file = File('${directory.path}/${key.substring(prefix.length)}');
    if (!key.startsWith(prefix) || !file.existsSync()) {
      throw FlutterError('Unable to load asset: "$key".');
    }
    return ByteData.sublistView(await file.readAsBytes());
  }
}

/// A [PackFontRepository] whose state the test sets.
final class _FakePackFonts extends ChangeNotifier
    implements PackFontRepository {
  @override
  PackFontState state = const PackFontLoading();

  void set(PackFontState value) {
    state = value;
    notifyListeners();
  }
}

/// A route that shows [text] in [QuranText] once it is given.
GoRouter _probeRouter(ValueNotifier<PackText?> text) => GoRouter(
  routes: [
    GoRoute(
      path: '/',
      builder: (_, _) => ValueListenableBuilder(
        valueListenable: text,
        builder: (_, value, _) =>
            value == null ? const SizedBox() : QuranText(value),
      ),
    ),
  ],
);

Finder get _quranParagraph => find.descendant(
  of: find.byType(QuranText),
  matching: find.byType(RichText),
);

String? _family(WidgetTester tester) => tester
    .renderObject<RenderParagraph>(_quranParagraph)
    .text
    .style!
    .fontFamily;

void main() {
  late Directory root;

  setUp(() => root = Directory.systemTemp.createTempSync('app_pack_font'));
  tearDown(() => root.deleteSync(recursive: true));

  /// The providers of the settings and the Quran area over a bundled
  /// synthetic pack in [formatVersion], its font registered with the engine
  /// as the app does it.
  Future<List<SingleChildWidget>> providers(
    WidgetTester tester, {
    required int formatVersion,
    SyntheticFormat3Fault? fault,
  }) async {
    final basePack = await tester.runAsync(() async {
      final presented = formatVersion >= presentedPackFormatVersion;
      final pack = await buildSyntheticPack(
        Directory('${root.path}/bundle'),
        surahs: presented ? presentedSyntheticSurahs : defaultSyntheticSurahs,
        formatVersion: formatVersion,
        format3Fault: fault,
        fontFamily: presented ? syntheticPackFontFamily : AppFonts.quran,
      );
      return BasePackService(
        id: _id,
        version: 1,
        bundle: _DirectoryBundle(pack.directory),
        supportDirectory: () async =>
            Directory('${root.path}/support').create(),
      );
    });
    return (await tester.runAsync(
      () => buildDependencies(
        areas: [
          (dependencies) async =>
              dependencies.provideListenable<AppSettingsRepository>(
                FakeAppSettingsRepository(),
              ),
          (dependencies) => provideQuran(
            dependencies,
            basePack: basePack!,
            signatures: const SignatureNotConfigured(),
          ),
        ],
      ),
    ))!;
  }

  /// Pumps the app over [providers] with a route that shows the first ayah
  /// of the pack in [QuranText].
  Future<void> showFirstAyah(
    WidgetTester tester,
    List<SingleChildWidget> providers,
  ) async {
    final shown = ValueNotifier<PackText?>(null);
    addTearDown(shown.dispose);
    final router = _probeRouter(shown);
    addTearDown(router.dispose);
    await tester.pumpWidget(
      MultiProvider(
        providers: providers,
        child: QuranApp(router: router),
      ),
    );
    await tester.pumpAndSettle();
    final context = tester.element(
      find.byType(ValueListenableBuilder<PackText?>),
    );
    final text = context.read<QuranTextRepository>();
    addTearDown((text as PackQuranTextRepository).close);
    final ayah = await tester.runAsync(
      () => text.ayahText(QuranAddress('hafs', 1, 1)),
    );
    shown.value = (ayah! as Ok<PackText>).value;
    await tester.pump();
  }

  testWidgets('a format 3 pack\'s text is drawn in the font it carries', (
    tester,
  ) async {
    await showFirstAyah(
      tester,
      await providers(tester, formatVersion: presentedPackFormatVersion),
    );

    expect(_family(tester), syntheticPackFontFamily);
    final context = tester.element(find.byType(QuranText));
    expect(
      QuranFontScope.of(context),
      const QuranFont.pack(syntheticPackFontFamily),
    );
  });

  for (final format in [packFormatVersion, aspectPackFormatVersion]) {
    testWidgets('a format $format pack keeps the app font', (tester) async {
      final list = await providers(tester, formatVersion: format);
      await showFirstAyah(tester, list);

      expect(_family(tester), AppFonts.quran);
      final context = tester.element(find.byType(QuranText));
      expect(context.read<PackFontRepository?>(), isNull);
      expect(QuranFontScope.of(context), QuranFont.app);
    });
  }

  testWidgets('nothing is painted until the pack font is registered, and '
      'nothing after it failed', (tester) async {
    final fonts = _FakePackFonts();
    addTearDown(fonts.dispose);
    final shown = ValueNotifier<PackText?>(
      const PackText.fromPack('نص تجريبي'),
    );
    addTearDown(shown.dispose);
    final router = _probeRouter(shown);
    addTearDown(router.dispose);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AppSettingsRepository>.value(
            value: FakeAppSettingsRepository(),
          ),
          ListenableProvider<PackFontRepository>.value(value: fonts),
        ],
        child: QuranApp(router: router),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(QuranText), findsOneWidget);
    expect(_quranParagraph, findsNothing);

    fonts.set(const PackFontLoaded(syntheticPackFontFamily));
    await tester.pump();
    expect(_family(tester), syntheticPackFontFamily);

    fonts.set(const PackFontFailed(FileHashMismatch(_id, 'font.ttf')));
    await tester.pump();
    expect(_quranParagraph, findsNothing);
  });

  testWidgets('a format 3 pack whose font fails its hash shows the reader\'s '
      'failed state, and no text', (tester) async {
    final list = await providers(
      tester,
      formatVersion: presentedPackFormatVersion,
      fault: SyntheticFormat3Fault.changedFont,
    );
    tester.view
      ..physicalSize = const Size(390, 844)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final router = createRouter(
      features: [
        homeRoutesFor(_pack),
        mushafRoutesFor(_pack),
        indexRoutesFor(_pack),
        searchRoutesFor(_pack),
        listenRoutes,
        studyRoutesFor(_pack),
        tafsirRoutesFor(_pack),
        moreRoutes,
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      MultiProvider(
        providers: list,
        child: QuranApp(router: router),
      ),
    );
    router.go(Routes.mushaf);
    await tester.pumpAndSettle();

    expect(find.byType(MushafScreen), findsOneWidget);
    expect(find.byType(IntegrityAlert), findsOneWidget);
    expect(find.text(_l10n.integrityBaseTitle), findsOneWidget);
    expect(find.byType(QuranText), findsNothing);
    final context = tester.element(find.byType(MushafScreen));
    expect(context.read<PackFontRepository>().state, isA<PackFontFailed>());
    expect(QuranFontScope.of(context), isNull);
  });
}
