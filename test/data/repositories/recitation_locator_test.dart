import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/data/repositories/chosen_recitation_repository.dart';
import 'package:holyquran/data/repositories/download_settings_repository.dart';
import 'package:holyquran/data/repositories/player_repository.dart';
import 'package:holyquran/data/repositories/recitation_locator.dart';
import 'package:holyquran/data/repositories/recitation_repository.dart';
import 'package:holyquran/domain/models/install_job.dart';
import 'package:holyquran/domain/models/playback_segment.dart';
import 'package:holyquran/domain/models/player_state.dart';
import 'package:holyquran/domain/models/quran_address.dart';
import 'package:holyquran/domain/models/recitation_file.dart';
import 'package:holyquran/utils/result.dart';

import '../../../testing/fakes/fake_catalogue_repository.dart';
import '../../../testing/fakes/fake_recitation_repository.dart';

// The recitation repository is a fake that says which qualities are on the
// device; the locator picks among them.

const _id = 'synthetic-listed';
final _ayah = QuranAddress('hafs', 1, 1);

RecitationAudio _audio(int quality, {required bool local}) => RecitationAudio(
  file: RecitationFile(
    qualityKbps: quality,
    part: RecitationFilePart.ayah,
    surah: 1,
    ayah: 1,
    path: 'q$quality/1_1.mp3',
    bytes: 1,
    sha256: syntheticHash(),
    duration: null,
  ),
  uri: Uri.parse(
    local ? 'file:///synthetic/q$quality' : 'https://example.invalid/q$quality',
  ),
  local: local,
);

void main() {
  late FakeRecitationRepository recitations;
  late InMemoryDownloadSettingsRepository settings;
  late Set<int> onDevice;

  setUp(() {
    recitations = FakeRecitationRepository(syntheticCatalogue().recitations)
      ..answers = (id, surah, ayah, quality) =>
          Ok(_audio(quality, local: onDevice.contains(quality)));
    settings = InMemoryDownloadSettingsRepository();
    onDevice = {};
  });

  Future<Uri?> locate({PlaybackSource? source}) async {
    final recitation = recitations.recitations.first.recitation;
    final found = await recitationLocator(
      recitations: recitations,
      settings: settings,
    )(recitation, source ?? AyahFile(_ayah));
    return found?.uri;
  }

  test('plays the chosen quality from the device when it is there', () async {
    settings = InMemoryDownloadSettingsRepository(qualities: {_id: 64});
    onDevice = {64, 128};

    expect(await locate(), Uri.parse('file:///synthetic/q64'));
  });

  test('plays the highest quality when none was chosen', () async {
    onDevice = {64, 128};

    expect(await locate(), Uri.parse('file:///synthetic/q128'));
  });

  test('falls back to a quality that is downloaded', () async {
    settings = InMemoryDownloadSettingsRepository(qualities: {_id: 128});
    onDevice = {64};

    expect(await locate(), Uri.parse('file:///synthetic/q64'));
  });

  test('streams the chosen quality when none is downloaded', () async {
    settings = InMemoryDownloadSettingsRepository(qualities: {_id: 64});

    final recitation = recitations.recitations.first.recitation;
    final found = await recitationLocator(
      recitations: recitations,
      settings: settings,
    )(recitation, AyahFile(_ayah));

    expect(found?.uri, Uri.parse('https://example.invalid/q64'));
    expect(found?.streamed, isTrue);
  });

  test('finds a surah file for a surah segment', () async {
    onDevice = {128};

    expect(
      await locate(source: const SurahFile(1)),
      Uri.parse('file:///synthetic/q128'),
    );
    expect(recitations.calls.single.$3, isNull);
  });

  test('finds nothing when the recitation has no such file', () async {
    recitations.answers = (id, _, _, _) => Failure(RecitationNotListed(id));

    expect(await locate(), isNull);
  });

  group('a recitation whose pack is not installed', () {
    late bool installed;
    late List<String> prepared;

    setUp(() {
      installed = false;
      prepared = [];
      recitations.answers = (id, surah, ayah, quality) => installed
          ? Ok(_audio(quality, local: false))
          : Failure(RecitationPackNotInstalled(id, 'synthetic-recitation'));
    });

    Future<LocatedAudio?> locateWith(Result<void> Function() outcome) {
      final recitation = recitations.recitations.first.recitation;
      return recitationLocator(
        recitations: recitations,
        settings: settings,
        prepare: (id) async {
          prepared.add(id);
          final result = outcome();
          if (result is Ok<void>) installed = true;
          return result;
        },
      )(recitation, AyahFile(_ayah));
    }

    test('has its pack prepared once, then streams', () async {
      final found = await locateWith(() => const Ok(null));

      expect(prepared, [_id]);
      expect(found?.uri, Uri.parse('https://example.invalid/q128'));
      expect(found?.streamed, isTrue);
    });

    for (final (name, failure, error) in [
      (
        'waits for a network',
        const RecitationPackNotReady('synthetic', connection: true),
        PlayerError.connectionFailed,
      ),
      (
        'did not arrive',
        const DownloadFailed('synthetic', 'manifest.json'),
        PlayerError.connectionFailed,
      ),
      (
        'is not on the server',
        const DownloadFailed('synthetic', 'manifest.json', statusCode: 404),
        PlayerError.fileMissing,
      ),
      (
        'is gone from the server',
        const DownloadFailed('synthetic', 'manifest.json', statusCode: 410),
        PlayerError.fileMissing,
      ),
      (
        'is refused by the server',
        const DownloadFailed('synthetic', 'manifest.json', statusCode: 403),
        PlayerError.playbackFailed,
      ),
      (
        'meets a server error',
        const DownloadFailed('synthetic', 'manifest.json', statusCode: 503),
        PlayerError.playbackFailed,
      ),
      (
        'is redirected where it may not go',
        RedirectRefused(
          'synthetic',
          from: Uri.parse('https://example.invalid/a'),
          to: Uri.parse('http://example.invalid/b'),
        ),
        PlayerError.playbackFailed,
      ),
      (
        'waits for space',
        const RecitationPackNotReady('synthetic', connection: false),
        PlayerError.playbackFailed,
      ),
      (
        'failed its check',
        const ManifestRejected('synthetic'),
        PlayerError.playbackFailed,
      ),
    ]) {
      test('says why when its pack $name', () async {
        await expectLater(
          locateWith(() => Failure(failure)),
          throwsA(
            isA<AudioUnavailable>().having((u) => u.error, 'error', error),
          ),
        );
        expect(prepared, [_id]);
      });
    }

    test('finds nothing when it is no longer listed', () async {
      final found = await locateWith(
        () => const Failure(RecitationNotListed(_id)),
      );

      expect(prepared, [_id]);
      expect(found, isNull);
    });

    test('finds nothing without a way to prepare it', () async {
      final recitation = recitations.recitations.first.recitation;

      expect(
        await recitationLocator(recitations: recitations, settings: settings)(
          recitation,
          AyahFile(_ayah),
        ),
        isNull,
      );
    });
  });

  test('prepares nothing for a recitation whose pack is installed', () async {
    var prepared = 0;
    final recitation = recitations.recitations.first.recitation;
    await recitationLocator(
      recitations: recitations,
      settings: settings,
      prepare: (_) async {
        prepared++;
        return const Ok(null);
      },
    )(recitation, AyahFile(_ayah));

    expect(prepared, 0);
  });

  test(
    'finds nothing for the reciter\'s own basmala, which is not served yet',
    () async {
      expect(await locate(source: const BasmalaFile()), isNull);
    },
  );
}
