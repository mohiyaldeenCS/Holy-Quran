import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import 'raw_pack.dart';
import 'synthetic_files.dart';
import 'synthetic_pack_font.dart' show syntheticPackFontFamily;
import 'synthetic_search_forms.dart';

export 'synthetic_files.dart' show manifestFileName;
export 'synthetic_search_forms.dart';

/// The pinned font the text pack names (pubspec.yaml, D-026).
const amiriQuranFontPath = 'assets/fonts/AmiriQuran-Regular.ttf';

const textFileName = 'text.sqlite';

/// The font file beside a synthetic format 3 pack, outside its `files`
/// (docs/CONTENT_PACKS.md, "Format version 3").
const fontFileName = 'font.ttf';

/// The copyright line of the synthetic font of a format 3 manifest.
const syntheticFontCopyright = 'Synthetic font copyright';

/// A synthetic opening presentation span, as format 3 stores one: a sign and
/// U+00A0. Private-use, so that it is plainly not a Quran sign.
const syntheticOpening = '\u{E000}\u{A0}';

/// A synthetic ending presentation span: U+00A0 and a number glyph.
const syntheticEnding = '\u{A0}\u{E001}';

/// A mark of a synthetic ayah: the number of the word it follows (0 before
/// the first word) and its UTF-16 half-open span.
typedef SyntheticMark = ({int afterWord, int start, int end});

/// One synthetic ayah. Its text is never Quran text.
///
/// [text] is the ayah's own span, what the app shows; [words], [marks], [spans]
/// and [markSpans] count from its start. In a format 3 pack the ayah is stored
/// as [stored], [opening] and [ending] around [text], presentation spans of
/// their own, and the offsets stored are shifted by [shift].
final class SyntheticAyah {
  const SyntheticAyah(
    this.text, {
    this.words,
    this.marks,
    this.opening = '',
    this.ending = '',
  });

  final String text;

  /// The presentation span before [text], or empty.
  final String opening;

  /// The presentation span after [text], or empty.
  final String ending;

  /// The text as a format 3 pack stores it.
  String get stored => '$opening$text$ending';

  /// The offset of [text] in [stored].
  int get shift => opening.length;

  bool get isPresented => opening.isNotEmpty || ending.isNotEmpty;

  /// The presentation spans a format 3 pack stores for this ayah: the
  /// number of words before each, and its UTF-16 half-open span in [stored].
  List<({int afterWord, int start, int end})> get presentationSpans => [
    if (opening.isNotEmpty) (afterWord: 0, start: 0, end: opening.length),
    if (ending.isNotEmpty)
      (
        afterWord: spans.length,
        start: opening.length + text.length,
        end: stored.length,
      ),
  ];

  /// UTF-16 half-open spans, when given.
  final List<(int, int)>? words;

  /// The marks, when given.
  final List<SyntheticMark>? marks;

  /// [words], or else the tokens between single ASCII spaces that hold a
  /// letter.
  List<(int, int)> get spans =>
      words ??
      [
        for (final (start, end, isWord) in _tokens(text))
          if (isWord) (start, end),
      ];

  /// [marks], or else, when [words] is not given either, the tokens between
  /// single ASCII spaces that hold no letter, each after the word before it.
  List<SyntheticMark> get markSpans {
    if (marks case final given?) return given;
    if (words != null) return const [];
    final found = <SyntheticMark>[];
    var word = 0;
    for (final (start, end, isWord) in _tokens(text)) {
      if (isWord) {
        word++;
      } else {
        found.add((afterWord: word, start: start, end: end));
      }
    }
    return found;
  }

  /// Synthetic test data only, never how the app or the pipeline finds
  /// words: a token holding a letter of [_isLetter] is a word, any other a
  /// mark (D-078). Which tokens of a real pack are marks is the pipeline's
  /// rule, from its own table of code points.
  static List<(int, int, bool)> _tokens(String text) {
    final tokens = <(int, int, bool)>[];
    var start = 0;
    for (final token in text.split(' ')) {
      if (token.isNotEmpty) {
        tokens.add((start, start + token.length, token.runes.any(_isLetter)));
      }
      start += token.length + 1;
    }
    return tokens;
  }

  /// The letters of the synthetic texts: ASCII and Latin-1 letters, and the
  /// Arabic letters from hamza to yeh without the tatweel.
  static bool _isLetter(int rune) =>
      (rune >= 0x41 && rune <= 0x5A) ||
      (rune >= 0x61 && rune <= 0x7A) ||
      (rune >= 0xC0 && rune <= 0xFF && rune != 0xD7 && rune != 0xF7) ||
      (rune >= 0x621 && rune <= 0x64A && rune != 0x640);
}

