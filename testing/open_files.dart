import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Fails when this process still holds a file open under [root]. Windows
/// refuses to delete an open file, and Linux does not, so a test that deletes
/// its temporary directory calls this first to find on Linux what only
/// Windows would show. It looks at `/proc/self/fd` and does nothing elsewhere.
void expectNoOpenFilesUnder(Directory root) {
  if (!Platform.isLinux) return;
  final prefix = root.resolveSymbolicLinksSync();
  final open = <String>[];
  for (final entry in Directory('/proc/self/fd').listSync()) {
    try {
      final target = Link(entry.path).targetSync();
      if (target == prefix || target.startsWith('$prefix/')) open.add(target);
    } on FileSystemException {
      // The descriptor that listed the directory is already closed.
    }
  }
  expect(open, isEmpty, reason: 'files still open under $prefix');
}

/// [expectNoOpenFilesUnder], then deletes [root]; the directory goes even when
/// the check fails, so a leak does not also leave the folder behind.
Future<void> deleteExpectingNoOpenFiles(Directory root) async {
  try {
    expectNoOpenFilesUnder(root);
  } finally {
    await root.delete(recursive: true);
  }
}
