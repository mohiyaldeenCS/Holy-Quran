import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/domain/models/pack_failure.dart';
import 'package:holyquran/domain/models/pack_integrity.dart';
import 'package:holyquran/domain/models/player_state.dart';
import 'package:holyquran/ui/core/widgets/word_sheet.dart';
import 'package:holyquran/ui/features/sheets/view_models/word_sheet_view_model.dart';

import '../../../../testing/fakes/fake_word_clip_repository.dart';
import 'sheets_harness.dart';

void main() {
  WordSheetViewModel open(
    WidgetTester tester,
    SheetsWorld world,
    int surah,
    int ayah,
    int word, {
    bool tafsirs = true,
  }) {
    final model = WordSheetViewModel(
      address: world.word(surah, ayah, word),
      text: world.text,
      tafsirs: tafsirs ? world.fixture.tafsirs : null,
      integrity: world.integrity,
    );
    addTearDown(model.dispose);
    return model;
  }

  sheetsTest('holds the ayah as stored and the offsets of the word', (
    tester,
    world,
  ) async {
    final model = open(tester, world, 1, 2, 3);
    await waitUntil(tester, () => model.loaded);

    expect(model.unavailable, isFalse);
    expect(model.ayahText, await world.ayahText(tester, world.ayah(1, 2)));
    expect(model.span, await world.wordSpan(tester, world.ayah(1, 2), 3));
    expect(model.wordCount, 3);
  });

  sheetsTest('offers the text tab alone while no tafsir is installed', (
    tester,
    world,
  ) async {
    final model = open(tester, world, 1, 1, 1, tafsirs: false);
    await waitUntil(tester, () => model.loaded);

    expect(model.tabs, {WordSheetTab.text});
    expect(model.selectedTab, WordSheetTab.text);
    expect(model.tafsir.available, isFalse);
  }, install: false);

  sheetsTest('adds the tafsir tab while a tafsir is installed', (
    tester,
    world,
  ) async {
    final model = open(tester, world, 1, 1, 1);
    await waitUntil(tester, () => model.loaded);

    expect(model.tabs, {WordSheetTab.text, WordSheetTab.tafsir});
  });

  sheetsTest('reads the tafsir only once its tab is chosen', (
    tester,
    world,
  ) async {
    final model = open(tester, world, 1, 2, 1);
    await waitUntil(tester, () => model.loaded);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    expect(model.tafsir.loaded, isFalse);

    model.select(WordSheetTab.tafsir);
    expect(model.selectedTab, WordSheetTab.tafsir);
    await waitUntil(tester, () => model.tafsir.loaded);

    expect(model.tafsir.page, isNotNull);
    expect(model.tafsir.page!.passage, isNotNull);
  });

  sheetsTest('refuses a tab that is not offered', (tester, world) async {
    final model = open(tester, world, 1, 1, 1, tafsirs: false);
    await waitUntil(tester, () => model.loaded);

    model.select(WordSheetTab.tafsir);
    model.select(WordSheetTab.sarf);

    expect(model.selectedTab, WordSheetTab.text);
  }, install: false);

  sheetsTest('goes back to the text tab when the tafsir is removed', (
    tester,
    world,
  ) async {
    final model = open(tester, world, 1, 1, 1);
    await waitUntil(tester, () => model.loaded);
    model.select(WordSheetTab.tafsir);
    await waitUntil(tester, () => model.tafsir.loaded);

    world.fixture.installs.installed = const [];
    await tester.pump();

    expect(model.tabs, {WordSheetTab.text});
    expect(model.selectedTab, WordSheetTab.text);
  });

  sheetsTest('a word the ayah does not have makes the sheet unavailable', (
    tester,
    world,
  ) async {
    final model = open(tester, world, 1, 1, 4);
    await waitUntil(tester, () => model.loaded);

    expect(model.unavailable, isTrue);
  });

  sheetsTest('an ayah the pack does not have makes it unavailable', (
    tester,
    world,
  ) async {
    final model = open(tester, world, 1, 9, 1);
    await waitUntil(tester, () => model.loaded);

    expect(model.unavailable, isTrue);
    expect(model.ayahText, isNull);
  });

  sheetsTest('becomes unavailable when the pack stops serving', (
    tester,
    world,
  ) async {
    final model = open(tester, world, 1, 1, 1);
    await waitUntil(tester, () => model.loaded);
    expect(model.unavailable, isFalse);

    world.text.failing = true;
    world.integrity.report(
      'synthetic-text',
      const IntegrityFailed(PackDisabled('synthetic-text')),
    );
    await waitUntil(tester, () => model.unavailable);

    expect(model.ayahText, isNull);
  });

  sheetsTest('keeps what the later read found when an earlier one ends '
      'after it', (tester, world) async {
    // The first read is told the pack fails and waits at the gate; the pack
    // then serves again, its integrity is reported, and a second read ends
    // first. The first, ending last, must not take the sheet down.
    world.text
      ..failing = true
      ..gate = Completer<void>();
    final held = world.text.gate!;
    final model = open(tester, world, 1, 1, 1);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    expect(model.loaded, isFalse);

    world.text.failing = false;
    world.integrity.report('synthetic-text', const IntegrityOk());
    await waitUntil(tester, () => model.loaded);
    expect(model.unavailable, isFalse);

    held.complete();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );

    expect(model.unavailable, isFalse);
    expect(model.ayahText, isNotNull);
  });

  // NF-05: a word or ayah sheet opens in 200 ms. What the sheet waits for is
  // its reads of the pack; the draw is a frame.
  sheetsTest('has its word within the 200 ms of NF-05', (tester, world) async {
    final model = open(tester, world, 1, 2, 3);
    final took = await timeUntil(tester, () => model.loaded);

    expect(took, lessThan(const Duration(milliseconds: 200)));
  });

  group('the word clip (AU-20)', () {
    WordSheetViewModel openWithClips(SheetsWorld world, int word) {
      final model = WordSheetViewModel(
        address: world.word(1, 2, word),
        text: world.text,
        tafsirs: null,
        clips: world.clips,
        player: world.player,
        chosen: world.chosen,
      );
      addTearDown(model.dispose);
      return model;
    }

    sheetsTest('asks for the clip of its word, and has it when there is one', (
      tester,
      world,
    ) async {
      final word = world.word(1, 2, 3);
      world.clips.clips[word] = FakeWordClipRepository.clipFor(word);
      final model = openWithClips(world, 3);
      await notifiedUntil(tester, model, () => model.clip != null);

      expect(model.clip, world.clips.clips[word]);
      expect(world.clips.asked, [word]);
      expect(model.clipPlaying, isFalse);
      expect(model.clipFailed, isFalse);
    });

    sheetsTest('has no clip when the repository has none, and asks nothing '
        'without a player', (tester, world) async {
      final model = openWithClips(world, 3);
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      expect(model.clip, isNull);

      final word = world.word(1, 2, 3);
      world.clips.clips[word] = FakeWordClipRepository.clipFor(word);
      world.clips.asked.clear();
      final noPlayer = WordSheetViewModel(
        address: word,
        text: world.text,
        tafsirs: null,
        clips: world.clips,
      );
      addTearDown(noPlayer.dispose);
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );

      expect(noPlayer.clip, isNull);
      expect(world.clips.asked, isEmpty);
    });

    sheetsTest('asks again when the chosen recitation changes, and drops the '
        'clip the new one lacks', (tester, world) async {
      final word = world.word(1, 2, 3);
      world.clips.clips[word] = FakeWordClipRepository.clipFor(word);
      final model = openWithClips(world, 3);
      await notifiedUntil(tester, model, () => model.clip != null);

      world.clips.clips.remove(word);
      world.chosen.chosenId = 'another';
      await notifiedUntil(tester, model, () => model.clip == null);

      expect(world.clips.asked, [word, word]);
    });

    sheetsTest('plays when toggled, stops when toggled while playing, and '
        'follows the player\'s state', (tester, world) async {
      final word = world.word(1, 2, 3);
      world.clips.clips[word] = FakeWordClipRepository.clipFor(word);
      final model = openWithClips(world, 3);
      await notifiedUntil(tester, model, () => model.clip != null);

      model.toggleClip();
      await tester.pump();
      expect(model.clipPlaying, isTrue);

      model.toggleClip();
      await tester.pump();
      expect(model.clipPlaying, isFalse);
      expect(world.player.commands, ['clip $word', 'stopClip']);
    });

    sheetsTest('tells a failure only of a clip it asked for', (
      tester,
      world,
    ) async {
      final word = world.word(1, 2, 3);
      world.clips.clips[word] = FakeWordClipRepository.clipFor(word);
      // A failure left by an earlier sheet of the same word.
      world.player.clipFailure = PlayerError.fileMissing;
      await world.player.playClip(world.clips.clips[word]!);
      final model = openWithClips(world, 3);
      await notifiedUntil(tester, model, () => model.clip != null);
      expect(model.clipFailed, isFalse);

      world.player.clipFailure = PlayerError.fileMissing;
      model.toggleClip();
      await tester.pump();

      expect(model.clipFailed, isTrue);
    });

    sheetsTest('stops a playing clip when disposed, and nothing otherwise', (
      tester,
      world,
    ) async {
      final word = world.word(1, 2, 3);
      world.clips.clips[word] = FakeWordClipRepository.clipFor(word);
      final model = WordSheetViewModel(
        address: word,
        text: world.text,
        tafsirs: null,
        clips: world.clips,
        player: world.player,
      );
      await notifiedUntil(tester, model, () => model.clip != null);
      model.toggleClip();
      await tester.pump();

      model.dispose();
      await tester.pump();

      expect(world.player.commands, ['clip $word', 'stopClip']);
    });
  });
}
