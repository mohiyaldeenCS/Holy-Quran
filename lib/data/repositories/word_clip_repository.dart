import '../../domain/models/playback_segment.dart';
import '../../domain/models/quran_address.dart';
import '../../domain/models/recitation.dart';
import '../../domain/models/word_clip.dart';
import '../../domain/models/word_segment.dart';
import '../../utils/result.dart';
import 'chosen_recitation_repository.dart';
import 'player_repository.dart';
import 'word_timing_repository.dart';

/// Which words can be played one by one in the chosen recitation (`AU-20`,
/// D-243 (7)).
abstract interface class WordClipRepository {
  /// The clip of the word at [word], such as `hafs:2:255:3`, in the chosen
  /// recitation; null when there is none to offer, whatever the reason, and
  /// the action is then hidden (D-033): no recitation chosen or none of that
  /// word's riwaya, a recitation without a bound timing pack, an ayah whose
  /// word timing was dropped (D-221 (2)), a word that shares its segment with
  /// others (D-221 (1)), or an ayah file that cannot be had now.
  ///
  /// Playing it is [PlayerRepository.playClip].
  Future<WordClip?> clipOf(QuranAddress word);
}

/// [WordClipRepository] over the chosen recitation, its word timing and the
/// locator the player finds files with.
final class PlayerWordClipRepository implements WordClipRepository {
  PlayerWordClipRepository({
    required this._chosen,
    required this._timing,
    required this._locate,
  });

  final ChosenRecitationRepository _chosen;
  final WordTimingRepository _timing;
  final RecitationFileLocator _locate;

  @override
  Future<WordClip?> clipOf(QuranAddress word) async {
    final number = word.word;
    final chosen = _chosen.current;
    if (number == null || chosen == null) return null;
    final recitation = chosen.recitation;
    if (chosen.timingPackId == null ||
        recitation.unit != RecitationUnit.ayah ||
        recitation.riwaya != word.riwaya) {
      return null;
    }
    final ayah = word.ayahAddress;
    final segments = switch (await _timing.segments(recitation.id, ayah)) {
      Ok(:final value) => value,
      Failure() => const <WordSegment>[],
    };
    final own = ownSegmentOf(segments, number);
    if (own == null) return null;
    try {
      if (await _locate(recitation, AyahFile(ayah)) == null) return null;
    } on AudioUnavailable {
      return null;
    }
    return WordClip(
      recitation: recitation,
      word: word,
      start: own.start,
      end: own.end,
    );
  }
}
