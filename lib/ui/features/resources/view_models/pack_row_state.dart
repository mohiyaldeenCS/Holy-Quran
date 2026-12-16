import 'package:holyquran/domain/models/catalogue_entry.dart';
import 'package:holyquran/domain/models/install_job.dart';
import 'package:holyquran/domain/models/resource_state.dart';

/// The alert a row shows beside its state.
enum PackRowAlert {
  /// The pack failed a check, at install or at run time (PRD §9.5).
  integrity,

  /// A file of the last install job did not arrive.
  connection,

  /// The last rollback of the pack did not happen (`OF-06`).
  rollbackFailed,

  /// The job is stopped because the device lacks the space for it.
  lowSpace,
}

/// One pack of the resource manager: the catalogue's entry joined with the
/// installer, and whether its installed copy failed its run-time check.
final class PackRowState {
  const PackRowState(
    this.resource, {
    required this.integrityFailed,
    this.previousVersion,
    this.rollbackFailed = false,
    this.lastProgress = 0,
    this._bytesToFetch,
  });

  final Resource resource;
  final bool integrityFailed;

  /// The version kept on the device beside the installed one; null when
  /// there is none (`OF-06`).
  final int? previousVersion;

  /// The user's last rollback of this pack failed.
  final bool rollbackFailed;

  /// How far the job had got when it last fetched, which the row keeps
  /// showing while the job waits for its network.
  final double lastProgress;

  final int? _bytesToFetch;

  CatalogueEntry get entry => resource.entry;

  /// The size the row shows: what a download of the entry would fetch now,
  /// which for a pages pack an update lowers by the parts the device holds;
  /// the entry's whole size where nothing is reused.
  int get bytes => _bytesToFetch ?? entry.bytes;

  ResourceState get state => resource.state;

  /// From 0 to 1 while downloading, 0 while the size is not known, [lastProgress]
  /// while the job waits for its network, and 1 once every file has arrived
  /// and is being verified.
  double get progress => switch (state) {
    ResourceDownloading(
      job: InstallDownloading(:final progress) ||
          InstallPaused(:final progress),
    ) =>
      progress.fraction ?? 0,
    ResourceDownloading(job: InstallVerifying()) => 1,
    ResourceDownloading(job: InstallWaitingForNetwork()) => lastProgress,
    _ => 0,
  };

  /// The job waits for a network, or for Wi-Fi when its `wifiOnly` is set.
  InstallWaitingForNetwork? get waiting => switch (state) {
    ResourceDownloading(job: final InstallWaitingForNetwork waiting) => waiting,
    _ => null,
  };

  /// A job that can be stopped: it waits, fetches or has not started.
  bool get canStop => switch (state) {
    ResourceDownloading(
      job: InstallQueued() ||
          InstallWaitingForNetwork() ||
          InstallDownloading(),
    ) =>
      true,
    _ => false,
  };

  /// A job the user stopped, or that stopped for low space, holds the queue
  /// until it is resumed.
  bool get canResume => switch (state) {
    ResourceDownloading(job: InstallPaused() || InstallStoppedLowSpace()) =>
      true,
    _ => false,
  };

  /// The catalogue has a newer version than the installed one (`OF-06`).
  bool get canUpdate => state is ResourceUpdateAvailable;

  /// An older version kept on the device can come back, while no job runs
  /// (`OF-06`). A kept version that is newer than the installed one is what
  /// a rollback left behind: the update brings it back.
  bool get canRollback => switch ((state, previousVersion)) {
    (ResourceDownloaded(:final version), final previous?) => previous < version,
    (ResourceUpdateAvailable(:final installedVersion), final previous?) =>
      previous < installedVersion,
    _ => false,
  };

  PackRowAlert? get alert {
    if (integrityFailed) return PackRowAlert.integrity;
    if (rollbackFailed) return PackRowAlert.rollbackFailed;
    if (state case ResourceDownloading(job: InstallStoppedLowSpace())) {
      return PackRowAlert.lowSpace;
    }
    return switch (resource.failure) {
      ManifestRejected() ||
      FileRejected() ||
      VerificationFailed() ||
      SignatureNotChecked() => PackRowAlert.integrity,
      DownloadFailed() => PackRowAlert.connection,
      _ => null,
    };
  }
}

/// Remembers how far each pack's job got, because a job that waits for its
/// network carries no progress of its own: the row would fall back to zero.
final class DownloadProgressMemory {
  final _fractions = <String, double>{};

  /// The fraction of [resource]'s job to draw now. Call it each time the row
  /// is built; it forgets a pack once it has no job.
  double of(Resource resource) {
    final id = resource.entry.id;
    final fraction = switch (resource.state) {
      ResourceDownloading(
        job: InstallDownloading(:final progress) ||
            InstallPaused(:final progress),
      ) =>
        progress.fraction ?? 0,
      ResourceDownloading(job: InstallVerifying()) => 1.0,
      ResourceDownloading() => _fractions[id] ?? 0,
      _ => null,
    };
    if (fraction == null) {
      _fractions.remove(id);
      return 0;
    }
    return _fractions[id] = fraction;
  }
}
