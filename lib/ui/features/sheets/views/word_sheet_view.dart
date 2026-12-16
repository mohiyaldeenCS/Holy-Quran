import 'package:flutter/widgets.dart';

import 'package:holyquran/l10n/app_localizations.dart';
import 'package:holyquran/routing/routes/sheet_needs.dart';
import 'package:holyquran/ui/core/theme/tokens.g.dart';
import 'package:holyquran/ui/core/widgets/copy_sheet.dart';
import 'package:holyquran/ui/core/widgets/icon_button.dart';
import 'package:holyquran/ui/core/widgets/icon_paths.g.dart';
import 'package:holyquran/ui/core/widgets/integrity_alert.dart';
import 'package:holyquran/ui/core/widgets/switch.dart';
import 'package:holyquran/ui/core/widgets/word_sheet.dart';
import 'package:holyquran/ui/features/sheets/view_models/word_sheet_view_model.dart';
import 'package:holyquran/ui/features/sheets/views/tafsir_passage_block.dart';

/// The word sheet of the word in [viewModel] (`LX-01`, `LX-11`): the
/// identity's `WordSheet` with the tabs of the installed packs. The text tab
/// shows the word and its place in the ayah and no rows, since no source of
/// word-level facts is ready; the tafsir tab shows the ayah's passage. The
/// sheet closes when the pack stops serving the word. Opened above the
/// user's level, it carries the line that offers to always show it (`LV-04`).
/// Where the chosen recitation has the word's own segment (`AU-20`), the play
/// button under the word plays it; while it plays the button stops it, and a
/// clip that could not be played says so in a line beside it.
class WordSheetView extends StatelessWidget {
  const WordSheetView({required this.viewModel, super.key});

  final WordSheetViewModel viewModel;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: viewModel,
    builder: (context, _) {
      if (viewModel.unavailable) {
        return SheetNeeds(available: (_) => false, child: const SizedBox());
      }
      final ayah = viewModel.ayahText;
      final span = viewModel.span;
      final number = viewModel.address.word;
      if (!viewModel.loaded || ayah == null || span == null || number == null) {
        return const CopySheetFrame(children: []);
      }
      final tab = viewModel.selectedTab;
      return WordSheet(
        word: ayah,
        span: span,
        wordNumber: number,
        wordCount: viewModel.wordCount,
        tabs: viewModel.tabs,
        selectedTab: tab,
        onTabSelected: viewModel.select,
        action: viewModel.clip == null ? null : _ClipAction(viewModel),
        body: tab == WordSheetTab.tafsir
            ? TafsirPassageBlock(tafsir: viewModel.tafsir)
            : null,
        footer: viewModel.offersAlwaysShow
            ? Switch(
                label: AppLocalizations.of(context).levelAlwaysShow,
                value: viewModel.alwaysShown,
                onChanged: viewModel.setAlwaysShow,
              )
            : null,
      );
    },
  );
}

/// The play button of the word's clip, which becomes the pause button while it
/// plays, as the player's main button does, and the line for a clip that
/// failed. The state is told by the icon and its name, and the failure by its
/// icon and sentence, never by colour alone.
class _ClipAction extends StatelessWidget {
  const _ClipAction(this.viewModel);

  final WordSheetViewModel viewModel;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final playing = viewModel.clipPlaying;
    return Row(
      spacing: AppSpacing.space3,
      children: [
        IconButton(
          icon: playing ? IconName.pause : IconName.play,
          label: playing ? l10n.playerPause : l10n.wordClipPlay,
          onPressed: viewModel.toggleClip,
        ),
        if (viewModel.clipFailed)
          Expanded(child: IntegrityAlert(title: l10n.wordClipFailed)),
      ],
    );
  }
}
