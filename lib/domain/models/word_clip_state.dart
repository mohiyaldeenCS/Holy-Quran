import 'player_state.dart';
import 'word_clip.dart';

enum WordClipStatus {
  /// Asked for and playing, or being looked for.
  playing,

  /// Played to its end, or stopped.
  ended,

  /// Could not be played; [WordClipState.error] says why.
  failed,
}

/// What became of the last word clip asked for (`AU-20`).
final class WordClipState {
  const WordClipState(this.clip, this.status, {this.error});

  final WordClip clip;
  final WordClipStatus status;

  /// Set when [status] is [WordClipStatus.failed].
  final PlayerError? error;

  @override
  bool operator ==(Object other) =>
      other is WordClipState &&
      other.clip == clip &&
      other.status == status &&
      other.error == error;

  @override
  int get hashCode => Object.hash(clip, status, error);

  @override
  String toString() => 'WordClipState($clip, ${status.name}, $error)';
}
