import 'dart:typed_data';

import 'package:holyquran/data/services/share_service.dart';
import 'package:holyquran/utils/result.dart';

/// A [ShareService] that records what it is asked to share. A test sets
/// [failure] to make every call fail.
final class FakeShareService implements ShareService {
  /// The PNG bytes and file name of each image shared, in order.
  final images = <(Uint8List, String)>[];

  /// Each text shared, in order.
  final texts = <String>[];

  Exception? failure;

  @override
  Future<Result<void>> shareImage(
    Uint8List png, {
    required String fileName,
  }) async {
    images.add((png, fileName));
    return _answer();
  }

  @override
  Future<Result<void>> shareText(String text) async {
    texts.add(text);
    return _answer();
  }

  Result<void> _answer() => switch (failure) {
    final error? => Failure(error),
    null => const Ok(null),
  };
}
