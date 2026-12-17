import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';
import 'package:holyquran/domain/models/quran_address.dart';
import 'package:holyquran/domain/models/reader_mode.dart';
import 'package:holyquran/l10n/app_localizations.dart';
import 'package:holyquran/routing/routes.dart';
import 'package:holyquran/ui/core/metrics/reader_screen_metrics.dart';
import 'package:holyquran/ui/core/widgets/mode_chips.dart';
import 'package:holyquran/ui/features/mushaf/view_models/reader_mode_view_model.dart';
import 'package:provider/provider.dart';

/// The mode switch of the reader's bar (`RD-04`): the two modes as the
/// identity's mode chips, [mode] selected. Choosing the other remembers it
/// and opens that reader at [ayah], the ayah that stays in view (`go`, so
/// that the two readers do not pile up). The switch keeps the place, it is not
/// a new destination: the reader it opens saves nothing (D-106).
///
/// The identity draws no icon for the modes; the chips name them in words.
/// Both stand in the width at any system text scale, their scale capped as
/// the tab bar's labels are (D-300).
class ReaderModeSwitch extends StatelessWidget {
  const ReaderModeSwitch({required this.mode, required this.ayah, super.key});

  final ReaderMode mode;

  /// The ayah to keep in view; null when the reader does not know one.
  final QuranAddress? ayah;

  // The reader in [chosen] that keeps [ayah] in view: the page holding it in
  // page mode, the surah reader at it in surah mode. Without an ayah, page mode
  // opens at the first page and surah mode at the tab's reader, which opens at
  // the last position.
  void _choose(BuildContext context, ReaderMode chosen) {
    if (chosen == mode) return;
    final router = GoRouter.maybeOf(context);
    unawaited(context.read<ReaderModeViewModel?>()?.remember(chosen));
    final ayah = this.ayah;
    switch (chosen) {
      case ReaderMode.page:
        router?.go(
          ayah == null ? Routes.mushafPage(1) : Routes.mushafPageOf(ayah),
          extra: Routes.keepsPlaceExtra,
        );
      case ReaderMode.surah when ayah != null:
        router?.go(Routes.mushafRead(ayah), extra: Routes.keepsPlaceExtra);
      case ReaderMode.surah:
        router?.go(Routes.mushaf, extra: Routes.surahReaderExtra);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Padding(
      padding: ReaderScreenMetrics.modeSwitchPadding,
      child: ModeChips(
        label: l10n.readerModeGroup,
        options: [l10n.displayModeSurah, l10n.displayModePage],
        selectedIndex: mode.index,
        fitWidth: true,
        onChanged: (index) => _choose(context, ReaderMode.values[index]),
      ),
    );
  }
}

/// Opens the surah reader at [ayah] from the page reader that was opened at
/// it: in place of the page reader when that was pushed over a caller, so that
/// Back returns to the caller, and by `go` otherwise.
///
/// [tabReaderAt] is where the tab's own reader opens (the last position). When
/// the page reader stands as the tab's first screen, [ayah] is that position,
/// and the tab itself is the surah reader: `go` to it, not to a second reader
/// at the same ayah over it.
void openSurahReaderAt(
  BuildContext context,
  QuranAddress ayah, {
  QuranAddress? tabReaderAt,
}) {
  final router = GoRouter.maybeOf(context);
  if (router != null) {
    _openSurahReaderAt(
      router,
      ayah,
      pushed: router.canPop(),
      tabReaderAt: tabReaderAt,
    );
  }
}

void _openSurahReaderAt(
  GoRouter router,
  QuranAddress ayah, {
  required bool pushed,
  required QuranAddress? tabReaderAt,
}) {
  if (pushed) {
    unawaited(
      router.pushReplacement<void>(
        Routes.mushafRead(ayah),
        extra: Routes.surahReaderExtra,
      ),
    );
  } else if (ayah == tabReaderAt) {
    router.go(Routes.mushaf, extra: Routes.surahReaderExtra);
  } else {
    router.go(Routes.mushafRead(ayah), extra: Routes.surahReaderExtra);
  }
}

/// Declines page mode where its pack is missing: surah mode is remembered and
/// the surah reader opens, whether or not the choice could be stored.
///
/// With [ayah], the ayah the page reader was opened at, it opens at that ayah
/// ([openSurahReaderAt], with [tabReaderAt]). Without it, the tab's reader
/// opens, at the position the surah reader kept (`RD-12`).
Future<void> returnToSurahMode(
  BuildContext context, {
  QuranAddress? ayah,
  QuranAddress? tabReaderAt,
}) async {
  final router = GoRouter.maybeOf(context);
  final pushed = router?.canPop() ?? false;
  // Surah mode is in force at once; the readers open before the write is
  // done, so that the page reader declined is not shown changing first.
  final remembered = context.read<ReaderModeViewModel?>()?.remember(
    ReaderMode.surah,
  );
  if (router != null) {
    if (ayah == null) {
      router.go(Routes.mushaf, extra: Routes.surahReaderExtra);
    } else {
      _openSurahReaderAt(
        router,
        ayah,
        pushed: pushed,
        tabReaderAt: tabReaderAt,
      );
    }
  }
  await remembered;
}
