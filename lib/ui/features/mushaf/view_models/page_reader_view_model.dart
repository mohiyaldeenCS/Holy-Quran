import 'dart:async';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:holyquran/data/repositories/bookmark_repository.dart';
import 'package:holyquran/data/repositories/category_repository.dart';
import 'package:holyquran/data/repositories/mushaf_page_repository.dart';
import 'package:holyquran/data/repositories/player_repository.dart';
import 'package:holyquran/data/repositories/quran_index_repository.dart';
import 'package:holyquran/data/repositories/quran_text_repository.dart';
import 'package:holyquran/domain/models/ayah_span.dart';
import 'package:holyquran/domain/models/pack_failure.dart';
import 'package:holyquran/domain/models/pack_manifest.dart';
import 'package:holyquran/domain/models/pack_text.dart';
import 'package:holyquran/domain/models/page_drawing.dart';
import 'package:holyquran/domain/models/pages_failure.dart';
import 'package:holyquran/domain/models/quran_address.dart';
import 'package:holyquran/ui/core/pages/page_units.dart';
import 'package:holyquran/ui/features/mushaf/view_models/mushaf_view_model.dart';
import 'package:holyquran/ui/features/mushaf/view_models/page_reading_position.dart';
import 'package:holyquran/ui/features/mushaf/view_models/reader_bookmarks.dart';
import 'package:holyquran/ui/features/mushaf/view_models/recitation_follow.dart';
import 'package:holyquran/utils/result.dart';

/// Where the page reader stands as a whole.
enum PageReaderStatus {
  /// The pack's layout is being read.
  loading,

  /// Pages can be shown: [PageReaderViewModel.page] and the pages around it
  /// are being or have been decoded.
  ready,

  /// There is no pages pack to draw from: none is installed, or the one
  /// installed is not bound to the text in use (D-269), or the build provides
  /// no pages.
  unavailable,

  /// The pack's manifest, signature or part sizes failed their checks
  /// (PRD §9.5): nothing of it is drawn.
  failed,
}

/// What the reader has of one page.
sealed class PageContent {
  const PageContent();
}

final class PageLoading extends PageContent {
  const PageLoading();
}

/// A decoded page. [spans] says where its ayat lie (D-262) and is null when
/// the pack's geometry for the page failed its checks; the drawing is then
/// still shown.
final class PageDrawn extends PageContent {
  const PageDrawn(this.drawing, this.spans);

  final PageDrawing drawing;
  final List<AyahSpan>? spans;
}

/// A page that cannot be drawn: its part failed a check, or it could not be
/// decoded. Other pages still draw.
final class PageFailed extends PageContent {
  const PageFailed(this.error);

  final Exception error;
}

/// The position bar's facts for a page (`RD-05`); the reference page number
/// is the page's own, which the pack's builder checks against the base
/// pack's divisions.
typedef PageBarData = ({PackText surah, int juz, int hizb});

/// The page-mode reader (`RD-03`): the current page of the mushaf, 1 to the
/// pack's page count, with the pages either side kept decoded so that
/// turning is immediate. Decoding runs off the UI isolate inside the
/// repository; this only asks, keeps the window of pages and drops the rest.
///
/// It follows the recitation that plays (`SY-01`, `SY-03`, D-262, D-275): the
/// ayah being recited is shown on its page, and the reader turns to that page
/// when the recitation reaches it. It opens where it was asked to, as the
/// surah reader does: when a recitation is already running and the ayah heard
/// is on that page, it follows from there; otherwise it does not follow, and
/// «عُد إلى موضع التلاوة» is offered. A page the user turns to by hand stops
/// the following until [RecitationFollow.resume], which turns back to the
/// recited ayah.
///
/// A pages pack that is missing, unbound, or failed leaves the reader with
/// nothing to draw, never an error: pack removal and installation are
/// followed through the repository's notifications.
class PageReaderViewModel extends ChangeNotifier {
  /// A reader of [pages] that opens at [page], or at the page of [address]
  /// when one is given and the pack has it. [index] names the surah of the
  /// position bar; without it the bar is left out. [text] gives the stored
  /// text of the shown page's ayat, which a screen reader reads as in surah
  /// mode; without it they are read by number. [bookmarks] and [categories]
  /// serve the selected ayah's bookmark, and [tools] says which of its other
  /// tools can work. [position] saves the page the user turns to (`RD-12`),
  /// and, when [savesOpening] says the user asked to go to the page or ayah
  /// the reader opens at (a link, a search result, a bookmark, «اذهب إلى»),
  /// that place too, as turning to it would. [player] is the recitation to
  /// follow; without it none is.
  PageReaderViewModel({
    required this._pages,
    this._index,
    this._text,
    int page = 1,
    this._address,
    BookmarkRepository? bookmarks,
    CategoryRepository? categories,
    PlayerRepository? player,
    this.tools = AyahTools.none,
    this._position,
    this._savesOpening = false,
  }) : follow = RecitationFollow(player),
       bookmarks = ReaderBookmarks(
         bookmarks: bookmarks,
         categories: categories,
       ),
       _current = page < 1 ? 1 : page,
       _status = _pages == null
           ? PageReaderStatus.unavailable
           : PageReaderStatus.loading;

