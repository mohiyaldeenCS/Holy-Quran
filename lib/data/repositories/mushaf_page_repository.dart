import 'dart:async';
import 'dart:isolate';

import 'package:flutter/foundation.dart';

import '../../domain/models/ayah_span.dart';
import '../../domain/models/installed_pack.dart';
import '../../domain/models/pack_failure.dart';
import '../../domain/models/pack_integrity.dart';
import '../../domain/models/pack_manifest.dart';
import '../../domain/models/page_drawing.dart';
import '../../domain/models/page_geometry.dart';
import '../../domain/models/pages_binding.dart';
import '../../domain/models/pages_failure.dart';
import '../../domain/models/quran_address.dart';
import '../../domain/models/verified_pack.dart';
import '../../utils/result.dart';
import '../services/hqpath/hqpath.dart';
import '../services/pack_file_service.dart';
import '../services/pages_pack_database.dart';
import 'pack_integrity_repository.dart' show PackCheck;
import 'recitation_repository.dart' show IntegrityReport;

/// The pages of the mushaf as drawn by the pages pack (`RD-03`, D-260).
abstract interface class MushafPageRepository implements Listenable {
  /// The geometry of the pages pack page mode may use; a failure says why
  /// there is none: [PagesPackNotInstalled] or [PagesPackNotBound], or a
  /// [PackFailure] when the pack's manifest, signature or part sizes fail
  /// their checks.
  Future<Result<PagesLayout>> layout();

  /// The decoded drawing of [page], 1 to the pack's page count
  /// ([PageOutOfRange] outside). Decoding runs off the calling isolate. A
  /// [PackFailure] is a part that failed a check: it draws nothing for the
  /// rest of the session, and the other parts still draw.
  Future<Result<PageDrawing>> drawing(int page);

  /// The ayat of [page] with the rectangles that highlight them (D-262), in
  /// mushaf order.
  Future<Result<List<AyahSpan>>> spans(int page);

  /// The page of the ayah at [address] (its word, if any, is ignored);
  /// [AddressNotInPack] when the pack has none for it.
  Future<Result<int>> pageOf(QuranAddress address);
}

/// [MushafPageRepository] over the pages pack on the device. The pack is used
/// only with the text pack whose id and 114 digests its manifest names
/// (docs/CONTENT_PACKS.md, "Verification by the app"). The first use of a
/// pack directory in a session checks its signature, manifest and part
/// sizes; the first use of a part checks its SHA-256, opens it and checks its
/// schema and rows; every outcome goes to [_report]. A part that fails, in
/// those checks or in a decode, serves nothing until the pack is installed
/// again; the other parts go on.
final class PackMushafPageRepository implements MushafPageRepository {
  PackMushafPageRepository({
    required this._installed,
    required this._textPacks,
    required this._changes,
    required this._verifySizes,
    required this._files,
    required this._integrityOf,
    required this._report,
  });

  final List<InstalledPack> Function() _installed;

  /// The manifests of the text packs in use.
  final List<PackManifest> Function() _textPacks;
  final Listenable _changes;

  /// Checks a pack directory's signature, manifest and file sizes, without
  /// hashing: each part is hashed when first opened.
  final PackCheck _verifySizes;
  final PackFileService _files;
  final PackIntegrity Function(String pack) _integrityOf;
  final IntegrityReport _report;

  final _opened = <String, _OpenPack>{};
  bool _listening = false;

  @override
  void addListener(VoidCallback listener) => _changes.addListener(listener);

  @override
  void removeListener(VoidCallback listener) =>
      _changes.removeListener(listener);

  void _onChange() => _retireGone(_installed());

  /// Closes the part files. No call may follow.
  Future<void> close() async {
    _changes.removeListener(_onChange);
    _listening = false;
    final packs = [..._opened.values];
    _opened.clear();
    for (final pack in packs) {
      await pack.close();
    }
  }

  @override
  Future<Result<PagesLayout>> layout() async => switch (await _serving()) {
    Ok(:final value) => Ok(value.layout),
    Failure(:final error) => Failure(error),
  };

  @override
  Future<Result<PageDrawing>> drawing(int page) =>
      _onPage(page, (pack, part) async {
        final row = part.database.drawingOf(page);
        if (row == null) throw PackInconsistent(part.path, 'has no page $page');
        final (blob, table, path) = (row.blob, part.table, part.path);
        final decoded = await Isolate.run(
          () => _decodePage(blob, table, page: page, pack: path),
        );
        return switch (decoded) {
          Ok(:final value) => value,
          Failure(:final error) => throw error,
        };
      });

  @override
  Future<Result<List<AyahSpan>>> spans(int page) => _onPage(
    page,
    (pack, part) async => ayahSpansOf(
      pack: part.path,
      riwaya: pack.riwaya,
      ayat: part.database.ayatOf(page),
      lines: part.database.linesOf(page),
    ),
  );

