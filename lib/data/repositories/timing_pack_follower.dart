import 'dart:async';

import '../../domain/models/install_job.dart';
import '../../domain/models/pack_manifest.dart';
import '../../utils/result.dart';
import 'catalogue_repository.dart';
import 'pack_install_repository.dart';

/// Keeps each recitation's timing pack with its recitation pack (`SY-02`,
/// D-221 (4)): the user never asks for a timing pack, which no list shows.
///
/// When the catalogue names a timing pack for a listed recitation whose pack
/// is installed at the catalogue's version, and that timing pack is not
/// installed at the catalogue's version nor queued, it is installed over any
/// network, as the recitation's small pack is (D-227 (2)). Each version is
/// asked for once per install of its recitation pack, so a refused install
/// is not retried in a loop; a failed one is retried, and its failed job
/// cleared, when the recitation pack is installed again (D-242 (2)).
/// A timing pack whose recitation pack is no longer installed nor queued is
/// deleted, once a session: it serves nothing, and nothing else would delete
/// it; a recitation pack installed again then brings it back. A recitation
/// pack rolled back to a version the timing pack does not name keeps it, and
/// plays with ayah highlighting only (D-221 (3)).
final class TimingPackFollower {
  TimingPackFollower({required this._catalogue, required this._installs});

  final CatalogueRepository _catalogue;
  final PackInstallRepository _installs;

  final _asked = <(String, int)>{};
  final _deleting = <String>{};
  bool _ready = false;
  bool _disposed = false;

  /// Follows the catalogue and the installer once the installer has
  /// started.
  void start() {
    _catalogue.addListener(_sync);
    _installs.addListener(_sync);
    unawaited(
      _installs.started.then((_) {
        _ready = true;
        _sync();
      }),
    );
  }

  void dispose() {
    _disposed = true;
    _catalogue.removeListener(_sync);
    _installs.removeListener(_sync);
  }

  void _sync() {
    if (!_ready || _disposed) return;
    final installed = {for (final pack in _installs.installed) pack.id: pack};
    final queued = {for (final job in _installs.jobs) job.request.packId};
    final failed = {
      for (final job in _installs.jobs)
        if (job.state is InstallFailed) job.request.packId,
    };
    for (final pack in installed.values) {
      final recitationPack = pack.manifest.kind == PackKind.timing
          ? pack.manifest.recitationPack.id
          : null;
      if (recitationPack != null &&
          !installed.containsKey(recitationPack) &&
          !queued.contains(recitationPack) &&
          !queued.contains(pack.id) &&
          _deleting.add(pack.id)) {
        _asked.removeWhere((asked) => asked.$1 == pack.id);
        unawaited(
          _installs.delete(pack.id).then((result) {
            // A delete that failed is not tried again this session.
            if (result is Ok<void>) _deleting.remove(pack.id);
          }),
        );
      }
    }
    final catalogue = _catalogue.catalogue;
    if (catalogue == null) return;
    for (final recitation in catalogue.listedRecitations) {
      final timingId = recitation.timingPackId;
      final timing = timingId == null ? null : catalogue.pack(timingId);
      final recitationPack = catalogue.pack(recitation.packId);
      if (timing == null || recitationPack == null) continue;
      if (installed[recitation.packId]?.version != recitationPack.version) {
        _asked.removeWhere((asked) => asked.$1 == timing.id);
        continue;
      }
      if ((installed[timing.id]?.version ?? 0) >= timing.version ||
          (queued.contains(timing.id) && !failed.contains(timing.id)) ||
          !_asked.add((timing.id, timing.version))) {
        continue;
      }
      unawaited(_installs.install(timing.installRequest(wifiOnly: false)));
    }
  }
}