  final MushafPageRepository? _pages;
  final QuranIndexRepository? _index;
  final QuranTextRepository? _text;
  final QuranAddress? _address;
  final PageReadingPosition? _position;
  final bool _savesOpening;
  ({QuranAddress address, int page})? _reached;

  /// The selected ayah's tools that can work.
  final AyahTools tools;

  /// The bookmarks of the ayat the reader shows.
  final ReaderBookmarks bookmarks;

  /// The recitation the reader follows (`SY-03`).
  final RecitationFollow follow;

  final _content = <int, PageContent>{};
  final _texts = <QuranAddress, PackText>{};
  PageReaderStatus _status;
  PagesLayout? _layout;
  Exception? _failure;
  int _current;
  bool _distractionFree = false;
  QuranAddress? _selected;
  bool _opened = false;
  bool _disposed = false;
  int _reads = 0;
  int _generation = 0;
  QuranAddress? _addressToResolve;
  QuranAddress? _unplaced;
  bool _placed = false;
  FollowRequest? _answered;
  QuranAddress? _recitedShown;
  bool _returnShown = false;
  (QuranAddress?, bool, String?, bool) _barShown = (null, false, null, false);
  int _turns = 0;

  PageReaderStatus get status => _status;

  /// The ayah the reader was asked to open at when the pack has no page for
  /// it; the reader then shows the page asked for, or the first. Null
  /// otherwise.
  QuranAddress? get unplacedAddress => _unplaced;

  /// Why the pack failed, while [status] is [PageReaderStatus.failed].
  Exception? get failure => _failure;

  /// The page shown, 1 to [pageCount].
  int get page => _current;

  /// How many pages the pack has; 0 until the layout is read.
  int get pageCount => _layout?.pages ?? 0;

  /// A page's size in the drawing's own unit, points; null until the layout
  /// is read.
  Size? get pageSize => switch (_layout) {
    final layout? => pageSizeOf(layout),
    null => null,
  };

  /// What the reader has of [page]; [PageLoading] for a page it has not
  /// started on, or has let go of.
  PageContent contentOf(int page) => _content[page] ?? const PageLoading();

  /// The pages the reader keeps: the one shown and those either side.
  Set<int> get retained => {
    for (var page = _current - 1; page <= _current + 1; page++)
      if (page >= 1 && page <= pageCount) page,
  };

  /// The position bar of the page shown, from its first ayah; null when the
  /// page has no ayat measured or no index serves.
  PageBarData? get bar {
    final index = _index;
    final content = _content[_current];
    final first = switch (content) {
      PageDrawn(:final spans) => spans?.firstOrNull,
      _ => null,
    };
    if (index == null || first == null) return null;
    final names = index.surahs;
    try {
      final position = index.positionOf(first.address);
      if (position.surah > names.length) return null;
      return (
        surah: names[position.surah - 1].name,
        juz: position.juz,
        hizb: position.hizb,
      );
    } on ArgumentError {
      // The pack names an ayah the text in use does not have.
      return null;
    }
  }

  /// Distraction-free mode (`RD-09`): everything but the page is hidden.
  bool get distractionFree => _distractionFree;

  void setDistractionFree(bool value) {
    if (value == _distractionFree) return;
    _distractionFree = value;
    notifyListeners();
  }

  void toggleInterface() => setDistractionFree(!_distractionFree);

  /// The ayah a tap chose (D-262), shown on its page until it is cleared.
  QuranAddress? get selectedAyah => _selected;

