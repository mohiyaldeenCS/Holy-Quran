import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../domain/models/catalogue.dart';
import '../../domain/models/installed_pack.dart';
import '../../domain/models/pack_failure.dart';
import '../../domain/models/pack_integrity.dart';
import '../../domain/models/pack_manifest.dart';
import '../../domain/models/quran_address.dart';
import '../../domain/models/timing_binding.dart';
import '../../domain/models/verified_pack.dart';
import '../../domain/models/word_segment.dart';
import '../../utils/result.dart';
import '../models/pack_manifest_json.dart';
import '../services/timing_pack_database.dart';
import 'pack_integrity_repository.dart' show PackCheck;
import 'recitation_repository.dart' show IntegrityReport;

/// The words of an ayah and when a recitation speaks them (`SY-02`).
abstract interface class WordTimingRepository implements Listenable {
  /// Whether [recitationId] has word timing now: the catalogue names a
  /// timing pack for it and the installed packs bind (D-221 (3)).
  Future<bool> hasWordTiming(String recitationId);

  /// The segments of the ayah at [address] in the recitation's audio, in
  /// word order. Empty when the app has no word timing for the recitation,
  /// whatever the reason, and when the timing pack has no row for the ayah:
  /// the caller highlights the ayah only. A failure is a timing pack that
  /// is installed and bound but unsound; it is disabled and reported, and
  /// an address of another riwaya is [AddressNotInPack].
  Future<Result<List<WordSegment>>> segments(
    String recitationId,
    QuranAddress address,
  );
}

/// [WordTimingRepository] over the packs on the device. Word timing is used
/// only when the installed text pack's id and 114 digests, and the installed
/// recitation pack's id and version, equal the timing manifest's; anything
/// else is no word timing, and the timing pack's integrity is not touched,
/// since the pack may be sound. On its first use in the session a timing
/// pack is verified in full and its rows are checked; the outcome goes to
/// the report, and a pack that fails, or that [_integrityOf] says failed,
/// serves nothing.
final class PackWordTimingRepository implements WordTimingRepository {
  PackWordTimingRepository({
    required this._catalogue,
    required this._installed,
    required this._textPacks,
    required this._changes,
    required this._verify,
    required this._integrityOf,
    required this._report,
  });

  final Catalogue? Function() _catalogue;
  final List<InstalledPack> Function() _installed;

  /// The manifests of the text packs in use: the bundled base pack and the
  /// installed text packs.
  final List<PackManifest> Function() _textPacks;
  final Listenable _changes;
  final PackCheck _verify;
  final PackIntegrity Function(String pack) _integrityOf;
  final IntegrityReport _report;

  final _opened = <String, Future<Result<TimingPackDatabase>>>{};

  @override
  void addListener(VoidCallback listener) => _changes.addListener(listener);

  @override
  void removeListener(VoidCallback listener) =>
      _changes.removeListener(listener);

  /// Closes the timing pack files. No call may follow.
  Future<void> close() async {
    final opened = [..._opened.values];
    _opened.clear();
    for (final database in opened) {
      if (await database case Ok(:final value)) value.close();
    }
  }

  @override
  Future<bool> hasWordTiming(String recitationId) async =>
      switch (await _serving(recitationId)) {
        Ok(value: final serving) => serving != null,
        Failure() => false,
      };

  @override
  Future<Result<List<WordSegment>>> segments(
    String recitationId,
    QuranAddress address,
  ) async {
    switch (await _serving(recitationId)) {
      case Failure(:final error):
        return Failure(error);
      case Ok(value: null):
        return const Ok([]);
      case Ok(value: final serving?):
        if (address.riwaya != serving.riwaya) {
          return Failure(AddressNotInPack(serving.packId, address));
        }
        try {
          return Ok(serving.database.segmentsOf(address.surah, address.ayah));
        } on PackFailure catch (failure) {
          return Failure(failure);
        }
    }
  }