  @override
  Future<Result<int>> pageOf(QuranAddress address) async {
    final _OpenPack pack;
    switch (await _serving()) {
      case Failure(:final error):
        return Failure(error);
      case Ok(:final value):
        pack = value;
    }
    final missing = Failure<int>(AddressNotInPack(pack.id, address));
    if (address.riwaya != pack.riwaya) return missing;
    final wanted = (address.surah, address.ayah);
    var low = 0;
    var high = pack.layout.parts.length - 1;
    var scanning = false;
    PackFailure? unsound;
    while (low <= high) {
      // A part that fails cannot say which side the ayah is on, so the
      // parts left are looked through one by one instead.
      final index = scanning ? low : (low + high) ~/ 2;
      final _OpenPart part;
      switch (await pack.part(index)) {
        case Failure(error: final PackFailure failure):
          unsound ??= failure;
          if (scanning) low++;
          scanning = true;
          continue;
        case Failure(:final error):
          return Failure(error);
        case Ok(:final value):
          part = value;
      }
      final PagesAyahRange range;
      try {
        range = part.database.ayahRange() ?? (throw _noAyat(part));
      } on PackFailure catch (failure) {
        unsound ??= pack.fail(index, failure);
        if (scanning) low++;
        scanning = true;
        continue;
      } on StateError {
        return Failure(_closedWhileRead(part));
      }
      final inside =
          !_before(wanted, range.first) && !_before(range.last, wanted);
      if (inside) {
        try {
          return switch (part.database.pageOfAyah(
            address.surah,
            address.ayah,
          )) {
            final int page => Ok(page),
            null => missing,
          };
        } on StateError {
          return Failure(_closedWhileRead(part));
        }
      }
      if (scanning) {
        low++;
      } else if (_before(wanted, range.first)) {
        high = index - 1;
      } else {
        low = index + 1;
      }
    }
    return unsound == null ? missing : Failure(unsound);
  }

  static PackFailure _noAyat(_OpenPart part) =>
      PackInconsistent(part.path, 'has no ayah');

  static bool _before((int, int) a, (int, int) b) =>
      a.$1 < b.$1 || (a.$1 == b.$1 && a.$2 < b.$2);

  Future<Result<T>> _onPage<T>(
    int page,
    Future<T> Function(_OpenPack pack, _OpenPart part) read,
  ) async {
    final _OpenPack pack;
    switch (await _serving()) {
      case Failure(:final error):
        return Failure(error);
      case Ok(:final value):
        pack = value;
    }
    final index = pack.layout.parts.indexWhere((part) => part.holds(page));
    if (index < 0) return Failure(PageOutOfRange(page));
    final _OpenPart part;
    switch (await pack.part(index)) {
      case Failure(:final error):
        return Failure(error);
      case Ok(:final value):
        part = value;
    }
    try {
      return Ok(await read(pack, part));
    } on PackFailure catch (failure) {
      return Failure(pack.fail(index, failure));
    } on StateError {
      return Failure(_closedWhileRead(part));
    }
  }

  // The pack was retired or the repository closed while a read was under
  // way; the part is not at fault, so it is not marked as failed.
  static PackFailure _closedWhileRead(_OpenPart part) =>
      PackInconsistent(part.path, 'was closed while it was read');

  /// The pages pack in use, its directory checked for the first use of the
  /// session.
  Future<Result<_OpenPack>> _serving() async {
    final installed = _installed();
    _retireGone(installed);
    final pack = installed
        .where((pack) => pack.manifest.kind == PackKind.pages)
        .firstOrNull;
    if (pack == null) return const Failure(PagesPackNotInstalled());
    if (!_textPacks().any(
      (text) => pagesBind(pages: pack.manifest, text: text),
    )) {
      return const Failure(PagesPackNotBound());
    }
    if (!_listening) {
      _listening = true;
      _changes.addListener(_onChange);
    }
    final opened = _opened[pack.directory] ??= _OpenPack(
      pack,
      _files,
      _integrityOf,
      _report,
      _verifySizes(pack.directory),
    );
    return opened.checked();
  }

  /// Closes the files of packs no longer installed, removed or replaced, so
  /// that a pack installed again in the same directory is checked afresh.
  void _retireGone(List<InstalledPack> installed) {
    final directories = {for (final pack in installed) pack.directory};
    final gone = [
      for (final directory in _opened.keys)
        if (!directories.contains(directory)) directory,
    ];
    for (final directory in gone) {
      unawaited(_opened.remove(directory)!.close());
    }
  }
}

