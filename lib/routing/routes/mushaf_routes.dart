import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

import 'package:holyquran/config/base_pack.dart';
import 'package:holyquran/data/repositories/app_settings_repository.dart';
import 'package:holyquran/data/repositories/bookmark_repository.dart';
import 'package:holyquran/data/repositories/catalogue_repository.dart';
import 'package:holyquran/data/repositories/category_repository.dart';
import 'package:holyquran/data/repositories/download_settings_repository.dart';
import 'package:holyquran/data/repositories/keep_awake_repository.dart';
import 'package:holyquran/data/repositories/mushaf_page_repository.dart';
import 'package:holyquran/data/repositories/note_repository.dart';
import 'package:holyquran/data/repositories/pack_install_repository.dart';
import 'package:holyquran/data/repositories/pack_integrity_repository.dart';
import 'package:holyquran/data/repositories/player_repository.dart';
import 'package:holyquran/data/repositories/quran_index_repository.dart';
import 'package:holyquran/data/repositories/quran_text_repository.dart';
import 'package:holyquran/data/repositories/reading_position_repository.dart';
import 'package:holyquran/data/repositories/spoken_range_repository.dart';
import 'package:holyquran/data/services/clipboard_service.dart';
import 'package:holyquran/data/services/share_service.dart';
import 'package:holyquran/domain/models/playback_plan_builder.dart';
import 'package:holyquran/domain/models/quran_address.dart';
import 'package:holyquran/domain/models/reader_mode.dart';
import 'package:holyquran/routing/routes.dart';
import 'package:holyquran/routing/routes/feature_routes.dart';
import 'package:holyquran/routing/routes/sheet_needs.dart';
import 'package:holyquran/ui/features/mushaf/view_models/mushaf_view_model.dart';
import 'package:holyquran/ui/features/mushaf/view_models/page_reader_view_model.dart';
import 'package:holyquran/ui/features/mushaf/view_models/page_reading_position.dart';
import 'package:holyquran/ui/features/mushaf/view_models/reader_mode_view_model.dart';
import 'package:holyquran/ui/features/mushaf/view_models/surah_info_view_model.dart';
import 'package:holyquran/ui/features/mushaf/views/mushaf_screen.dart';
import 'package:holyquran/ui/features/mushaf/views/page_reader_screen.dart';
import 'package:holyquran/ui/features/mushaf/views/reader_mode_switch.dart';
import 'package:holyquran/ui/features/mushaf/views/surah_info_sheet.dart';
import 'package:holyquran/ui/features/resources/view_models/pages_download_view_model.dart';
import 'package:holyquran/ui/features/resources/views/pages_download_prompt.dart';
import 'package:provider/provider.dart';

/// The mushaf tab's root, which opens the reader in the mode chosen last
/// (`RD-04`), the reader in surah mode at an address (`NV-06`), the reader in
/// page mode at a page or at the page of an ayah (`RD-03`; the mode switch of
/// `RD-04` links to it), and the sheet
/// «مقدمة السورة». Their view models read the pack through repositories the
/// app may not provide yet; without them the reader shows no text, with the
/// alert of the base pack, the page reader shows nothing, and the sheet is
/// empty.
final mushafRoutes = mushafRoutesFor(basePackInUse);

/// The mushaf routes over [basePack], the pack this build reads; a parameter
/// so a test can give it the test copy's pack, as `homeRoutesFor` does.
FeatureRoutes mushafRoutesFor(({String id, int version})? basePack) =>
    FeatureRoutes(
      tabRoot: TabRoot(
        ShellTab.mushaf,
        (context, state) => _tabReader(context, state, basePack?.id),
        redirect: _openInChosenMode,
      ),
      tabChildren: {
        ShellTab.mushaf: [
          GoRoute(
            path: RoutePaths.mushafRead,
            builder: (context, state) => _reader(
              context,
              Routes.addressOf(state),
              basePack?.id,
              savesOpening: _asksToGo(state),
            ),
          ),
        ],
      },
      // The page reader stands in place of the surah reader, not over it: Back
      // from it leaves the tab as Back from the surah reader does, and the
      // surah reader is not built beneath it, however the page reader was
      // reached (the tab's redirect, the start at the last position, the mode
      // switch). It gives way to the surah reader at its ayah once surah mode
      // is chosen (D-282).
      tabAlternates: {
        ShellTab.mushaf: [
          GoRoute(
            path: '${Routes.mushaf}/${RoutePaths.mushafPage}',
            builder: (context, state) => _untilSurahChosen(
              context,
              page: (context) => _pageReader(
                context,
                page: Routes.pageNumberOf(state),
                savesOpening: _asksToGo(state),
              ),
              surah: (context) => _reader(context, null, basePack?.id),
            ),
          ),
          GoRoute(
            path: '${Routes.mushaf}/${RoutePaths.mushafPageOf}',
            builder: (context, state) {
              final address = Routes.addressOf(state);
              return _untilSurahChosen(
                context,
                page: (context) => _pageReader(
                  context,
                  address: address,
                  declineAt: address,
                  savesOpening: _asksToGo(state),
                ),
                surah: (context) => _reader(
                  context,
                  address,
                  basePack?.id,
                  savesOpening: _asksToGo(state),
                ),
              );
            },
          ),
        ],
      },
      sheets: [
        SheetRoute(
          path: RoutePaths.surahInfoSheet,
          builder: (context, state) => SheetNeeds(
            available: (context) =>
                context.read<QuranIndexRepository?>() != null,
            child: ChangeNotifierProvider(
              create: (context) => SurahInfoViewModel(
                surah: Routes.surahOf(state)!,
                index: context.read<QuranIndexRepository?>(),
                integrity: context.read<PackIntegrityRepository?>(),
              ),
              child: Builder(
                builder: (context) => SurahInfoSheet(
                  viewModel: Provider.of<SurahInfoViewModel>(
                    context,
                    listen: false,
                  ),
                ),
              ),
            ),
          ),
          owner: (state) => Routes.mushaf,
        ),
      ],
    );