  /// The rectangles of the selected ayah on [page], in the drawing's own
  /// units; empty when no ayah is selected or it has no part on that page.
  List<PageBox> selectionOn(int page) {
    final selected = _selected;
    if (selected == null) return const [];
    final spans = switch (_content[page]) {
      PageDrawn(:final spans?) => spans,
      _ => const <AyahSpan>[],
    };
    return [
      for (final span in spans)
        if (span.address == selected) ...span.boxes,
    ];
  }

  /// The ayah being recited (`SY-01`), or null when none is.
  QuranAddress? get recitedAyah => follow.recited;

  /// Whether «عُد إلى موضع التلاوة» is offered: a recitation runs and the
  /// reader no longer follows it (`SY-03`).
  bool get showReturn => follow.showReturn;

  /// The name of the surah being recited, for the player bar. Null when no
  /// ayah is heard: before a plan's first segment, after a stop, or for a plan
  /// without ayah boundaries (the catalogue has none); also when the pack's
  /// surahs cannot be read.
  PackText? get playerSurahName {
    final heard = follow.heard;
    final names = _index?.surahs;
    if (heard == null || names == null || heard.surah > names.length) {
      return null;
    }
    return names[heard.surah - 1].name;
  }

  /// Whether the reader owns the player controls while a recitation plays or
  /// is paused: it draws the player bar in place of the shell's mini player.
  bool get hasPlayerBar =>
      _status == PageReaderStatus.ready && playerSurahName != null;

  /// Whether the reader holds the player: it has a ready text and a
  /// recitation with ayah boundaries runs, from its plan's publication to its
  /// stop (D-296). The shell's mini player is hidden only while the reader
  /// will draw the bar ([hasPlayerBar]) or no ayah is heard yet; a heard ayah
  /// without a surah name draws no bar, so the mini player stays (identity
  /// audit 49979161111 on D-296).
  bool get holdsPlayer =>
      _status == PageReaderStatus.ready &&
      follow.running &&
      (playerSurahName != null || follow.heard == null);

  /// Whether the player bar is drawn: the distraction-free state hides it
  /// with the rest of the interface.
  bool get showPlayerBar => hasPlayerBar && !_distractionFree;

  /// The rectangles of the ayah being recited on [page], in the drawing's own
  /// units; empty when none is recited or it has no part on that page.
  List<PageBox> recitedOn(int page) {
    final recited = follow.recited;
    if (recited == null) return const [];
    final spans = switch (_content[page]) {
      PageDrawn(:final spans?) => spans,
      _ => const <AyahSpan>[],
    };
    return [
      for (final span in spans)
        if (span.address == recited) ...span.boxes,
    ];
  }

  /// The ayah whose rectangles on [page] hold the point ([x], [y]) of the
  /// drawing's own space; null off every ayah, or while the page's geometry
  /// is missing.
  QuranAddress? ayahAt(int page, int x, int y) {
    if (_content[page] case PageDrawn(:final spans?)) {
      for (final span in spans) {
        if (span.contains(x, y)) return span.address;
      }
    }
    return null;
  }

  /// The stored text of [ayah], for a screen reader, once it is read; null
  /// before, for an ayah off the page shown, and when no text serves.
  PackText? textOf(QuranAddress ayah) => _texts[ayah];

  /// A tap on [page] at [point], in the drawing's own units, or off the page
  /// when it is null. A tap on an ayah selects it (D-262: a word acts on its
  /// ayah), which shows its toolbar; any other tap first dismisses a
  /// selection, and otherwise shows or hides everything but the page
  /// (`RD-09`).
  void tap(int page, ({int x, int y})? point) {
    if (_selected != null) {
      clearSelection();
      return;
    }
    final ayah = point == null ? null : ayahAt(page, point.x, point.y);
    if (ayah == null) {
      toggleInterface();
    } else {
      select(ayah);
    }
  }

  /// Selects [ayah], as a tap on it does, for a screen reader or a keyboard
  /// to activate it: one that is already selected stays so.
  void select(QuranAddress ayah) {
    if (ayah == _selected) return;
    _selected = ayah;
    bookmarks.leave();
    notifyListeners();
  }

  void clearSelection() {
    if (_selected == null) return;
    _deselect();
    notifyListeners();
  }

  void _deselect() {
    _selected = null;
    bookmarks.leave();
  }