final class SyntheticSurah {
  const SyntheticSurah({
    required this.name,
    required this.ayat,
    this.basmala,
    this.revelationPlace,
    this.revelationOrder,
  });

  final String name;
  final String? basmala;
  final List<SyntheticAyah> ayat;

  /// `makki`, `madani` or null.
  final String? revelationPlace;
  final int? revelationOrder;
}

/// The first ayah of a unit of [kind] (`juz`, `hizb`, `rub` or `page`).
final class SyntheticDivision {
  const SyntheticDivision(this.kind, this.number, this.surah, this.ayah);

  final String kind;
  final int number;
  final int surah;
  final int ayah;
}

/// One defect, applied to an otherwise valid pack.
enum SyntheticFault {
  /// One byte of the text of the first ayah is changed after hashing.
  flippedByte,

  /// `surah_sha256["1"]` is a well-formed hash of something else.
  wrongSurahHash,

  /// `counts.ayat` is one more than stored.
  wrongCounts,

  /// The first ayah is stored with a leading U+FEFF (bytes EF BB BF); every
  /// hash in the manifest is consistent with it.
  leadingBom,

  /// The file is left in WAL mode: header bytes 18 and 19 are 2.
  walHeader,

  /// `application_id` is not `HQPK`.
  wrongApplicationId,

  /// `user_version` differs from `format_version`.
  wrongUserVersion,

  /// `format_version` is one the app does not know.
  unsupportedFormatVersion,

  /// `files[0].name` is `../text.sqlite`.
  pathInFileName,

  /// `text.sqlite` is deleted after the manifest is written.
  missingFile,

  /// `files[0].bytes` is one more than the file's size; its hash is right.
  wrongFileSize,

  /// The second word of the first ayah starts inside the first; the counts
  /// and every hash are consistent with it.
  overlappingSpans,

  /// The `sajda` table is created without `STRICT`.
  nonStrictSchema,

  /// The first mark that follows a word starts one code unit before that
  /// word ends; the counts and every hash are consistent with it.
  markOverlapsWord,

  /// The first mark that follows a word names the word after it in
  /// `after_word`; the counts and every hash are consistent with it.
  wrongAfterWord,

  /// `counts.marks` is one more than stored.
  wrongMarkCount,
}

/// One defect of a format 3 pack, built apart from the [SyntheticFault]s.
enum SyntheticFormat3Fault {
  /// `counts.presentations` is one more than stored.
  wrongPresentationCount,

  /// The first presentation span of the first presented ayah lies inside
  /// the ayah, at neither edge; the counts and every hash are consistent
  /// with it.
  presentationNotAtEdge,

  /// The opening span of the first presented ayah ends one code unit inside
  /// its first word; the counts and every hash are consistent with it.
  presentationOverlapsWord,

  /// The ending span of the first presented ayah has an `after_word` one
  /// too large; the counts and every hash are consistent with it.
  presentationWrongAfterWord,

  /// The first presented ayah stores one presentation span that covers all
  /// of it, so that nothing is left to show; the counts and every hash are
  /// consistent with it.
  presentationEmptyBody,

  /// `font.ttf` is deleted after the manifest is written.
  missingFont,

  /// One byte of `font.ttf` is changed after hashing.
  changedFont,
}

/// A built pack and what it truly holds. [manifest] is what the pack claims;
/// the other fields describe what was stored, so a fault shows up as a
/// difference between the two.
final class SyntheticPack {
  SyntheticPack({
    required this.directory,
    required this.manifest,
    required this.surahs,
    required this.divisions,
    required this.sajdas,
    required this.surahSha256,
    required this.counts,
    required this.searchForms,
    required this.presentation,
    required this.fault,
  });

  final Directory directory;
  final Map<String, Object?> manifest;
  final List<SyntheticSurah> surahs;
  final List<SyntheticDivision> divisions;
  final List<(int, int)> sajdas;

  /// Digests of the stored values, keyed `"1"` to `"<surahs>"`.
  final Map<String, String> surahSha256;

  /// The counts of the stored rows, in the manifest's shape.
  final Map<String, Object?> counts;

  /// The search forms stored, empty in format 1.
  final List<SyntheticSearchForm> searchForms;

  /// The presentation spans stored, by `(surah, ayah)`; empty before format 3.
  final Map<(int, int), List<SyntheticPresentation>> presentation;
  final SyntheticFault? fault;

  File get textFile => File('${directory.path}/$textFileName');
  File get manifestFile => File('${directory.path}/$manifestFileName');

  /// The font file beside a format 3 pack.
  File get fontFile => File('${directory.path}/$fontFileName');
}

/// A presentation span as stored: the words before it and its half-open
/// UTF-16 span in the stored text.
typedef SyntheticPresentation = ({int afterWord, int start, int end});

