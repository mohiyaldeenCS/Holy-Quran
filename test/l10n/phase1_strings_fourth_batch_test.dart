import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Batch 4 (D-243 (7)): interface wording by the lead under D-128 (5), for the
/// word sheet's play action (AU-20).
const _expected = {
  'wordClipPlay': 'استمع إلى الكلمة',
  'wordClipFailed': 'تعذّر تشغيل الكلمة',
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
          contains('Worded by the lead under D-128 (5), D-243 (7)'),
        );
      });
    });
  }
}
