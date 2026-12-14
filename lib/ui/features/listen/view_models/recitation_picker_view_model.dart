import 'dart:async';

import 'package:flutter/foundation.dart';

import 'package:holyquran/data/repositories/catalogue_repository.dart';
import 'package:holyquran/data/repositories/chosen_recitation_repository.dart';
import 'package:holyquran/data/repositories/download_settings_repository.dart';
import 'package:holyquran/data/repositories/pack_install_repository.dart';
import 'package:holyquran/data/repositories/recitation_download_repository.dart';
import 'package:holyquran/data/repositories/recitation_repository.dart';
import 'package:holyquran/domain/models/catalogue_entry.dart';
import 'package:holyquran/domain/models/install_job.dart';
import 'package:holyquran/domain/models/recitation_download.dart';
import 'package:holyquran/domain/models/recitation_target.dart';
import 'package:holyquran/domain/models/resource_state.dart';
import 'package:holyquran/ui/core/metrics/resources_metrics.dart';
import 'package:holyquran/ui/core/throttle.dart';
import 'package:holyquran/utils/result.dart';

/// A recitation as the picker lists it (`AU-01`): its download state is
/// null when the catalogue or the installer cannot say.
typedef RecitationListing = ({
  CatalogueRecitation recitation,
  ResourceState? state,

  /// Some of the audio is on the device, but not all of it.
  bool partial,

  /// While its pack is fetched, paused or verified, the bytes received over
  /// its total, from 0 to 1, as the resource manager reads them (D-240): 0
  /// while the total is not known, 1 while verifying. Null otherwise.
  double? packProgress,
});

/// The recitations that may be chosen, with their download state (`AU-01`,
/// `AU-13`), over whichever repositories the app provides; with no
/// recitation repository nothing is listed.
///
/// With the audio downloads, a recitation is downloaded once its pack is
/// installed and all of its audio is on the device, and downloading while a
/// job for it runs; without them, the state is that of its pack.
final class RecitationPickerViewModel extends ChangeNotifier {
  RecitationPickerViewModel({
    this._recitations,
    this._catalogue,
    this._installs,
    this._downloads,
    this._settings,
    this._chosen,
    this._countEvery = recitationCountEvery,
  }) {
    if (_downloads case final downloads?) _look(downloads);
    _changes.addListener(_onChange);
    unawaited(_readAudio());
    if (_chosen case final chosen? when chosen.recitations.isEmpty) {
      unawaited(chosen.refresh());
    }
  }

  final RecitationRepository? _recitations;
  final CatalogueRepository? _catalogue;
  final PackInstallRepository? _installs;
  final RecitationDownloadRepository? _downloads;
  final DownloadSettingsRepository? _settings;
  final ChosenRecitationRepository? _chosen;

  /// How often the files on the device are counted again while a download
  /// adds to them.
  final Duration _countEvery;
  late final Listenable _changes = Listenable.merge([
    _recitations,
    _catalogue,
    _installs,
    _downloads,
    _settings,
    _chosen,
  ]);

  /// How much of each installed recitation is on the device, by pack id, as
  /// last read, with the quality it was read at.
  Map<String, ({int quality, AudioCoverage coverage})> _coverage = const {};
  int _revisionSeen = 0;
  Object? _installedSeen;
  Set<String> _jobKeys = const {};
  Map<String, int> _qualitiesSeen = const {};
  late final _counts = Throttle(_countEvery, () => unawaited(_readAudio()));
  bool _reading = false;
  bool _readAgain = false;
  bool _disposed = false;

  /// In the catalogue's order. A recitation without a complete rights
  /// record is never listed, whatever the repository hands over.
  List<RecitationListing> get listings => [
    for (final listed
        in _recitations?.recitations ?? const <CatalogueRecitation>[])
      if (listed.recitation.rightsComplete) _listing(listed),
  ];

  /// Whether a recitation can be chosen: only where the app keeps a choice.
  bool get canChoose => _chosen != null;

  /// The id of the recitation the app plays with (`AU-01`), or null.
  String? get currentId => _chosen?.current?.id;

  /// Whether the last choice could not be stored.
  bool get choiceNotSaved => _choiceNotSaved;
  bool _choiceNotSaved = false;

  /// Makes [recitationId] the recitation the app plays with.
  Future<Result<void>> choose(String recitationId) async {
    final result = await _chosen?.choose(recitationId) ?? const Ok(null);
    final notSaved = result is Failure<void>;
    if (notSaved != _choiceNotSaved && !_disposed) {
      _choiceNotSaved = notSaved;
      notifyListeners();
    }
    return result;
  }

  RecitationListing _listing(CatalogueRecitation listed) {
    final state = _stateOf(listed);
    return (
      recitation: listed,
      state: state,
      partial:
          state is ResourceAvailable &&
          _coverageOf(listed) == AudioCoverage.partial,
      packProgress: _packProgressOf(listed),
    );
  }

