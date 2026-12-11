import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/config/base_pack.dart';

void main() {
  test('the base pack in use is the bundled one outside a test copy', () {
    expect(basePackInUse, bundledBasePack);
  });

  test('a bundled base pack has its manifest and signature in the assets', () {
    if (bundledBasePack case (:final id, :final version)) {
      final directory = 'assets/packs/$id/$version';
      expect(File('$directory/manifest.json').existsSync(), isTrue);
      expect(File('$directory/manifest.json.sig').existsSync(), isTrue);
    } else {
      expect(Directory('assets/packs').existsSync(), isFalse);
    }
  });

  group('parseBundledBasePack', () {
    test('is null with no define', () {
      expect(parseBundledBasePack('', testCopy: false), isNull);
    });

    test('names the id and version of the define', () {
      expect(parseBundledBasePack('base-hafs-kfgqpc/12', testCopy: false), (
        id: 'base-hafs-kfgqpc',
        version: 12,
      ));
    });

    test('is null with no define even for a test copy', () {
      expect(parseBundledBasePack('', testCopy: true), isNull);
    });

    test('throws at start when the build is also a test copy', () {
      expect(
        () => parseBundledBasePack('base-hafs/1', testCopy: true),
        throwsStateError,
      );
    });

    test('refuses what is not <id>/<version>', () {
      for (final define in [
        'base',
        '/1',
        'base/',
        'base/0',
        'base/-1',
        'base/01',
        'base/+1',
        'base/1.5',
        'base/x',
        'base/1/2',
        'Base/1',
        'base id/1',
        '../1',
        '-base/1',
        'base\\x/1',
      ]) {
        expect(
          () => parseBundledBasePack(define, testCopy: false),
          throwsFormatException,
          reason: define,
        );
      }
    });

    test('refuses an id that marks a pack no one approved', () {
      expect(
        () => parseBundledBasePack('unapproved-copy/1', testCopy: false),
        throwsStateError,
      );
    });
  });
}
