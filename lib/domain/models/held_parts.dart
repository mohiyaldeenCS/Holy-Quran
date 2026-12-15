import 'pack_manifest.dart';

/// The parts of a pages pack that versions already on the device hold, found
/// by SHA-256 and size (docs/CONTENT_PACKS.md, "Install, update and
/// rollback"). The installer copies from them and the catalogue's size
/// leaves them out, both through this one rule, so the size shown is what is
/// fetched.
final class HeldParts {
  final _parts = <String, (String origin, PackFile file)>{};

  /// Adds the files of [manifest], found at [origin]; the first to hold a
  /// part keeps it, so add the active version before the rollback copy.
  void add(String origin, PackManifest manifest) {
    for (final file in manifest.files) {
      _parts.putIfAbsent(file.sha256, () => (origin, file));
    }
  }

  /// The part with this [sha256] and [bytes], with the origin it was added
  /// under, or null when no version holds it.
  ({String origin, PackFile file})? find(String sha256, int bytes) {
    final held = _parts[sha256];
    if (held == null || held.$2.bytes != bytes) return null;
    return (origin: held.$1, file: held.$2);
  }
}
