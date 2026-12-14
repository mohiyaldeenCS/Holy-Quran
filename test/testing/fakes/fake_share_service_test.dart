import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/utils/result.dart';

import '../../../testing/fakes/fake_share_service.dart';

void main() {
  test('records what it shares, in order', () async {
    final share = FakeShareService();
    final png = Uint8List.fromList([1, 2, 3]);

    expect(await share.shareImage(png, fileName: 'a.png'), isA<Ok<void>>());
    expect(await share.shareText('synthetic'), isA<Ok<void>>());

    expect(share.images, [(png, 'a.png')]);
    expect(share.texts, ['synthetic']);
  });

  test('fails every call once failure is set', () async {
    final share = FakeShareService()..failure = const FormatException('x');

    expect(await share.shareText('synthetic'), isA<Failure<void>>());
    expect(
      await share.shareImage(Uint8List(0), fileName: 'a.png'),
      isA<Failure<void>>(),
    );
  });
}