  /// The open timing database of [recitationId]'s timing pack; null when
  /// there is no word timing for it.
  Future<Result<_Serving?>> _serving(String recitationId) async {
    final listed = _catalogue()?.listedRecitations
        .where((r) => r.id == recitationId)
        .firstOrNull;
    final timingId = listed?.timingPackId;
    if (listed == null || timingId == null) return const Ok(null);
    final installed = _installed();
    _retireGone(installed);
    final timing = _find(
      [for (final pack in installed) pack.manifest],
      timingId,
      PackKind.timing,
    );
    final recitation = _find(
      [for (final pack in installed) pack.manifest],
      listed.packId,
      PackKind.recitation,
    );
    final text = timing == null
        ? null
        : _find(_textPacks(), timing.textPack.id, PackKind.text);
    if (timing == null ||
        recitation == null ||
        text == null ||
        !timingBinds(timing: timing, text: text, recitation: recitation)) {
      return const Ok(null);
    }
    final pack = installed.firstWhere((pack) => pack.manifest == timing);
    // A pack that failed and was then installed again, which forgets its
    // integrity, is opened and checked afresh.
    if (_opened[pack.directory] case final cached?
        when _integrityOf(timingId) is IntegrityMissing &&
            await cached is Failure &&
            identical(_opened[pack.directory], cached)) {
      _retire(_opened.remove(pack.directory)!);
    }
    final TimingPackDatabase database;
    switch (await (_opened[pack.directory] ??= _open(pack))) {
      case Ok(:final value):
        database = value;
      case Failure(:final error):
        return Failure(error);
    }
    if (_integrityOf(timingId) is IntegrityFailed) {
      return Failure(PackDisabled(timingId));
    }
    return Ok(
      _Serving(database: database, packId: timingId, riwaya: timing.riwaya!),
    );
  }

  /// Forgets and closes the files of packs no longer installed, removed or
  /// replaced, so that a pack installed again in the same directory is
  /// opened and checked afresh.
  void _retireGone(List<InstalledPack> installed) {
    final directories = {for (final pack in installed) pack.directory};
    final gone = [
      for (final directory in _opened.keys)
        if (!directories.contains(directory)) directory,
    ];
    for (final directory in gone) {
      _retire(_opened.remove(directory)!);
    }
  }

  /// Closes [database] once it is open and after the reads it was already
  /// handed to: each reads in the microtasks that follow, before any timer.
  static void _retire(Future<Result<TimingPackDatabase>> database) {
    unawaited(
      database.then((result) {
        if (result case Ok(:final value)) Timer.run(value.close);
      }),
    );
  }

  static PackManifest? _find(
    List<PackManifest> manifests,
    String id,
    PackKind kind,
  ) => manifests
      .where((manifest) => manifest.id == id && manifest.kind == kind)
      .firstOrNull;

  Future<Result<TimingPackDatabase>> _open(InstalledPack pack) async {
    final result = switch (await _verify(pack.directory)) {
      Ok(:final value) => _read(value),
      Failure(:final error) => Failure<TimingPackDatabase>(error),
    };
    _report(pack.id, switch (result) {
      Ok() => const IntegrityOk(),
      Failure(error: final PackFailure failure) => IntegrityFailed(failure),
      Failure(:final error) => IntegrityFailed(
        PackInconsistent(pack.directory, '$error'),
      ),
    }, pack.version);
    return result;
  }

  /// The pack's database, once its ayat and segments are the manifest's
  /// counts and every row follows the format.
  static Result<TimingPackDatabase> _read(VerifiedPack pack) {
    final directory = pack.directory;
    final manifest = pack.manifest;
    final TimingCounts counts;
    switch (manifest.kindCounts) {
      case final TimingCounts found:
        counts = found;
      default:
        return Failure(PackInconsistent(directory, 'is not a timing pack'));
    }
    TimingPackDatabase? database;
    try {
      database = TimingPackDatabase.open(
        '$directory/$timingPackFileName',
        formatVersion: manifest.formatVersion,
      );
      final ayat = database.ayahCount();
      final segments = database.segmentCount();
      if (ayat != counts.ayat || segments != counts.segments) {
        database.close();
        return Failure(
          PackInconsistent(
            directory,
            'holds $ayat ayat and $segments segments, counts say '
            '${counts.ayat} and ${counts.segments}',
          ),
        );
      }
      database.check();
      return Ok(database);
    } on PackFailure catch (failure) {
      database?.close();
      return Failure(failure);
    } on Exception catch (error) {
      database?.close();
      return Failure(PackInconsistent(directory, '$error'));
    }
  }
}

final class _Serving {
  const _Serving({
    required this.database,
    required this.packId,
    required this.riwaya,
  });

  final TimingPackDatabase database;
  final String packId;
  final String riwaya;
}
