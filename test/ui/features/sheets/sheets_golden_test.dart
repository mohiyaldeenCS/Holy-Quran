@Tags(['golden'])
library;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/domain/models/player_state.dart';
import 'package:holyquran/domain/models/reading_theme.dart';
import 'package:holyquran/routing/routes.dart';
import 'package:holyquran/ui/core/widgets/icon_button.dart' as qk;
import 'package:holyquran/ui/core/widgets/source_badge.dart';
import 'package:holyquran/ui/core/widgets/word_sheet.dart';
import 'package:holyquran/ui/features/sheets/views/ayah_sheet_view.dart';

import '../../../../testing/fakes/fake_word_clip_repository.dart';
import 'sheets_harness.dart';

// The word sheet on its text tab and on its tafsir tab, with its play action
// and with the line for a clip that failed, and the mini ayah sheet with
// every section, in the four themes, over the synthetic packs.

const _phone = Size(390, 900);

void main() {
  for (final theme in ReadingTheme.values) {
    sheetsTest('the word sheet, text tab, in ${theme.name}', (
      tester,
      world,
    ) async {
      final router = await pumpSheetsApp(
        tester,
        world,
        theme: theme,
        size: _phone,
      );
      await openSheet(
        tester,
        router,
        Routes.wordSheet(world.word(1, 2, 3)),
        until: find.byType(WordSheet),
      );

      await expectLater(
        find.byType(WidgetsApp),
        matchesGoldenFile('goldens/word_sheet_text_${theme.name}.png'),
      );
    });

    for (final failed in [false, true]) {
      sheetsTest(
        'the word sheet with its play action${failed ? ', failed,' : ''} '
        'in ${theme.name}',
        (tester, world) async {
          final word = world.word(1, 2, 3);
          final play = find.descendant(
            of: find.byType(WordSheet),
            matching: find.byType(qk.IconButton),
          );
          world.clips.clips[word] = FakeWordClipRepository.clipFor(word);
          final router = await pumpSheetsApp(
            tester,
            world,
            theme: theme,
            size: _phone,
          );
          await openSheet(tester, router, Routes.wordSheet(word), until: play);
          if (failed) {
            world.player.clipFailure = PlayerError.fileMissing;
            await tester.tap(play);
            await tester.pumpAndSettle();
          }

          await expectLater(
            find.byType(WidgetsApp),
            matchesGoldenFile(
              'goldens/word_sheet_clip${failed ? '_failed' : ''}'
              '_${theme.name}.png',
            ),
          );
        },
      );
    }

    sheetsTest('the word sheet, tafsir tab, in ${theme.name}', (
      tester,
      world,
    ) async {
      final router = await pumpSheetsApp(
        tester,
        world,
        theme: theme,
        size: _phone,
      );
      await openSheet(
        tester,
        router,
        Routes.wordSheet(world.word(1, 2, 3)),
        until: find.byType(WordSheet),
      );
      await tester.tap(find.text(sheetsL10n.wordSheetTabTafsir));
      await settleReads(tester, until: find.byType(SourceBadge));

      await expectLater(
        find.byType(WidgetsApp),
        matchesGoldenFile('goldens/word_sheet_tafsir_${theme.name}.png'),
      );
    });

    sheetsTest('the mini ayah sheet in ${theme.name}', (tester, world) async {
      await world.note(world.ayah(1, 2), 'نص تجريبي');
      final router = await pumpSheetsApp(
        tester,
        world,
        theme: theme,
        size: _phone,
      );
      await openSheet(
        tester,
        router,
        Routes.ayahSheet(world.ayah(1, 2)),
        until: find.byType(AyahSheetView),
      );
      await settleReads(tester, until: find.byType(SourceBadge));

      await expectLater(
        find.byType(WidgetsApp),
        matchesGoldenFile('goldens/ayah_sheet_${theme.name}.png'),
      );
    });
  }
}