// Whether the user asked to go to the place a reader opens at (a link, a search
// result, «اذهب إلى»): its opening is then the reading position (`RD-12`). The
// mode switch keeps the place instead, and opens its reader without saving.
bool _asksToGo(GoRouterState state) => state.extra != Routes.keepsPlaceExtra;

// Whether the tab's first screen is the page reader: page mode is remembered
// (`RD-04`) and the going does not ask for the surah reader.
bool _opensPageReader(BuildContext context, GoRouterState state) =>
    state.extra != Routes.surahReaderExtra &&
    _modeInForce(context) == ReaderMode.page;

// A page reader of the tab that gives way to the surah reader once surah mode
// is chosen in this run (declining the pages download, D-282). It listens, as
// go_router does not rebuild a tab whose location has not changed: one left
// beneath a screen, or as the tab's last location, would show page mode again.
// A page link followed in surah mode, with no choice made, still opens it.
Widget _untilSurahChosen(
  BuildContext context, {
  required WidgetBuilder page,
  required WidgetBuilder surah,
}) {
  final settings = context.read<AppSettingsRepository?>();
  if (settings == null) return page(context);
  return ValueListenableBuilder<ReaderMode?>(
    valueListenable: settings.readerModeChoice,
    builder: (context, chosen, _) =>
        chosen == ReaderMode.surah ? surah(context) : page(context),
  );
}

// Null where the app keeps no settings: no mode is remembered then.
ReaderMode? _modeInForce(BuildContext context) =>
    switch (context.read<AppSettingsRepository?>()) {
      final settings? => settings.readerModeInForce,
      null => null,
    };

// The mushaf tab opens in the mode chosen last (`RD-04`): in page mode, at the
// page of the last position; an ayah address opened in page mode opens the page
// reader at that ayah (D-280). Neither happens when the going asks for the
// surah reader. The redirect runs for every location under the tab too; only
// these two are changed, and a malformed address is left to the router's own
// handling.
String? _openInChosenMode(BuildContext context, GoRouterState state) {
  if (!_opensPageReader(context, state)) return null;
  if (state.uri.path == Routes.mushaf) {
    // With no position the tab stays: its own reader opens the first page,
    // which no one asked for, so that nothing is saved (D-106).
    final last = context.read<ReadingPositionRepository?>()?.last;
    return last == null ? null : Routes.mushafPageOf(last);
  }
  if (state.fullPath != '${Routes.mushaf}/${RoutePaths.mushafRead}') {
    return null;
  }
  final address = Routes.addressOf(state);
  return address == null ? null : Routes.mushafPageOf(address);
}

// The tab's first screen. A redirect does not run when Back reaches it, so a
// screen stacked over the tab (the index, the surah reader reached by `go`)
// would leave the surah reader beneath it in page mode: the first screen is
// the page reader then, at the last position, as the redirect would open it.
Widget _tabReader(
  BuildContext context,
  GoRouterState state,
  String? basePackId,
) {
  if (!_opensPageReader(context, state)) {
    return _reader(context, null, basePackId);
  }
  final last = context.read<ReadingPositionRepository?>()?.last;
  return _untilSurahChosen(
    context,
    page: (context) => _pageReader(context, address: last, declineAt: last),
    surah: (context) => _reader(context, null, basePackId),
  );
}

