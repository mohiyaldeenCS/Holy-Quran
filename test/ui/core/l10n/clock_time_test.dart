import 'package:flutter_test/flutter_test.dart';

import 'package:holyquran/ui/core/l10n/clock_time.dart';

void main() {
  test('writes minutes and two-digit seconds in Arabic-Indic digits', () {
    expect(clockTime(Duration.zero), '٠:٠٠');
    expect(clockTime(const Duration(seconds: 31)), '٠:٣١');
    expect(clockTime(const Duration(minutes: 12, seconds: 5)), '١٢:٠٥');
  });

  test('drops the part of a second', () {
    expect(clockTime(const Duration(milliseconds: 3999)), '٠:٠٣');
  });

  test('puts the hours first from the first hour', () {
    expect(
      clockTime(const Duration(hours: 1, minutes: 2, seconds: 3)),
      '١:٠٢:٠٣',
    );
  });
}
