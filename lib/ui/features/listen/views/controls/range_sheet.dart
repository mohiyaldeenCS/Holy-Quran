import 'package:flutter/widgets.dart' hide Icon;
import 'package:go_router/go_router.dart';

import 'package:holyquran/domain/models/pack_text.dart';
import 'package:holyquran/l10n/app_localizations.dart';
import 'package:holyquran/ui/core/theme/theme_context.dart';
import 'package:holyquran/ui/core/theme/tokens.g.dart';
import 'package:holyquran/ui/core/widgets/button.dart';
import 'package:holyquran/ui/core/widgets/icon_paths.g.dart';
import 'package:holyquran/ui/core/widgets/mode_chips.dart';
import 'package:holyquran/ui/core/widgets/stepper.dart';
import 'package:holyquran/ui/core/widgets/surah_name.dart';
import 'package:holyquran/ui/features/listen/view_models/controls/range_sheet_view_model.dart';
import 'package:holyquran/ui/features/listen/views/controls/controls_sheet.dart';

/// The range picker (PRD §7.7, `AU-02`), «محدد النطاق»: `ModeChips` for the
/// kind of range, shown when the recitation can play more than one, a
/// `Stepper` for where it starts and, for a run of ayat, pages or surahs, a
/// second, «إلى», for where it ends, then play. Before any plan it is
/// empty.
class RangeSheet extends StatelessWidget {
  const RangeSheet({required this.viewModel, super.key});

  final RangeSheetViewModel viewModel;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: viewModel,
    builder: (context, _) {
      final vm = viewModel;
      final kinds = vm.kinds;
      if (kinds.isEmpty) return const ControlsSheet(children: []);
      final l10n = AppLocalizations.of(context);
      String label(RangeKind kind) => switch (kind) {
        RangeKind.ayah => l10n.goToAyah,
        RangeKind.page => l10n.goToPage,
        RangeKind.juz => l10n.goToJuz,
        RangeKind.hizb => l10n.goToHizb,
        RangeKind.surah => l10n.goToSurah,
        RangeKind.surahSet => l10n.rangeSurahSet,
        RangeKind.toEndOfMushaf => l10n.rangeToEndOfMushaf,
      };
      // A run of surahs and the end of the mushaf are named by their chip;
      // their stepper starts the range «من».
      final startLabel = switch (vm.kind) {
        RangeKind.surahSet || RangeKind.toEndOfMushaf => l10n.rangeFrom,
        final kind => label(kind),
      };
      final surahName = vm.surahName;
      final endSurahName = vm.endSurahName;
      final end = vm.end;
      return ControlsSheet(
        title: l10n.rangeSelectorTitle,
        chips: kinds.length > 1
            ? ModeChips(
                label: l10n.rangeSelectorTitle,
                options: [for (final kind in kinds) label(kind)],
                selectedIndex: kinds.indexOf(vm.kind),
                onChanged: (index) => vm.selectKind(kinds[index]),
              )
            : null,
        children: [
          if (surahName != null) _SurahLine(surahName),
          Stepper(
            key: ValueKey((vm.kind, false)),
            label: startLabel,
            value: vm.value,
            min: vm.min,
            max: vm.max,
            onChanged: vm.setValue,
          ),
          if (endSurahName != null) _SurahLine(endSurahName),
          if (end != null)
            Stepper(
              key: ValueKey((vm.kind, true)),
              label: l10n.rangeTo,
              value: end,
              min: vm.value,
              max: vm.max,
              onChanged: vm.setEnd,
            ),
          Button(
            label: l10n.playerPlay,
            icon: IconName.play,
            onPressed: () async {
              if (await vm.play() && context.mounted) context.pop();
            },
          ),
        ],
      );
    },
  );
}

/// The surah a stepper picks in, named as it changes.
class _SurahLine extends StatelessWidget {
  const _SurahLine(this.name);

  final PackText name;

  // Stepping through surahs changes the name with the number.
  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: SurahName(
      name,
      format: SurahNameFormat.titled,
      style: AppTextStyles.bodyStrong.copyWith(color: context.colors.ink),
    ),
  );
}
