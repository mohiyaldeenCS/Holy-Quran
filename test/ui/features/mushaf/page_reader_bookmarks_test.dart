import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/data/repositories/bookmark_repository.dart';
import 'package:holyquran/domain/models/bookmark.dart';
import 'package:holyquran/domain/models/quran_address.dart';
import 'package:holyquran/ui/features/mushaf/view_models/page_reader_view_model.dart';
import 'package:holyquran/utils/result.dart';

import '../../../../testing/fakes/fake_bookmark_repository.dart';
import '../../../../testing/fakes/fake_category_repository.dart';
import 'page_reader_fakes.dart';

final _ayah = QuranAddress('hafs', 1, 3);

/// A store that keeps the bookmarks of a [FakeBookmarkRepository] and counts
/// who listens to it and how often it was read.
final class _Watched extends BookmarkRepository {
  _Watched(this.inner);

  final FakeBookmarkRepository inner;
  var listeners = 0;
  var reads = 0;

  @override
  void addListener(VoidCallback listener) {
    listeners++;
    inner.addListener(listener);
  }

  @override
  void removeListener(VoidCallback listener) {
    listeners--;
    inner.removeListener(listener);
  }

  @override
  Future<Result<List<Bookmark>>> list({
    ListOrder order = ListOrder.newest,
    String? categoryId,
    String? tagId,
    String query = '',
  }) {
    reads++;
    return inner.list(
      order: order,
      categoryId: categoryId,
      tagId: tagId,
      query: query,
    );
  }

  @override
  Future<Result<Bookmark>> add(QuranAddress ayah, String categoryId) =>
      inner.add(ayah, categoryId);

  @override
  Future<Result<Bookmark?>> bookmarkAt(QuranAddress ayah) =>
      inner.bookmarkAt(ayah);

  @override
  Future<Result<Set<QuranAddress>>> bookmarkedAyat() => inner.bookmarkedAyat();

  @override
  Future<Result<void>> setCategory(String id, String categoryId) =>
      inner.setCategory(id, categoryId);

  @override
  Future<Result<void>> setTags(String id, Set<String> tagIds) =>
      inner.setTags(id, tagIds);

  @override
  Future<Result<void>> delete(String id) => inner.delete(id);

  @override
  Future<Result<void>> restore(String id) => inner.restore(id);
}

// Let the repositories' answers and the chain of neighbours finish.
Future<void> _settle() => Future<void>.delayed(Duration.zero);

// The reader's bookmark wiring (UD-01, UD-07): its listener on the shared
// repository lives and dies with it, and the undo and the notice of a refused
// action belong to the ayah selected and the pack shown.
void main() {
  late FakeMushafPageRepository pages;
  late FakeBookmarkRepository inner;
  late _Watched store;
  late PageReaderViewModel model;
  var disposed = false;

  setUp(() async {
    pages = FakeMushafPageRepository();
    inner = FakeBookmarkRepository(
      bookmarks: [
        Bookmark(
          id: 'synthetic-bookmark',
          address: _ayah,
          categoryId: 'fake-study',
          tagIds: const {},
          createdAt: DateTime.utc(2030),
          updatedAt: DateTime.utc(2030),
        ),
      ],
    );
    store = _Watched(inner);
    disposed = false;
    model = PageReaderViewModel(
      pages: pages,
      bookmarks: store,
      categories: FakeCategoryRepository(),
    );
    await model.open();
    await _settle();
  });
  tearDown(() {
    if (!disposed) model.dispose();
    inner.dispose();
    pages.dispose();
  });

  // Removes the bookmark of the selected ayah, which leaves an undo.
  Future<void> removeBookmark() async {
    model.select(_ayah);
    await model.bookmarks.toggle(_ayah);
    expect(model.bookmarks.canUndoAt(_ayah), isTrue);
  }

  // Makes the store refuse an action, which leaves the notice.
  Future<void> refuseAction() async {
    model.select(_ayah);
    inner.failure = Exception('synthetic refusal');
    await model.bookmarks.toggle(_ayah);
    expect(model.bookmarks.failed, isTrue);
    inner.failure = null;
  }

  group('the shared repository', () {
    test('is listened to while the reader is open', () {
      expect(store.listeners, 1);
    });

    test('is no longer listened to once the reader is disposed, and a change '
        'then reads nothing', () async {
      model.dispose();
      disposed = true;
      expect(store.listeners, 0);

      final readsBefore = store.reads;
      await inner.delete('synthetic-bookmark');
      await _settle();

      expect(store.reads, readsBefore);
    });

    test('is read again when it changes while the reader is open', () async {
      final readsBefore = store.reads;
      await inner.delete('synthetic-bookmark');
      await _settle();

      expect(store.reads, greaterThan(readsBefore));
      expect(model.bookmarks.has(_ayah), isFalse);
    });
  });

  group('turning to another page', () {
    test('clears the undo of a removed bookmark and the selection', () async {
      await removeBookmark();

      model.turnTo(2);

      expect(model.bookmarks.canUndoAt(_ayah), isFalse);
      expect(model.selectedAyah, isNull);
    });

    test('clears the notice of a refused action', () async {
      await refuseAction();

      model.turnTo(2);

      expect(model.bookmarks.failed, isFalse);
    });

    test('to the page already shown keeps the undo and the notice', () async {
      await removeBookmark();

      model.turnTo(1);

      expect(model.bookmarks.canUndoAt(_ayah), isTrue);
      expect(model.selectedAyah, _ayah);
    });

    test('tells its listeners of the cleared undo', () async {
      await removeBookmark();
      var heard = 0;
      model.bookmarks.addListener(() => heard++);

      model.turnTo(2);

      expect(heard, greaterThan(0));
    });
  });

  group('a pack that changed', () {
    test('clears the undo of a removed bookmark', () async {
      await removeBookmark();

      pages.layoutResult = Ok(fakeLayout(digest: 'b'));
      pages.changed();
      await _settle();

      expect(model.bookmarks.canUndoAt(_ayah), isFalse);
      expect(model.selectedAyah, isNull);
    });

    test('clears the notice of a refused action', () async {
      await refuseAction();

      pages.layoutResult = Ok(fakeLayout(digest: 'b'));
      pages.changed();
      await _settle();

      expect(model.bookmarks.failed, isFalse);
    });

    test('that is still the one shown, as a download\'s progress says, keeps '
        'the undo', () async {
      await removeBookmark();

      pages.changed();
      await _settle();

      expect(model.bookmarks.canUndoAt(_ayah), isTrue);
      expect(model.selectedAyah, _ayah);
    });
  });
}
