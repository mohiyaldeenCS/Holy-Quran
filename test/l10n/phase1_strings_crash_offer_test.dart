import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Batch 4 (D-286, NF-21): the crash offer's wording, given by the lead.
const _expected = {
  'crashOfferTitle': 'توقّف التطبيق في المرة السابقة',
  'crashOfferBody':
      'حُفظ على جهازك تقرير عن العطل فيه نوع الخطأ وموضعه ووقته وإصدار التطبيق '
      'والنظام، بلا ملاحظاتك ولا قراءتك. يمكنك إرساله بالبريد لنصلحه، وتراه '
      'قبل أن ترسله.',
  'crashOfferSend': 'أرسل التقرير',
  'crashOfferDecline': 'احذفه',
  'crashReportSubject': 'تقرير عطل في التطبيق',
};

void main() {
  final arb = jsonDecode(
    File('lib/l10n/app_ar.arb').readAsStringSync(),
  ) as Map<String, dynamic>;
  final generated = File('lib/l10n/app_localizations.dart').readAsStringSync();

  for (final entry in _expected.entries) {
    group(entry.key, () {
      final meta = arb['@${entry.key}'] as Map<String, dynamic>?;

      test('has exactly the given wording', () {
        expect(arb[entry.key], entry.value);
      });

      test('is in the generated class', () {
        expect(generated, matches(RegExp('String (get )?${entry.key}\\b')));
      });

      test('has a description naming its decision', () {
        expect(
          meta?['description'],
          contains('Worded by the lead under D-286'),
        );
      });
    });
  }
}