/// Three short surahs of plainly synthetic text that would change under any
/// normalising, trimming or offset error: a precomposed and a decomposed
/// e-acute, leading, trailing and double spaces, a character outside the BMP,
/// an Arabic-script synthetic phrase, a word holding a hyphen, and surahs
/// with and without a basmala. Single code points stand alone as marks:
/// between words, after the last word, before the first word, and one
/// outside the BMP. Only U+0020 lies outside the words and marks
/// (docs/CONTENT_PACKS.md, "Word and mark offsets").
const List<SyntheticSurah> defaultSyntheticSurahs = [
  SyntheticSurah(
    name: 'Synthetic surah one',
    basmala: 'Synthetic opening line',
    revelationPlace: 'makki',
    revelationOrder: 2,
    ayat: [
      SyntheticAyah('Synthetic ayah one'),
      SyntheticAyah('Synthetic \u{E9} \u{6D6} two \u{6D7} \u{6E9}'),
      SyntheticAyah('\u{6DA} Synthetic e\u{301} three'),
      SyntheticAyah(' $syntheticArabic  '),
    ],
  ),
  SyntheticSurah(
    name: 'Synthetic surah two',
    revelationPlace: 'madani',
    revelationOrder: 1,
    ayat: [
      SyntheticAyah('Synthetic  double  spaces'),
      SyntheticAyah('ab \u{1F600} cd'),
      SyntheticAyah('Synthetic-pair joined'),
    ],
  ),
  SyntheticSurah(
    name: 'Synthetic surah three',
    basmala: 'Synthetic opening line',
    ayat: [SyntheticAyah('Synthetic last ayah')],
  ),
];

/// [surahs] stored with their presentation: every ayah ends with
/// [syntheticEnding], and the first of each surah also opens with
/// [syntheticOpening]. An ayah that already has an opening or an ending keeps
/// it.
List<SyntheticSurah> withSyntheticPresentation(List<SyntheticSurah> surahs) => [
  for (final surah in surahs)
    SyntheticSurah(
      name: surah.name,
      basmala: surah.basmala,
      revelationPlace: surah.revelationPlace,
      revelationOrder: surah.revelationOrder,
      ayat: [
        for (final (index, ayah) in surah.ayat.indexed)
          SyntheticAyah(
            ayah.text,
            words: ayah.spans,
            marks: ayah.markSpans,
            opening: index == 0 ? syntheticOpening : ayah.opening,
            ending: ayah.ending.isEmpty ? syntheticEnding : ayah.ending,
          ),
      ],
    ),
];

/// Three surahs stored with their presentation, whose ayat are those of
/// [defaultSyntheticSurahs] and one more, in the first surah, that holds a
/// pause-like mark joined to its word, cut from it at its offset. That ayah
/// has an opening span as well as a mark, so that a mark's stored offset is
/// shifted by the opening's length.
final List<SyntheticSurah> presentedSyntheticSurahs = withSyntheticPresentation(
  [
    for (final (index, surah) in defaultSyntheticSurahs.indexed)
      if (index != 0)
        surah
      else
        SyntheticSurah(
          name: surah.name,
          basmala: surah.basmala,
          revelationPlace: surah.revelationPlace,
          revelationOrder: surah.revelationOrder,
          ayat: [
            ...surah.ayat,
            const SyntheticAyah(
              'Synthetic\u{6D6} joined',
              words: [(0, 9), (11, 17)],
              marks: [(afterWord: 1, start: 9, end: 10)],
              opening: syntheticOpening,
            ),
          ],
        ),
  ],
);

const List<SyntheticDivision> defaultSyntheticDivisions = [
  SyntheticDivision('juz', 1, 1, 1),
  SyntheticDivision('juz', 2, 2, 1),
  SyntheticDivision('hizb', 1, 1, 1),
  SyntheticDivision('hizb', 2, 1, 3),
  SyntheticDivision('hizb', 3, 2, 1),
  SyntheticDivision('hizb', 4, 3, 1),
  SyntheticDivision('rub', 1, 1, 1),
  SyntheticDivision('rub', 2, 1, 2),
  SyntheticDivision('rub', 3, 1, 3),
  SyntheticDivision('rub', 4, 1, 4),
  SyntheticDivision('rub', 5, 2, 1),
  SyntheticDivision('rub', 6, 2, 2),
  SyntheticDivision('rub', 7, 2, 3),
  SyntheticDivision('rub', 8, 3, 1),
  SyntheticDivision('page', 1, 1, 1),
  SyntheticDivision('page', 2, 1, 4),
  SyntheticDivision('page', 3, 2, 2),
  SyntheticDivision('page', 4, 3, 1),
];

