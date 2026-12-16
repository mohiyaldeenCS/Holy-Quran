@Tags(['golden'])
library;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:holyquran/domain/models/category.dart';
import 'package:holyquran/ui/core/metrics/reader_screen_metrics.dart';
import 'package:holyquran/ui/core/reader/note_mark.dart';
import 'package:holyquran/ui/core/reader/ribbon_category.dart';
import 'package:holyquran/ui/core/theme/tokens.g.dart';
import 'package:holyquran/ui/core/widgets/bookmark_ribbon.dart';

import '../../../../testing/golden.dart';

void main() {
  testWidgets('the note mark alone and under a ribbon, in the four themes', (
    tester,
  ) async {
    await expectGoldensInThemes(
      tester,
      'note_mark',
      (context) => Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: AppSpacing.space6,
        children: [
          const NoteMark(),
          SizedBox(
            width: BookmarkRibbon.size.width,
            child: Column(
              spacing: ReaderScreenMetrics.noteMarkGap,
              children: [
                BookmarkRibbon(
                  shape: ribbonShapeOf(BuiltinCategory.review),
                  label: 'a',
                  category: 'b',
                ),
                const NoteMark(),
              ],
            ),
          ),
        ],
      ),
      surfaceSize: const Size(160, 120),
    );
  });
}
