import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/data/repositories/timing_pack_follower.dart';
import 'package:holyquran/domain/models/install_job.dart';
import 'package:holyquran/domain/models/installed_pack.dart';
import 'package:holyquran/domain/models/pack_manifest.dart';
import 'package:holyquran/utils/result.dart';

import '../../../testing/fakes/fake_catalogue_repository.dart';
import '../../../testing/fakes/fake_pack_install_repository.dart';
import '../timing/timing_manifests.dart';

// The timing pack of a recitation installs with its recitation pack, over
// any network, and goes with it (SY-02, D-221 (4), D-227 (2)).

const _recitationPack = 'synthetic-recitation';

InstalledPack _installed(PackManifest manifest) => InstalledPack(
  manifest: manifest,
  directory: '/synthetic/packs/${manifest.id}/${manifest.version}',
  previousVersion: null,
);

InstalledPack _recitation({int version = 1}) => _installed(
  syntheticRecitationManifest(id: _recitationPack, version: version),
);

InstalledPack _timing({int version = 1}) => _installed(
  syntheticTimingManifest(
    id: syntheticTimingPackId,
    version: version,
    recitationId: _recitationPack,
  ),
);

void main() {
  late FakeCatalogueRepository catalogue;
  late FakePackInstallRepository installs;
  late List<InstallRequest> requests;

  setUp(() {
    catalogue = FakeCatalogueRepository(syntheticCatalogue(timing: true));
    installs = FakePackInstallRepository();
    requests = [];
    installs.installs = (request) {
      requests.add(request);
      return Failure(AlreadyQueued(request.packId));
    };
    addTearDown(catalogue.dispose);
    addTearDown(installs.dispose);
  });

  Future<TimingPackFollower> follow() async {
    final follower = TimingPackFollower(
      catalogue: catalogue,
      installs: installs,
    )..start();
    addTearDown(follower.dispose);
    await pumpEventQueue();
    return follower;
  }

  test('installs the timing pack once the recitation pack is installed, '
      'over any network', () async {
    await follow();
    expect(requests, isEmpty);

    installs.installed = [_recitation()];
    await pumpEventQueue();

    expect(
      [for (final r in requests) (r.packId, r.version, r.wifiOnly)],
      [(syntheticTimingPackId, 1, false)],
    );
    expect(requests.single.recitationPack, _recitationPack);
  });

  test('waits for the installer to start', () async {
    installs.installed = [_recitation()];
    final follower = TimingPackFollower(
      catalogue: catalogue,
      installs: installs,
    )..start();
    addTearDown(follower.dispose);
    installs.notifyListeners();
    expect(requests, isEmpty);

    await pumpEventQueue();
    expect(requests, hasLength(1));
  });

  test('installs nothing for a recitation pack of another version than the '
      'catalogue\'s, whose timing would not bind', () async {
    installs.installed = [_recitation(version: 2)];
    await follow();
    expect(requests, isEmpty);
  });

  test('installs nothing when the catalogue names no timing pack', () async {
    catalogue.catalogue = syntheticCatalogue();
    installs.installed = [_recitation()];
    await follow();
    expect(installs.calls, isEmpty);
  });

  test('leaves a timing pack at the catalogue\'s version, and updates an '
      'older one', () async {
    installs.installed = [_recitation(), _timing()];
    await follow();
    expect(requests, isEmpty);

    installs.installed = [_recitation(), _timing(version: 0)];
    await pumpEventQueue();
    expect([for (final r in requests) r.packId], [syntheticTimingPackId]);
  });

  // The installer keeps a failed job listed until the pack is asked again.
  void failInstalls() {
    installs.installs = (request) {
      requests.add(request);
      final failure = DownloadFailed(request.packId, 'timing.sqlite');
      installs.jobs = [InstallJob(request, InstallFailed(failure))];
      return Failure(failure);
    };
  }

  test('asks once per install of the recitation pack, also when the install '
      'fails', () async {
    failInstalls();
    installs.installed = [_recitation()];
    await follow();
    installs.notifyListeners();
    catalogue.catalogue = syntheticCatalogue(timing: true);
    await pumpEventQueue();

    expect(installs.jobs.single.state, isA<InstallFailed>());
    expect(requests, hasLength(1));
  });

  test('asks again for a timing pack that failed once its recitation pack is '
      'installed again', () async {
    failInstalls();
    installs.installed = [_recitation()];
    await follow();
    expect(requests, hasLength(1));

    final results = <Result<InstalledPack>>[];
    installs.installs = (request) {
      requests.add(request);
      installs.jobs = [];
      final result = Ok(_timing());
      results.add(result);
      return result;
    };
    installs.installed = [];
    await pumpEventQueue();
    expect(requests, hasLength(1));

    installs.installed = [_recitation()];
    await pumpEventQueue();
    installs.installed = [_recitation(), _timing()];
    await pumpEventQueue();

    expect(
      [for (final r in requests) r.packId],
      [syntheticTimingPackId, syntheticTimingPackId],
    );
    expect(results.single, isA<Ok<InstalledPack>>());
  });

  test('asks nothing while a job for the timing pack is queued', () async {
    installs.installed = [_recitation()];
    installs.jobs = [
      InstallJob(
        catalogue.catalogue!
            .pack(syntheticTimingPackId)!
            .installRequest(wifiOnly: false),
        const InstallQueued(),
      ),
    ];
    await follow();
    expect(requests, isEmpty);
  });

  test('deletes a timing pack whose recitation pack is gone, once', () async {
    installs.installed = [_recitation(), _timing()];
    await follow();
    expect(installs.calls, isEmpty);

    installs.installed = [_timing()];
    installs.notifyListeners();
    await pumpEventQueue();

    expect(installs.calls, [('delete', syntheticTimingPackId)]);
  });

  test('brings the timing pack back when the recitation pack is installed '
      'again after a delete', () async {
    installs.installed = [_recitation()];
    await follow();
    installs.installed = [_recitation(), _timing()];
    await pumpEventQueue();
    requests.clear();

    installs.installed = [_timing()];
    await pumpEventQueue();
    installs.installed = [];
    installs.installed = [_recitation()];
    await pumpEventQueue();

    expect(installs.calls, contains(('delete', syntheticTimingPackId)));
    expect([for (final r in requests) r.packId], [syntheticTimingPackId]);
  });

  test('keeps the timing pack while its recitation pack is queued, as a '
      'download again does', () async {
    installs.installed = [_timing()];
    installs.jobs = [
      InstallJob(
        catalogue.catalogue!
            .pack(_recitationPack)!
            .installRequest(wifiOnly: false),
        const InstallQueued(),
      ),
    ];
    await follow();
    expect(installs.calls, isEmpty);
  });

  test('tries a delete that failed no more this session', () async {
    installs.deletes = (packId) => Failure(InstallCancelled(packId));
    installs.installed = [_timing()];
    await follow();
    installs.notifyListeners();
    await pumpEventQueue();

    expect(installs.calls, [('delete', syntheticTimingPackId)]);
  });

  test('does nothing once disposed', () async {
    final follower = await follow();
    follower.dispose();
    installs.installed = [_recitation()];
    await pumpEventQueue();
    expect(installs.calls, isEmpty);
  });
}
