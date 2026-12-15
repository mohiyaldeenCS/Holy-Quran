import 'dart:io';

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/ui/core/metrics/reader_screen_metrics.dart';
import 'package:holyquran/ui/core/theme/tokens.g.dart';

// The declaration of [name], from its type to the semicolon that ends it.
String _declaration(String source, String name) {
  final match = RegExp('EdgeInsetsDirectional $name =[^;]*;')
      .firstMatch(source);
  expect(match, isNotNull, reason: '$name is declared');
  return match!.group(0)!;
}

void main() {
  final source = File('lib/ui/core/metrics/reader_screen_metrics.dart')
      .readAsStringSync();

  // DESIGN_SYSTEM.md, "Metrics that are not tokens": a value that equals a
  // token uses the token.
  for (final name in ['barPadding', 'modeSwitchPadding']) {
    test('$name takes its 24 sides from the space-5 token', () {
      final declaration = _declaration(source, name);
      expect(declaration, contains('AppSpacing.space5'));
      expect(declaration, isNot(matches(RegExp(r'\b24\b'))));
    });
  }

  test('the bar and the mode switch have the sides the board draws', () {
    expect(ReaderScreenMetrics.barPadding.start, AppSpacing.space5);
    expect(ReaderScreenMetrics.barPadding.end, AppSpacing.space5);
    expect(
      ReaderScreenMetrics.modeSwitchPadding,
      const EdgeInsetsDirectional.fromSTEB(
        AppSpacing.space5,
        AppSpacing.space2,
        AppSpacing.space5,
        0,
      ),
    );
  });
}