Widget _reader(
  BuildContext context,
  QuranAddress? address,
  String? basePackId, {
  bool savesOpening = true,
}) => _withModeChoice(
  context,
  ChangeNotifierProvider(
    create: (context) => MushafViewModel(
      text: context.read<QuranTextRepository?>(),
      index: context.read<QuranIndexRepository?>(),
      positions: context.read<ReadingPositionRepository?>(),
      integrity: context.read<PackIntegrityRepository?>(),
      basePackId: basePackId,
      address: address,
      // A reader opened at an address is where the user asked to go, unless the
      // mode switch opened it.
      savesOpening: address != null && savesOpening,
      settings: context.read<AppSettingsRepository?>(),
      bookmarks: context.read<BookmarkRepository?>(),
      categories: context.read<CategoryRepository?>(),
      notes: context.read<NoteRepository?>(),
      keepAwake: context.read<KeepAwakeRepository?>(),
      player: context.read<PlayerRepository?>(),
      spokenRange: context.read<SpokenRangeRepository?>(),
      tools: _ayahTools(context),
    ),
    // The screen listens to its view model itself.
    child: Builder(
      builder: (context) => MushafScreen(
        viewModel: Provider.of<MushafViewModel>(context, listen: false),
      ),
    ),
  ),
);

// Both readers carry the mode switch of `RD-04`, which remembers the mode
// chosen.
Widget _withModeChoice(BuildContext context, Widget child) =>
    Provider<ReaderModeViewModel?>(
      create: (context) =>
          ReaderModeViewModel(context.read<AppSettingsRepository?>()),
      child: child,
    );

// The tools whose sheets read objects that only a verified base pack, or the
// player, provide; an entry point hides what cannot work (D-138, 3).
AyahTools _ayahTools(BuildContext context) {
  final hasText = context.read<QuranTextRepository?>() != null;
  return AyahTools(
    play:
        context.read<PlayerRepository?>() != null &&
        context.read<PlaybackPlanBuilder?>() != null &&
        context.read<QuranIndexRepository?>() != null,
    copy: hasText && context.read<ClipboardService?>() != null,
    share: hasText && context.read<ShareService?>() != null,
  );
}

// A page reader without a page or an ayah opens at the first page. With no
// pages pack it offers the download (`RD-03`, PRD §10.7); declined, the surah
// reader opens at [declineAt], the ayah the page reader was opened at. The tab
// root's page reader and the one the redirects open at the last position are
// told apart from a link by that position: the tab's own reader opens there,
// so a decline goes to the tab and leaves one reader, as Back leaves it. A
// reader opened by a link saves where it opens as the user's position
// ([savesOpening]); the tab's own reader saves nothing until the user turns.
Widget _pageReader(
  BuildContext context, {
  int? page,
  QuranAddress? address,
  QuranAddress? declineAt,
  bool savesOpening = false,
}) => _withModeChoice(
  context,
  MultiProvider(
    providers: [
      ChangeNotifierProvider<PageReaderViewModel>(
        create: (context) => PageReaderViewModel(
          pages: context.read<MushafPageRepository?>(),
          index: context.read<QuranIndexRepository?>(),
          text: context.read<QuranTextRepository?>(),
          page: page ?? 1,
          address: address,
          bookmarks: context.read<BookmarkRepository?>(),
          categories: context.read<CategoryRepository?>(),
          player: context.read<PlayerRepository?>(),
          tools: _ayahTools(context),
          position: _pagePosition(context),
          savesOpening: savesOpening,
        ),
      ),
      ChangeNotifierProvider<PagesDownloadViewModel?>(create: _pagesDownload),
    ],
    child: Builder(
      builder: (context) => PageReaderScreen(
        viewModel: Provider.of<PageReaderViewModel>(context, listen: false),
        unavailableBuilder: (context) => PagesDownloadPrompt(
          viewModel: context.read<PagesDownloadViewModel?>(),
          onDecline: () => unawaited(
            returnToSurahMode(
              context,
              ayah: declineAt,
              tabReaderAt: _lastPosition(context),
            ),
          ),
        ),
        onAddressUnplaced: declineAt == null
            ? null
            : (ayah) => openSurahReaderAt(
                context,
                ayah,
                tabReaderAt: _lastPosition(context),
              ),
      ),
    ),
  ),
);

QuranAddress? _lastPosition(BuildContext context) =>
    context.read<ReadingPositionRepository?>()?.last;

PageReadingPosition? _pagePosition(BuildContext context) {
  final pages = context.read<MushafPageRepository?>();
  final positions = context.read<ReadingPositionRepository?>();
  if (pages == null || positions == null) return null;
  return PageReadingPosition(pages: pages, positions: positions);
}

PagesDownloadViewModel? _pagesDownload(BuildContext context) {
  final catalogue = context.read<CatalogueRepository?>();
  final installs = context.read<PackInstallRepository?>();
  if (catalogue == null || installs == null) return null;
  return PagesDownloadViewModel(
    catalogue: catalogue,
    installs: installs,
    settings: context.read<DownloadSettingsRepository?>(),
  );
}
