import 'package:holyquran/config/test_copy.dart';

const _define = String.fromEnvironment('HOLYQURAN_BASE_PACK');

/// The base pack this build bundles under `assets/packs/<id>/<version>/`,
/// named by the define `HOLYQURAN_BASE_PACK=<id>/<version>` when the build is
/// made (D-206). Null in a build without the define: the base pack is then
/// missing, as before B0.2 (D-180). Only a signed, verified pack is ever
/// bundled, and it never enters Git (D-030). Reading it throws when the
/// build is also an unapproved test copy.
final ({String id, int version})? bundledBasePack = parseBundledBasePack(
  _define,
  testCopy: testCopy != null,
);

/// The base pack this build reads: the unapproved test copy's pack when the
/// build is one (D-163), else the bundled one. Reading it throws as
/// [bundledBasePack] does.
({String id, int version})? get basePackInUse {
  final bundled = bundledBasePack;
  return testCopy?.pack ?? bundled;
}

final _idPattern = RegExp(r'^[a-z0-9][a-z0-9-]*$');
const _testCopyIdPrefix = 'unapproved-';

/// The pack [define], `<id>/<version>`, names; null when it is empty.
///
/// Throws a [StateError] when [testCopy] is true, since a build is one or the
/// other, or when the id begins `unapproved-`, which only a test copy has
/// (D-163). Throws a [FormatException] when [define] is not `<id>/<version>`
/// with a version of 1 or more.
({String id, int version})? parseBundledBasePack(
  String define, {
  required bool testCopy,
}) {
  if (define.isEmpty) return null;
  if (testCopy) {
    throw StateError(
      'HOLYQURAN_BASE_PACK is set in a build that is an unapproved test '
      'copy: a build bundles a base pack or is a test copy, not both '
      '(D-206).',
    );
  }
  final parts = define.split('/');
  final version = parts.length == 2 ? int.tryParse(parts[1]) : null;
  if (version == null ||
      version < 1 ||
      '$version' != parts[1] ||
      !_idPattern.hasMatch(parts[0])) {
    throw FormatException('HOLYQURAN_BASE_PACK is not <id>/<version>', define);
  }
  if (parts[0].startsWith(_testCopyIdPrefix)) {
    throw StateError(
      'The bundled base pack id must not begin "$_testCopyIdPrefix": that '
      'prefix marks a pack no one approved (D-163).',
    );
  }
  return (id: parts[0], version: version);
}
