import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../../domain/models/download_progress.dart';
import '../../domain/models/held_parts.dart';
import '../../domain/models/install_job.dart';
import '../../domain/models/installed_pack.dart';
import '../../domain/models/pack_failure.dart';
import '../../domain/models/pack_manifest.dart';
import '../../domain/models/verified_pack.dart';
import '../../utils/result.dart';
import '../models/pack_manifest_json.dart';
import '../services/connectivity_service.dart';
import '../services/download_service.dart';
import '../services/free_space_service.dart';
import '../services/installed_packs_store.dart';
import '../services/pack_file_service.dart';
import 'pack_repository.dart';

/// Installs, rolls back and deletes packs (`OF-04` to `OF-07`). Listeners
/// hear of every change to [installed] and [jobs].
abstract interface class PackInstallRepository implements Listenable {
  /// Completes once the installed packs have been read: a [Failure] when the
  /// store could not open, or when an installed manifest could not be read;
  /// in that case the other packs are listed and installs still run.
  Future<Result<void>> get started;

  List<InstalledPack> get installed;

  /// The queue in order, the running job first, then the jobs that failed.
  List<InstallJob> get jobs;

  /// Queues [request] and completes when it is installed or has failed. A
  /// newer version kept beside the active one after a rollback is not
  /// fetched again: it is verified and made active at once (`OF-06`).
  Future<Result<InstalledPack>> install(InstallRequest request);

  Future<void> pause(String packId);

  /// Resumes a paused job, or one stopped for low space after checking the
  /// space again.
  Future<void> resume(String packId);

  /// Cancels the job for [packId], or dismisses its failure.
  Future<void> cancel(String packId);

  Future<Result<InstalledPack>> rollback(String packId);

  Future<Result<void>> delete(String packId);
}

