import 'dart:convert';

import 'package:flutter/services.dart';

import '../../utils/result.dart';

/// The font families the app bundles, as the build lists them in the
/// `FontManifest.json` of its asset bundle.
class BundledFontService {
  const BundledFontService({this._bundle});

  final AssetBundle? _bundle;

  /// The declared family names. Fails with a [FormatException] when the
  /// manifest is missing or is not a list of entries that each name a family.
  Future<Result<Set<String>>> families() async {
    try {
      final decoded = jsonDecode(
        await (_bundle ?? rootBundle).loadString('FontManifest.json'),
      );
      return Ok({
        for (final entry in decoded as List<Object?>)
          (entry! as Map<String, Object?>)['family']! as String,
      });
    } catch (error) {
      return Failure(FormatException('FontManifest.json unreadable: $error'));
    }
  }
}
