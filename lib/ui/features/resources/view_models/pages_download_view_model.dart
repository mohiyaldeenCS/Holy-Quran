import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:holyquran/data/repositories/catalogue_repository.dart';
import 'package:holyquran/data/repositories/download_settings_repository.dart';
import 'package:holyquran/data/repositories/pack_install_repository.dart';
import 'package:holyquran/domain/models/catalogue_entry.dart';
import 'package:holyquran/domain/models/pack_manifest.dart';
import 'package:holyquran/domain/models/resource_state.dart';
import 'package:holyquran/ui/features/resources/view_models/pack_row_state.dart';
import 'package:holyquran/utils/result.dart';

/// The offer of the pages pack at the first use of page mode (`RD-03`, PRD
/// §10.7): what the pack is, its size, and the download through the same
/// installer and states as the resource manager (D-240). It follows the
/// catalogue and the installer, so the page reader, which follows the pack,
/// takes over when the pack is installed.
final class PagesDownloadViewModel extends ChangeNotifier {
  PagesDownloadViewModel({
    required this._catalogue,
    required this._installs,
    this._settings,
  }) {
    _catalogue.addListener(notifyListeners);
    _installs.addListener(notifyListeners);
    // A catalogue kept from before the pages pack was listed has no entry for
    // it: it is fetched again, as one that is not kept is.
    if (_entry == null) unawaited(_refresh());
  }

  final CatalogueRepository _catalogue;
  final PackInstallRepository _installs;
  final _progress = DownloadProgressMemory();

  /// The user's Wi-Fi-only choice; null where the app keeps none, which
  /// reads as its default.
  final DownloadSettingsRepository? _settings;

  bool _refreshed = false;
  bool _unreachable = false;
  bool _requesting = false;
  bool _disposed = false;

  CatalogueEntry? get _entry => _catalogue.catalogue?.offeredPacks
      .where((pack) => pack.kind == PackKind.pages)
      .firstOrNull;

  /// True when the catalogue could not be fetched and what is kept does not
  /// list the pages pack.
  bool get unreachable => _unreachable && _entry == null;

  /// True when there is no pack to offer and nothing more to wait for (D-278):
  /// the catalogue, fetched, lists no pages pack, or the pack is installed and
  /// page mode is still not available with it, as when it is not bound to the
  /// active text (D-271, 4). False while the first fetch runs.
  bool get unavailable =>
      _entry == null ? _refreshed && !_unreachable : row == null;

  /// The pages pack as the resource manager shows it, with the size still to
  /// fetch, or its update when it is installed and a newer version is listed;
  /// null while the catalogue offers none, and when the installed pack has no
  /// update to offer.
  PackRowState? get row {
    final entry = _entry;
    if (entry == null) return null;
    final installed = _installs.installed
        .where((pack) => pack.id == entry.id)
        .firstOrNull;
    final resource = resourceOf(
      entry,
      installed: installed,
      job: _installs.jobs
          .where((job) => job.request.packId == entry.id)
          .firstOrNull,
    );
    if (resource.state is ResourceDownloaded) return null;
    return PackRowState(
      resource,
      integrityFailed: false,
      lastProgress: _progress.of(resource),
      bytesToFetch: entry.bytesToFetch([?installed?.manifest]),
    );
  }

  /// Requests the pack once: further calls do nothing until that request
  /// has ended.
  Future<void> download() async {
    final entry = _entry;
    if (entry == null || _requesting) return;
    _requesting = true;
    try {
      await _installs.install(
        entry.installRequest(
          wifiOnly:
              _settings?.wifiOnly ?? DownloadSettingsRepository.wifiOnlyDefault,
        ),
      );
    } finally {
      _requesting = false;
    }
  }

  /// Deletes the installed pack, which its row offers beside an update, as
  /// the resource manager's does.
  void delete() {
    if (_entry case final entry?) unawaited(_installs.delete(entry.id));
  }

  void stop() {
    if (_entry case final entry?) unawaited(_installs.pause(entry.id));
  }

  void resume() {
    if (_entry case final entry?) unawaited(_installs.resume(entry.id));
  }

  Future<void> _refresh() async {
    final result = await _catalogue.refresh();
    if (_disposed) return;
    _refreshed = true;
    _unreachable = result is Failure;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _catalogue.removeListener(notifyListeners);
    _installs.removeListener(notifyListeners);
    super.dispose();
  }
}
