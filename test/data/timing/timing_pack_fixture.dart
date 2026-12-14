import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import '../../../testing/packs/raw_pack.dart';
import '../../../testing/packs/synthetic_files.dart';

// A synthetic timing pack (docs/CONTENT_PACKS.md, "Format version 4"): the
// numbers are made up and no text is in it.

const timingRecitationPackId = 'synthetic-reciter';
const timingPackId = 'synthetic-reciter-timing';
const timingTextPackId = 'synthetic-text';
const timingFile = 'timing.sqlite';

/// surah, ayah, first_word, last_word, start_ms, end_ms.
typedef SegmentRow = (int, int, int, int, int, int);

const defaultSegmentRows = <SegmentRow>[
  (1, 1, 1, 1, 0, 500),
  (1, 1, 2, 3, 500, 1400),
  (1, 2, 1, 2, 100, 900),
  (2, 5, 1, 1, 0, 300),
  (2, 5, 3, 4, 350, 800),
];

const segmentTable =
    'CREATE TABLE segment ('
    'surah INTEGER NOT NULL, ayah INTEGER NOT NULL, '
    'first_word INTEGER NOT NULL, last_word INTEGER NOT NULL, '
    'start_ms INTEGER NOT NULL, end_ms INTEGER NOT NULL, '
    'PRIMARY KEY (surah, ayah, first_word)) STRICT, WITHOUT ROWID';

/// 114 digests of made-up bytes, as a text pack's manifest holds them; a
/// different [seed] gives different digests.
Map<String, String> surahDigests([String seed = 'text']) => {
  for (var n = 1; n <= 114; n++)
    '$n': sha256.convert(utf8.encode('$seed surah $n')).toString(),
};

/// The manifest of a valid timing pack, without `files`.
Map<String, Object?> timingManifestFields({
  int ayat = 3,
  int segments = 5,
  Map<String, String>? digests,
}) => {
  'recitation_pack': {'id': timingRecitationPackId, 'version': 1},
  'text_pack': {
    'id': timingTextPackId,
    'surah_sha256': digests ?? surahDigests(),
  },
  'sources': [
    {
      ...syntheticSource('timing', 6, null),
      'trust_grade': 'C',
      'licence': {
        'text': 'Synthetic licence',
        'permission_ref': null,
        'notice': 'Synthetic notice of the changes',
        'allows_export': false,
      },
    },
  ],
  'counts': {'ayat': ayat, 'segments': segments},
};

Map<String, Object?> timingManifest({
  Map<String, Object?>? fields,
  int formatVersion = 4,
  String id = timingPackId,
  int version = 1,
  List<Map<String, Object?>> files = const [
    {
      'name': timingFile,
      'sha256':
          '0000000000000000000000000000000000000000000000000000000000000000',
      'bytes': 1,
    },
  ],
}) => syntheticManifest(
  formatVersion: formatVersion,
  id: id,
  kind: 'timing',
  version: version,
  fields: {...(fields ?? timingManifestFields()), 'files': files},
);

/// Writes `<root>/<id>/<version>/` holding `timing.sqlite` and its
/// manifest, and returns that directory. [edit] changes the manifest after
/// the file entry is filled in; [fill] replaces the rows written.
Future<Directory> buildTimingPack(
  Directory root, {
  List<SegmentRow> rows = defaultSegmentRows,
  int userVersion = 4,
  int applicationId = hqpkApplicationId,
  List<String> schema = const [segmentTable],
  bool wal = false,
  Map<String, Object?>? fields,
  String id = timingPackId,
  int version = 1,
  void Function(Map<String, Object?> manifest)? edit,
}) async {
  final directory = Directory('${root.path}/$id/$version');
  if (directory.existsSync()) directory.deleteSync(recursive: true);
  directory.createSync(recursive: true);
  final file = File('${directory.path}/$timingFile');
  writePackFile(
    file,
    userVersion: userVersion,
    applicationId: applicationId,
    wal: wal,
    schema: schema,
    fill: (db) {
      if (rows.isEmpty) return;
      final insert = db.prepare(
        'INSERT INTO segment VALUES (?, ?, ?, ?, ?, ?)',
      );
      for (final (a, b, c, d, e, f) in rows) {
        insert.execute([a, b, c, d, e, f]);
      }
      insert.close();
    },
  );
  final manifest = timingManifest(
    fields: fields,
    id: id,
    version: version,
    files: [await fileEntry(file)],
  );
  edit?.call(manifest);
  await writeManifest(directory, manifest);
  return directory;
}
