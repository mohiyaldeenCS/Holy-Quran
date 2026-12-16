import 'package:holyquran/data/repositories/word_clip_repository.dart';
import 'package:holyquran/domain/models/quran_address.dart';
import 'package:holyquran/domain/models/recitation.dart';
import 'package:holyquran/domain/models/word_clip.dart';

/// A [WordClipRepository] for view-model and widget tests: it has a clip only
/// for the words in [clips], and logs every word asked about in [asked].
final class FakeWordClipRepository implements WordClipRepository {
  FakeWordClipRepository({Map<QuranAddress, WordClip>? clips})
    : clips = clips ?? {};

  final Map<QuranAddress, WordClip> clips;
  final List<QuranAddress> asked = [];

  @override
  Future<WordClip?> clipOf(QuranAddress word) async {
    asked.add(word);
    return clips[word];
  }

  /// A synthetic clip of [word], 120 to 480 ms into an ayah file of a
  /// synthetic recitation.
  static WordClip clipFor(QuranAddress word) => WordClip(
    recitation: Recitation(
      id: 'synthetic-listed',
      reciter: 'Synthetic reciter',
      riwaya: 'hafs',
      style: 'Synthetic style',
      unit: RecitationUnit.ayah,
      hasWordTiming: true,
      rightsComplete: true,
    ),
    word: word,
    start: const Duration(milliseconds: 120),
    end: const Duration(milliseconds: 480),
  );
}