const List<(int, int)> defaultSyntheticSajdas = [(1, 2), (2, 3)];

const _divisionKinds = ['juz', 'hizb', 'rub', 'page'];

// The DDL of docs/CONTENT_PACKS.md, "Text pack".
const _schema = [
  '''
CREATE TABLE surah (
  number           INTEGER PRIMARY KEY,
  name             TEXT NOT NULL,
  ayah_count       INTEGER NOT NULL,
  revelation_place TEXT CHECK (revelation_place IN ('makki','madani')),
  revelation_order INTEGER,
  basmala          TEXT
) STRICT''',
  '''
CREATE TABLE ayah (
  surah  INTEGER NOT NULL REFERENCES surah(number),
  number INTEGER NOT NULL,
  text   TEXT NOT NULL,
  PRIMARY KEY (surah, number)
) STRICT, WITHOUT ROWID''',
  '''
CREATE TABLE word (
  surah        INTEGER NOT NULL,
  ayah         INTEGER NOT NULL,
  number       INTEGER NOT NULL,
  start_offset INTEGER NOT NULL,
  end_offset   INTEGER NOT NULL,
  PRIMARY KEY (surah, ayah, number),
  FOREIGN KEY (surah, ayah) REFERENCES ayah(surah, number)
) STRICT, WITHOUT ROWID''',
  '''
CREATE TABLE mark (
  surah        INTEGER NOT NULL,
  ayah         INTEGER NOT NULL,
  number       INTEGER NOT NULL,
  after_word   INTEGER NOT NULL,
  start_offset INTEGER NOT NULL,
  end_offset   INTEGER NOT NULL,
  PRIMARY KEY (surah, ayah, number),
  FOREIGN KEY (surah, ayah) REFERENCES ayah(surah, number)
) STRICT, WITHOUT ROWID''',
  '''
CREATE TABLE division (
  kind   TEXT NOT NULL CHECK (kind IN ('juz','hizb','rub','page')),
  number INTEGER NOT NULL,
  surah  INTEGER NOT NULL,
  ayah   INTEGER NOT NULL,
  PRIMARY KEY (kind, number),
  FOREIGN KEY (surah, ayah) REFERENCES ayah(surah, number)
) STRICT, WITHOUT ROWID''',
  _sajdaTable,
];

const _sajdaTable = '''
CREATE TABLE sajda (
  surah INTEGER NOT NULL,
  ayah  INTEGER NOT NULL,
  PRIMARY KEY (surah, ayah),
  FOREIGN KEY (surah, ayah) REFERENCES ayah(surah, number)
) STRICT, WITHOUT ROWID''';

// Added by format 3 (docs/CONTENT_PACKS.md, "Format version 3").
const _presentationTable = '''
CREATE TABLE presentation (
  surah        INTEGER NOT NULL,
  ayah         INTEGER NOT NULL,
  number       INTEGER NOT NULL,
  after_word   INTEGER NOT NULL,
  start_offset INTEGER NOT NULL,
  end_offset   INTEGER NOT NULL,
  PRIMARY KEY (surah, ayah, number),
  FOREIGN KEY (surah, ayah) REFERENCES ayah(surah, number)
) STRICT, WITHOUT ROWID''';

// Added by format 2 (docs/CONTENT_PACKS.md, "Format version 2").
const _searchFormTable = '''
CREATE TABLE search_form (
  surah INTEGER NOT NULL,
  ayah  INTEGER NOT NULL,
  word  INTEGER NOT NULL,
  kind  TEXT NOT NULL,
  form  TEXT NOT NULL,
  PRIMARY KEY (surah, ayah, word, kind),
  FOREIGN KEY (surah, ayah, word) REFERENCES word(surah, ayah, number)
) STRICT, WITHOUT ROWID''';

