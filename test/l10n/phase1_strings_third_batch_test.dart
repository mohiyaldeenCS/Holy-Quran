import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Batch 3 (D-244): interface wording by the lead under D-128 (5).
const _expected = {
  'playerTimeProgress': '{elapsed} / {total}',
  'playerBuffering': 'جارٍ التحميل…',
  'resourceRollback': 'الرجوع إلى الإصدار السابق',
  'resourceRollbackConfirmTitle': 'الرجوع إلى الإصدار السابق؟',
  'resourceRollbackConfirmBody':
      'يُستبدل الإصدار الحالي بالإصدار السابق المحفوظ على الجهاز.',
  'resourceRollbackConfirmAction': 'رجوع',
  'rangeSurahSet': 'مجموعة سور',
  'rangeToEndOfMushaf': 'حتى آخر المصحف',
};

void main() {
  final arb = jsonDecode(
    File('lib/l10n/app_ar.arb').readAsStringSync(),
  ) as Map<String, dynamic>;
  final generated = File('lib/l10n/app_localizations.dart').readAsStringSync();

  for (final entry in _expected.entries) {
    group(entry.key, () {
      final meta = arb['@${entry.key}'] as Map<String, dynamic>?;

      test('has exactly the approved wording', () {
        expect(arb[entry.key], entry.value);
      });

      test('is in the generated class', () {
        expect(generated, matches(RegExp('String (get )?${entry.key}\\b')));
      });

      test('has a description naming its decision', () {
        expect(
          meta?['description'],
          contains('Worded by the lead under D-128 (5), D-244'),
        );
      });
    });
  }

  test('playerTimeProgress types both placeholders as String', () {
    final placeholders =
        (arb['@playerTimeProgress'] as Map<String, dynamic>)['placeholders']
            as Map<String, dynamic>;
    expect(placeholders.keys.toSet(), {'elapsed', 'total'});
    for (final value in placeholders.values) {
      expect((value as Map<String, dynamic>)['type'], 'String');
    }
  });
}