  /// Reads the pack and starts on the pages around the first one shown.
  /// Called once, when the screen opens.
  Future<void> open() async {
    final pages = _pages;
    if (pages == null || _opened) return;
    _opened = true;
    unawaited(bookmarks.load());
    _addressToResolve = _address;
    pages.addListener(_onPackChanged);
    follow.addListener(_onFollow);
    await _load(pages);
  }

  /// Shows [page], clamped to the pack's pages, and keeps the pages around
  /// it decoded. It is the user's turn, which stops the recitation being
  /// followed (`SY-03`); the page the recitation reaches is shown by
  /// [_showPage].
  void turnTo(int page) {
    if (_showPage(page)) follow.userScrolled();
  }

  bool _showPage(int page) {
    final last = pageCount;
    final target = page < 1 ? 1 : (last > 0 && page > last ? last : page);
    if (target == _current) return false;
    _current = target;
    unawaited(_position?.turned(target));
    _deselect();
    _texts.clear();
    if (_status == PageReaderStatus.ready) _keepReady(_generation);
    _loadTexts(target);
    notifyListeners();
    return true;
  }

  // The recitation's changes: the page it moved to is shown while it is
  // followed, and the highlight, the way back and the player bar follow what
  // it holds.
  void _onFollow() {
    if (_disposed) return;
    final request = follow.request;
    if (request != null && !identical(request, _answered)) {
      _answered = request;
      unawaited(_turnToRecited(request.address));
    }
    final recited = follow.recited;
    final showReturn = follow.showReturn;
    final bar = (follow.heard, follow.playing, follow.reciter, follow.running);
    if (recited != _recitedShown ||
        showReturn != _returnShown ||
        bar != _barShown) {
      _recitedShown = recited;
      _returnShown = showReturn;
      _barShown = bar;
      notifyListeners();
    }
  }

  // A request that finds the pack not ready is dropped: when the pack
  // becomes ready, [_load] sets the reader against the recitation as it is
  // then (first time or after a reload).
  Future<void> _turnToRecited(QuranAddress ayah) async {
    final pages = _pages;
    if (pages == null || _status != PageReaderStatus.ready) return;
    final turn = ++_turns;
    final result = await pages.pageOf(ayah);
    if (_disposed || turn != _turns || !follow.following) return;
    if (result case Ok(:final value)) _showPage(value);
  }

  @override
  void dispose() {
    _disposed = true;
    _pages?.removeListener(_onPackChanged);
    follow
      ..removeListener(_onFollow)
      ..dispose();
    bookmarks.dispose();
    super.dispose();
  }

  void _onPackChanged() {
    final pages = _pages;
    if (_disposed || !_opened || pages == null) return;
    unawaited(_load(pages));
  }

  // Every notification of the installer, a download's progress included,
  // comes here: the pages are let go of only when the pack is not the one
  // that is shown.
  Future<void> _load(MushafPageRepository pages) async {
    final ticket = ++_reads;
    final result = await pages.layout();
    if (_disposed || ticket != _reads) return;
    if (result case Ok(:final value)
        when _status == PageReaderStatus.ready && _sameLayout(_layout, value)) {
      return;
    }
    final generation = ++_generation;
    _content.clear();
    _deselect();
    switch (result) {
      case Failure(:final error):
        _layout = null;
        _failure = error;
        _status = error is PagesUnavailable
            ? PageReaderStatus.unavailable
            : PageReaderStatus.failed;
        notifyListeners();
        return;
      case Ok(:final value):
        _layout = value;
        _failure = null;
    }
    await _placeAndShow(pages, ticket, generation);
  }

  static bool _sameLayout(PagesLayout? before, PagesLayout after) =>
      before != null &&
      before.edition == after.edition &&
      before.pages == after.pages &&
      before.pageWidth == after.pageWidth &&
      before.pageHeight == after.pageHeight &&
      before.parts.length == after.parts.length &&
      [
        for (final (index, part) in before.parts.indexed)
          part.sha256 == after.parts[index].sha256,
      ].every((same) => same);

