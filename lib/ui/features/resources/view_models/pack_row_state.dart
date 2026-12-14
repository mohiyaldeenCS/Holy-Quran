import 'package:holyquran/domain/models/catalogue_entry.dart';
import 'package:holyquran/domain/models/install_job.dart';
import 'package:holyquran/domain/models/resource_state.dart';

/// The alert a row shows beside its state.
enum PackRowAlert {
  /// The pack failed a check, at install or at run time (PRD §9.5).
  integrity,

  /// A file of the last install job did not arrive.
  connection,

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
  });

  final Resource resource;
  final bool integrityFailed;

  /// The version kept on the device beside the installed one; null when
  /// there is none (`OF-06`).
  final int? previousVersion;

  CatalogueEntry get entry => resource.entry;

  ResourceState get state => resource.state;

  /// From 0 to 1 while downloading, 0 while the size is not known, and 1
  /// once every file has arrived and is being verified.
  double get progress => switch (state) {
    ResourceDownloading(
      job: InstallDownloading(:final progress) ||
          InstallPaused(:final progress),
    ) =>
      progress.fraction ?? 0,
    ResourceDownloading(job: InstallVerifying()) => 1,
    _ => 0,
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

  /// A kept previous version can come back, while no job runs (`OF-06`).
  bool get canRollback =>
      previousVersion != null &&
      (state is ResourceDownloaded || state is ResourceUpdateAvailable);

  PackRowAlert? get alert {
    if (integrityFailed) return PackRowAlert.integrity;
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
