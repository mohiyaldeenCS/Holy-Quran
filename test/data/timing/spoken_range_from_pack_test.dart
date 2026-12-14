import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/data/models/pack_manifest_json.dart';
import 'package:holyquran/data/repositories/local_pack_repository.dart';
import 'package:holyquran/data/repositories/spoken_range_repository.dart';
import 'package:holyquran/data/repositories/word_timing_repository.dart';
import 'package:holyquran/data/services/manifest_signature.dart';
import 'package:holyquran/data/services/pack_file_service.dart';
import 'package:holyquran/domain/models/catalogue.dart';
import 'package:holyquran/domain/models/catalogue_entry.dart';
import 'package:holyquran/domain/models/install_job.dart';
import 'package:holyquran/domain/models/installed_pack.dart';
import 'package:holyquran/domain/models/pack_integrity.dart';
import 'package:holyquran/domain/models/pack_manifest.dart';
import 'package:holyquran/domain/models/playback_plan.dart';
import 'package:holyquran/domain/models/playback_range.dart';
import 'package:holyquran/domain/models/playback_segment.dart';
import 'package:holyquran/domain/models/player_state.dart';
import 'package:holyquran/domain/models/quran_address.dart';
import 'package:holyquran/domain/models/recitation.dart';
import 'package:holyquran/domain/models/repeat_mode.dart';
import 'package:holyquran/domain/models/spoken_range.dart';
import 'package:holyquran/utils/result.dart';

import '../../../testing/fakes/fake_player_repository.dart';
import 'timing_manifests.dart';
import 'timing_pack_fixture.dart';

// The words spoken, read from a synthetic timing pack on disk through the
// production reader and its bindings (D-221 (3), (4)): the player's
// position in the ayah's file picks the segment, and a recitation pack of
// another version than the timing pack names gives none.

const _recitationId = 'synthetic-recitation';

RemoteFile _remote() => RemoteFile(
  url: Uri.parse('https://example.invalid/x'),
  sha256: 'a' * 64,
  bytes: 10,
);

CatalogueEntry _entry(String id, PackKind kind, {String? times}) =>
    CatalogueEntry(
      id: id,
      kind: kind,
      version: 1,
      title: 'Synthetic title',
      manifest: _remote(),
      signature: null,
      files: {'data.sqlite': _remote()},
      source: 'Synthetic source',
      changes: 'Synthetic changes',
      role: null,
      timesRecitationPack: times,
    );

final _recitation = Recitation(
  id: _recitationId,
  reciter: 'Synthetic reciter',
  riwaya: 'hafs',
  style: 'Synthetic style',
  unit: RecitationUnit.ayah,
  hasWordTiming: true,
  rightsComplete: true,
);

final _catalogue = Catalogue(
  date: '2026-12-14',
  packs: [
    _entry(timingRecitationPackId, PackKind.recitation),
    _entry(timingPackId, PackKind.timing, times: timingRecitationPackId),
  ],
  recitations: [
    CatalogueRecitation(
      recitation: _recitation,
      qualities: [64],
      packId: timingRecitationPackId,
      timingPackId: timingPackId,
    ),
  ],
);

PlayerState _playing(QuranAddress ayah, int atMs) => PlayerState(
  plan: PlaybackPlan(
    recitation: _recitation,
    range: SingleAyah(ayah),
    repeat: RepeatMode.once,
    silence: Duration.zero,
    continuesToNextSurah: false,
    hasAyahBoundaries: true,
    segments: const [],
  ),
  segment: PlaybackSegment(
    kind: SegmentKind.ayah,
    address: ayah,
    source: AyahFile(ayah),
    repeat: 1,
  ),
  segmentIndex: 0,
  ayah: ayah,
  position: Duration(milliseconds: atMs),
);

void main() {
  late Directory root;
  late Directory pack;

  setUpAll(() async {
    root = await Directory.systemTemp.createTemp('spoken_range_from_pack');
    pack = await buildTimingPack(root);
  });
  tearDownAll(() => root.delete(recursive: true));

  Future<SpokenRangeRepository> spokenOver(
    FakePlayerRepository player, {
    int recitationVersion = 1,
  }) async {
    final manifest = switch (parsePackManifest(
      File('${pack.path}/manifest.json').readAsBytesSync(),
      pack: pack.path,
    )) {
      Ok(:final value) => value,
      Failure(:final error) => throw StateError('$error'),
    };
    final timing = PackWordTimingRepository(
      catalogue: () => _catalogue,
      installed: () => [
        InstalledPack(
          manifest: syntheticRecitationManifest(
            id: timingRecitationPackId,
            version: recitationVersion,
          ),
          directory: '${root.path}/none',
          previousVersion: null,
        ),
        InstalledPack(
          manifest: manifest,
          directory: pack.path,
          previousVersion: null,
        ),
      ],
      textPacks: () => [syntheticTextManifest(id: timingTextPackId)],
      changes: ValueNotifier(0),
      verify: const LocalPackRepository(
        files: PackFileService(),
        signatures: SignatureNotConfigured(),
      ).verify,
      integrityOf: (_) => const IntegrityOk(),
      report: (_, _, _) {},
    );
    addTearDown(timing.close);
    final spoken = PlayerSpokenRangeRepository(player: player, timing: timing);
    addTearDown(spoken.dispose);
    return spoken;
  }

  /// Waits, in real time, for the pack's first read and check.
  Future<void> settled(SpokenRangeRepository spoken, bool Function() done) {
    final clock = Stopwatch()..start();
    return Future.doWhile(() async {
      if (done()) return false;
      if (clock.elapsed > const Duration(seconds: 20)) {
        throw TestFailure('the spoken range was not read within 20 s');
      }
      await Future<void>.delayed(const Duration(milliseconds: 10));
      return true;
    });
  }

  test('the segment at the position of a paused player is spoken', () async {
    final player = FakePlayerRepository();
    addTearDown(player.dispose);
    final spoken = await spokenOver(player);
    final ayah = QuranAddress('hafs', 1, 1);

    player.state = _playing(ayah, 700);
    await settled(spoken, () => spoken.value != null);
    expect(spoken.value, SpokenRange(ayah: ayah, firstWord: 2, lastWord: 3));

    final gap = QuranAddress('hafs', 2, 5);
    player.state = _playing(gap, 320);
    await settled(spoken, () => spoken.value == null);
    player.state = _playing(gap, 360);
    await settled(spoken, () => spoken.value != null);
    expect(spoken.value, SpokenRange(ayah: gap, firstWord: 3, lastWord: 4));
  });

  test('an ayah the pack does not time speaks no word', () async {
    final player = FakePlayerRepository();
    addTearDown(player.dispose);
    final spoken = await spokenOver(player);
    final timed = QuranAddress('hafs', 1, 2);

    player.state = _playing(QuranAddress('hafs', 1, 3), 100);
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(spoken.value, isNull);
    player.state = _playing(timed, 100);
    await settled(spoken, () => spoken.value != null);
    expect(spoken.value, SpokenRange(ayah: timed, firstWord: 1, lastWord: 2));
  });

  test('a recitation pack of another version than the timing names speaks '
      'no word', () async {
    final player = FakePlayerRepository();
    addTearDown(player.dispose);
    final spoken = await spokenOver(player, recitationVersion: 2);

    player.state = _playing(QuranAddress('hafs', 1, 1), 700);
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(spoken.value, isNull);
  });
}
