import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/domain/models/bookmark.dart';
import 'package:holyquran/domain/models/note.dart';
import 'package:holyquran/domain/models/quran_address.dart';
import 'package:holyquran/l10n/app_localizations.dart';
import 'package:holyquran/ui/core/reader/note_mark.dart';
import 'package:holyquran/ui/core/widgets/bookmark_ribbon.dart';
import 'package:holyquran/ui/features/mushaf/view_models/mushaf_view_model.dart';
import 'package:holyquran/ui/features/mushaf/view_models/reader_notes.dart';

import '../../../../testing/fakes/fake_bookmark_repository.dart';
import '../../../../testing/fakes/fake_category_repository.dart';
import '../../../../testing/fakes/fake_note_repository.dart';
import '../../../../testing/open_files.dart';
import 'mushaf_harness.dart';

QuranAddress _at(int ayah) => QuranAddress('hafs', 2, ayah);

Note _note(QuranAddress at) => Note(
  id: 'n-${at.ayah}',
  address: at,
  // Synthetic, never Quran text.
  body: 'ملاحظة تجريبية',
  categoryId: null,
  tagIds: const {},
  createdAt: DateTime.utc(2030),
  updatedAt: DateTime.utc(2030),
);

void main() {
  late Directory root;
  late MushafRig rig;
  final strings = lookupAppLocalizations(const Locale('ar'));

  setUpAll(() async {
    root = await Directory.systemTemp.createTemp('reader_note_mark');
    rig = await MushafRig.load(root);
  });
  tearDownAll(() async {
    rig.close();
    expectNoOpenFilesUnder(root);
    await root.delete(recursive: true);
  });

  group('ReaderNotes', () {
    test('has no mark without the repository', () async {
      final notes = ReaderNotes(null);
      addTearDown(notes.dispose);
      await notes.load();
      expect(notes.annotated.value, isEmpty);
    });

    test('reads the ayat with a note, and again when a note changes', () async {
      final store = FakeNoteRepository(notes: [_note(_at(3))]);
      final notes = ReaderNotes(store);
      addTearDown(notes.dispose);
      await notes.load();
      expect(notes.annotated.value, {_at(3)});
      await store.add(_at(5), 'ملاحظة تجريبية');
      await Future<void>.delayed(Duration.zero);
      expect(notes.annotated.value, {_at(3), _at(5)});
      await store.delete('n-3');
      await Future<void>.delayed(Duration.zero);
      expect(notes.annotated.value, {_at(5)});
    });

    test('keeps what it knew when the store refuses', () async {
      final store = FakeNoteRepository(notes: [_note(_at(3))]);
      final notes = ReaderNotes(store);
      addTearDown(notes.dispose);
      await notes.load();
      store.failure = Exception('closed');
      await notes.load();
      expect(notes.annotated.value, {_at(3)});
    });

    test('stops listening when disposed', () async {
      final store = FakeNoteRepository();
      ReaderNotes(store).dispose();
      // ignore: invalid_use_of_protected_member
      expect(store.hasListeners, isFalse);
    });
  });

  group('the note mark in the surah reader', () {
    late MushafViewModel viewModel;

    Future<void> pump(
      WidgetTester tester, {
      required FakeNoteRepository notes,
      FakeBookmarkRepository? bookmarks,
    }) async {
      setReaderView(tester);
      viewModel = rig.viewModel(
        address: _at(1),
        notes: notes,
        bookmarks: bookmarks,
        categories: bookmarks == null ? null : FakeCategoryRepository(),
      );
      addTearDown(viewModel.dispose);
      await tester.pumpWidget(readerApp(viewModel));
      await tester.pumpAndSettle();
    }

    testWidgets('shows for an ayah with a note, and not without one', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pump(tester, notes: FakeNoteRepository());
      expect(find.byType(NoteMark), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await pump(tester, notes: FakeNoteRepository(notes: [_note(_at(1))]));
      expect(find.byType(NoteMark), findsOneWidget);
      expect(find.bySemanticsLabel(strings.noteLabel), findsOneWidget);
      handle.dispose();
    });

    testWidgets('updates when a note is added and when it is deleted', (
      tester,
    ) async {
      final store = FakeNoteRepository();
      await pump(tester, notes: store);
      expect(find.byType(NoteMark), findsNothing);
      await store.add(_at(1), 'ملاحظة تجريبية');
      await tester.pumpAndSettle();
      expect(find.byType(NoteMark), findsOneWidget);
      await store.delete('fake-note-0');
      await tester.pumpAndSettle();
      expect(find.byType(NoteMark), findsNothing);
    });

    testWidgets('stands beside the ribbon when the ayah has both', (
      tester,
    ) async {
      final existing = Bookmark(
        id: 'b1',
        address: _at(1),
        categoryId: 'fake-review',
        tagIds: const {},
        createdAt: DateTime.utc(2030),
        updatedAt: DateTime.utc(2030),
      );
      await pump(
        tester,
        notes: FakeNoteRepository(notes: [_note(_at(1))]),
        bookmarks: FakeBookmarkRepository(bookmarks: [existing]),
      );
      expect(find.byType(BookmarkRibbon), findsOneWidget);
      expect(find.byType(NoteMark), findsOneWidget);
      expect(
        tester.getTopLeft(find.byType(NoteMark)).dy,
        greaterThan(tester.getBottomLeft(find.byType(BookmarkRibbon)).dy),
      );
    });
  });
}
