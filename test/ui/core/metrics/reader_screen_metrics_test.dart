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

  // D-295 (1) names the foot band 69 and the padded player bar 88.
  test('the foot at scale 1 is the band, and the band with the padded bar', () {
    expect(ReaderScreenMetrics.pageFootHeight(playerBar: false), 69);
    expect(ReaderScreenMetrics.pageFootHeight(playerBar: true), 69 + 88);
  });

  test('the header budget is half the column, less where the foot needs the '
      'room, and negative where the foot alone is over half', () {
    expect(ReaderScreenMetrics.pageHeaderBudget(842, playerBar: false), 421);
    expect(ReaderScreenMetrics.pageHeaderBudget(542, playerBar: false), 271);
    expect(
      ReaderScreenMetrics.pageHeaderBudget(542, playerBar: true),
      542 - 2 * 157,
    );
    expect(
      ReaderScreenMetrics.pageHeaderBudget(300, playerBar: true),
      isNegative,
    );
  });

  // The page number's line is 15 × 1.6 = 24 within 10 below it; the padded
  // player bar is 88 (68 + 20).
  test('the surah foot at scale 1 is the number, and the number with the '
      'padded bar, and its header budget follows the page reader\'s rule', () {
    expect(ReaderScreenMetrics.surahFootHeight(playerBar: false), 34);
    expect(ReaderScreenMetrics.surahFootHeight(playerBar: true), 34 + 88);
    expect(ReaderScreenMetrics.surahHeaderBudget(640, playerBar: false), 320);
    expect(
      ReaderScreenMetrics.surahHeaderBudget(400, playerBar: true),
      400 - 2 * 122,
    );
    expect(
      ReaderScreenMetrics.surahHeaderBudget(200, playerBar: true),
      isNegative,
    );
  });
}
