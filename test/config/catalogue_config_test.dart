import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/config/catalogue_config.dart';

void main() {
  test('the catalogue address is the https catalogue Release asset', () {
    final url = catalogueUrl;
    expect(url.scheme, 'https');
    expect(url.host, 'github.com');
    expect(url.path, endsWith('/releases/download/catalogue/catalogue.json'));
    expect(url.hasQuery || url.hasFragment, isFalse);
  });
}