/// Builds `<root>/<id>/<version>/` with `text.sqlite` and `manifest.json`
/// as docs/CONTENT_PACKS.md defines them in [formatVersion], then applies
/// [fault], if any. From format 2 every word has one synthetic form of each of
/// [searchFormKinds], changed by [searchFormFault], if any; no kinds is a pack
/// with none. The manifest carries the hash of [fontBytes], read from
/// [amiriQuranFontPath] when not given: that path is relative to the
/// repository, which a device lacks. In format 3 the ayat are stored with
/// their presentation spans, those [SyntheticAyah.opening] and
/// [SyntheticAyah.ending] give, and the font is written beside the pack as
/// [fontFileName] with [fontCopyright] in its manifest entry. The manifest
/// names the font [fontFamily], under which a format 3 pack's font is
/// registered: [syntheticPackFontFamily] when not given, and for format 1 and
/// 2, which carry no font of their own, the bundled «Amiri Quran».
/// [editPresentation] replaces the presentation rows of the first presented
/// ayah with what it makes of them, for a defect no
/// [SyntheticFormat3Fault] names; the counts and every hash follow the rows.
Future<SyntheticPack> buildSyntheticPack(
  Directory root, {
  List<SyntheticSurah> surahs = defaultSyntheticSurahs,
  List<SyntheticDivision> divisions = defaultSyntheticDivisions,
  List<(int, int)> sajdas = defaultSyntheticSajdas,
  SyntheticFault? fault,
  SyntheticFormat3Fault? format3Fault,
  List<SyntheticPresentation> Function(
    List<SyntheticPresentation> rows,
    SyntheticAyah ayah,
  )?
  editPresentation,
  String id = 'synthetic-text',
  int version = 1,
  int formatVersion = packFormatVersion,
  List<String> searchFormKinds = defaultSyntheticSearchFormKinds,
  SyntheticSearchFormFault? searchFormFault,
  Uint8List? fontBytes,
  String? fontCopyright = syntheticFontCopyright,
  String? fontFamily,
}) async {
  if (formatVersion < 2 && searchFormFault != null) {
    throw ArgumentError.value(
      searchFormFault,
      'searchFormFault',
      'needs format 2',
    );
  }
  final presented = formatVersion >= presentedPackFormatVersion;
  if (!presented &&
      (surahs.any((s) => s.ayat.any((a) => a.isPresented)) ||
          format3Fault != null)) {
    throw ArgumentError('Presentation spans and their faults need format 3');
  }
  final kinds = formatVersion < 2 ? const <String>[] : searchFormKinds;
  final stored = switch (fault) {
    SyntheticFault.leadingBom => _withLeadingBom(surahs),
    SyntheticFault.overlappingSpans => _withOverlappingSpans(surahs),
    SyntheticFault.markOverlapsWord => _withFirstMarkAfterWord(
      surahs,
      (mark, words) => (
        afterWord: mark.afterWord,
        start: words[mark.afterWord - 1].$2 - 1,
        end: mark.end,
      ),
    ),
    SyntheticFault.wrongAfterWord => _withFirstMarkAfterWord(
      surahs,
      (mark, _) =>
          (afterWord: mark.afterWord + 1, start: mark.start, end: mark.end),
    ),
    _ => surahs,
  };
  final directory = await Directory('${root.path}/$id/$version')
      .create(recursive: true);
  final textFile = File('${directory.path}/$textFileName');

  final presentation = {
    for (final (s, surah) in stored.indexed)
      for (final (a, ayah) in surah.ayat.indexed)
        if (presented && ayah.isPresented)
          (s + 1, a + 1): ayah.presentationSpans,
  };
  _applyPresentationFault(presentation, format3Fault, editPresentation, {
    for (final (s, surah) in stored.indexed)
      for (final (a, ayah) in surah.ayat.indexed) (s + 1, a + 1): ayah,
  });

  final searchForms = syntheticSearchForms(stored, [
    ...kinds,
    if (searchFormFault == SyntheticSearchFormFault.unlistedKind)
      unlistedSearchFormKind,
  ]);
  switch (searchFormFault) {
    case SyntheticSearchFormFault.missing:
      searchForms.removeAt(0);
    case SyntheticSearchFormFault.empty:
      final first = searchForms.first;
      searchForms[0] = (
        surah: first.surah,
        ayah: first.ayah,
        word: first.word,
        kind: first.kind,
        form: '',
      );
    default:
  }
  _writeDatabase(
    textFile,
    stored,
    divisions,
    sajdas,
    formatVersion,
    searchForms,
    presentation,
    fault,
  );

  final fontContent = fontBytes ?? await File(amiriQuranFontPath).readAsBytes();
  if (presented) {
    await File('${directory.path}/$fontFileName').writeAsBytes(fontContent);
  }

  final textBytes = await textFile.readAsBytes();
  final surahSha256 = {
    for (var i = 0; i < stored.length; i++)
      '${i + 1}': surahDigest(
        [
          for (final ayah in stored[i].ayat)
            utf8.encode(presented ? ayah.stored : ayah.text),
        ],
        basmala: switch (stored[i].basmala) {
          final basmala? => utf8.encode(basmala),
          null => null,
        },
      ),
  };
  final counts = <String, Object?>{
    'surahs': stored.length,
    'ayat': stored.fold<int>(0, (n, s) => n + s.ayat.length),
    'words': stored.fold<int>(
      0,
      (n, s) => s.ayat.fold<int>(n, (m, a) => m + a.spans.length),
    ),
    'marks': stored.fold<int>(
      0,
      (n, s) => s.ayat.fold<int>(n, (m, a) => m + a.markSpans.length),
    ),
    if (presented)
      'presentations': presentation.values.fold<int>(
        0,
        (n, spans) => n + spans.length,
      ),
    'divisions': {
      for (final kind in _divisionKinds)
        kind: divisions.where((d) => d.kind == kind).length,
    },
    'sajdas': sajdas.length,
    if (formatVersion >= 2)
      'search_forms': {
        for (final kind in kinds)
          kind: stored.fold<int>(
            0,
            (n, s) => s.ayat.fold<int>(n, (m, a) => m + a.spans.length),
          ),
      },
  };

  final manifest = jsonCopy(
    _manifest(
      id: id,
      version: version,
      formatVersion: formatVersion,
      hasSearchForms: kinds.isNotEmpty,
      fontSha256: sha256.convert(fontContent).toString(),
      fontCopyright: fontCopyright,
      fontFamily:
          fontFamily ?? (presented ? syntheticPackFontFamily : 'Amiri Quran'),
      textSha256: sha256.convert(textBytes).toString(),
      textBytes: textBytes.length,
      surahSha256: surahSha256,
      counts: counts,
    ),
  );
  _applyManifestFault(manifest, fault, format3Fault);

  await writeManifest(directory, manifest);

  switch (fault) {
    case SyntheticFault.flippedByte:
      await _flipFirstByteOf(textFile, utf8.encode(stored[0].ayat[0].text));
    case SyntheticFault.missingFile:
      await textFile.delete();
    default:
  }
  switch (format3Fault) {
    case SyntheticFormat3Fault.missingFont:
      await File('${directory.path}/$fontFileName').delete();
    case SyntheticFormat3Fault.changedFont:
      final font = File('${directory.path}/$fontFileName');
      final bytes = await font.readAsBytes();
      bytes[bytes.length ~/ 2] ^= 0x01;
      await font.writeAsBytes(bytes);
    default:
  }

  return SyntheticPack(
    directory: directory,
    manifest: manifest,
    surahs: stored,
    divisions: divisions,
    sajdas: sajdas,
    surahSha256: surahSha256,
    counts: counts,
    searchForms: searchForms,
    presentation: presentation,
    fault: fault,
  );
}