/// [PackInstallRepository] on the device. Jobs run one at a time, in order;
/// a paused job, or one stopped for low space, holds the queue, and a failed
/// one leaves it. A job waiting for its network, between files or with the
/// downloader holding its file, steps aside for a job behind it whose
/// network is up, and goes on after it (D-227); while none is, the jobs
/// behind it show that they wait for theirs too. Each job fetches the
/// manifest and checks it against the request, then the files it lists into
/// staging, reusing files an earlier attempt left there whole; verifies the pack, fetching a file that fails
/// its hash once more; applies the signature policy (D-108); and activates
/// it. Staging is kept after a network failure, so the next attempt resumes,
/// and discarded after a rejection or a cancel.
final class LocalPackInstallRepository extends ChangeNotifier
    implements PackInstallRepository {
  LocalPackInstallRepository({
    required this._openStore,
    required this._downloads,
    required this._urlCheck,
    required this._connectivity,
    required this._freeSpace,
    required this._files,
    required this._verifier,
    required this._policy,
    required this._acceptUnchecked,
    this._onPackChanged,
    this._reservedPackIds = const {},
  });

  static const _manifest = 'manifest.json';
  static const _signature = 'manifest.json.sig';

  final Future<InstalledPacksStore> Function() _openStore;
  final DownloadService _downloads;
  final UrlCheck _urlCheck;
  final ConnectivityService _connectivity;
  final FreeSpaceService _freeSpace;
  final PackFileService _files;
  final PackRepository _verifier;
  final UrlPolicy _policy;

  /// Whether a pack whose signature was not checked may be activated: only
  /// outside release builds (D-108).
  final bool _acceptUnchecked;

  /// Called with the id of a pack whose files were replaced, rolled back or
  /// deleted, so that what was said of the old files is not kept for the
  /// new ones.
  final void Function(String packId)? _onPackChanged;

  /// Ids that are never installed, rolled back or deleted: the bundled base
  /// pack's, which shares its folder with the installed packs.
  final Set<String> _reservedPackIds;

  final _started = Completer<Result<void>>();
  final _queue = <_Job>[];
  final _failed = <String, InstallJob>{};
  InstalledPacksStore? _store;
  StreamSubscription<NetworkKind>? _networkChanges;
  NetworkKind _network = NetworkKind.none;

  /// Packs being rolled back or deleted; no job for them may start meanwhile.
  final _changing = <String>{};
  List<InstalledPack> _installed = const [];
  _Job? _current;
  bool _starting = false;
  bool _disposed = false;

  @override
  Future<Result<void>> get started => _started.future;

  @override
  List<InstalledPack> get installed => _installed;

  @override
  List<InstallJob> get jobs => List.unmodifiable([
    for (final job in _queue) InstallJob(job.request, job.state),
    ..._failed.values,
  ]);

  /// Opens the store, recovers it from a cut-short change, starts the
  /// downloader and reads the installed packs. Throws nothing but an
  /// [Error], which is a bug: [started] still completes, as a failure, so
  /// that no install waits for it for ever.
  Future<Result<void>> start() async {
    if (_starting) return started;
    _starting = true;
    Result<void> result = const Failure(StoreFailed('', 'the start stopped'));
    try {
      final store = await _openStore();
      await store.recover();
      await _downloads.start();
      // A failed connectivity event changes nothing: each job asks for the
      // network again before each file.
      _networkChanges = _connectivity.changes.listen(
        _onNetwork,
        onError: (Object _) {},
      );
      _store = store;
      result = await _reload();
    } on Exception catch (e) {
      result = Failure(e);
    } finally {
      _started.complete(result);
      _notify();
      unawaited(_drain());
    }
    return result;
  }

  @override
  Future<Result<InstalledPack>> install(InstallRequest request) async {
    final id = request.packId;
    if (!InstalledPacksStore.isValidId(id)) return Failure(InvalidPackId(id));
    if (_reservedPackIds.contains(id)) return Failure(ReservedPackId(id));
    for (final url in request.urls) {
      if (!_policy.allows(url)) return Failure(UrlNotAllowed(id, url));
    }
    if (await _unavailable() case final failure?) return Failure(failure);
    switch (_standing(request)) {
      case _Standing.installed:
        return Failure(AlreadyInstalled(id, request.version));
      case _Standing.keptNewer:
        if (_jobOf(id) != null || _changing.contains(id)) {
          return Failure(AlreadyQueued(id));
        }
        _failed.remove(id);
        // After a rollback the newer version is the kept one: it comes back
        // by swapping the two when its files are still on the device and
        // pass every check, and is fetched like any other when they do not.
        if (await _rollForward(request) case final result?) return result;
        if (_jobOf(id) != null || _changing.contains(id)) {
          return Failure(AlreadyQueued(id));
        }
      case _Standing.absent:
        if (_jobOf(id) != null || _changing.contains(id)) {
          return Failure(AlreadyQueued(id));
        }
        _failed.remove(id);
    }
    final job = _Job(request);
    _queue.add(job);
    _notify();
    // A running job that waits for its network looks again at the queue.
    _current?.wake();
    unawaited(_drain());
    return job.result.future;
  }

  /// How [request] stands against what is installed.
  _Standing _standing(InstallRequest request) {
    final installed = _installed
        .where((pack) => pack.id == request.packId)
        .firstOrNull;
    if (installed == null) return _Standing.absent;
    final kept = installed.previousVersion == request.version;
    if (kept && request.version > installed.version) return _Standing.keptNewer;
    return installed.version == request.version || kept
        ? _Standing.installed
        : _Standing.absent;
  }

  @override
  Future<void> pause(String packId) async {
    final job = _jobOf(packId);
    if (job == null || job.paused || job.state is InstallVerifying) return;
    job.paused = true;
    _set(job, InstallPaused(job.progress));
    if (job.order case final order?) {
      // A task the plugin cannot pause is ended; it starts again on resume.
      if (!await _downloads.pause(order) && job.paused && job.order == order) {
        await _downloads.cancel(order);
        // A job that stepped aside fetches the file anew when it runs.
        if (!identical(job, _current)) {
          job
            ..order = null
            ..download = null;
        }
      }
    }
  }

  @override
  Future<void> resume(String packId) async {
    final job = _jobOf(packId);
    if (job == null || !job.held) return;
    job
      ..paused = false
      ..lowSpace = false;
    final order = job.order;
    _set(
      job,
      order == null || !identical(job, _current)
          ? const InstallQueued()
          : InstallDownloading(job.progress),
    );
    job.wake();
    if (order != null) await _downloads.resume(order);
  }

  @override
  Future<void> cancel(String packId) async {
    if (_failed.remove(packId) != null) _notify();
    final job = _jobOf(packId);
    if (job == null) return;
    job
      ..cancelled = true
      ..wake();
    if (job == _current) {
      if (job.order case final order?) await _downloads.cancel(order);
      return;
    }
    _queue.remove(job);
    _notify();
    if (job.order case final order?) await _downloads.cancel(order);
    await _discardStaging(job.request);
    job.result.complete(Failure(InstallCancelled(packId)));
  }

  @override
  Future<Result<InstalledPack>> rollback(String packId) async {
    if (_reservedPackIds.contains(packId)) {
      return Failure(ReservedPackId(packId));
    }
    if (await _unavailable() case final failure?) return Failure(failure);
    if (_jobOf(packId) != null || !_changing.add(packId)) {
      return Failure(AlreadyQueued(packId));
    }
    try {
      return await _swapVersions(packId);
    } on Exception catch (e) {
      return Failure(StoreFailed(packId, '$e'));
    } finally {
      _changing.remove(packId);
    }
  }

  /// Makes the kept newer version the active one again, after checking that
  /// it is the catalogue's, that it fits the request and that it still
  /// verifies. A copy that fails any of these is discarded and null is
  /// returned, so that the caller fetches the version afresh: the row then
  /// shows the download's own failure, not a silent one.
  Future<Result<InstalledPack>?> _rollForward(InstallRequest request) async {
    final id = request.packId;
    if (!_changing.add(id)) return Failure(AlreadyQueued(id));
    try {
      switch (_standing(request)) {
        case _Standing.installed:
          return Failure(AlreadyInstalled(id, request.version));
        case _Standing.absent:
          return null;
        case _Standing.keptNewer:
          break;
      }
      try {
        if (await _keptCopyIsSound(request)) {
          final swapped = await _swapVersions(id);
          if (swapped is Ok) return swapped;
        }
      } on Exception {
        // Treated like a copy that fails its checks.
      }
      await _discardKept(request);
      return null;
    } finally {
      _changing.remove(id);
    }
  }

  Future<bool> _keptCopyIsSound(InstallRequest request) async {
    final directory = _store!.versionPath(request.packId, request.version);
    final expected = request.manifest;
    if (!await _matches(
      '$directory/$_manifest',
      expected.bytes,
      expected.sha256,
    )) {
      return false;
    }
    final PackManifest manifest;
    switch (await _readManifest(directory)) {
      case Ok(:final value):
        manifest = value;
      case Failure():
        return false;
    }
    if (_requestMismatch(manifest, request) != null) return false;
    return switch (await _verifier.verify(directory)) {
      Ok(:final value) => value.signatureChecked || _acceptUnchecked,
      Failure() => false,
    };
  }

  /// Removes the kept copy so that the download can be activated. When that
  /// fails the download still runs and ends in its own failure.
  Future<void> _discardKept(InstallRequest request) async {
    try {
      await _store!.discardKept(request.packId, request.version);
      await _reload();
    } on Exception {
      // The download's activation refuses the folder and fails visibly.
    }
  }

  /// Swaps the active and the kept version of [packId] and reads the packs
  /// again; the caller holds [packId] in [_changing].
  Future<Result<InstalledPack>> _swapVersions(String packId) async {
    switch (await _store!.rollback(packId)) {
      case Failure(:final error):
        return Failure(error);
      case Ok(:final value):
        await _reloadAfterChange(packId);
        return switch (_installed
            .where((pack) => pack.id == packId)
            .firstOrNull) {
          final pack? => Ok(pack),
          null => Failure(
            StoreFailed(
              packId,
              'manifest of version ${value.active} not readable',
            ),
          ),
        };
    }
  }

  @override
  Future<Result<void>> delete(String packId) async {
    if (_reservedPackIds.contains(packId)) {
      return Failure(ReservedPackId(packId));
    }
    if (await _unavailable() case final failure?) return Failure(failure);
    if (_jobOf(packId) != null || !_changing.add(packId)) {
      return Failure(AlreadyQueued(packId));
    }
    try {
      final result = await _store!.delete(packId);
      if (result is Ok) {
        await _reloadAfterChange(packId);
      } else {
        await _reload();
      }
      return result;
    } on Exception catch (e) {
      return Failure(StoreFailed(packId, '$e'));
    } finally {
      _changing.remove(packId);
    }
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_networkChanges?.cancel());
    super.dispose();
  }

  /// Why nothing can be changed: the store did not open.
  Future<Exception?> _unavailable() async => switch (await started) {
    Failure(:final error) when _store == null => error,
    _ => null,
  };

  _Job? _jobOf(String packId) =>
      _queue.where((job) => job.request.packId == packId).firstOrNull;

  Future<void> _drain() async {
    if (_current != null || !_started.isCompleted) return;
    while (_queue.isNotEmpty) {
      final job = _current = _queue.first;
      final Result<InstalledPack> result;
      try {
        result = await _run(job);
      } on _StepAside catch (aside) {
        // What it staged stays, so it resumes from there when it runs again.
        _queue
          ..remove(aside.to)
          ..insert(0, aside.to);
        aside.to.state = const InstallQueued();
        job
          ..total = null
          ..done = 0
          ..fileReceived = 0;
        _current = null;
        _notify();
        continue;
      }
      _queue.remove(job);
      _current = null;
      if (result case Failure(error: final InstallFailure failure)
          when failure is! InstallCancelled) {
        _failed[job.request.packId] = InstallJob(
          job.request,
          InstallFailed(failure),
        );
      }
      job.result.complete(result);
      _notify();
    }
  }

  Future<Result<InstalledPack>> _run(_Job job) async {
    final request = job.request;
    Result<InstalledPack> result;
    try {
      result = await _install(job);
    } on _StepAside {
      rethrow;
    } on Exception catch (e) {
      result = Failure(StoreFailed(request.packId, '$e'));
    }
    if (result case Failure(
      error: ManifestRejected() ||
          FileRejected() ||
          VerificationFailed() ||
          SignatureNotChecked() ||
          InstallCancelled(),
    )) {
      await _discardStaging(request);
    }
    return result;
  }

  Future<Result<InstalledPack>> _install(_Job job) async {
    final request = job.request;
    final id = request.packId;
    final staging = job.staging = await _store!.prepareStaging(
      id,
      request.version,
    );

    if (await _fetchManifest(job) case final failure?) return Failure(failure);
    if (request.signature case final url?
        when await _files.sizeOf('$staging/$_signature') == null) {
      if (await _fetch(job, _signature, url) case final failure?) {
        return Failure(failure);
      }
    }

    final PackManifest manifest;
    switch (await _readManifest(staging)) {
      case Ok(:final value):
        manifest = value;
      case Failure(error: final PackFailure failure):
        return Failure(VerificationFailed(id, failure));
      case Failure(:final error):
        return Failure(StoreFailed(id, '$error'));
    }
    if (_requestMismatch(manifest, request) case final failure?) {
      return Failure(failure);
    }

    await _reuseInstalledParts(job, manifest);
    final missing = [
      for (final file in manifest.files)
        if (!await _matches('$staging/${file.name}', file.bytes, file.sha256))
          file,
    ];
    job.total = missing.fold<int>(0, (sum, file) => sum + file.bytes);
    if (await _waitForSpace(job) case final failure?) return Failure(failure);
    for (final file in missing) {
      if (await _refetch(job, file) case final failure?) {
        return Failure(failure);
      }
    }
    return _verifyAndActivate(job, manifest);
  }

  /// Copies into staging each part of a pages pack that an installed version
  /// of it already holds, by SHA-256 (docs/CONTENT_PACKS.md, "Install,
  /// update and rollback"). A copy that does not match the manifest entry is
  /// removed, and the part is fetched like any other.
  Future<void> _reuseInstalledParts(_Job job, PackManifest manifest) async {
    if (manifest.kind != PackKind.pages) return;
    final id = job.request.packId;
    final held = HeldParts();
    for (final pack in _installed.where((pack) => pack.id == id)) {
      final directories = [
        pack.directory,
        if (pack.previousVersion case final previous?)
          _store!.versionPath(id, previous),
      ];
      for (final directory in directories) {
        if (await _readManifest(directory) case Ok(:final value)) {
          held.add(directory, value);
        }
      }
    }
    for (final file in manifest.files) {
      if (job.cancelled) return;
      final source = held.find(file.sha256, file.bytes);
      final staged = '${job.staging}/${file.name}';
      if (source == null || await _matches(staged, file.bytes, file.sha256)) {
        continue;
      }
      try {
        await _store!.copyIntoStaging(
          id,
          job.request.version,
          file.name,
          '${source.origin}/${source.file.name}',
        );
      } on FileSystemException {
        // The part is fetched instead.
      }
      if (!await _matches(staged, file.bytes, file.sha256)) {
        await _store!.discardStagedFile(id, job.request.version, file.name);
      }
    }
  }

  /// Why [manifest] does not fit the catalogue's [request]: the timing pack
  /// it names, or a file the request gives no URL for.
  InstallFailure? _requestMismatch(
    PackManifest manifest,
    InstallRequest request,
  ) {
    final id = request.packId;
    if (manifest.kind == PackKind.timing) {
      final times = manifest.recitationPack.id;
      if (times != request.recitationPack) {
        return VerificationFailed(
          id,
          PackInconsistent(
            id,
            'times the recitation pack $times, the catalogue has '
            '${request.recitationPack ?? 'none'} for it',
          ),
        );
      }
    } else if (request.recitationPack != null) {
      return VerificationFailed(
        id,
        PackInconsistent(id, 'is not a timing pack, as the catalogue says'),
      );
    }
    for (final file in manifest.files) {
      if (!request.files.containsKey(file.name)) {
        return FileUrlMissing(id, file.name);
      }
    }
    return null;
  }

  /// The manifest in staging, matching the request; fetched once more when
  /// it does not.
  Future<InstallFailure?> _fetchManifest(_Job job) async {
    final request = job.request;
    final expected = request.manifest;
    final path = '${job.staging}/$_manifest';
    for (var attempt = 0; attempt < 2; attempt++) {
      if (await _matches(path, expected.bytes, expected.sha256)) return null;
      await _store!.discardStagedFile(
        request.packId,
        request.version,
        _manifest,
      );
      if (await _fetch(job, _manifest, expected.url) case final failure?) {
        return failure;
      }
    }
    return await _matches(path, expected.bytes, expected.sha256)
        ? null
        : ManifestRejected(request.packId);
  }

  Future<Result<PackManifest>> _readManifest(String directory) async {
    final bytes = await _files.readIfExists('$directory/$_manifest');
    if (bytes == null) {
      return Failure(ManifestUnreadable(directory, '$_manifest is missing'));
    }
    return parsePackManifest(bytes, pack: directory);
  }

  Future<Result<InstalledPack>> _verifyAndActivate(
    _Job job,
    PackManifest manifest,
  ) async {
    final request = job.request;
    final id = request.packId;
    final fetchedAgain = <String>{};
    while (true) {
      if (!await _ready(job, network: false)) {
        return Failure(InstallCancelled(id));
      }
      _set(job, const InstallVerifying());
      final VerifiedPack pack;
      switch (await _verifier.verify(job.staging!)) {
        case Ok(:final value):
          pack = value;
        case Failure(error: FileHashMismatch(:final file)):
          if (!fetchedAgain.add(file)) return Failure(FileRejected(id, file));
          final entry = manifest.files.firstWhere((f) => f.name == file);
          job.total = (job.total ?? 0) + entry.bytes;
          if (await _refetch(job, entry) case final failure?) {
            return Failure(failure);
          }
          continue;
        case Failure(error: final PackFailure failure):
          return Failure(VerificationFailed(id, failure));
        case Failure(:final error):
          return Failure(StoreFailed(id, '$error'));
      }
      if (job.cancelled) return Failure(InstallCancelled(id));
      if (!pack.signatureChecked && !_acceptUnchecked) {
        return Failure(SignatureNotChecked(id));
      }
      switch (await _store!.activate(id, request.version)) {
        case Ok(:final value):
          await _reloadAfterChange(id);
          return Ok(
            InstalledPack(
              manifest: pack.manifest,
              directory: value.directory,
              previousVersion: value.previous,
              keptBytes: switch (value.previous) {
                final previous? => await _store!.versionBytes(id, previous),
                null => 0,
              },
            ),
          );
        case Failure(:final error):
          return Failure(
            error is InstallFailure ? error : StoreFailed(id, '$error'),
          );
      }
    }
  }

  /// Fetches [file] afresh: what staging holds of it is removed first,
  /// unless the downloader still holds the file for the job.
  Future<InstallFailure?> _refetch(_Job job, PackFile file) async {
    final request = job.request;
    if (job.download == null || !job.order!.path.endsWith('/${file.name}')) {
      await _store!.discardStagedFile(
        request.packId,
        request.version,
        file.name,
      );
    }
    final failure = await _fetch(job, file.name, request.files[file.name]!);
    if (failure == null) job.done += file.bytes;
    return failure;
  }

  /// Fetches [url] to [name] in staging; null once it has arrived.
  Future<InstallFailure?> _fetch(_Job job, String name, Uri url) async {
    final request = job.request;
    final id = request.packId;
    while (true) {
      if (!await _ready(job)) return InstallCancelled(id);
      switch (await _urlCheck.checkRedirects(url, _policy)) {
        case Ok():
          break;
        case Failure(error: UrlRefused(url: final to, from: final from?)):
          return RedirectRefused(id, from: from, to: to);
        case Failure(error: UrlRefused(:final url)):
          return UrlNotAllowed(id, url);
        case Failure():
          return DownloadFailed(id, name);
      }
      if (job.cancelled) return InstallCancelled(id);
      if (job.held) continue;

      final path =
          '${InstalledPacksStore.stagingRelativePath(id, request.version)}'
          '/$name';
      // A file the job left to the downloader when it stepped aside goes on
      // from where it was.
      if (job.order case final order?
          when order.path != path || order.url != url) {
        job.download = null;
      }
      final order = job.order = job.download == null
          ? FileOrder(url: url, path: path, wifiOnly: request.wifiOnly)
          : job.order!;
      job.fileReceived = 0;
      _set(job, InstallDownloading(job.progress));
      final download = job.download ??= _downloads.download(
        order,
        (update) => _onUpdate(job, update),
      );
      final outcome = await _awaitDownload(job, download);
      job
        ..order = null
        ..download = null
        ..fileReceived = 0;
      if (job.cancelled) return InstallCancelled(id);
      switch (outcome) {
        case FileDownloaded():
          return null;
        case _ when job.paused:
          continue;
        case FileDownloadNoSpace():
          job.lowSpace = true;
          _set(
            job,
            InstallStoppedLowSpace(
              neededBytes: job.remaining + packSpaceReserveBytes,
              freeBytes: await _freeSpace.freeBytesAt(job.staging!),
            ),
          );
          if (await _waitForSpace(job) case final failure?) return failure;
        case FileDownloadFailed(statusCode: null)
            when !await _networkAllows(request.wifiOnly):
          // The file failed before the downloader saw the network go: wait
          // for it, then ask for the file again.
          continue;
        case FileDownloadCanceled():
          return DownloadFailed(id, name);
        case FileDownloadFailed(:final statusCode):
          return DownloadFailed(id, name, statusCode: statusCode);
      }
    }
  }

  /// The outcome of [download]. Throws [_StepAside] when the downloader
  /// holds the file for the job's network while a job behind it could run
  /// now (D-227): the file stays with the downloader, which keeps what has
  /// arrived, and the job takes it up again when it runs.
  Future<FileDownloadOutcome> _awaitDownload(
    _Job job,
    Future<FileDownloadOutcome> download,
  ) async {
    while (true) {
      final outcome = await Future.any<FileDownloadOutcome?>([
        download,
        job.sleep().then((_) => null),
      ]);
      if (outcome != null) {
        job.forgetSleep();
        return outcome;
      }
      if (job.held ||
          job.cancelled ||
          await _networkAllows(job.request.wifiOnly)) {
        continue;
      }
      if (_runnableBehind(job) case final next?) throw _StepAside(next);
    }
  }

  /// A job other than [job] that could run on the network now.
  _Job? _runnableBehind(_Job job) => _queue
      .where(
        (other) =>
            !identical(other, job) &&
            !other.held &&
            !other.cancelled &&
            _allows(_network, other.request.wifiOnly),
      )
      .firstOrNull;

  /// Waits until the job is not held and, when [network], its network is
  /// up; false when it was cancelled. Throws [_StepAside] when it waits for
  /// its network and a job behind it could run now.
  Future<bool> _ready(_Job job, {bool network = true}) async {
    while (!job.cancelled) {
      if (job.held) {
        await job.sleep();
        continue;
      }
      if (!network) return true;
      if (await _networkAllows(job.request.wifiOnly)) {
        _markBehind(job, waiting: false);
        return true;
      }
      _set(job, _waiting(job));
      if (_runnableBehind(job) case final next?) throw _StepAside(next);
      _markBehind(job, waiting: true);
      await job.sleep();
    }
    return false;
  }

  /// Shows the jobs behind [running] as waiting for their network while
  /// [waiting], since none of them has it, and once it goes on, those whose
  /// network is up as queued.
  void _markBehind(_Job running, {required bool waiting}) {
    var changed = false;
    for (final job in _queue) {
      if (identical(job, running) || job.held || job.cancelled) continue;
      if (waiting == (job.state is InstallWaitingForNetwork)) continue;
      if (!waiting && !_allows(_network, job.request.wifiOnly)) continue;
      job.state = waiting ? _waiting(job) : const InstallQueued();
      changed = true;
    }
    if (changed) _notify();
  }

  /// Waits until the device has room for what is left to fetch and the
  /// reserve. An unknown free space never stops the job.
  Future<InstallFailure?> _waitForSpace(_Job job) async {
    while (true) {
      if (!await _ready(job)) return InstallCancelled(job.request.packId);
      final needed = job.remaining + packSpaceReserveBytes;
      final free = await _freeSpace.freeBytesAt(job.staging!);
      if (free == null || free >= needed) return null;
      job.lowSpace = true;
      _set(job, InstallStoppedLowSpace(neededBytes: needed, freeBytes: free));
    }
  }

  /// A task the downloader holds while the job's network is down is shown
  /// as waiting for it; the downloader does not say why it waits (S5).
  void _onUpdate(_Job job, FileTaskUpdate update) {
    if (job.held || job.cancelled || !identical(job, _current)) return;
    if (update.progress case final progress?) {
      job.fileReceived = progress.receivedBytes;
    }
    final waiting =
        update.status != FileTaskStatus.running &&
        !_allows(_network, job.request.wifiOnly);
    _set(job, waiting ? _waiting(job) : InstallDownloading(job.progress));
  }

  void _onNetwork(NetworkKind kind) {
    _network = kind;
    for (final job in _queue) {
      job.wake();
    }
    final job = _current;
    if (job != null &&
        job.order != null &&
        !job.held &&
        !_allows(kind, job.request.wifiOnly)) {
      _set(job, _waiting(job));
    }
  }

  Future<bool> _networkAllows(bool wifiOnly) async =>
      _allows(_network = await _connectivity.current(), wifiOnly);

  static bool _allows(NetworkKind kind, bool wifiOnly) =>
      wifiOnly ? kind == NetworkKind.unmetered : kind != NetworkKind.none;

  Future<bool> _matches(String path, int bytes, String sha256) async =>
      await _files.sizeOf(path) == bytes &&
      await _files.sha256Of(path) == sha256;

  Future<void> _discardStaging(InstallRequest request) async {
    try {
      await _store?.discardStaging(request.packId, request.version);
    } on Exception {
      // The next attempt checks every staged file against its hash again.
    }
  }

  /// Reads the packs again after the files of [packId] changed, and tells of
  /// the change whether or not the read worked: what was said of the old
  /// files must not outlive them.
  Future<void> _reloadAfterChange(String packId) async {
    try {
      await _reload();
    } finally {
      _onPackChanged?.call(packId);
    }
  }

  /// Reads the installed packs; a [Failure] names the first manifest that
  /// could not be read, and that pack is left out.
  Future<Result<void>> _reload() async {
    final packs = <InstalledPack>[];
    Exception? problem;
    for (final stored in await _store!.readAll()) {
      switch (await _readManifest(stored.directory)) {
        case Ok(:final value):
          packs.add(
            InstalledPack(
              manifest: value,
              directory: stored.directory,
              previousVersion: stored.previous,
              keptBytes: switch (stored.previous) {
                final previous? => await _store!.versionBytes(
                  stored.id,
                  previous,
                ),
                null => 0,
              },
            ),
          );
        case Failure(:final error):
          problem ??= error;
      }
    }
    _installed = List.unmodifiable(packs);
    _notify();
    return problem == null ? const Ok(null) : Failure(problem);
  }

  /// The waiting state of [job], which keeps the furthest progress it showed
  /// since the file in flight is fetched again from the staged part, and a
  /// job that stopped waiting and waits again must not fall back.
  InstallWaitingForNetwork _waiting(_Job job) {
    final now = job.progress;
    final shown = switch (job.state) {
      InstallDownloading(:final progress) ||
      InstallPaused(:final progress) ||
      InstallWaitingForNetwork(:final progress) => progress,
      _ => null,
    };
    final progress = shown != null && shown.receivedBytes > now.receivedBytes
        ? DownloadProgress(
            receivedBytes: shown.receivedBytes,
            totalBytes: now.totalBytes ?? shown.totalBytes,
          )
        : now;
    return InstallWaitingForNetwork(
      wifiOnly: job.request.wifiOnly,
      progress: progress,
    );
  }

  void _set(_Job job, InstallState state) {
    job.state = state;
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }
}