/// A pages pack directory in use in this session, and its parts opened so
/// far.
final class _OpenPack {
  _OpenPack(
    this._pack,
    this._files,
    this._integrityOf,
    this._report,
    Future<Result<VerifiedPack>> check,
  ) : _check = check.then((result) {
        if (result case Failure(error: final PackFailure failure)) {
          _report(_pack.id, IntegrityFailed(failure), _pack.version);
        }
        return result;
      }),
      _parts = List.filled(_pack.manifest.pagesLayout.parts.length, null);

  final InstalledPack _pack;
  final PackFileService _files;
  final PackIntegrity Function(String pack) _integrityOf;
  final IntegrityReport _report;
  final Future<Result<VerifiedPack>> _check;
  final List<Future<Result<_OpenPart>>?> _parts;

  // Every database opened, so that closing reaches a part still being
  // opened, whose file the part's own future cannot yet hand over.
  final _databases = <PagesPackDatabase>[];
  bool _closed = false;

  String get id => _pack.id;
  String get riwaya => _pack.manifest.riwaya!;
  PagesLayout get layout => _pack.manifest.pagesLayout;

  Future<Result<_OpenPack>> checked() async => switch (await _check) {
    Ok() => Ok(this),
    Failure(:final error) => Failure(error),
  };

  Future<Result<_OpenPart>> part(int index) => _parts[index] ??= _open(index);

  /// Marks the part as failed for the session and reports it.
  PackFailure fail(int index, PackFailure failure) {
    final before = _parts[index];
    _parts[index] = Future.value(Failure(failure));
    if (before != null) {
      unawaited(
        before.then((result) {
          if (result case Ok(:final value)) value.database.close();
        }),
      );
    }
    _report(id, IntegrityFailed(failure), _pack.version);
    return failure;
  }

  Future<Result<_OpenPart>> _open(int index) async {
    final entry = layout.parts[index];
    final path = '${_pack.directory}/${entry.file}';
    if (_closed) return Failure(_closedBeforeOpen(path));
    PagesPackDatabase? database;
    try {
      final String? hash;
      try {
        hash = await _files.sha256Of(path);
      } on Exception {
        throw FileHashMismatch(_pack.directory, entry.file);
      }
      if (hash != entry.sha256) {
        throw FileHashMismatch(_pack.directory, entry.file);
      }
      if (_closed) throw _closedBeforeOpen(path);
      final opened = database = PagesPackDatabase.open(
        path,
        formatVersion: _pack.manifest.formatVersion,
      );
      _databases.add(opened);
      opened.check(entry, index + 1, layout);
      final shared = opened.part().shared;
      final table = switch (await Isolate.run(
        () => _decodeTable(shared, pack: path),
      )) {
        Ok(:final value) => value,
        Failure(:final error) => throw error,
      };
      // Closing closed the database but could not stop this open: end it
      // here, closing the database again, without a report about a pack no
      // longer in use.
      if (_closed) throw _closedBeforeOpen(path);
      if (_integrityOf(id) is IntegrityMissing) {
        _report(id, const IntegrityOk(), _pack.version);
      }
      return Ok(_OpenPart(path, opened, table));
    } on PackFailure catch (failure) {
      database?.close();
      if (!_closed) _report(id, IntegrityFailed(failure), _pack.version);
      return Failure(failure);
    }
  }

  static PackFailure _closedBeforeOpen(String path) =>
      PackInconsistent(path, 'was closed before it opened');

  Future<void> close() async {
    _closed = true;
    final parts = [..._parts.nonNulls];
    _parts.fillRange(0, _parts.length, null);
    for (final database in _databases) {
      database.close();
    }
    // A part still being hashed holds its file until the hash returns, so
    // wait for every open in flight: nothing is open once close() returns.
    for (final part in parts) {
      if (await part case Ok(:final value)) value.database.close();
    }
  }
}

final class _OpenPart {
  const _OpenPart(this.path, this.database, this.table);

  final String path;
  final PagesPackDatabase database;
  final SharedTable table;
}

// The decoders read untrusted bytes: whatever they throw is a refusal of the
// pack, never an error that crosses the isolate.
Result<SharedTable> _decodeTable(Uint8List container, {required String pack}) {
  try {
    return Ok(decodeSharedTable(container, pack: pack));
  } on PackFailure catch (failure) {
    return Failure(failure);
  } on Object catch (error) {
    return Failure(PackInconsistent(pack, 'shared table not decoded: $error'));
  }
}

Result<PageDrawing> _decodePage(
  Uint8List blob,
  SharedTable table, {
  required int page,
  required String pack,
}) {
  try {
    return Ok(decodePageDrawing(blob, table, page: page, pack: pack));
  } on PackFailure catch (failure) {
    return Failure(failure);
  } on Object catch (error) {
    return Failure(PackInconsistent(pack, 'page $page not decoded: $error'));
  }
}