/// Changes the presentation rows of the first presented ayah, in surah and
/// ayah order, as [fault] says; the other faults leave them as they are.
void _applyPresentationFault(
  Map<(int, int), List<SyntheticPresentation>> presentation,
  SyntheticFormat3Fault? fault,
  List<SyntheticPresentation> Function(
    List<SyntheticPresentation> rows,
    SyntheticAyah ayah,
  )?
  edit,
  Map<(int, int), SyntheticAyah> ayat,
) {
  if (presentation.isEmpty) return;
  final first =
      (presentation.keys.toList()
            ..sort((a, b) => a.$1 != b.$1 ? a.$1 - b.$1 : a.$2 - b.$2))
          .first;
  final rows = presentation[first]!;
  final ayah = ayat[first]!;
  switch (fault) {
    case SyntheticFormat3Fault.presentationNotAtEdge:
      final row = rows.first;
      rows[0] = (
        afterWord: row.afterWord,
        start: row.start + 1,
        end: row.end + 1,
      );
    case SyntheticFormat3Fault.presentationOverlapsWord:
      final row = rows.first;
      rows[0] = (afterWord: row.afterWord, start: row.start, end: row.end + 1);
    case SyntheticFormat3Fault.presentationWrongAfterWord:
      final row = rows.last;
      rows[rows.length - 1] = (
        afterWord: row.afterWord + 1,
        start: row.start,
        end: row.end,
      );
    case SyntheticFormat3Fault.presentationEmptyBody:
      rows
        ..clear()
        ..add((afterWord: 0, start: 0, end: ayah.stored.length));
    default:
  }
  if (edit != null) presentation[first] = edit(rows, ayah);
}

List<SyntheticSurah> _withLeadingBom(List<SyntheticSurah> surahs) {
  final ayah = surahs[0].ayat[0];
  return _withFirstAyah(
    surahs,
    ayah.opening.isNotEmpty
        ? SyntheticAyah(
            ayah.text,
            words: ayah.spans,
            marks: ayah.markSpans,
            opening: '\u{FEFF}${ayah.opening}',
            ending: ayah.ending,
          )
        : SyntheticAyah(
            '\u{FEFF}${ayah.text}',
            words: [
              for (final (start, end) in ayah.spans) (start + 1, end + 1),
            ],
            marks: [
              for (final mark in ayah.markSpans)
                (
                  afterWord: mark.afterWord,
                  start: mark.start + 1,
                  end: mark.end + 1,
                ),
            ],
            ending: ayah.ending,
          ),
  );
}

