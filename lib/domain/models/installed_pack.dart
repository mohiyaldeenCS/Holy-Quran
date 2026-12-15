import 'pack_manifest.dart';

/// The active version of an installed pack. [previousVersion] is kept on the
/// device for a rollback; null when there is none, and [keptBytes] is what
/// that copy takes of the device's storage (`OF-03`), 0 without one.
final class InstalledPack {
  const InstalledPack({
    required this.manifest,
    required this.directory,
    required this.previousVersion,
    this.keptBytes = 0,
  });

  final PackManifest manifest;
  final String directory;
  final int? previousVersion;
  final int keptBytes;

  String get id => manifest.id;
  int get version => manifest.version;
}
