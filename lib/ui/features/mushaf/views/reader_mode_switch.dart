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
/// that the two readers do not pile up).
///
/// The identity draws no icon for the modes; the chips name them in words.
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
        );
      case ReaderMode.surah when ayah != null:
        router?.go(Routes.mushafRead(ayah), extra: Routes.surahReaderExtra);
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
        onChanged: (index) => _choose(context, ReaderMode.values[index]),
      ),
    );
  }
}

/// Declines page mode where its pack is missing: surah mode is remembered and
/// the tab's reader opens, at the position the surah reader kept (`RD-12`),
/// whether or not the choice could be stored.
Future<void> returnToSurahMode(BuildContext context) async {
  final router = GoRouter.maybeOf(context);
  await context.read<ReaderModeViewModel?>()?.remember(ReaderMode.surah);
  router?.go(Routes.mushaf, extra: Routes.surahReaderExtra);
}