  double? _packProgressOf(CatalogueRecitation listed) {
    final job = _installs?.jobs
        .where((j) => j.request.packId == listed.packId)
        .firstOrNull;
    return switch (job?.state) {
      InstallDownloading(:final progress) ||
      InstallPaused(:final progress) => progress.fraction ?? 0,
      InstallVerifying() => 1,
      _ => null,
    };
  }

  /// What was read, if it was read at the quality now chosen: a row never
  /// shows the state of another quality while the new one is counted.
  AudioCoverage? _coverageOf(CatalogueRecitation listed) {
    final read = _coverage[listed.packId];
    return read != null && read.quality == _qualityOf(listed)
        ? read.coverage
        : null;
  }

  ResourceState? _stateOf(CatalogueRecitation listed) {
    final entry = _catalogue?.catalogue?.pack(listed.packId);
    final installs = _installs;
    if (entry == null || installs == null) return null;
    final installed = installs.installed
        .where((p) => p.id == listed.packId)
        .firstOrNull;
    final pack = resourceOf(
      entry,
      installed: installed,
      job: installs.jobs
          .where((j) => j.request.packId == listed.packId)
          .firstOrNull,
    ).state;
    final downloads = _downloads;
    if (downloads == null) return pack;
    final job = downloads.jobs
        .where((j) => j.target.contents.recitationId == listed.id)
        .firstOrNull;
    return switch (job?.state) {
      RecitationDownloading(:final progress) => ResourceDownloading(
        InstallDownloading(progress),
      ),
      RecitationWaitingForNetwork(:final wifiOnly) => ResourceDownloading(
        InstallWaitingForNetwork(wifiOnly: wifiOnly),
      ),
      RecitationQueued() => const ResourceDownloading(InstallQueued()),
      _ when pack is ResourceDownloading || pack is ResourceUpdateAvailable =>
        pack,
      _ when installed != null && _coverageOf(listed) == AudioCoverage.whole =>
        ResourceDownloaded(installed.version),
      _ => const ResourceAvailable(),
    };
  }

  /// The quality chosen for [listed], else the highest it offers.
  int _qualityOf(CatalogueRecitation listed) {
    final chosen = _settings?.qualityOf(listed.id);
    return chosen != null && listed.qualities.contains(chosen)
        ? chosen
        : listed.qualities.last;
  }

  void _onChange() {
    if (_downloads case final downloads?) {
      final (:listed, :added) = _look(downloads);
      if (listed) {
        _counts.now();
      } else if (added) {
        _counts.soon();
      }
    }
    notifyListeners();
  }

  /// What changed since the last look: the jobs, installed packs or chosen
  /// qualities, which change what is judged, or only the files on the
  /// device.
  ({bool listed, bool added}) _look(RecitationDownloadRepository downloads) {
    final keys = {for (final job in downloads.jobs) job.key};
    final installed = _installs?.installed;
    final qualities = {
      for (final listed
          in _recitations?.recitations ?? const <CatalogueRecitation>[])
        listed.id: _qualityOf(listed),
    };
    final seen = (
      listed:
          !setEquals(keys, _jobKeys) ||
          !identical(installed, _installedSeen) ||
          !mapEquals(qualities, _qualitiesSeen),
      added: downloads.revision != _revisionSeen,
    );
    _qualitiesSeen = qualities;
    _installedSeen = installed;
    _revisionSeen = downloads.revision;
    _jobKeys = keys;
    return seen;
  }

  /// A count looks at every file, so one runs at a time; a change that
  /// comes meanwhile is counted when it ends.
  Future<void> _readAudio() async {
    if (_reading) {
      _readAgain = true;
      return;
    }
    _reading = true;
    try {
      do {
        _readAgain = false;
        try {
          await _countAudio();
        } on Exception catch (error, stack) {
          FlutterError.reportError(
            FlutterErrorDetails(
              exception: error,
              stack: stack,
              library: 'recitation picker',
            ),
          );
        }
      } while (_readAgain && !_disposed);
    } finally {
      _reading = false;
    }
  }

  Future<void> _countAudio() async {
    final downloads = _downloads;
    if (downloads == null) return;
    final found = <String, ({int quality, AudioCoverage coverage})>{};
    for (final listed
        in _recitations?.recitations ?? const <CatalogueRecitation>[]) {
      if (_installs?.installed.any((p) => p.id == listed.packId) != true) {
        continue;
      }
      if (await downloads.contents(listed.id) case Ok(:final value)) {
        final quality = _qualityOf(listed);
        found[listed.packId] = (
          quality: quality,
          coverage: value.coverageAt(
            quality,
            await downloads.present(value, quality),
          ),
        );
      }
    }
    if (_disposed || mapEquals(found, _coverage)) return;
    _coverage = found;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _counts.cancel();
    _changes.removeListener(_onChange);
    super.dispose();
  }
}
