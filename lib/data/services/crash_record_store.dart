import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../../utils/result.dart';

/// The file is larger than [CrashRecordStore.maxBytes] or is not UTF-8: it
/// cannot be one the app wrote.
final class CrashRecordFileCorrupt implements Exception {
  const CrashRecordFileCorrupt();
}

/// The text of the crash record file in the application-support directory
/// (NF-21), where the user's database also lives: private to the app and
/// outside every backup. It reads, replaces and deletes that one file and
/// knows nothing of its format. The file is replaced by renaming
/// `crash-records.json.tmp` over it, so that a cut-off write leaves the old
/// file whole. A file over [maxBytes] or not valid UTF-8 is not read: [read]
/// fails with [CrashRecordFileCorrupt], the length being checked first.
interface class CrashRecordStore {
  CrashRecordStore({Future<Directory> Function()? supportDirectory})
    : _support = supportDirectory ?? getApplicationSupportDirectory;

  static const fileName = 'crash-records.json';

  /// Far above the largest file the app writes: five records of thirty frames.
  static const maxBytes = 256 * 1024;
  static const _tempName = '$fileName.tmp';

  final Future<Directory> Function() _support;

  /// The file's text; null when there is none.
  Future<Result<String?>> read() => _run(() async {
    final file = await _file(fileName);
    if (!await file.exists()) return null;
    if (await file.length() > maxBytes) throw const CrashRecordFileCorrupt();
    final bytes = await file.readAsBytes();
    if (bytes.length > maxBytes) throw const CrashRecordFileCorrupt();
    try {
      return utf8.decode(bytes);
    } on FormatException {
      throw const CrashRecordFileCorrupt();
    }
  });

  Future<Result<void>> write(String text) => _run(() async {
    final temp = await _file(_tempName);
    await temp.writeAsString(text, flush: true);
    await temp.rename((await _file(fileName)).path);
  });

  /// Deletes the file; a file that is not there is fine.
  Future<Result<void>> delete() => _run(() async {
    final file = await _file(fileName);
    if (await file.exists()) await file.delete();
    final temp = await _file(_tempName);
    if (await temp.exists()) await temp.delete();
  });

  Future<File> _file(String name) async =>
      File('${(await _support()).path}/$name');

  Future<Result<T>> _run<T>(Future<T> Function() action) async {
    try {
      return Ok(await action());
    } on Exception catch (error) {
      return Failure(error);
    }
  }
}