List<SyntheticSurah> _withOverlappingSpans(List<SyntheticSurah> surahs) {
  final ayah = surahs[0].ayat[0];
  final [(firstStart, firstEnd), (_, secondEnd), ...rest] = ayah.spans;
  return _withFirstAyah(
    surahs,
    SyntheticAyah(
      ayah.text,
      words: [(firstStart, firstEnd), (firstEnd - 1, secondEnd), ...rest],
      marks: ayah.markSpans,
      opening: ayah.opening,
      ending: ayah.ending,
    ),
  );
}

/// [surahs] with the first mark that follows a word, in surah and ayah
/// order, replaced by what [change] makes of it and the ayah's word spans.
List<SyntheticSurah> _withFirstMarkAfterWord(
  List<SyntheticSurah> surahs,
  SyntheticMark Function(SyntheticMark mark, List<(int, int)> words) change,
) {
  for (final (s, surah) in surahs.indexed) {
    for (final (a, ayah) in surah.ayat.indexed) {
      final marks = [...ayah.markSpans];
      final at = marks.indexWhere((mark) => mark.afterWord > 0);
      if (at < 0) continue;
      marks[at] = change(marks[at], ayah.spans);
      return _withAyah(
        surahs,
        s,
        a,
        SyntheticAyah(
          ayah.text,
          words: ayah.spans,
          marks: marks,
          opening: ayah.opening,
          ending: ayah.ending,
        ),
      );
    }
  }
  throw StateError('No synthetic mark follows a word.');
}

List<SyntheticSurah> _withFirstAyah(
  List<SyntheticSurah> surahs,
  SyntheticAyah ayah,
) => _withAyah(surahs, 0, 0, ayah);

/// [surahs] with ayah [a] of surah [s], both counted from 0, replaced.
List<SyntheticSurah> _withAyah(
  List<SyntheticSurah> surahs,
  int s,
  int a,
  SyntheticAyah ayah,
) => [
  for (final (index, surah) in surahs.indexed)
    if (index != s)
      surah
    else
      SyntheticSurah(
        name: surah.name,
        basmala: surah.basmala,
        revelationPlace: surah.revelationPlace,
        revelationOrder: surah.revelationOrder,
        ayat: [...surah.ayat]..[a] = ayah,
      ),
];

void _writeDatabase(
  File file,
  List<SyntheticSurah> surahs,
  List<SyntheticDivision> divisions,
  List<(int, int)> sajdas,
  int formatVersion,
  List<SyntheticSearchForm> searchForms,
  Map<(int, int), List<SyntheticPresentation>> presentation,
  SyntheticFault? fault,
) => writePackFile(
  file,
  userVersion: fault == SyntheticFault.wrongUserVersion
      ? formatVersion + 1
      : formatVersion,
  applicationId: fault == SyntheticFault.wrongApplicationId
      ? hqpkApplicationId + 1
      : hqpkApplicationId,
  wal: fault == SyntheticFault.walHeader,
  schema: [
    for (final table in _schema)
      fault == SyntheticFault.nonStrictSchema && table == _sajdaTable
          ? table.replaceFirst('STRICT, ', '')
          : table,
    if (formatVersion >= 2) _searchFormTable,
    if (formatVersion >= presentedPackFormatVersion) _presentationTable,
  ],
  fill: (db) {
    // Text is bound as the UTF-8 bytes written here and cast to TEXT, so the
    // stored bytes do not depend on the driver's string encoding.
    for (var s = 0; s < surahs.length; s++) {
      final surah = surahs[s];
      db.execute(
        'INSERT INTO surah VALUES (?, CAST(? AS TEXT), ?, ?, ?, CAST(? AS TEXT))',
        [
          s + 1,
          _bytes(surah.name),
          surah.ayat.length,
          surah.revelationPlace,
          surah.revelationOrder,
          switch (surah.basmala) {
            final basmala? => _bytes(basmala),
            null => null,
          },
        ],
      );
      for (var a = 0; a < surah.ayat.length; a++) {
        final ayah = surah.ayat[a];
        final presented = formatVersion >= presentedPackFormatVersion;
        final shift = presented ? ayah.shift : 0;
        db.execute('INSERT INTO ayah VALUES (?, ?, CAST(? AS TEXT))', [
          s + 1,
          a + 1,
          _bytes(presented ? ayah.stored : ayah.text),
        ]);
        final words = ayah.spans;
        for (var w = 0; w < words.length; w++) {
          db.execute('INSERT INTO word VALUES (?, ?, ?, ?, ?)', [
            s + 1,
            a + 1,
            w + 1,
            words[w].$1 + shift,
            words[w].$2 + shift,
          ]);
        }
        final marks = ayah.markSpans;
        for (var m = 0; m < marks.length; m++) {
          db.execute('INSERT INTO mark VALUES (?, ?, ?, ?, ?, ?)', [
            s + 1,
            a + 1,
            m + 1,
            marks[m].afterWord,
            marks[m].start + shift,
            marks[m].end + shift,
          ]);
        }
        final spans = presentation[(s + 1, a + 1)] ?? const [];
        for (var p = 0; p < spans.length; p++) {
          db.execute('INSERT INTO presentation VALUES (?, ?, ?, ?, ?, ?)', [
            s + 1,
            a + 1,
            p + 1,
            spans[p].afterWord,
            spans[p].start,
            spans[p].end,
          ]);
        }
      }
    }
    for (final d in divisions) {
      db.execute('INSERT INTO division VALUES (?, ?, ?, ?)', [
        d.kind,
        d.number,
        d.surah,
        d.ayah,
      ]);
    }
    for (final (surah, ayah) in sajdas) {
      db.execute('INSERT INTO sajda VALUES (?, ?)', [surah, ayah]);
    }
    for (final form in searchForms) {
      db.execute(
        'INSERT INTO search_form VALUES (?, ?, ?, ?, CAST(? AS TEXT))',
        [form.surah, form.ayah, form.word, form.kind, _bytes(form.form)],
      );
    }
  },
);

