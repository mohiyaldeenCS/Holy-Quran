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
  /// the catalogue over any network (D-227) when it is not, and completes
  /// once it is ([Ok]) or cannot be ([Failure]). A job already queued for
  /// the pack is waited for while it runs, or while only jobs waiting for
  /// their network are ahead of it, since the installer lets it pass them;
  /// one that cannot run now, or a wait past a time limit, is a [Failure]
  /// at once, since the player waits for this. A [Failure] when it is not
  /// listed.
  Future<Result<void>> prepare(String recitationId);
}

/// The pack of a recitation cannot be installed now: its job waits for a
/// network, for space, for the user, or behind another pack, or took longer
/// than the player waits. The job stays queued.
final class RecitationPackNotReady implements Exception {
  const RecitationPackNotReady(this.packId, {required this.connection});

  final String packId;

  /// The job waits for a network, or its download ran past the time limit.
  final bool connection;

  @override
  String toString() =>
      'RecitationPackNotReady($packId${connection ? ', connection' : ''})';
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

  /// How long a play waits for a pack's index before it gives up.
  static const preparationLimit = Duration(seconds: 60);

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
    // The player waits for this, its controls with it, so a job that cannot
    // go on now ends the wait: it stays queued and installs later.
    final done = Completer<Result<void>>();
    void finish(Result<void> outcome) {
      if (!done.isCompleted) done.complete(outcome);
    }

    var queued = false;
    void check() {
      if (_installed(packId)) return finish(const Ok(null));
      final jobs = _installs.jobs;
      final job = jobs.where((j) => j.request.packId == packId).firstOrNull;
      if (job == null) {
        if (queued) finish(Failure(InstallCancelled(packId)));
        return;
      }
      queued = true;
      switch (job.state) {
        case InstallFailed(:final failure):
          finish(Failure(failure));
        case InstallWaitingForNetwork():
          finish(Failure(RecitationPackNotReady(packId, connection: true)));
        case InstallPaused() || InstallStoppedLowSpace():
          finish(Failure(RecitationPackNotReady(packId, connection: false)));
        case InstallQueued()
            when jobs
                .takeWhile((ahead) => !identical(ahead, job))
                .any((ahead) => ahead.state is! InstallWaitingForNetwork):
          finish(Failure(RecitationPackNotReady(packId, connection: false)));
        case _:
          break;
      }
    }

    _installs.addListener(check);
    final limit = Timer(
      preparationLimit,
      () => finish(Failure(RecitationPackNotReady(packId, connection: true))),
    );
    // The index is small and is all that streaming needs, so it does not
    // wait for Wi-Fi.
    unawaited(
      _installs.install(entry.installRequest(wifiOnly: false)).then((result) {
        switch (result) {
          case Ok() || Failure(error: AlreadyInstalled()):
            finish(const Ok(null));
          case Failure(error: AlreadyQueued()):
            queued = true;
            check();
          case Failure(:final error):
            finish(Failure(error));
        }
      }),
    );
    try {
      return await done.future;
    } finally {
      _installs.removeListener(check);
      limit.cancel();
    }
  }

  bool _installed(String packId) =>
      _installs.installed.any((pack) => pack.id == packId);

  CatalogueRecitation? _listed(String? recitationId) =>
      recitations.where((r) => r.id == recitationId).firstOrNull;
}
