import 'package:flutter/foundation.dart';

import '../../domain/models/pack_failure.dart';
import '../../domain/models/pack_font_state.dart';
import '../../domain/models/pack_manifest.dart';
import '../../domain/models/verified_pack.dart';
import '../../utils/result.dart';
import '../services/pack_font_service.dart';

/// The font a text pack carries (format 3). Text of the pack is to be drawn
/// only once [state] is [PackFontLoaded]; before that, and when loading
/// failed, it is not to be shown, so that it never paints in a fallback font.
/// The app gives its state to Quran text through `QuranFontScope`. The state
/// is that of the last load; the cache of loads is per pack id and version.
abstract interface class PackFontRepository implements Listenable {
  PackFontState get state;
}

/// Loads the font of a verified pack once, through a [PackFontService].
final class LocalPackFontRepository extends ChangeNotifier
    implements PackFontRepository {
  LocalPackFontRepository({
    required this._service,
    required Set<String> reservedFamilies,
  }) : _reservedFamilies = {for (final f in reservedFamilies) _key(f)};

  final PackFontService _service;

  /// The families the app bundles, as [_key] writes them. A pack's font may
  /// not take one: it would replace the bundled font for every text drawn in
  /// it. The engine matches families ASCII-case-insensitively, so this does.
  final Set<String> _reservedFamilies;

  @override
  PackFontState get state => _state;

  static String _key(String family) {
    final trimmed = family.trim();
    final buffer = StringBuffer();
    for (final unit in trimmed.codeUnits) {
      buffer.writeCharCode(unit >= 0x41 && unit <= 0x5A ? unit + 0x20 : unit);
    }
    return buffer.toString();
  }

  PackFontState _state = const PackFontLoading();
  final _loading = <(String, int), Future<Result<PackFont>>>{};

  /// Reads, checks and registers the font of [pack], and returns its manifest
  /// entry. A second call for the same pack id and version returns the first
  /// call's result; another pack is loaded in its own right. Fails with
  /// [UnsupportedPackFormat] when the pack carries no font file, with
  /// [FileHashMismatch] when the file is missing or is not the one the
  /// manifest names by hash, with [ManifestUnreadable] when the family is empty
  /// or a reserved one, and with [FontRejected] when the engine refuses the
  /// font by throwing anything; the state is then [PackFontFailed].
  Future<Result<PackFont>> load(VerifiedPack pack) => _loading.putIfAbsent((
    pack.manifest.id,
    pack.manifest.version,
  ), () => _load(pack));

  Future<Result<PackFont>> _load(VerifiedPack pack) async {
    final manifest = pack.manifest;
    final font = manifest.kind == PackKind.text ? manifest.font : null;
    final file = font?.file;
    if (font == null || file == null) {
      return _fail(UnsupportedPackFormat(manifest.id, manifest.formatVersion));
    }
    final key = _key(font.family);
    if (key.isEmpty || _reservedFamilies.contains(key)) {
      return _fail(ManifestUnreadable(manifest.id, 'font family not allowed'));
    }
    try {
      await _service.load(
        directory: pack.directory,
        file: file,
        family: font.family,
        sha256: font.sha256,
      );
    } on FileHashMismatch catch (failure) {
      return _fail(FileHashMismatch(manifest.id, failure.file));
    } catch (error) {
      // The engine may throw an Error or any object; all are a failed pack.
      return _fail(FontRejected(manifest.id, '$error'));
    }
    _state = PackFontLoaded(font.family);
    notifyListeners();
    return Ok(font);
  }

  Result<PackFont> _fail(PackFailure failure) {
    _state = PackFontFailed(failure);
    notifyListeners();
    return Failure(failure);
  }
}
