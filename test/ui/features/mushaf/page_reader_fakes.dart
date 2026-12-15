import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:holyquran/data/repositories/mushaf_page_repository.dart';
import 'package:holyquran/domain/models/ayah_span.dart';
import 'package:holyquran/domain/models/pack_failure.dart';
import 'package:holyquran/domain/models/pack_manifest.dart';
import 'package:holyquran/domain/models/page_drawing.dart';
import 'package:holyquran/domain/models/quran_address.dart';
import 'package:holyquran/utils/result.dart';

/// A pages layout of [pages] pages of the real format's size.
PagesLayout fakeLayout({int pages = 604, String digest = 'a'}) => PagesLayout(
  edition: 'synthetic',
  pages: pages,
  lines: 15,
  pageWidth: 382677,
  pageHeight: 547086,
  parts: [
    PagesPart(
      file: 'pages-01.sqlite',
      firstPage: 1,
      lastPage: pages,
      bytes: 1,
      sha256: digest,
    ),
  ],
);

/// A drawing that paints nothing, for [page].
PageDrawing emptyDrawing(int page) => PageDrawing(
  page: page,
  operators: Uint8List(0),
  coordinates: Int32List(0),
  decimalDigits: Int64List(0),
  decimalPlaces: Uint8List(0),
  arguments: Int32List(0),
  names: const [],
  images: const [],
  fills: Uint8List(0),
);

/// A span on [address] in a box of its own.
AyahSpan spanOf(QuranAddress address) => AyahSpan(
  address: address,
  boxes: const [PageBox(left: 0, right: 1000, top: 2000, bottom: 1000)],
);

/// A [MushafPageRepository] that answers from maps a test fills, and logs
/// what it was asked. A page in [held] waits for [release].
final class FakeMushafPageRepository extends ChangeNotifier
    implements MushafPageRepository {
  Result<PagesLayout> layoutResult = Ok(fakeLayout());
  final Map<int, Result<PageDrawing>> drawings = {};
  final Map<int, Result<List<AyahSpan>>> spanResults = {};
  final Map<QuranAddress, Result<int>> pages = {};
  final held = <int, Completer<void>>{};

  /// While set, [layout] waits for it.
  Completer<void>? heldLayout;

  /// While set, [pageOf] waits for it.
  Completer<void>? heldPageOf;
  final drawingCalls = <int>[];
  var layoutCalls = 0;

  void hold(int page) => held[page] = Completer<void>();

  void release(int page) => held.remove(page)!.complete();

  @override
  Future<Result<PagesLayout>> layout() async {
    layoutCalls++;
    await heldLayout?.future;
    return layoutResult;
  }

  @override
  Future<Result<PageDrawing>> drawing(int page) async {
    drawingCalls.add(page);
    await held[page]?.future;
    return drawings[page] ?? Ok(emptyDrawing(page));
  }

  @override
  Future<Result<List<AyahSpan>>> spans(int page) async =>
      spanResults[page] ?? const Ok(<AyahSpan>[]);

  @override
  Future<Result<int>> pageOf(QuranAddress address) async {
    await heldPageOf?.future;
    return pages[address] ?? Failure(AddressNotInPack('synthetic', address));
  }

  void changed() => notifyListeners();
}