enum _Standing { absent, installed, keptNewer }

/// The running job waits for its network while [to], behind it, could run.
final class _StepAside implements Exception {
  const _StepAside(this.to);

  final _Job to;
}

final class _Job {
  _Job(this.request);

  final InstallRequest request;
  final result = Completer<Result<InstalledPack>>();
  InstallState state = const InstallQueued();
  bool paused = false;
  bool lowSpace = false;
  bool cancelled = false;
  String? staging;
  FileOrder? order;

  /// The download of [order], kept when the job steps aside mid-file.
  Future<FileDownloadOutcome>? download;

  /// Bytes this attempt fetches, once the manifest is read.
  int? total;
  int done = 0;
  int fileReceived = 0;
  Completer<void>? _sleeper;
  bool _woken = false;

  bool get held => paused || lowSpace;

  int get remaining => (total ?? 0) - done;

  DownloadProgress get progress =>
      DownloadProgress(receivedBytes: done + fileReceived, totalBytes: total);

  /// Completes at the next [wake], or at once if one came since the last
  /// sleep, so that no wake is lost.
  Future<void> sleep() {
    if (_woken) {
      _woken = false;
      return Future.value();
    }
    return (_sleeper = Completer()).future;
  }

  /// Drops a [sleep] no one waits on any more, so that the next [wake] is
  /// kept for the next one.
  void forgetSleep() => _sleeper = null;

  void wake() {
    final sleeper = _sleeper;
    _sleeper = null;
    if (sleeper == null) {
      _woken = true;
    } else {
      sleeper.complete();
    }
  }
}
