import 'package:holyquran/data/models/pack_manifest_json.dart'
    show timingPackFileName;
import 'package:holyquran/data/services/timing_pack_database.dart';
import 'package:holyquran/domain/models/pack_failure.dart';
import 'package:holyquran/domain/models/pack_manifest.dart';

import 'pack_file_suite.dart';
import 'pack_integrity_suite.dart';

// The integrity suite for one timing pack (docs/CONTENT_PACKS.md, "Format
// version 4"). Every expected value comes from the manifest or from the text
// pack it times; the pack holds numbers only.

void defineTimingPackIntegritySuite(
  String description,
  Future<String> Function() packDirectory, {
  Future<String?> Function()? textPackDirectory,
  bool requireSignature = false,
}) => definePackFileSuite(
  description,
  timingPackFileName,
  packDirectory,
  checks: timingPackChecks,
  textChecks: {'times only words of the text pack': timingTextProblems},
  textPackDirectory: textPackDirectory,
  requireSignature: requireSignature,
);

final timingPackChecks = <String, PackFileCheck>{
  'has the header of a format 4 pack file': (pack) =>
      fileHeaderProblems(pack.file, pack.manifest.formatVersion),
  'has the table and columns of a timing pack, STRICT': (pack) async =>
      rawSchemaProblems(pack.raw, _schema),
  'sits in the directories its id and version name': (pack) =>
      directoryLocationProblems(pack.directory),
  'is named after the recitation pack it times': timingIdProblems,
  'holds counts.ayat ayat and counts.segments segments': timingCountProblems,
  'has segments that are valid and in order within each ayah':
      timingOrderProblems,
  'is read by the production reader': timingReadProblems,
};

const _schema = {
  'segment': (
    true,
    [
      'surah INTEGER NOT NULL pk1',
      'ayah INTEGER NOT NULL pk2',
      'first_word INTEGER NOT NULL pk3',
      'last_word INTEGER NOT NULL',
      'start_ms INTEGER NOT NULL',
      'end_ms INTEGER NOT NULL',
    ],
  ),
};

typedef _Segment = ({
  int surah,
  int ayah,
  int firstWord,
  int lastWord,
  int start,
  int end,
});

List<_Segment> _segments(PackFileUnderTest pack) => [
  for (final [surah, ayah, first, last, start, end] in pack.raw.rows(
    'SELECT surah, ayah, first_word, last_word, start_ms, end_ms '
    'FROM segment ORDER BY surah, ayah, first_word',
  ))
    (
      surah: surah! as int,
      ayah: ayah! as int,
      firstWord: first! as int,
      lastWord: last! as int,
      start: start! as int,
      end: end! as int,
    ),
];

Future<List<String>> timingIdProblems(PackFileUnderTest pack) async {
  final manifest = pack.manifest;
  final expected = '${manifest.recitationPack.id}-timing';
  return [if (manifest.id != expected) 'the id is not $expected'];
}

Future<List<String>> timingCountProblems(PackFileUnderTest pack) async {
  final counts = pack.manifest.kindCounts;
  if (counts is! TimingCounts) return ['counts are not those of a timing pack'];
  final segments = _segments(pack);
  final ayat = {for (final s in segments) (s.surah, s.ayah)}.length;
  return [
    if (ayat != counts.ayat) 'counts.ayat is ${counts.ayat}; it holds $ayat',
    if (segments.length != counts.segments)
      'counts.segments is ${counts.segments}; it holds ${segments.length}',
  ];
}

Future<List<String>> timingOrderProblems(PackFileUnderTest pack) async {
  final problems = <String>[];
  _Segment? before;
  for (final s in _segments(pack)) {
    final at = '${s.surah}:${s.ayah} word ${s.firstWord}';
    if (s.surah < 1 || s.ayah < 1 || s.firstWord < 1) {
      problems.add('$at: not numbered from 1');
    }
    if (s.lastWord < s.firstWord) problems.add('$at: ends before it starts');
    if (s.start < 0 || s.end <= s.start) {
      problems.add('$at: spans ${s.start} to ${s.end} ms');
    }
    if (before != null && before.surah == s.surah && before.ayah == s.ayah) {
      if (s.firstWord <= before.lastWord) {
        problems.add('$at: starts within the words of the one before');
      }
      if (s.start < before.end) {
        problems.add('$at: starts before the one before ends');
      }
    }
    before = s;
  }
  return problems;
}

Future<List<String>> timingReadProblems(PackFileUnderTest pack) async {
  final problems = <String>[];
  final TimingPackDatabase database;
  try {
    database = TimingPackDatabase.open(
      pack.file.path,
      formatVersion: pack.manifest.formatVersion,
    );
  } on PackFailure catch (failure) {
    return ['the production reader refuses the pack: $failure'];
  }
  pack.onClose(database.close);
  try {
    database.check();
    final stored = _segments(pack);
    final ayat = {for (final s in stored) (s.surah, s.ayah)};
    final read = [
      for (final (surah, ayah) in ayat)
        for (final s in database.segmentsOf(surah, ayah))
          (
            surah: surah,
            ayah: ayah,
            firstWord: s.firstWord,
            lastWord: s.lastWord,
            start: s.start.inMilliseconds,
            end: s.end.inMilliseconds,
          ),
    ];
    if ('$read' != '$stored') {
      problems.add('the app gives other segments than the file holds');
    }
  } on PackFailure catch (failure) {
    problems.add('the production reader refuses the pack: $failure');
  }
  return problems;
}

Future<List<String>> timingTextProblems(PackFileUnderTest pack) async {
  final words = <(int, int), int>{
    for (final [surah, ayah, count] in pack.text!.rows(
      'SELECT surah, ayah, max(number) FROM word GROUP BY surah, ayah',
    ))
      (surah! as int, ayah! as int): count! as int,
  };
  return [
    for (final s in _segments(pack))
      if (words[(s.surah, s.ayah)] case final count?)
        if (s.lastWord > count)
          '${s.surah}:${s.ayah} word ${s.lastWord}: the ayah has $count words'
        else
          ...const <String>[]
      else
        '${s.surah}:${s.ayah}: not an ayah with words in the text pack',
  ];
}
