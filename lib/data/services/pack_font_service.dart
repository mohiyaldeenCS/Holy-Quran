import 'dart:io';

import 'package:crypto/crypto.dart' as crypto;
import 'package:flutter/services.dart';

import '../../domain/models/pack_failure.dart';
import 'pack_file_service.dart';

/// Makes the font bytes known to the engine under [family].
typedef FontRegistrar = Future<void> Function(String family, Uint8List bytes);

/// Registers [bytes] under [family] with Flutter's [FontLoader].
Future<void> registerWithFontLoader(String family, Uint8List bytes) {
  final loader = FontLoader(family)
    ..addFont(Future.value(ByteData.sublistView(bytes)));
  return loader.load();
}

/// The font file of a text pack, kept beside the pack outside its `files`
/// (docs/CONTENT_PACKS.md, format 3). It reads the file once, checks the bytes
/// it read against the manifest's SHA-256 and registers those same bytes, so
/// that no other bytes than the signed ones are ever drawn with.
class PackFontService {
  const PackFontService({
    this._files = const PackFileService(),
    this._register = registerWithFontLoader,
  });

  final PackFileService _files;
  final FontRegistrar _register;

  /// Registers the font file [file] of the pack in [directory] under
  /// [family]. Throws [FileHashMismatch], naming [directory], when the file is
  /// missing, unreadable, or does not have the SHA-256 [sha256]; nothing is
  /// registered then. An error of the registration itself is not caught.
  Future<void> load({
    required String directory,
    required String file,
    required String family,
    required String sha256,
  }) async {
    final Uint8List? bytes;
    try {
      bytes = await _files.readIfExists('$directory/$file');
    } on FileSystemException {
      throw FileHashMismatch(directory, file);
    }
    if (bytes == null || _hashOf(bytes) != sha256) {
      throw FileHashMismatch(directory, file);
    }
    await _register(family, bytes);
  }

  static String _hashOf(Uint8List bytes) =>
      crypto.sha256.convert(bytes).toString();
}
