import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';

import 'package:holyquran/l10n/app_localizations.dart';
import 'package:holyquran/ui/core/share/copy_sheet_view_model.dart';
import 'package:holyquran/ui/core/widgets/copy_sheet.dart';

/// The copy sheet for the view model [create] makes. It closes once the
/// ayat are on the clipboard, and tells a screen reader so, in words only it
/// hears (D-168).
class CopySheetView extends StatefulWidget {
  const CopySheetView({required this.create, super.key});

  final CopySheetViewModel Function() create;

  @override
  State<CopySheetView> createState() => _CopySheetViewState();
}

class _CopySheetViewState extends State<CopySheetView> {
  late final CopySheetViewModel _viewModel = widget.create()
    ..copy.addListener(_onCopy);
  late final Listenable _changes = Listenable.merge([
    _viewModel,
    _viewModel.copy,
  ]);

  void _onCopy() {
    // A sheet already closing is no longer current; popping then would close
    // the page under it.
    if (_viewModel.copy.completed &&
        (ModalRoute.isCurrentOf(context) ?? false)) {
      SemanticsService.sendAnnouncement(
        View.of(context),
        _viewModel.copiedCount > 1
            ? AppLocalizations.of(context).copyConfirmedRange
            : AppLocalizations.of(context).copyConfirmed,
        Directionality.of(context),
      );
      Navigator.of(context).pop();
    }
  }

  @override
  void dispose() {
    _viewModel.copy.removeListener(_onCopy);
    _viewModel.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _changes,
    builder: (context, _) => CopySheet(
      forms: _viewModel.forms,
      selected: _viewModel.selected,
      onSelected: _viewModel.select,
      onCopy: _viewModel.copy.running ? null : _viewModel.copy.execute,
      ayah: _viewModel.preview?.ayah,
      surahName:
          _viewModel.preview?.surahName ?? _viewModel.rangePreview?.surahName,
      ayahNumber: _viewModel.preview?.ayahNumber,
      count: _viewModel.count,
      maxCount: _viewModel.maxCount,
      onCountChanged: _viewModel.setCount,
      ayat: _viewModel.rangePreview?.ayat,
      firstAyah: _viewModel.rangePreview?.first,
    ),
  );
}
