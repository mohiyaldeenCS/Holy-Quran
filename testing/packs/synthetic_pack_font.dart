import 'dart:io';

import 'package:flutter/services.dart';

import 'synthetic_pack.dart';

/// The family a synthetic format 3 pack's font is registered under in tests.
const syntheticPackFontFamily = 'Synthetic Pack Font';

/// Registers a copy of the app's OFL Quran font under
/// [syntheticPackFontFamily], standing for a format 3 pack's own font, which
/// the repository does not hold (D-206 (2)). Run from the repository root.
Future<void> registerSyntheticPackFont() async {
  final loader = FontLoader(
    syntheticPackFontFamily,
  )..addFont(File(amiriQuranFontPath).readAsBytes().then(ByteData.sublistView));
  await loader.load();
}