Uint8List _bytes(String text) => utf8.encode(text);

Map<String, Object?> _manifest({
  required String id,
  required int version,
  required int formatVersion,
  required bool hasSearchForms,
  required String fontSha256,
  required String? fontCopyright,
  required String fontFamily,
  required String textSha256,
  required int textBytes,
  required Map<String, String> surahSha256,
  required Map<String, Object?> counts,
}) => syntheticManifest(
  formatVersion: formatVersion,
  id: id,
  kind: 'text',
  version: version,
  fields: {
    'edition': 'synthetic-edition',
    'font': {
      'family': fontFamily,
      'version': '1.003',
      'sha256': fontSha256,
      if (formatVersion >= presentedPackFormatVersion)
        'copyright': fontCopyright,
    },
    'sources': [
      syntheticSource('text', 1, {
        'synthetic_type': 'synthetic',
        'synthetic_marks': true,
        'synthetic_level': 1,
      }),
      syntheticSource('edition_map', 4, null),
      if (formatVersion >= presentedPackFormatVersion)
        syntheticSource('witness', 5, null),
      if (hasSearchForms) syntheticSource('search_forms', 1, null),
    ],
    'files': [
      {'name': textFileName, 'sha256': textSha256, 'bytes': textBytes},
    ],
    'surah_sha256': surahSha256,
    'counts': counts,
  },
);

void _applyManifestFault(
  Map<String, Object?> manifest,
  SyntheticFault? fault,
  SyntheticFormat3Fault? format3Fault,
) {
  final file =
      (manifest['files']! as List<Object?>)[0]! as Map<String, Object?>;
  switch (fault) {
    case SyntheticFault.wrongSurahHash:
      (manifest['surah_sha256']! as Map<String, Object?>)['1'] = sha256
          .convert(utf8.encode('synthetic wrong digest'))
          .toString();
    case SyntheticFault.wrongCounts:
      final counts = manifest['counts']! as Map<String, Object?>;
      counts['ayat'] = (counts['ayat']! as int) + 1;
    case SyntheticFault.unsupportedFormatVersion:
      manifest['format_version'] = unsupportedPackFormatVersion;
    case SyntheticFault.pathInFileName:
      file['name'] = '../$textFileName';
    case SyntheticFault.wrongFileSize:
      file['bytes'] = (file['bytes']! as int) + 1;
    case SyntheticFault.wrongMarkCount:
      final counts = manifest['counts']! as Map<String, Object?>;
      counts['marks'] = (counts['marks']! as int) + 1;
    default:
  }
  if (format3Fault == SyntheticFormat3Fault.wrongPresentationCount) {
    final counts = manifest['counts']! as Map<String, Object?>;
    counts['presentations'] = (counts['presentations']! as int) + 1;
  }
}

Future<void> _flipFirstByteOf(File file, List<int> needle) async {
  final bytes = await file.readAsBytes();
  final at = _indexOf(bytes, needle);
  if (at < 0) {
    throw StateError('The first ayah was not found in $textFileName.');
  }
  bytes[at] ^= 0x01;
  await file.writeAsBytes(bytes, flush: true);
}

int _indexOf(List<int> haystack, List<int> needle) {
  outer:
  for (var i = 0; i + needle.length <= haystack.length; i++) {
    for (var j = 0; j < needle.length; j++) {
      if (haystack[i + j] != needle[j]) continue outer;
    }
    return i;
  }
  return -1;
}
