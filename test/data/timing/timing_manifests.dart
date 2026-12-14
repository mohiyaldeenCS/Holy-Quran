import 'package:holyquran/domain/models/edition_map.dart';
import 'package:holyquran/domain/models/pack_manifest.dart';

import 'timing_pack_fixture.dart';

// Manifests of the text and recitation packs a synthetic timing pack names.

PackSource syntheticSource(SourceRole role) => PackSource(
  role: role,
  registryRow: 1,
  name: 'Synthetic source',
  publisher: 'Synthetic publisher',
  url: 'https://example.invalid/synthetic',
  version: '1',
  fetchedOn: '2026-01-01',
  fileSha256: '0' * 64,
  trustGrade: TrustGrade.c,
  options: null,
  licence: const PackLicence(
    text: 'Synthetic licence',
    permissionRef: null,
    notice: null,
    allowsExport: false,
  ),
);

const syntheticFile = PackFile(name: 'a.sqlite', sha256: '', bytes: 1);

Map<int, String> syntheticDigests([String seed = 'text']) => {
  for (final MapEntry(:key, :value) in surahDigests(seed).entries)
    int.parse(key): value,
};

PackManifest syntheticTextManifest({
  String id = 'text',
  Map<int, String>? digests,
}) => PackManifest(
  formatVersion: 3,
  id: id,
  kind: PackKind.text,
  version: 1,
  changelog: const [],
  riwaya: 'hafs',
  edition: 'synthetic',
  font: const PackFont(family: 'f', version: '1', sha256: ''),
  sources: [syntheticSource(SourceRole.text)],
  files: const [syntheticFile],
  surahSha256: digests ?? syntheticDigests(),
  counts: PackCounts(
    surahs: 114,
    ayat: 1,
    words: 1,
    marks: 0,
    divisions: {for (final d in Division.values) d: 1},
    sajdas: 0,
  ),
  reviews: const [],
);

PackManifest syntheticRecitationManifest({
  String id = 'rec',
  int version = 1,
}) => PackManifest(
  formatVersion: 2,
  id: id,
  kind: PackKind.recitation,
  version: version,
  changelog: const [],
  riwaya: 'hafs',
  sources: [syntheticSource(SourceRole.recitation)],
  files: const [syntheticFile],
  counts: const RecitationCounts(files: 1),
  reviews: const [],
);

PackManifest syntheticTimingManifest({
  String id = 'rec-timing',
  int version = 1,
  String recitationId = 'rec',
  int recitationVersion = 1,
}) => PackManifest(
  formatVersion: 4,
  id: id,
  kind: PackKind.timing,
  version: version,
  changelog: const [],
  riwaya: 'hafs',
  sources: [syntheticSource(SourceRole.timing)],
  files: const [syntheticFile],
  recitationPack: TimingRecitationRef(
    id: recitationId,
    version: recitationVersion,
  ),
  textPack: TimingTextRef(id: 'text', surahSha256: syntheticDigests()),
  counts: const TimingCounts(ayat: 1, segments: 1),
  reviews: const [],
);
