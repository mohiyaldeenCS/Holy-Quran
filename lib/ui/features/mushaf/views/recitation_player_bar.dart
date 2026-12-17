import 'package:flutter/widgets.dart';
import 'package:holyquran/domain/models/pack_text.dart';
import 'package:holyquran/ui/core/widgets/reader_player_bar.dart';
import 'package:holyquran/ui/features/mushaf/view_models/recitation_follow.dart';

/// The floating player bar the Screens board draws under the reader while a
/// recitation plays or is paused, for the ayah [follow] hears. Both readers
/// draw it; only the surah reader passes [onStandMode], which draws the
/// stand-mode button (`SY-05`).
class RecitationPlayerBar extends StatelessWidget {
  const RecitationPlayerBar({
    required this.follow,
    required this.surah,
    this.onStandMode,
    super.key,
  });

  final RecitationFollow follow;

  /// The name of the surah heard, from the view model's `playerSurahName`.
  final PackText surah;

  final VoidCallback? onStandMode;

  @override
  Widget build(BuildContext context) => ReaderPlayerBar(
    surah: surah,
    ayah: follow.heard!.ayah,
    reciter: follow.reciter,
    playing: follow.playing,
    onPlayPause: follow.playPause,
    onNext: follow.nextAyah,
    onStandMode: onStandMode,
  );
}