  // Before the pack is shown, the reader opens on the page it was asked for,
  // or on that of the ayah it was asked for (D-275); the first read that goes
  // on to show the pack looks it up, once. A pack that does not have it opens
  // at the page asked for, or the first, and says so in [unplacedAddress].
  //
  // Then it is set against the recitation as it is when the pack is ready,
  // since asks made before are dropped (a first read, and a read after the
  // pack was removed and installed again). The first time, a recitation
  // whose ayah is on the page is followed from there and any other is not, as
  // the surah reader leaves one it did not open on (`SY-03`). Later, a reader
  // that follows turns to the recited ayah's page; one that does not keeps
  // its page and the way back, which follow shows on its own. The pack is
  // shown in the same step, so that no ask falls between.
  Future<void> _placeAndShow(
    MushafPageRepository pages,
    int ticket,
    int generation,
  ) async {
    if (!_placed) {
      if (_addressToResolve case final address?) {
        final result = await pages.pageOf(address);
        if (_disposed || ticket != _reads) return;
        _addressToResolve = null;
        switch (result) {
          case Ok(:final value):
            _current = value;
            _reached = (address: address, page: value);
          case Failure(error: AddressNotInPack()):
            _unplaced = address;
          case Failure():
        }
      }
    }
    // The recitation can move while its page is looked up; the last step
    // runs with no wait after the ayah it was looked up for is still heard.
    while (true) {
      final heard = follow.heard;
      final result = heard == null ? null : await pages.pageOf(heard);
      if (_disposed || ticket != _reads) return;
      if (follow.heard != heard) continue;
      if (result case Ok(:final value)) _alignWith(value);
      final first = !_placed;
      _placed = true;
      _current = _current.clamp(1, pageCount);
      _status = PageReaderStatus.ready;
      if (first && _savesOpening) _saveOpening();
      notifyListeners();
      _keepReady(generation);
      return;
    }
  }

  // Where the user asked to go is the position, as a turn to it would make
  // it: the ayah asked for when its page is the one shown, else the first
  // ayah of the page shown. An ayah the pack does not place saves nothing.
  void _saveOpening() {
    final position = _position;
    if (position == null || _unplaced != null) return;
    switch (_reached) {
      case (:final address, :final page) when page == _current:
        unawaited(position.reached(address));
      case null when _address == null:
        unawaited(position.turned(_current));
      case _:
    }
  }

  void _alignWith(int recitedPage) {
    final first = !_placed;
    if (!follow.following) {
      if (first && recitedPage == _current) follow.resume();
    } else if (recitedPage != _current && !(first && follow.stopFollowing())) {
      _current = recitedPage;
      _texts.clear();
    }
  }

  void _keepReady(int generation) {
    final keep = retained;
    _content.removeWhere((page, _) => !keep.contains(page));
    unawaited(() async {
      for (final page in [_current, _current + 1, _current - 1]) {
        if (_disposed || generation != _generation) return;
        if (retained.contains(page)) await _fetch(page, generation);
      }
    }());
  }

  Future<void> _fetch(int page, int generation) async {
    final pages = _pages;
    if (pages == null || _content.containsKey(page)) return;
    _content[page] = const PageLoading();
    final (drawing, spans) = await (
      pages.drawing(page),
      pages.spans(page),
    ).wait;
    // The page may have been let go of, or the pack changed, meanwhile.
    if (_disposed ||
        generation != _generation ||
        _content[page] is! PageLoading) {
      return;
    }
    switch (drawing) {
      case Ok(:final value):
        _content[page] = PageDrawn(value, switch (spans) {
          Ok(:final value) => value,
          Failure() => null,
        });
      case Failure(:final error) when error is PagesUnavailable:
        _failure = error;
        _status = PageReaderStatus.unavailable;
      case Failure(:final error):
        _content[page] = PageFailed(error);
    }
    if (page == _current) _loadTexts(page);
    notifyListeners();
  }

  // The stored text of the ayat of the page shown, which only a screen reader
  // uses; the drawing needs none of it.
  void _loadTexts(int page) {
    final text = _text;
    final spans = switch (_content[page]) {
      PageDrawn(:final spans?) => spans,
      _ => null,
    };
    if (text == null || spans == null) return;
    final wanted = [
      for (final span in spans)
        if (!_texts.containsKey(span.address)) span.address,
    ];
    unawaited(() async {
      final results = await Future.wait([
        for (final address in wanted) text.ayahText(address),
      ]);
      if (_disposed || page != _current) return;
      var added = false;
      for (final (index, result) in results.indexed) {
        if (result case Ok(:final value)) {
          _texts[wanted[index]] = value;
          added = true;
        }
      }
      if (added) notifyListeners();
    }());
  }
}
