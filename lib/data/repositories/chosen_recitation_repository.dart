import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../domain/models/catalogue_entry.dart';
import '../../domain/models/install_job.dart';
import '../../utils/result.dart';
import 'catalogue_repository.dart';
import 'download_settings_repository.dart';
import 'pack_install_repository.dart';
import 'recitation_repository.dart';

/// The recitation the app plays with (`AU-01`): the one the user chose while
/// the catalogue lists it, else the first listed recitation in the
/// catalogue's order (D-224). Listeners hear when the recitations or the
/// choice change.
abstract interface class ChosenRecitationRepository implements Listenable {
  /// The listed recitations, in the catalogue's order.
  List<CatalogueRecitation> get recitations;

  /// The chosen recitation, or the default; null while none is listed.
  CatalogueRecitation? get current;

  /// Stores [recitationId] as the choice and starts installing its pack
  /// without waiting. A [Failure] when it is not listed or cannot be stored.
  Future<Result<void>> choose(String recitationId);

  /// Fetches the catalogue again; never throws.
  Future<void> refresh();

  /// Makes sure the pack of [recitationId] is installed, installing it from
  /// the catalogue when it is not, and completes once it is ([Ok]) or cannot
  /// be ([Failure]). A job already queued for the pack is waited for. A
  /// [Failure] when it is not listed.
  Future<Result<void>> prepare(String recitationId);
}

/// [ChosenRecitationRepository] over the recitations, the catalogue, the
/// installer and the choice kept in the download settings.
final class LocalChosenRecitationRepository
    implements ChosenRecitationRepository {
  LocalChosenRecitationRepository({
    required this._recitations,
    required this._catalogue,
    required this._installs,
    required this._settings,
  }) : _changes = Listenable.merge([_recitations, _settings]);

  final RecitationRepository _recitations;
  final CatalogueRepository _catalogue;
  final PackInstallRepository _installs;
  final DownloadSettingsRepository _settings;
  final Listenable _changes;

  /// One preparation per pack, shared by every caller while it runs.
  final _preparing = <String, Future<Result<void>>>{};

  @override
  void addListener(VoidCallback listener) => _changes.addListener(listener);

  @override
  void removeListener(VoidCallback listener) =>
      _changes.removeListener(listener);

  @override
  List<CatalogueRecitation> get recitations => _recitations.recitations;

  @override
  CatalogueRecitation? get current =>
      _listed(_settings.recitationId) ?? recitations.firstOrNull;

  @override
  Future<Result<void>> choose(String recitationId) async {
    if (_listed(recitationId) == null) {
      return Failure(RecitationNotListed(recitationId));
    }
    final stored = await _settings.setRecitation(recitationId);
    if (stored is Ok<void>) unawaited(prepare(recitationId));
    return stored;
  }

  @override
  Future<void> refresh() async {
    await _catalogue.refresh();
  }

  @override
  Future<Result<void>> prepare(String recitationId) {
    final listed = _listed(recitationId);
    if (listed == null) {
      return Future.value(Failure(RecitationNotListed(recitationId)));
    }
    final packId = listed.packId;
    // A block body: an arrow would return the removed future, and
    // whenComplete would wait for it, that is for itself.
    return _preparing[packId] ??= _prepare(recitationId, packId).whenComplete(
      () {
        _preparing.remove(packId);
      },
    );
  }

  Future<Result<void>> _prepare(String recitationId, String packId) async {
    await _installs.started;
    if (_installed(packId)) return const Ok(null);
    final entry = _catalogue.catalogue?.pack(packId);
    if (entry == null) return Failure(RecitationNotListed(recitationId));
    // The index is small and is all that streaming needs, so it does not
    // wait for Wi-Fi.
    return switch (await _installs.install(
      entry.installRequest(wifiOnly: false),
    )) {
      Ok() || Failure(error: AlreadyInstalled()) => const Ok(null),
      Failure(error: AlreadyQueued()) => _queued(packId),
      Failure(:final error) => Failure(error),
    };
  }

  /// Waits for the job queued for [packId], until the pack is installed or
  /// the job failed or is gone.
  Future<Result<void>> _queued(String packId) {
    final done = Completer<Result<void>>();
    void check() {
      if (done.isCompleted) return;
      final Result<void>? outcome;
      if (_installed(packId)) {
        outcome = const Ok(null);
      } else {
        outcome = switch (_installs.jobs
            .where((job) => job.request.packId == packId)
            .firstOrNull
            ?.state) {
          null => Failure(InstallCancelled(packId)),
          InstallFailed(:final failure) => Failure(failure),
          _ => null,
        };
      }
      if (outcome == null) return;
      _installs.removeListener(check);
      done.complete(outcome);
    }

    _installs.addListener(check);
    check();
    return done.future;
  }

  bool _installed(String packId) =>
      _installs.installed.any((pack) => pack.id == packId);

  CatalogueRecitation? _listed(String? recitationId) =>
      recitations.where((r) => r.id == recitationId).firstOrNull;
}
