import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';
import 'package:holyquran/domain/models/quran_address.dart';
import 'package:holyquran/l10n/app_localizations.dart';
import 'package:holyquran/routing/route_table.dart';
import 'package:holyquran/routing/routes.dart';
import 'package:holyquran/ui/core/widgets/ayah_toolbar.dart';
import 'package:holyquran/ui/features/mushaf/view_models/mushaf_view_model.dart';
import 'package:holyquran/ui/features/mushaf/view_models/reader_bookmarks.dart';

/// The selected ayah's toolbar, with the tools that can work and have a
/// sheet to open. Both readers show it for the ayah they have selected.
class SelectedAyahToolbar extends StatelessWidget {
  const SelectedAyahToolbar({
    required this.tools,
    required this.bookmarks,
    required this.ayah,
    super.key,
  });

  final AyahTools tools;
  final ReaderBookmarks bookmarks;
  final QuranAddress ayah;

  @override
  Widget build(BuildContext context) {
    final router = GoRouter.maybeOf(context);
    VoidCallback? open(bool works, String location) =>
        works && router != null && hasRoute(router, location)
        ? () => unawaited(context.push<Object?>(location))
        : null;
    return ListenableBuilder(
      listenable: bookmarks,
      builder: (context, _) => AyahToolbar(
        onPlay: open(tools.play, Routes.playOptionsSheet(ayah)),
        onBookmark: bookmarks.available
            ? () => unawaited(bookmarks.toggle(ayah))
            : null,
        bookmarked: bookmarks.has(ayah),
        onStudy: open(true, Routes.ayahSheet(ayah)),
        onCopy: open(tools.copy, Routes.copySheet(ayah)),
        onShare: open(tools.share, Routes.shareSheet(ayah)),
        onUndo: bookmarks.canUndoAt(ayah)
            ? () => unawaited(bookmarks.undo())
            : null,
        notice: bookmarks.failed
            ? AppLocalizations.of(context).changeNotSaved
            : null,
      ),
    );
  }
}
