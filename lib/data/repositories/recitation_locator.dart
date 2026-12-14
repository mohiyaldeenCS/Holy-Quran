import 'package:holyquran/data/repositories/chosen_recitation_repository.dart';
import 'package:holyquran/data/repositories/download_settings_repository.dart';
import 'package:holyquran/data/repositories/player_repository.dart';
import 'package:holyquran/data/repositories/recitation_repository.dart';
import 'package:holyquran/domain/models/catalogue_entry.dart';
import 'package:holyquran/domain/models/install_job.dart';
import 'package:holyquran/domain/models/playback_segment.dart';
import 'package:holyquran/domain/models/player_state.dart';
import 'package:holyquran/utils/result.dart';

/// The locator the player uses to find a segment's file (`AU-13`, `AU-14`).
/// It looks for the quality the user chose, or the highest the recitation
/// offers; a file of that quality is played from the device when it is
/// there. Failing that, any other quality of it that is on the device whole
/// is played, since the user downloaded it; and only when none is, the
/// chosen quality is streamed. A recitation whose pack is not installed yet
/// is given once to [prepare], when there is one, and looked up again once
/// its pack is (D-224); a pack that cannot be installed now throws
/// [AudioUnavailable] with why, so that the player does not call it
/// missing. A reciter's own basmala or isti'adha file is not
/// served by [RecitationRepository] yet, so those segments find none.
RecitationFileLocator recitationLocator({
  required RecitationRepository recitations,
  required DownloadSettingsRepository settings,
  Future<Result<void>> Function(String recitationId)? prepare,
}) => (recitation, source) async {
  final listed = recitations.recitations
      .where((r) => r.id == recitation.id)
      .firstOrNull;
  if (listed == null) return null;
  final (found, :notInstalled) = await _locate(
    recitations,
    settings,
    listed,
    source,
  );
  if (found != null || !notInstalled || prepare == null) return found;
  switch (await prepare(listed.id)) {
    case Ok():
      return (await _locate(recitations, settings, listed, source)).$1;
    case Failure(error: RecitationNotListed()):
      return null;
    case Failure(:final error):
      throw AudioUnavailable(_playerErrorOf(error));
  }
};

/// Only a network that could not be reached is a connection error; a server
/// that answered with another status is not (D-219).
PlayerError _playerErrorOf(Exception failure) => switch (failure) {
  RecitationPackNotReady(connection: true) => PlayerError.connectionFailed,
  DownloadFailed(statusCode: null) => PlayerError.connectionFailed,
  DownloadFailed(statusCode: 404 || 410) => PlayerError.fileMissing,
  _ => PlayerError.playbackFailed,
};

Future<(LocatedAudio?, {bool notInstalled})> _locate(
  RecitationRepository recitations,
  DownloadSettingsRepository settings,
  CatalogueRecitation listed,
  PlaybackSource source,
) async {
  final chosen = settings.qualityOf(listed.id);
  final first = chosen != null && listed.qualities.contains(chosen)
      ? chosen
      : listed.qualities.last;
  final order = [
    first,
    ...listed.qualities.reversed.where((quality) => quality != first),
  ];
  RecitationAudio? streamed;
  var notInstalled = false;
  for (final quality in order) {
    final result = switch (source) {
      AyahFile(:final ayah) => await recitations.ayahFile(
        listed.id,
        ayah,
        qualityKbps: quality,
      ),
      SurahFile(:final surah) || SurahClip(:final surah) =>
        await recitations.surahFile(listed.id, surah, qualityKbps: quality),
      BasmalaFile() || IstiadhaFile() => null,
    };
    switch (result) {
      case null:
        return (null, notInstalled: false);
      case Ok(:final value) when value.local:
        return ((uri: value.uri, streamed: false), notInstalled: false);
      case Ok(:final value):
        streamed ??= value;
      case Failure(error: RecitationPackNotInstalled()):
        notInstalled = true;
      case Failure():
        break;
    }
  }
  return (
    streamed == null ? null : (uri: streamed.uri, streamed: true),
    notInstalled: notInstalled,
  );
}
