import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../../utils/result.dart';

/// The text of the crash record file in the application-support directory
/// (NF-21), where the user's database also lives: private to the app and
/// outside every backup. It reads, replaces and deletes that one file and
/// knows nothing of its format. The file is replaced by renaming
/// `crash-records.json.tmp` over it, so that a cut-off write leaves the old
/// file whole.
final class CrashRecordStore {
  CrashRecordStore({Future<Directory> Function()? supportDirectory})
    : _support = supportDirectory ?? getApplicationSupportDirectory;

  static const fileName = 'crash-records.json';
  static const _tempName = '$fileName.tmp';

  final Future<Directory> Function() _support;

  /// The file's text; null when there is none.
  Future<Result<String?>> read() => _run(() async {
    final file = await _file(fileName);
    return await file.exists() ? file.readAsString() : null;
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
