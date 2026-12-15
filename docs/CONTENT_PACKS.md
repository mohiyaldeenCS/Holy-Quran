# Content packs — formats 1 to 5

This file defines what a content pack is on disk, so that the app (stream A) and the
pipeline in `tools/packs/` (stream B) agree without sharing code (D-035, D-064). The
app's verification and the integrity suite in `test/integrity/` decide whether a pack
is accepted. Written in M0.3; the planning session reviews it in the pull request.

Version 1 defines the text pack (`kind: "text"`), which carries the Hafs base text,
its word offsets, surah metadata and the reference edition's divisions. Version 2
(P1-06, D-110) adds the source's search forms to the text pack and the kinds `tafsir`
and `recitation`; see "Format version 2" below, which amends the sections before it.
Version 3 (T9, D-206) stores a text pack's ayat with their presentation, the way
KFGQPC publishes them, as separate spans of the stored text that are never shown,
copied or searched, and lets the pack carry its font; see "Format version 3" at the
end of this file, which amends the sections before it.
Other kinds (pages, timing, tajweed, linguistic) are added with their milestones as
new `kind` values and new versions of this file.

Nothing in this file is Quran text. Every value shown below is a placeholder.

## Directory

```
<pack-id>/<version>/
  manifest.json        UTF-8 without BOM; its exact bytes are what is signed
  manifest.json.sig    detached signature over manifest.json (format fixed by D-024; absent until then)
  text.sqlite          kind "text": exactly one data file with this name
  tafsir.sqlite        kind "tafsir" (format 2), in place of text.sqlite
  recitation.sqlite    kind "recitation" (format 2), in place of text.sqlite
  font.ttf             kind "text", format 3 only: the font the text is drawn with; not in `files`
```

## Manifest (`manifest.json`)

The fields of PRD §9.2. Every field is required; `riwaya` is `null` when it does not
apply. Unknown fields are rejected.

```json
{
  "format": "holyquran-pack",
  "format_version": 1,
  "id": "base-hafs-tanzil",
  "kind": "text",
  "version": 1,
  "changelog": [{"version": 1, "date": "YYYY-MM-DD", "summary": "<text>"}],
  "riwaya": "hafs",
  "edition": "kfgqpc-madinah-1421",
  "font": {"family": "Amiri Quran", "version": "1.003", "sha256": "<hex>"},
  "sources": [
    {"role": "text", "registry_row": 1, "name": "<name>", "publisher": "<body>",
     "url": "<url>", "version": "<source version>", "fetched_on": "YYYY-MM-DD",
     "file_sha256": "<hex>", "trust_grade": "A",
     "options": {"<option name>": "<value>"},
     "licence": {"text": "<licence text or null>", "permission_ref": "<reference or null>",
                 "notice": "<notice the licence requires, or null>", "allows_export": true}},
    {"role": "edition_map", "registry_row": 4, "...": "same fields"}
  ],
  "files": [{"name": "text.sqlite", "sha256": "<hex>", "bytes": 0}],
  "surah_sha256": {"1": "<hex>", "2": "<hex>"},
  "counts": {"surahs": 0, "ayat": 0, "words": 0, "marks": 0,
             "divisions": {"juz": 0, "hizb": 0, "rub": 0, "page": 0}, "sajdas": 0},
  "reviews": [{"reviewer": "<name or role>", "date": "YYYY-MM-DD", "scope": "<what was reviewed>"}]
}
```

Rules:

- `format` is `holyquran-pack`. `format_version` outside the versions the app knows
  (today `1`, `2` and `3`) makes the pack unsupported: it is hidden, not opened.
- `kind` is one of the known kinds (today `text`, and from format 2 `tafsir` and
  `recitation`). `trust_grade` is `A`, `B` or `C`.
- Every hash is lowercase hexadecimal SHA-256: `^[0-9a-f]{64}$`.
- `files[].name` is a bare file name: no `/`, `\` or `..`.
- The keys of `surah_sha256` are exactly `"1"` to `"<counts.surahs>"`.
- `sources` is a list because a pack may draw on several registry rows (the base pack
  takes its text from row 1 and its divisions from row 4). Each entry carries its own
  licence and grade (question P1 of the M0.3 review). `role` is `text` or
  `edition_map` (format 2 adds `search_forms`, `tafsir` and `recitation`; see
  "Manifest by kind"); a text pack has at least one `text` source. Every licence has a
  non-null `text` or `permission_ref`, so no content is shown without a source and a
  permission (PRD §9.1).
- `options` holds the choices the source file was produced with (on Tanzil's
  download page: the text type and whether pause marks, sajda signs and other signs
  are included), with names and values as the source gives them. Values are strings,
  numbers or booleans; names are not empty. It is `null` when the source offers no
  choices (D-077); an empty object is refused.
- `id` and `version` equal the names of the two directories the pack sits in
  (`<pack-id>/<version>/`), so a manifest cannot be moved under another pack or
  version.
- `font` names the font the text is drawn with; text and font are one pair (PRD §9.1).
  The integrity suite checks it against the app's pinned font file.

## Text pack (`text.sqlite`)

- SQLite 3, `PRAGMA encoding = 'UTF-8'` set before any table is created.
- `PRAGMA application_id = 1213288523` (ASCII `HQPK`).
- `PRAGMA user_version = 1`, equal to `format_version`.
- `journal_mode = DELETE`, so bytes 18 and 19 of the file header are both 1. No WAL.
  The build ends with `VACUUM`.
- The tables are `STRICT`, so the pipeline needs SQLite 3.37 or later.
- No text value begins with U+FEFF. The pipeline stops on one; it never strips it.
  (Dart's UTF-8 decoders silently drop a leading U+FEFF, so it would reach the screen
  changed while the digest still passed.)
- The app opens the file read-only and immutable (`file:<path>?mode=ro&immutable=1`).
  A released file is never edited in place; a change is a new pack version.

```sql
CREATE TABLE surah (
  number           INTEGER PRIMARY KEY,           -- 1..counts.surahs, contiguous
  name             TEXT NOT NULL,                 -- as in the source metadata
  ayah_count       INTEGER NOT NULL,
  revelation_place TEXT CHECK (revelation_place IN ('makki','madani')), -- NULL if the source has none
  revelation_order INTEGER,                       -- NULL if the source has none
  basmala          TEXT                           -- the source's separate basmala field; NULL where it has none
) STRICT;

CREATE TABLE ayah (
  surah  INTEGER NOT NULL REFERENCES surah(number),
  number INTEGER NOT NULL,                        -- 1..ayah_count, contiguous
  text   TEXT NOT NULL,                           -- verbatim from the source
  PRIMARY KEY (surah, number)
) STRICT, WITHOUT ROWID;

CREATE TABLE word (
  surah        INTEGER NOT NULL,
  ayah         INTEGER NOT NULL,
  number       INTEGER NOT NULL,                  -- 1..n per ayah, contiguous; a token with no letter is a mark, not a word (D-078)
  start_offset INTEGER NOT NULL,                  -- UTF-16 code units into ayah.text, half-open
  end_offset   INTEGER NOT NULL,
  PRIMARY KEY (surah, ayah, number),
  FOREIGN KEY (surah, ayah) REFERENCES ayah(surah, number)
) STRICT, WITHOUT ROWID;

CREATE TABLE mark (
  surah        INTEGER NOT NULL,
  ayah         INTEGER NOT NULL,
  number       INTEGER NOT NULL,                  -- 1..n per ayah, contiguous, in text order
  after_word   INTEGER NOT NULL,                  -- number of the word it follows; 0 when it precedes the first word
  start_offset INTEGER NOT NULL,                  -- UTF-16 code units into ayah.text, half-open
  end_offset   INTEGER NOT NULL,
  PRIMARY KEY (surah, ayah, number),
  FOREIGN KEY (surah, ayah) REFERENCES ayah(surah, number)
) STRICT, WITHOUT ROWID;

CREATE TABLE division (
  kind   TEXT NOT NULL CHECK (kind IN ('juz','hizb','rub','page')),
  number INTEGER NOT NULL,                        -- 1..counts.divisions[kind], contiguous
  surah  INTEGER NOT NULL,                        -- first ayah of the unit in the reference edition
  ayah   INTEGER NOT NULL,
  PRIMARY KEY (kind, number),
  FOREIGN KEY (surah, ayah) REFERENCES ayah(surah, number)
) STRICT, WITHOUT ROWID;

CREATE TABLE sajda (
  surah INTEGER NOT NULL,
  ayah  INTEGER NOT NULL,
  PRIMARY KEY (surah, ayah),
  FOREIGN KEY (surah, ayah) REFERENCES ayah(surah, number)
) STRICT, WITHOUT ROWID;
```

### Word and mark offsets

The tokens of an ayah are separated by U+0020 only. A word is a token that holds at
least one letter, a code point of Unicode general category L (Lu, Ll, Lt, Lm or Lo,
so the tatweel U+0640 and the small waw and yeh U+06E5 and U+06E6 count); a token
with none (a pause mark, a sajda sign) is a mark (D-078). A mark has
no word number and lies outside every word span, so highlighting a spoken word does
not colour the mark after it. `counts.words` and `counts.marks` are the row counts of
`word` and `mark`. Which mark it is, is its slice; meanings come from their own
source (registry row 19), keyed by that slice.

Offsets are UTF-16 code units, because Flutter's text spans, hit testing and glyph
boxes all count in them, so the app slices with no conversion. In Python:
`len(s[:i].encode('utf-16-le')) // 2` for code-point index `i`.

Each word or mark span is exactly one token: it holds no U+0020, and the code unit
before it and the one at its end are U+0020 or the ayah's edge. So the spans of one
ayah, taken together, are ordered, do not overlap, lie within the ayah, and nothing
but U+0020 lies outside them; a source whose text uses any other separator is
refused by the pipeline, never rewritten. A mark's `after_word` is the number of
the last word before it (0 when no word precedes it). The integrity suite checks
all of this for every ayah.

### Surah digest

`surah_sha256` holds, per surah, the lowercase hex SHA-256 over a sequence of fields:
first the basmala when `basmala IS NOT NULL` (an empty string counts), with number 0;
then every ayah in order,
with its number. Each field is written as

```
u32be(number) ‖ u32be(byte_length) ‖ UTF-8 bytes
```

In Python, standard library only: `h.update(struct.pack('>II', n, len(b))); h.update(b)`.

Test vectors (synthetic, computed independently in Python and in Dart). The inputs
are written with escapes because an editor may silently recompose `e` + U+0301 into
U+00E9, which changes the bytes and the digest; that is exactly the kind of change
the digest exists to catch. `A` stands for the synthetic Arabic-script phrase
`\u0646\u0635 \u062a\u062c\u0631\u064a\u0628\u064a`.

| Ayat | Basmala | SHA-256 |
| --- | --- | --- |
| `'Synthetic ayah one'`, `'Synthetic e\u0301 two'`, `' A  '` | `'Synthetic opening line'` | `881415c778b801345a189d02c780cfc9d52a5f92e4390af1e176e02c12b73bb8` |
| the same | none | `1e0042fff89902b157ace9af9ce04a42b5059b3babd38e73e803480413d8051c` |
| `'Synthetic ayah one'`, `'Synthetic \u00e9 two'`, `' A  '` | `'Synthetic opening line'` | `3e93c75c683b8258ecc0e2698acd10f06c07c025ac7dada60a691f8e46edf177` |
| the same | none | `0b1fede8d41e15b1529f9a121f4a57a590759dd23159e12b707d840cc68816cb` |

And for offsets: in `'ab \u{1F600} cd'` the word `cd` starts at UTF-16 offset 6
(code-point index 5).

### File hash

`files[].sha256` is the lowercase hex SHA-256 of the whole file; `bytes` is its size.

## Verification order in the app (PRD §9.5, `OF-05`)

1. Read `manifest.json` and `manifest.json.sig`; check the signature (D-024; until a
   key exists the check reports "not checked", and no pack ships).
2. Parse the manifest strictly.
3. For each file: size, then SHA-256.
4. Open read-only and immutable; check the header bytes, `application_id`,
   `user_version`, and that the tables and columns are exactly those above, in
   order, with their types and `NOT NULL`, `STRICT`, and with no hidden or generated
   column (read through `pragma_table_list` and `pragma_table_xinfo`).
5. On the first read in a session, compare the row counts with `counts` and check
   that numbering is contiguous and every division and sajda points at an ayah.
6. The first time a surah is read in a session, compare its digest with
   `surah_sha256`, decode every text of the surah as strict UTF-8, and check its word
   and mark spans together (ordered, not overlapping, within the ayah, no offset
   inside a surrogate pair, each mark's `after_word` the last word before it).

Any failure in steps 5 and 6 disables the pack for the session (`PackInconsistent`,
`SurahHashMismatch`, `TextEncodingRejected`) and no text from it is shown. The app
keeps one open text repository per pack per session, so the disabled state holds
for the whole session.

When the whole pack is re-verified (first run after install or update) is wired in
M1.2 with the integrity alert. The bundled base pack is copied from the app's assets
to its support directory, verified, then opened (D-061).

## Accepting a pack

A pack built by the pipeline is accepted when the app's integrity suite passes on it:

```
flutter test test/integrity --dart-define=HOLYQURAN_PACK_DIR=<path to pack-id/version>
```

Add `--dart-define=HOLYQURAN_REQUIRE_SIGNATURE=true` once the pack is signed: the suite then also fails any real pack whose manifest signature is not valid for `manifestPublicKeys`.

The suite takes its expected values from the manifest, which the pipeline checked
against the source (PRD §9.4) and the signature binds. No count of surahs or ayat is
written in Dart.

## Format version 2

Written in P1-06 (D-110). **It needs the planning session's review in the pull
request (D-077)** before the pipeline builds against it; the app reads it already.
Nothing in this section is Quran text, tafsir text or a recitation; every value is a
placeholder.

### Version rules

- The app reads `format_version` 1 and 2. Any other value makes the pack unsupported,
  as before.
- A text pack may be format 1 or 2. A format 1 text pack stays readable and has no
  search forms. `tafsir` and `recitation` exist from format 2 on; a manifest that
  names either with `format_version` 1 is refused.
- `user_version` of the data file equals `format_version`, and the `application_id`
  is `HQPK` for every kind. The kind is decided by the signed manifest and by the
  exact schema check; a file of another kind does not pass that check.
- Unknown fields are refused as in format 1. The key set of the manifest depends on
  its kind (below); a key of another kind is an unknown field.
- `riwaya` is required, and not null, for all three kinds, because passages and files
  are addressed `riwaya:surah:ayah`.
- The file rules of "Text pack" apply to every data file: UTF-8 set first,
  `journal_mode = DELETE`, `VACUUM` last, `STRICT` tables, no text beginning with
  U+FEFF, opened read-only and immutable, never edited in place.

### Manifest by kind

| Key | `text` | `tafsir` | `recitation` |
| --- | --- | --- | --- |
| `format`, `format_version`, `id`, `kind`, `version`, `changelog`, `riwaya`, `sources`, `files`, `counts`, `reviews` | required | required | required |
| `edition`, `font`, `surah_sha256` | required | refused | refused |
| The one entry of `files` | `text.sqlite` | `tafsir.sqlite` | `recitation.sqlite` |
| Source roles allowed (first one required) | `text`, `edition_map`, `search_forms` | `tafsir` | `recitation` |

Font, edition and per-surah digests cannot apply to a tafsir or a recitation, so they
are absent rather than null. The registry row of each source is filled by the
pipeline from `docs/SOURCES.md`; this format fixes no row number.

`counts` by kind:

- `text`, format 1: unchanged.
- `text`, format 2: the format 1 counts plus `"search_forms": {"<kind>": n}`. The keys
  are the form kinds the pack provides, each a source-given name of lower-case
  letters and digits joined by `-` or `_` (`^[a-z0-9]+(?:[-_][a-z0-9]+)*$`). Each
  `n` equals `counts.words`, because every word has exactly one form of each kind.
  `{}` means the pack provides none. A `search_forms` source is listed exactly when
  this object is not empty.
- `tafsir`: `{"passages": n}`, `n` at least 1.
- `recitation`: `{"files": n}`, `n` at least 1.

```json
{"format": "holyquran-pack", "format_version": 2, "id": "<tafsir id>", "kind": "tafsir",
 "version": 1, "changelog": [], "riwaya": "hafs",
 "sources": [{"role": "tafsir", "registry_row": "<row>", "...": "the fields of format 1"}],
 "files": [{"name": "tafsir.sqlite", "sha256": "<hex>", "bytes": 0}],
 "counts": {"passages": 0}, "reviews": []}
```

### Text pack, format 2: search forms (`SR-03`)

The six tables of format 1, unchanged, plus:

```sql
CREATE TABLE search_form (
  surah INTEGER NOT NULL,
  ayah  INTEGER NOT NULL,
  word  INTEGER NOT NULL,          -- a row of word; a mark has no form
  kind  TEXT NOT NULL,             -- a key of counts.search_forms
  form  TEXT NOT NULL,             -- as the source gives it
  PRIMARY KEY (surah, ayah, word, kind),
  FOREIGN KEY (surah, ayah, word) REFERENCES word(surah, ayah, number)
) STRICT, WITHOUT ROWID;
```

- One row per word of the word index and per form kind the source provides, filled
  by the pipeline from the source through the mapping of B0.2 and B0.4. Neither the
  pipeline nor the app derives a form (D-037); only the user's query, and at most a
  rebuildable app-side index built from these forms, pass through the fold function.
- `form` is not empty and is stored byte for byte as the source gives it. It may hold
  U+0020 when the source spells one indexed word as several; the reverse (one form
  over two indexed words) has no place in this format, and the pipeline stops on it.
- The forms are covered by the file hash only, like word offsets: they are never
  displayed in place of the text.

### Tafsir pack (`kind: "tafsir"`, `tafsir.sqlite`; `TF-04`, `TF-05`)

One book per pack (docs/ARCHITECTURE.md, "Content packs").

```sql
CREATE TABLE book (
  title     TEXT NOT NULL,
  author    TEXT NOT NULL,
  publisher TEXT,                  -- NULL where the source names none
  edition   TEXT,
  editor    TEXT
) STRICT;                          -- exactly one row

CREATE TABLE passage (
  number     INTEGER PRIMARY KEY,  -- 1..counts.passages, contiguous, mushaf order
  surah      INTEGER NOT NULL,
  first_ayah INTEGER NOT NULL,     -- 0 for a surah-level passage (D-184)
  last_ayah  INTEGER NOT NULL,     -- >= first_ayah; 0 for a surah-level passage
  text       TEXT NOT NULL,        -- the book's wording, verbatim after the documented conversion
  UNIQUE (surah, first_ayah),
  CHECK (surah >= 1 AND ((first_ayah = 0 AND last_ayah = 0) OR (first_ayah >= 1 AND last_ayah >= first_ayah)))
) STRICT;
```

- The book's facts are in the pack so that they reach the badge through the strict
  decoder. A fact the source does not give is NULL and hidden; none is guessed.
  `publisher` is there because the Zaydi-library books name publisher, edition and
  editor on the badge (`docs/SOURCES.md`).
- The digitisation source and the version of `TF-05` are the manifest's `tafsir`
  source (`name`, `publisher`, `url`, `version`, `fetched_on`) and the pack
  `version`; they are not stored twice.
- A passage explains the ayat `first_ayah`..`last_ayah` of one surah and is shown
  once with that range. Passages do not overlap and follow in mushaf order, so an
  ayah has at most one passage. An ayah without a passage has none: there is no
  empty row. A source passage that crosses a surah boundary stops the pipeline, and
  so does a range that starts below ayah 1 or ends past its surah.
- **Surah-level passage (D-184).** Commentary a book links to a surah but to no ayah
  is at most one passage per surah, stored with the reserved range
  `first_ayah = last_ayah = 0` and shown where that surah's tafsir begins, before
  its first ayah passage. The CHECK admits that range or an ayah range from 1 and
  nothing else, and `UNIQUE (surah, first_ayah)` allows one per surah. In mushaf
  order it comes first in its surah, so its `number` is one below that of the
  surah's first ayah passage; it counts in `counts.passages`. It is not an ayah
  range: no ayah is 0, so a lookup by ayah never matches it, and a reader that does
  not know the rule refuses the pack (an address has no ayah 0), so an older app
  hides such a pack rather than showing it wrongly. The columns, and so the app's
  schema check, are unchanged; `pragma_table_xinfo` does not show a CHECK.
- `text` is not empty and holds no U+FEFF anywhere; a book fact that is not NULL is
  not empty. U+000A only joins two paragraphs of a passage (D-184): a passage's
  `text` does not begin or end with U+000A and holds no U+000A U+000A, and a book
  fact holds no U+000A. Every code point of the book and its passages is in the
  tafsir font, except U+2009 and U+2063 (D-185) anywhere, and U+000A in a passage's
  `text`, where it is laid out as a line break.
- Quran quotations inside a passage are part of the book's text (`TF-08`).
- No digest beyond the file hash. Ranges are checked against the text pack of the
  same riwaya by the integrity suite and by the tafsir repository (P1-20), and by
  the pipeline against the P5 ayah counts (`tools/packs/hqpack/verify_tafsir.py`).

### Recitation pack (`kind: "recitation"`, `recitation.sqlite`; `AU-13`, `AU-14`)

The pack is the index of a recitation's audio files; the audio is not in the pack and
not in `files`, so verifying the pack never reads it. Each audio file is fetched from
`base_url` + `path` and refused unless its size equals `bytes` and its SHA-256 equals
`sha256`.

```sql
CREATE TABLE recitation (
  reciter  TEXT NOT NULL,
  style    TEXT NOT NULL,
  unit     TEXT NOT NULL CHECK (unit IN ('ayah','surah')),
  base_url TEXT NOT NULL           -- absolute https, ends with '/'
) STRICT;                          -- exactly one row

CREATE TABLE file (
  quality_kbps INTEGER NOT NULL CHECK (quality_kbps > 0),
  part         TEXT NOT NULL CHECK (part IN ('surah','ayah','basmala','istiadha')),
  surah        INTEGER,            -- NULL for basmala and istiadha
  ayah         INTEGER,            -- set for part 'ayah' only
  path         TEXT NOT NULL,      -- relative to base_url
  bytes        INTEGER NOT NULL,   -- > 0, shown before download
  sha256       TEXT NOT NULL,      -- lowercase hex
  duration_ms  INTEGER,            -- > 0; NULL when the source does not state it exactly
  PRIMARY KEY (path),
  UNIQUE (quality_kbps, part, surah, ayah)
) STRICT, WITHOUT ROWID;
```

- The riwaya is the manifest's, the one signed place that already keys every address.
- `unit = 'ayah'`: the numbered files are `part = 'ayah'`, with surah and ayah.
  `unit = 'surah'`: they are `part = 'surah'`, with a surah and no ayah. A file of the
  other unit's part is refused.
- `basmala` and `istiadha` are the reciter's own recordings (`AU-24`), with no surah
  or ayah, at most one of each per quality.
- At most one file per quality, part, surah and ayah; paths are unique. `path` is
  segments of `A-Z a-z 0-9 . _ -` joined by `/`, with no `.` or `..` segment.
- `base_url` is `https`, has a host, ends with `/`, and has no user, query or
  fragment. Moving the files to another host is a new pack version.
- Whether a quality must cover the whole mushaf is not fixed by the format; the
  listing rules decide it (P1-13).
- `quality_kbps` is the lowest average bit rate of the quality's files in whole
  kbit/s, measured from the MP3 frames (an encoder's Xing, Info or VBRI first frame
  left out); a folder may mix rates above it (D-213).
- Three irregularities of real MP3 files are accepted, at most one in a file
  (D-217, D-218); the bytes they cover are not audio and the file is indexed whole and
  unchanged. Leading bytes: a file with no ID3v2 tag whose strict frame walk fails may
  start at the smallest offset from which the walk reaches the end tags exactly, if
  that offset is shorter than the frame found there, the bytes before it do not begin
  with a container or tag signature (`RIFF`, `ID3`, `TAG`, `APETAGEX`, `fLaC`, `OggS`),
  and do not begin with a whole Layer III frame of the stream's own MPEG version and
  sample rate, nor with a whole frame of another version or rate that another frame
  header follows: the tail of a cut frame. One whole frame of another version or rate
  followed by bytes that are no frame header is accepted (D-220; Abdul Basit murattal
  40:78 opens with one MPEG 2, 16 kHz frame of 145 bytes and, in bytes 145-182, five `0xFF` bytes
  followed by other non-zero data before its 44.1 kHz stream). A mid-file tag: one 128-byte block starting
  `TAG`, met after at least one frame, is skipped when valid frames of the same
  version, sample rate and channels follow it to the end. A truncated last frame
  (D-218): the last frame of a file with no end tag may be cut short, when its header
  matches the walk's (version, sample rate, channels) and at least one whole frame
  precedes it; a cut frame followed by an ID3v1 or APEv2 tag, or alone, is refused.
  The cut frame is not audio: it is counted in neither the frames nor the mean rate.
  `pack.py recitation` lists every file that used any of the three rules.
- The release gate (D-220): `tools/release/recitations.json` holds, per recitation
  folder, the exact list of its irregular files, each as `file`, `shape` (`lead_in`,
  `inner_tag` or `truncated_tail`) and `bytes` (`lead_in_bytes`, `inner_tag_offset` or
  `truncated_tail_bytes`), in file-name order, empty for none. `recitation.sh` compares
  the pack build's listing with it and stops on any difference, missing or extra, before
  anything is written to OUT. The lists were measured by reading every file of each
  folder: Minshawy murattal none; Abdul Basit murattal 14 `lead_in`; Abdul Basit mujawwad
  4 `inner_tag`; Minshawy mujawwad one `truncated_tail`. A new file shape or a changed
  upstream file is a new decision, not an edit of the list.
- Ayah and word timing is its own kind, `timing`, of format 4 ("Format version 4", below); it points at a recitation pack of unit `ayah`.

### Verification by kind

Steps 1 to 4 of "Verification order in the app" apply to every kind, with the schema
of that kind and version. Step 5 for a format 2 text pack is to compare the search
form rows of each kind with `counts.search_forms`; the text repository does not do it
yet (pending its owner's change). Steps 5 and 6 for the other kinds, a tafsir pack's
passage count, numbering and ranges and a recitation pack's file count and rows, are
for their repositories on first read in a session (P1-13, P1-20). The readers already
refuse overlapping passages, reversed ranges and malformed file rows as they read
them. The integrity suite checks all of it at acceptance:

```
flutter test test/integrity --dart-define=HOLYQURAN_PACK_DIR=<pack-id/version> \
  --dart-define=HOLYQURAN_TEXT_PACK_DIR=<text pack-id/version>
```

The suite chooses its checks by the manifest's `kind`; the text pack is the one whose
surahs and ayat the passages and files must lie within.

## Review by the planning session, 2026-10-07

Applied by stream A in the follow-up to M0.3 (D-083): the sections above now
include the `mark` table, `counts.marks` and `sources[].options`, and the app reads
and checks them. The review is kept as written.

Format v1 was read against PRD §9 and §10 and against what stream B knows of the
sources. It is accepted, with the two changes under "Changes requested". The text of
the format above is left as merged, so that it still describes the code; stream A
applies the changes and rewrites the sections they touch.

Stream B has not downloaded the source files yet. Answers that rest on the published
structure of a file, and not on the file itself, say so; the pipeline checks each of
them when B0.2 runs and stops if one does not hold.

### Answers

| | Question | Answer |
| --- | --- | --- |
| P1 | A list of `sources`, each with its licence and grade | Accepted. It is PRD §9.2 applied per source, and the base pack does draw on two registry rows. Stream B fills one entry per source file. See change 2 for one field to add |
| P2 | Do juz, hizb, rub and page units start at an ayah boundary? Are hizb and rub taken from the source? | In the source data, yes: the Tanzil metadata file gives every juz, quarter and page as a surah and an ayah, so it cannot express a start inside an ayah, and the KFGQPC file gives a page and a juz per ayah. The 240 quarters are the source's own list; a hizb is every fourth entry of that list, taken by position, with nothing computed. The page list is compared with the KFGQPC file for the 1421H edition (registry row 4), and a difference stops the build. Format v1 stands for Hafs. Other riwayat, in Phase 2, are checked again before their packs are specified. Rests on the published structure of both files |
| P3 | Mark-only tokens and `counts.words` | A word is a white-space-separated token of the ayah that contains at least one Arabic letter. A token with none (a pause mark, a sajda sign) is not a word, has no word number, and lies in the gap after the word before it: it is **outside** that word's span, so highlighting a spoken word does not colour the mark. `counts.words` is the number of rows of `word`. Marks get their own table: change 1. The pipeline decides "mark" from an explicit table of code points and stops on a letterless token that is not in it |
| P4 | Basmala from the separate field of the Tanzil XML | Yes. The pipeline reads the XML form, where the basmala is an attribute of the first ayah of a surah and not part of its text. It is `NULL` for surah 1, where it is ayah 1, and for surah 9, which has none. The pipeline stops if any other surah lacks it or if these two carry it. Rests on the published structure of the file |
| P5 | An independent reference file for the app suite | Yes, with B0.3. `testing/reference/kfgqpc-hafs-counts.json`: the name, version and SHA-256 of the KFGQPC Hafs file it was counted from, the date, the ayah count of each surah and the total. It is derived from the KFGQPC file alone, never from the pack. It holds counts, no text |
| P6 | `revelation_place` and `revelation_order` from the Tanzil metadata | Yes, both are attributes of each surah there (B0.9). The pipeline maps the source's two place values to `makki` and `madani` through a fixed table and stops on any other value. Reports on the order of revelation differ between scholars, so the app shows `revelation_order` only if the religious reviewer approves that list; the column is filled either way, and the mushaf order is the surah number |
| P7 | SQLite 3.37 or later in the owner's Python | Not known for his computer yet. The pipeline prints `sqlite3.sqlite_version` and refuses to run below 3.37. The planning session's own Python has 3.45.1, so packs can also be built there from files the owner uploads |
| | Signing | Agreed that it is a step outside the standard library, run by whoever holds the key (O-03). Proposed for D-024: `manifest.json.sig` is the raw 64-byte Ed25519 signature (RFC 8032) of the exact bytes of `manifest.json`; the app holds a list of accepted public keys, so that a key can be replaced; signing is one OpenSSL 3 command (`openssl pkeyutl -sign -rawin`), which needs nothing installed beyond OpenSSL |

### Changes requested

1. **A table for marks.** `WQ-01`…`WQ-03` need each pause mark to be addressable
   (tapping it opens its card), and D-038 keeps marks out of the word index.

   ```sql
   CREATE TABLE mark (
     surah        INTEGER NOT NULL,
     ayah         INTEGER NOT NULL,
     number       INTEGER NOT NULL,                  -- 1..n per ayah, contiguous, in text order
     after_word   INTEGER NOT NULL,                  -- number of the word it follows; 0 when it precedes the first word
     start_offset INTEGER NOT NULL,                  -- UTF-16 code units into ayah.text, half-open
     end_offset   INTEGER NOT NULL,
     PRIMARY KEY (surah, ayah, number),
     FOREIGN KEY (surah, ayah) REFERENCES ayah(surah, number)
   ) STRICT, WITHOUT ROWID;
   ```

   `counts.marks` is its row count. Word spans and mark spans together are ordered and
   do not overlap; the ayah rebuilt from all of them and the gaps between them equals
   the stored ayah. Which mark it is, is the slice itself; the meanings come from
   their own source (registry row 19, B0.8), keyed by that slice.

2. **The options a source file was produced with.** Tanzil builds its text file from
   choices made on its download page (the text type, and whether pause marks, sajda
   signs and other signs are included). They decide the bytes, so each `sources[]`
   entry gains `"options"`: an object of the option names and values as the source
   names them, or `null`.

Both are small enough to stay format version 1 if stream A agrees, because no pack
has been built or released under it.

### Which Tanzil file the base pack uses

Asked by stream A in `docs/plans/M0.4.md` (pull request #6). Proposed, and settled
in B0.2 with the proofreader (O-16):

| | |
| --- | --- |
| Text | Tanzil Uthmani, version 1.1, the XML output |
| Pause marks | Included. `WQ-01` shows them as they are in the text |
| Sajda signs | Included. `RD-15` takes the sign from the text |
| Rub-el-hizb signs | Not included. `RD-02` draws quarter, hizb and juz marks in the margin, from `division`; a sign inside the text as well would show every quarter twice, and it would travel with the ayah into cards, copies and shares |
| Metadata | Tanzil's `quran-data.xml`, for surah facts, divisions and sajdas |

The download address is the one the `spike-s1-text` task of M0.4 uses, with
`rub=false` in place of `rub=true`. The planning session cannot reach `tanzil.net`,
so it has not tried that address; the pipeline does not trust the address in any
case: it records the SHA-256 of the file it was given and stops if the file holds
U+06DE, or lacks the marks this table says it has.

The S1 measurements made on the site's default file (with the rub-el-hizb sign) stay
valid for shaping, hit-testing and timing. The checks that list code points and
mark-only tokens are worth one more run on the file above, since it is one input of
that task.

### Noted, with no change asked

- The per-surah digest covers the basmala and the ayat. Word and mark offsets,
  divisions and surah facts are covered by the file hash only, which is checked at
  install and not per session. That is enough for formats 1 and 2: they cannot change
  the text shown. In format 3 the offsets decide which stored characters are shown, so
  the app also checks the layout of the spans on each surah's first read (below).
- Search forms (`SR-03`) come with M1.8 as another `sources[]` role and their own
  table; stream B builds the mapping in B0.4.
- Tanzil's text has no character outside the Basic Multilingual Plane, so UTF-16
  offsets equal code-point indexes there. The pipeline still computes them as the
  format says, and stops if a text pack contains a code point its font lacks.
- The Tanzil copyright notice goes verbatim into `licence.notice` of the text source,
  and stays inside the downloaded file kept in `data/raw/`.

### What stream B delivers against this file

| Task | Delivers |
| --- | --- |
| B0.11 | `tools/packs/`: the builder for `kind: "text"`, with the checks of PRD §9.4 and the rules above; a synthetic source file and tests, so that the builder runs in CI without any Quran text |
| B0.2 | The base pack built from the downloaded Tanzil files; the proofreader's sign-off in `reviews` |
| B0.3 | `testing/reference/kfgqpc-hafs-counts.json` (P5) |
| B0.4 | The mark table of code points; mapping tables from the word index to KFGQPC words, search forms and timing data |

## Format version 3

Written in T9 (D-206), for the KFGQPC base text (D-195, D-198, D-203). The app reads
it; the pipeline writes it from `tools/packs` (the `presentation` table below is the
one it writes). Nothing in this section is Quran text; every value is a placeholder.

### Version rules

- The app reads `format_version` 1, 2 and 3. Only a text pack has format 3. A
  `tafsir` or `recitation` manifest with `format_version` 3 is refused; they stay
  format 2. Formats 1 and 2 are read exactly as before.
- `user_version` of `text.sqlite` is 3, equal to `format_version`; `application_id`
  and every file rule of "Text pack" stand.
- Unknown fields are refused. The differences from format 2 are the ones below.

### Manifest

```json
{
  "format": "holyquran-pack", "format_version": 3, "id": "<text pack id>", "kind": "text",
  "version": 1, "changelog": [], "riwaya": "hafs", "edition": "<edition>",
  "font": {"family": "<family>", "version": "<font version>", "sha256": "<hex>",
           "copyright": "<the font's copyright line, or null>"},
  "sources": [
    {"role": "text", "...": "the fields of format 1"},
    {"role": "edition_map", "...": "same fields"},
    {"role": "witness", "...": "same fields"},
    {"role": "search_forms", "...": "same fields, when the pack has forms"}
  ],
  "files": [{"name": "text.sqlite", "sha256": "<hex>", "bytes": 0}],
  "surah_sha256": {"1": "<hex>"},
  "counts": {"surahs": 0, "ayat": 0, "words": 0, "marks": 0, "presentations": 0,
             "divisions": {"juz": 0, "hizb": 0, "rub": 0, "page": 0}, "sajdas": 0,
             "search_forms": {}},
  "reviews": []
}
```

- `counts` is format 2's, with `presentations` after `marks`: the number of rows of
  `presentation`. `search_forms` is required as in format 2 and may be `{}`; a
  `search_forms` source is listed exactly when it is not empty.
- Source roles of a text pack: `text` (required), `edition_map`, `witness` and
  `search_forms`. A `witness` is a source the build compared the text with. It is
  recorded for its licence and credit; none of its text is stored in the pack.
- `font` has `family`, `version`, `sha256` and `copyright`, a string or `null`; format
  1 and 2 manifests have no `copyright`, and a format 3 manifest that lacks it is
  refused.
- `files` is exactly `text.sqlite`. The font file is not in it (below).

### Format 3 as the app defines it (D-206 (3))

Format 3 is the app's definition; the pipeline (task T3) conforms to it, not the other
way round. A format 3 pack is, field by field:

| Part | Format 3 |
| --- | --- |
| Tables of `text.sqlite` | format 2's seven tables, each with the columns of format 2, plus `presentation` |
| `search_form` table and the `search_forms` source | as in format 2; the table may hold no rows, and then no `search_forms` source is listed |
| `counts.search_forms` | required object; `{}` when the pack has no search forms |
| `counts.presentations` | required non-negative integer, the rows of `presentation`; `0` when none |
| `font.family`, `font.version`, `font.sha256` | required strings, as in format 1 and 2 |
| `font.copyright` | required key. A string, or `null` when the font gives no copyright line. A manifest **without** the key is refused; `null` is accepted and read as absent (the app shows no copyright line). An empty or guessed string is never to be written in its place. Formats 1 and 2 have no such key |
| `files` | exactly `text.sqlite`; the font file is not listed |
| Witness source | may carry `options.comparison_sha256`, the SHA-256 of the comparison report published beside the pack; it binds the signed report to the manifest and is the one option not given by the source itself (D-208) |
| Font file | `font.ttf`, beside `manifest.json`, hashed by `font.sha256` only |
| `user_version`, `format_version` | both 3 |

The app refuses any other key in `font` and in `counts`.

The reader draws a format 3 pack's text only in the pack's font. `QuranFontScope`,
provided above the navigator, carries the state of `PackFontRepository`, and
`QuranText` takes its font from it; with no scope Quran text is not drawn, so that it
never paints in a fallback font. Before registration the app checks the font file
against `font.sha256`, and it refuses a pack whose `font.family` is empty or equals a
family the app bundles, compared ASCII-case-insensitively as the engine matches
families. Either refusal is a failed pack.

### The font file

The pack's font is `font.ttf`, beside `manifest.json` in the pack directory and outside
`files`. Its SHA-256 is `font.sha256`; the signed manifest therefore binds it. The app
reads the file once, checks the bytes it read against `font.sha256`, and registers those
same bytes with Flutter's `FontLoader` under `font.family`. A missing, unreadable or
changed file is a failure of the pack (`FileHashMismatch` naming `font.ttf`), as is a
font the engine refuses. The text of the pack is drawn only after the font is loaded:
the app exposes the loaded state (`PackFontRepository`), so that no Quran text paints in
a fallback font. Formats 1 and 2 carry no font file; their text is drawn with the font
the app holds.

The bundled base pack's directory in the assets holds `font.ttf` as well, and it is
copied with the pack.

### Text pack, format 3: presentation

The seven tables of format 2, unchanged, plus:

```sql
CREATE TABLE presentation (
  surah        INTEGER NOT NULL,
  ayah         INTEGER NOT NULL,
  number       INTEGER NOT NULL,   -- 1..n per ayah, contiguous, in text order
  after_word   INTEGER NOT NULL,   -- number of the last word before it; 0 when none
  start_offset INTEGER NOT NULL,   -- UTF-16 code units into ayah.text, half-open
  end_offset   INTEGER NOT NULL,
  PRIMARY KEY (surah, ayah, number),
  FOREIGN KEY (surah, ayah) REFERENCES ayah(surah, number)
) STRICT, WITHOUT ROWID;
```

A KFGQPC ayah is stored as KFGQPC publishes it. What it publishes around the ayah is
stored but is not the ayah: the ayah-end separator with its number glyph, and, on the
first ayah of a quarter, the quarter sign with its separator. Each is a presentation
span of the ayah, cut by the pipeline's table of rules. Rules, all checked by the app on
the first read of a surah:

- An ayah has at most two spans: an **opening** span that starts at offset 0 and follows
  no word (`after_word` 0), and an **ending** span that ends where the stored text
  ends and follows every word (`after_word` is the ayah's word count). Numbers run from
  1 in text order, so an opening span, when there is one, is number 1.
- Each span is not empty, lies within the stored text and does not start or end inside
  a surrogate pair. No span lies in the middle of the ayah.
- The ayah's **own span** is what lies between them: from the end of the opening span
  (or 0) to the start of the ending span (or the end of the text). It is not empty.
- Every word and mark lies inside the own span. Their offsets are stored into the whole
  stored text; the app returns them shifted by the start of the own span, so that they
  count from the start of what it shows.

What is shown, copied, searched and shared is the own span, byte for byte. Nothing is
trimmed, rejoined, normalised or split by the app: it cuts only at the stored offsets
(`PackText.slice`). The identity's own ayah marker and margin mark are drawn in place of
the presentation. A pause mark that KFGQPC joins to its letter is, as in the pipeline, a
mark of its own, cut from its word at its offset, with no space between them.

The surah digest is unchanged: it covers the characters stored, presentation spans
included, so a changed character fails it. It does not cover the offsets; the file hash
covers them at install, and the first read of each surah checks them by the layout
rules above and by one more rule: in a format 3 pack nothing but U+0020 lies outside
the words and marks of an ayah's own span, at its edges too, as in the pipeline's
verifier. A presentation offset moved into the own span then leaves a sign or glyph
uncovered, and the pack is refused instead of showing it as Quran text.

Verification steps 1 to 4 are unchanged (the font is not among the files, so its hash is
the font service's, above). Step 5 also compares the rows of `presentation` with
`counts.presentations`; step 6 also checks the spans of each ayah by the rules above,
and a failure disables the pack as before (`PackInconsistent`).

### Signature

A release build accepts a bundled base pack only when its manifest signature is `valid`
for one of the embedded keys (D-108); with no signature, no key, or another key it is a
failed pack (`SignatureRejected`). Debug and profile builds accept a pack whose
signature was not checked.

### The bundled base pack

The base pack is bundled as assets under `assets/packs/<id>/<version>/` (`manifest.json`,
`manifest.json.sig`, `text.sqlite`, `font.ttf`), named when the app is built with
`--dart-define=HOLYQURAN_BASE_PACK=<id>/<version>`. The folder is never committed. A
pubspec cannot read a define, so the build job lists the folder under `flutter: assets:`
in its own checkout and gives `flutter build` the same define. A build without the
define bundles no base pack. The define together with the test copy's
(`HOLYQURAN_TEST_PACK`) is an error at start, and an `unapproved-` id is refused.

## Format version 4

Written in W1b (D-221 (3)), for word timing on KFGQPC words (PRD 10.4). The pipeline
writes and verifies it from `tools/packs` (`pack.py timing`, `verify`, `sign`). The app
reads it in `lib/data/services/timing_pack_database.dart` through
`lib/data/repositories/word_timing_repository.dart` (W1d), checks the bindings as
`docs/PACK_CATALOGUE.md` ("Word timing at playback") says, and gives the words being spoken
from `lib/data/repositories/spoken_range_repository.dart` (W1e). Real timing packs run the
integrity suite `test/integrity/timing_pack_integrity_suite.dart`. Nothing in this section
is Quran text; every value is a placeholder.

### Version rules

- Format 4 has one kind, `timing`, and `timing` exists in no other format. A `timing`
  manifest of another `format_version`, and a manifest of another kind with
  `format_version` 4, are refused. Formats 1 to 3 are unchanged.
- `user_version` of `timing.sqlite` is 4, equal to `format_version`; `application_id`
  is `HQPK` and every file rule of "Text pack" stands (UTF-8 set first,
  `journal_mode = DELETE`, `VACUUM` last, `STRICT`, opened read-only and immutable, never
  edited in place).
- Unknown fields are refused. `edition`, `font` and `surah_sha256` are refused, as for
  `tafsir` and `recitation`.
- One pack per recitation: its `id` is the id of the recitation pack it times and
  `-timing` (`<recitation id>-timing`).

### Manifest

```json
{
  "format": "holyquran-pack", "format_version": 4, "id": "<recitation id>-timing", "kind": "timing",
  "version": 1, "changelog": [], "riwaya": "hafs",
  "recitation_pack": {"id": "<recitation id>", "version": 1},
  "text_pack": {"id": "<text pack id>", "surah_sha256": {"1": "<hex>"}},
  "sources": [
    {"role": "timing", "registry_row": 6, "name": "quran-align", "publisher": "<publisher>",
     "url": "<url>", "version": "2016-11-24", "fetched_on": "YYYY-MM-DD", "file_sha256": "<hex>",
     "trust_grade": "C", "options": null,
     "licence": {"text": "CC BY 4.0", "permission_ref": null, "notice": "<the changes made>",
                 "allows_export": false}}
  ],
  "files": [{"name": "timing.sqlite", "sha256": "<hex>", "bytes": 0}],
  "counts": {"ayat": 0, "segments": 0},
  "reviews": []
}
```

- The common keys are those of format 2 (`format`, `format_version`, `id`, `kind`,
  `version`, `changelog`, `riwaya`, `sources`, `files`, `counts`, `reviews`); `riwaya` is
  `hafs`, the riwaya of the KFGQPC words. `recitation_pack` and `text_pack` are required.
- `recitation_pack` names the recitation pack by `id` and `version`. That pack is of unit
  `ayah` and holds a file for every ayah that has a segment: the times are from the start
  of that ayah's file.
- `text_pack` names the base pack by `id` and carries its `surah_sha256` as the manifest
  of the text pack has it: all 114 digests, nothing else. The words of the segments are
  words of that pack's `word` table, and the digests bind the timing to the exact text
  whose word numbers it uses. The base pack is a text pack of format 3.
- One source, role `timing`: quran-align (registry row 6), release `2016-11-24`,
  `file_sha256` the SHA-256 of the recitation's quran-align JSON, `trust_grade` `C`,
  `options` null, licence `CC BY 4.0` with a `notice` that names the changes (the word
  numbers are re-indexed onto KFGQPC words; listed ayat and defective segments are left
  out) and `allows_export` false.
- `files` is exactly `timing.sqlite`. `counts` is `{"ayat": n, "segments": n}`, each `n` at
  least 1: the ayat that have a segment, and the rows of `segment`.

### Timing pack (`kind: "timing"`, `timing.sqlite`)

```sql
CREATE TABLE segment (
  surah      INTEGER NOT NULL,
  ayah       INTEGER NOT NULL,
  first_word INTEGER NOT NULL,   -- a row of the text pack's word table, from 1
  last_word  INTEGER NOT NULL,   -- >= first_word, also a word of that table
  start_ms   INTEGER NOT NULL,   -- from the start of the ayah's file, >= 0
  end_ms     INTEGER NOT NULL,   -- > start_ms
  PRIMARY KEY (surah, ayah, first_word)
) STRICT, WITHOUT ROWID;
```

- A segment says that the recitation speaks the words `first_word` to `last_word` of the
  ayah, both included, between `start_ms` and `end_ms`.
- Per ayah, in word order, a segment starts after the last word of the one before it
  (`first_word` greater than its `last_word`) and at or after its end (`start_ms` at least
  its `end_ms`). A word may have no segment.
- An ayah with no row has no word timing: the app highlights by ayah only. An ayah of
  the source with a defect the pipeline cannot settle, or one an approved list leaves out
  (D-221), is such an ayah; no segment is clamped, merged or guessed.
- Every ayah with a row exists in the text pack, and every word of every segment is a word
  of its `word` table (so a mark is never a segment on its own: a segment over marks only
  is merged into the segment of the word before it or the word the marks are joined to,
  D-078, D-201, before it is stored).

### Verification

Steps 1 to 4 of "Verification order in the app" apply with this schema and
`user_version` 4. `pack.py verify <pack> --text-pack <dir> --recitation-pack <dir>` and
`pack.py sign` (the same two options) run an independent verifier that checks:
the manifest's keys and values above, the exact file set, the file hash and the schema; each
row against its neighbours (the order rules) and against the text pack (the ayah exists,
every word is in its `word` table); the file of every timed ayah in the recitation pack;
`counts`; and the binding: `text_pack.id` and `surah_sha256` equal those of the text pack's
manifest, `recitation_pack.id` and `version` those of the recitation pack's, `id` is the
recitation pack's id and `-timing`, and the riwaya is that of both. The two packs' data
files are checked against the hashes of their own manifests before they are read.

### How the pipeline builds it

`pack.py timing` takes the recitation's quran-align JSON, Tanzil's text and metadata, the
built text pack directory, the table of known differences, `word_boundaries.json`, the
dropped list and the recitation pack directory. It maps Tanzil's words to the text pack's
KFGQPC words and re-indexes the segments with the word map of B0.5 (see
`tools/packs/README.md`); it stops, writing nothing, unless there is no map problem that
`word_boundaries.json` or the dropped list does not approve in advance, every timed ayah's
KFGQPC word count equals the text pack's `word` table, and the text pack and the
recitation pack verify. A report `holyquran-timing-report` (version 1: input hashes, counts,
joins applied, dropped ayat and left-out segments by kind; ASCII, no text) is written beside
the pack as `<id>/<version>.timing-report.json`.

## Format version 5

Written in B0.3 (D-260, D-261 to D-265), for page mode on KFGQPC's 1441H vector
mushaf. The pipeline writes and verifies it from `tools/packs` (`hqpack/pdf_pages.py`,
`pages_build.py`, `verify_pages.py`, `pack.py pages`; `tools/release/pages-pack.sh`
runs them, task P-1). The app reads it with a format-5 manifest parser, a pages pack
database reader, xz decoding by `package:archive`'s `XZDecoder`, `MushafPageRepository`
and the domain types `PageDrawing` and `AyahSpan` (task P-2). The encoding is the one
spike S2 measured on branch `agent/s2c-pages-render` (`docs/spikes/S2-pages.md`, S2a to
S2c; `spike/pages_probe/flatten.py` and `codec.py`, `spike/pages_render/export.py` and
`lib/pages_codec.dart`): 52,124,816 bytes of xz containers for the 604 pages and
459,868 for the 30 part tables, every page decoded back to its operators exactly in
Python and, by hash, in Dart. Those sizes and S2c's dump hashes are of the spike's form,
which passed the numbers of form and image dictionaries through Python floats; this
section stores them as written ("Numbers" below), so a built pack's sizes may differ
slightly and its hashes are not S2c's. Where the spike made a choice it is adopted
here; what it left open is decided and marked "(decided here)"; what it did not measure
is listed under "Open points". Nothing in this section is Quran text or page data: the
values in angle brackets are placeholders and the test vectors synthetic, while D-260's
URL and hash, the page size and S2b's part cuts are real.

### Version rules

- Format 5 has one kind, `pages`, and `pages` exists in no other format. A `pages`
  manifest of another `format_version`, and a manifest of another kind with
  `format_version` 5, are refused. Formats 1 to 4 are unchanged.
- A reader that knows formats 1 to 4 only treats a format 5 manifest as unsupported
  (hidden, not opened), as format 1 already requires.
- `user_version` of every part file is 5, equal to `format_version`; `application_id`
  is `HQPK` and every file rule of "Text pack" stands (UTF-8 set first,
  `journal_mode = DELETE`, `VACUUM` last, `STRICT`, opened read-only and immutable,
  never edited in place). No part file has a `TEXT` column other than
  `page.drawing_sha256`.
- Unknown fields are refused. `files`, `font` and `surah_sha256` at the top level are
  refused: `parts` takes the place of `files`, the pack draws in no font, and its
  binding to the text is `text_pack` (decided here: one list of data files, not two
  that could disagree).
- One pack: `id` is `pages-kfgqpc-1441` (decided here, after the release tag
  `pages-kfgqpc-1441-1` that `docs/plans/B03_PAGES.md` names).

### Directory

```
pages-kfgqpc-1441/<version>/
  manifest.json
  manifest.json.sig
  pages-01.sqlite      part 1
  ...
  pages-30.sqlite      part 30
```

### Manifest

```json
{
  "format": "holyquran-pack", "format_version": 5, "id": "pages-kfgqpc-1441", "kind": "pages",
  "version": 1, "changelog": [], "riwaya": "hafs",
  "text_pack": {"id": "<text pack id>", "surah_sha256": {"1": "<hex>"}},
  "edition": {"id": "kfgqpc-madinah-1441", "pages": 604, "lines": 15},
  "page_size": {"width": 382677, "height": 547086},
  "drawing": {"encoding": "hqpath", "version": 1, "scale": 1000},
  "sources": [
    {"role": "pages", "registry_row": 3, "name": "<name>", "publisher": "<publisher>",
     "url": "<zip url>", "version": "<source version>", "fetched_on": "YYYY-MM-DD",
     "file_sha256": "<zip hex>", "trust_grade": "A", "options": null,
     "licence": {"text": "<text>", "permission_ref": "<reference>", "notice": "<notice>",
                 "allows_export": false}},
    {"role": "page_lines", "registry_row": 2, "...": "the fields of format 1"}
  ],
  "parts": [
    {"file": "pages-01.sqlite", "first_page": 1, "last_page": 0, "bytes": 0, "sha256": "<hex>"}
  ],
  "counts": {"pages": 604, "ayat": 0, "lines": 0, "marks": 0},
  "reviews": []
}
```

- The common keys are those of format 2 (`format`, `format_version`, `id`, `kind`,
  `version`, `changelog`, `riwaya`, `sources`, `counts`, `reviews`); `riwaya` is
  `hafs`. `text_pack`, `edition`, `page_size`, `drawing` and `parts` are required.
- `text_pack` is as in format 4: the base pack's `id` and its `surah_sha256` exactly as
  that pack's manifest has it, all 114 digests and nothing else. It binds the page and
  line of each ayah to the text whose page divisions they were checked against. The
  base pack is a text pack of format 3.
- `edition` is exactly `{"id": "kfgqpc-madinah-1441", "pages": 604, "lines": 15}`
  (decided here: an object, because a format 1 `edition` string names the text's
  edition, 1421H, and this one names the drawing's). `lines` is the lines of a page
  from page 3 on; pages 1 and 2 have 8 (S2a). Any other value is refused, since one
  edition exists.
- `page_size` is the MediaBox of every page, `0 0 382.677 547.086` (D-260, S2a), in
  thousandths of a point: exactly `{"width": 382677, "height": 547086}`.
- `drawing` is exactly `{"encoding": "hqpath", "version": 1, "scale": 1000}`:
  "The drawing" below, path coordinates in 1/1000 pt. The name is the plan's; any
  other value is refused. A change of encoding (for example D-265's zlib fallback) is
  a new `drawing.version` and a new version of this section.
- Two sources, in this order:
  - `pages`: registry row 3, KFGQPC's `1441-mushaf-hafs-ai.zip`; `url` and
    `file_sha256` exactly those of D-260 (`https://qurancomplex.gov.sa/files/downloads/1441-mushaf-hafs-ai.zip`,
    `c2fa8d93a7c4f689b58eb32756e1ae56cd1b7ce4826f63e09723be8b092224fb`); `trust_grade`
    `A`; `options` null. The licence is KFGQPC's credit (D-268): `text`,
    `permission_ref` and `notice` are equal to those of the base pack's KFGQPC text
    source's `licence`, which the base pack itself took from the KFGQPC record "Hafs
    text, riwayat texts, fonts, page fonts" of `docs/content/RIGHTS_REGISTER.md` (D-268
    (3); its credit is the header of KFGQPC's `read.me`, stored byte for byte as the
    notice). The builder copies them from the base pack and the verifier requires them
    equal; `allows_export` is false. If the base pack's licence lacks any of the three,
    the builder stops. The zip itself ships no licence file (S2a: 604 page files and one
    folder entry).
  - `page_lines`: registry row 2, KFGQPC's `hafsData_v2-0.json`, every field but `role`
    equal to the base pack's row-2 `text` source (the same file, pinned in
    `tools/release/sources.json`).
- `parts` lists the thirty part files in order. `file` is `pages-NN.sqlite`, `NN` the
  part's number in two digits, 01 to 30. Part `n` begins on the first page of juz `n`
  in `hafsData` (the lowest `page` of the rows whose `jozz` is `n`) and ends on the page
  before part `n+1` begins; part 30 ends on 604. The parts cover 1 to 604 with no gap
  or overlap, each `first_page` not above its `last_page`. `bytes` and `sha256` are the
  size and lowercase hex SHA-256 of the whole file. On the 1441H data S2b cut 1–21,
  22–41, 42–61, 62–81, 82–101, 102–120, 121–141, 142–161, 162–181, 182–201, 202–221,
  222–241, 242–261, 262–281, 282–301, 302–321, 322–341, 342–361, 362–381, 382–401,
  402–421, 422–441, 442–461, 462–481, 482–501, 502–521, 522–541, 542–561, 562–581,
  582–604; the builder derives the cuts from `hafsData` and the reader takes them from
  the manifest, never from this list.
- `counts`: `pages` is 604; `ayat` the rows of `ayah_line`, `lines` the rows of `line`
  and `marks` the rows of `ayah_mark`, each summed over the thirty parts. `ayat` and
  `marks` equal the base pack's `counts.ayat`.

### Part files (`pages-NN.sqlite`)

Each part holds only its own pages and the rows that lie on them. Tables in this
order, with the columns in this order:

```sql
CREATE TABLE part (
  number     INTEGER PRIMARY KEY,   -- 1..30, this part's position in `parts`
  first_page INTEGER NOT NULL,      -- equal to the manifest's entry
  last_page  INTEGER NOT NULL,
  shared     BLOB NOT NULL          -- xz container of the part's shared-subpath table
) STRICT;

CREATE TABLE page (
  number         INTEGER PRIMARY KEY, -- first_page..last_page, contiguous
  drawing        BLOB NOT NULL,       -- the page's five records (below)
  drawing_sha256 TEXT NOT NULL        -- lowercase hex SHA-256 of the page's canonical dump
) STRICT;

CREATE TABLE line (
  page   INTEGER NOT NULL REFERENCES page(number),
  line   INTEGER NOT NULL,          -- 1..15; 1..8 on pages 1 and 2
  left   INTEGER NOT NULL,          -- thousandths of a point, page space
  right  INTEGER NOT NULL,
  top    INTEGER NOT NULL,
  bottom INTEGER NOT NULL,
  PRIMARY KEY (page, line)
) STRICT, WITHOUT ROWID;

CREATE TABLE ayah_line (
  surah      INTEGER NOT NULL,
  ayah       INTEGER NOT NULL,
  page       INTEGER NOT NULL REFERENCES page(number),
  line_start INTEGER NOT NULL,      -- hafsData, unchanged
  line_end   INTEGER NOT NULL,
  PRIMARY KEY (surah, ayah)
) STRICT, WITHOUT ROWID;

CREATE TABLE ayah_mark (
  surah  INTEGER NOT NULL,
  ayah   INTEGER NOT NULL,
  page   INTEGER NOT NULL REFERENCES page(number),
  line   INTEGER NOT NULL,          -- equal to the ayah's line_end
  left   INTEGER NOT NULL,          -- the end-of-ayah rosette's box, page space
  right  INTEGER NOT NULL,
  top    INTEGER NOT NULL,
  bottom INTEGER NOT NULL,
  PRIMARY KEY (surah, ayah),
  FOREIGN KEY (surah, ayah) REFERENCES ayah_line(surah, ayah)
) STRICT, WITHOUT ROWID;
```

- `part` has exactly one row (decided here: it identifies a file on its own and holds
  the per-part table D-264 (2) requires, so a part decodes alone). There is no other
  `meta` table.
- `ayah_line` has one row per ayah whose `hafsData` page lies in the part; `hafsData`
  ends every page on an ayah end (S2a), so an ayah lies on one page. `ayah_mark` has one
  row per ayah of `ayah_line`. `line` has one row per line of a page that some ayah of
  that page covers (`line_start`..`line_end`); a line no ayah covers (a surah header or
  basmala line) has no row (decided here: nothing is highlighted there).
- `line` and `ayah_mark` order their box columns alike: `left`, `right`, `top`,
  `bottom`.
- Geometry is in thousandths of a point in the page's PDF space: origin at the
  bottom-left corner of the MediaBox, y upwards, the space the drawing starts in
  (decided here, so that one transform places the drawing and the geometry). So
  `top > bottom` and `right > left`, all within `0..page_size`.

### The drawing (`hqpath` 1)

**What is encoded.** Each page file is read as S2b's `flatten.py` reads it. The page's
content streams, joined by a line feed, are tokenised; every operator is listed where
it is painted. A `Do` of a form becomes `BX` (the form's resource name, its `Matrix`
and its `BBox`; an absent `Matrix` is stored as `1e0 0e0 0e0 1e0 0e0 0e0`), then the
form's own operators (with its own resources), then `EX`. A `Do` of an image becomes
`DI` (name, width, height, bits per component, mask flag, `Decode` array, the image's
decoded bytes; a missing `BitsPerComponent` is stored as 1, a missing `Decode` as
`n` = 0, no decimal). The list is then cut into five records, in this order: 0 the
scaffold, 1 ornaments, 2 header, 3 marks, 4 text. A layer run is the operators from a
top-level `BDC /OC /<name>` to its `EMC`, both included; a run of layer `L` goes to
record `L + 1`, and the scaffold holds `LY <layer> <count>` in its place, where
`<layer>` is 0 to 3 (ornaments, header, marks, text) and `<count>` the run's operator
count. Everything outside a run is in the scaffold. The layer is the optional-content
group's `Name` through S2a's table, and any other name stops the build:

| Layer | Names |
| --- | --- |
| 0 ornaments | `Ornaments`, `Ornament`, `  Ornaments` (two leading spaces) |
| 1 header | `Header & Marks & Page No.` |
| 2 marks | `Aya No.` |
| 3 text | `Quran Text`, `QuranText`, `Layer 1` |

`BDC`'s operands are stored as the names `/OC` and `/<property>` and the layer number.
Marked content outside a run, or nested inside one, stops the build (decided here; S2a
met neither). The joined list is rebuilt by walking the scaffold and, at each `LY`,
taking the next `<count>` operators of that layer's record; every operator of the four
layer records is taken exactly once.

**Numbers.** A path operand (of `m l c v y re`) is an integer in thousandths of a
point: the token's value times 1000, exact; a token finer than 0.001 stops the build
(S2a: none is). Every other number is a decimal `(digits, places)`: the token's digits
with the point removed, as a signed integer, and the count of digits after the point
(`-0.25` is `(-25, 2)`, `.5` is `(5, 1)`, `1` is `(1, 0)`, `1.0` is `(10, 1)`; a negative
zero is stored as zero, as in the spike). Numbers in the form and image dictionaries
(`Matrix`, `BBox`, `Decode`) are decimals of the token as written in the PDF (decided
here: the spike passed them through Python floats, which keeps the value but not the
written form and does not carry over to another language). Limits (decided here; every
page measured is within them): an absolute path coordinate, and `re`'s `w` and `h`, lie
in the signed 32-bit range; `digits` lies in -2^62..2^62-1, so that its zigzag fits the
uvarint bound below; `places` is 0 to 9 (S2a met at most 7); a `DI`'s width and height
lie below 2^31; a relative coordinate of the shared table, the difference of two 32-bit
ones, lies within -(2^32 - 1)..2^32 - 1, whether or not a `REF` uses it. A record holds
at most 1,048,576 (2^20) operators after `REF` expansion, and so does a page's joined
list (D-270: a real page has about 25,000); the reader counts them as it expands each
`REF` and as it joins each run, and refuses before it would pass the limit, not after.
A number or count outside them stops the build and is refused by the reader.

**Integers on disk.** `uvarint`: unsigned LEB128, seven bits per byte, least
significant group first, the high bit set on every byte but the last; at most 9 bytes,
so below 2^63 (decided here: it fits a signed 64-bit integer in Python and Dart). The
builder writes the shortest form; the verifier re-encodes and requires the same bytes;
the reader refuses a longer uvarint and a non-shortest one, whose last byte is 0 and
not its only byte (`80 00` for 0). `svarint`: zigzag, `n ≥ 0 → 2n`,
`n < 0 → -2n - 1`, then `uvarint`. There is no fixed-width integer and so no
endianness. A decimal is written `uvarint(places) ‖ svarint(digits)`.

**Operator codes.** One byte per operator, the index in the spike's list (the PDF
operators sorted bytewise, then five of the encoding's own):

| Code | Op | Code | Op | Code | Op | Code | Op |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 0 | `B` | 13 | `RG` | 26 | `f` | 39 | `rg` |
| 1 | `B*` | 14 | `S` | 27 | `f*` | 40 | `ri` |
| 2 | `BDC` | 15 | `SC` | 28 | `g` | 41 | `s` |
| 3 | `BMC` | 16 | `SCN` | 29 | `gs` | 42 | `sc` |
| 4 | `CS` | 17 | `TL` | 30 | `h` | 43 | `scn` |
| 5 | `Do` | 18 | `W` | 31 | `i` | 44 | `v` |
| 6 | `EMC` | 19 | `W*` | 32 | `j` | 45 | `w` |
| 7 | `F` | 20 | `b` | 33 | `k` | 46 | `y` |
| 8 | `G` | 21 | `b*` | 34 | `l` | 47 | `BX` |
| 9 | `J` | 22 | `c` | 35 | `m` | 48 | `EX` |
| 10 | `K` | 23 | `cm` | 36 | `n` | 49 | `DI` |
| 11 | `M` | 24 | `cs` | 37 | `q` | 50 | `LY` |
| 12 | `Q` | 25 | `d` | 38 | `re` | 51 | `REF` |

Allowed in `hqpath` 1 are only the operators S2a met, plus the encoding's five:
`BDC EMC q Q cm gs cs scn k g TL m l c v y h re f f* W n BX EX DI LY REF`. Every other
code, 52 and above included, is refused by the decoder, and the builder stops on any
other operator (decided here, following the plan's rule that the reader refuses what
the spike did not list; `W*` was not met). `LY` occurs only in the scaffold, `BDC`
only as the first operator of a layer run.

**A record.**

```
uvarint(name_count)
  name_count × (uvarint(length) ‖ name bytes)   the names the record uses, sorted bytewise, no repeats
uvarint(op_count)
uvarint(ops_length)                           equal to op_count
uvarint(coords_length)
ops    (ops_length bytes)                     one code per operator, REF counting as one
coords (coords_length bytes)                  path coordinates
misc   (the rest of the record)               every other operand
```

A name is the operand token as written, with its leading `/` (`/OC`, `/MC0`, `/GS0`).
The record lists exactly the names its operators use (decided here); the reader refuses
names that are not in strictly ascending bytewise order, which covers repeats. Each
stream is read in order and must end exactly where the next begins, and `misc` where
the record ends (decided here: the spike did not check it). Coordinates are
delta-coded against one base `(px, py)` per record, starting at `(0, 0)`: each `x` is
written as `svarint(x - px)` and becomes `px`, each `y` as `svarint(y - py)` and
becomes `py`. The base is the last pair written or expanded, not PDF's current point
(after `h` it does not move back). `re` moves the base to its `x y`; its `w h` do not
move it (vector R3).

| Op | In `coords` | In `misc` |
| --- | --- | --- |
| `m`, `l` | 1 pair | — |
| `c` | 3 pairs, each moving the base | — |
| `v`, `y` | 2 pairs | — |
| `re` | `x y` as a pair, then `svarint(w) svarint(h)` (not deltas; the base stays at `x y`) | — |
| `h f f* W n q Q EMC` | — | — |
| `EX` | — | `uvarint(0)`, an operand count (the spike stores it; adopted) |
| `cm` | — | 6 decimals |
| `k` | — | 4 decimals |
| `g`, `TL` | — | 1 decimal |
| `scn` | — | `uvarint(count)`, then that many decimals; the count is 1 |
| `gs`, `cs` | — | `uvarint(name index)` |
| `BDC` | — | `uvarint(name index of /OC) uvarint(name index of /<property>) uvarint(layer)` |
| `BX` | — | `uvarint(name index)`, then 10 decimals: `Matrix` a b c d e f, `BBox` llx lly urx ury |
| `DI` | — | `uvarint(name index)`, `uvarint` width, height, bits per component, mask flag, `uvarint(n)` and `n` decimals of `Decode`, `uvarint(length)` and the bytes. Width and height are at least 1, bits per component and the mask flag 1, `n` 0 or 2, and `length` exactly ceil(width / 8) × height, the rows of a 1-bit mask each a whole number of bytes: the builder stops on an image of any other length and the reader refuses it; nothing is padded or cut |
| `LY` | — | `uvarint(layer) uvarint(count)` |
| `REF` | the subpath's start point, 1 pair | `uvarint(table index)` |

**Shared subpaths.** A subpath is an `m` and the longest run of `l c v y h` after it;
its key is those operators with their coordinates relative to the `m`'s point (x from
x, y from y). The part table holds every key with at least 8 coordinate numbers after
the `m` that occurs at least twice in all five records of all the part's pages, in
order of count, highest first, ties in order of first occurrence (pages in order, each
page's records 0 to 4 in order, operators in order). The table is built from the part's
own pages only. Every occurrence of a key in the table is written as `REF`; nothing is
optional. Decoding `REF` gives `m x0 y0`, then the entry's operators with each
coordinate plus `x0` or `y0`; the base becomes the last pair expanded. The table on disk:

```
uvarint(ops_length)
ops:    uvarint(entry_count), then per entry uvarint(op_count) and op_count codes (l c v y h only)
coords: per entry, its relative coordinates delta-coded from (0, 0), the base reset for each entry
```

All of this is the spike's `codec.py` (`subpath_key`, `shared_table`, `encode_table`,
`encode_record` with `split=True`), adopted. A table with no entry is
`uvarint(1) ‖ uvarint(0)`. The table's streams follow the record's rules (decided
here): `ops` must end exactly at `ops_length` and `coords` exactly where the table
ends, with no byte left over; every code in an entry is one of `l c v y h` (34, 22, 44,
46, 30), and any other code is refused.

**Compression.** `part.shared` and each record are one xz container (`.xz` file
format, one stream, one block, no stream padding), LZMA2 with preset 9 extreme and
check CRC32, as `export.py` wrote them for S2c (the raw LZMA2 stream S2b measured is
not used: `XZDecoder` reads the container). The reader verifies the check and refuses
a container of more than one stream or block, with stream padding, or with bytes after
it (decided here). The block's filter chain is exactly one LZMA2 filter, with no BCJ
(x86 included, which `package:archive` would otherwise decode) or delta filter before
it; its dictionary is at most 64 MiB (preset 9's); a container holds at most 64 MiB of
data, as its index records it (D-270). `page.drawing` is the five records in order, each
`uvarint(length) ‖ xz container`, with nothing after the fifth (decided here: one row
and one hash per page; the spike wrote five files).

**Canonical dump and `drawing_sha256`.** The dump of a record is one ASCII line per
operator: the operator's name, one space, its operands joined by one space, a line
feed (an operator with no operand ends `op \n`). A path operand is the integer in
decimal; a decimal is `<digits>e<places>` (`-25e2`); a name or the image bytes are `/`
and the bytes in lowercase hex (`/2f4f43` for `/OC`); `Decode` is `[` the decimals
joined by `,` `]`; `BDC`'s layer, `LY`'s two values and `DI`'s four integers are
decimal. `REF` never appears: its expansion does. Counts stored in `misc` (`EX`, `scn`)
are not printed. The dump of a page is, for `K` 0 to 4, `#record K\n` and the dump of
record `K`. `drawing_sha256` is the SHA-256 of the page's dump: the spike's
`dump_sha256`, adopted (decided here as the column's meaning: it checks the decoder,
since the file hash already checks the stored bytes). The builder's verifier and the
app's integrity suite decode every page and compare it; the app does not compute it
when drawing.

**Round trip.** Decoding a record must give back the flattened operator list exactly:
the same operators in the same order with the same operands. The builder decodes every
record it writes, compares, and stops on any difference; no number is rounded and no
path simplified, merged, split, re-ordered, flattened or dropped.

**Test vectors.** `testing/packs/pages_vectors/` holds synthetic records only, never
data from a real page (decided here). Each vector is `<name>.dump` (the expected
dump), `<name>.record` (the raw record), `<name>.record.xz` (its container) and, when
it uses one, `<name>.table`; refusal vectors are `<name>.bad` with a line in
`README.md` saying why they must fail, at least one for each refusal of "Verification
by the app" step 6 (D-269, D-270). `vectors.json` gives each good record and page its `fills`:
the fill kind, `ink` or `white`, of each `f`, `f*` and `DI` in order ("Colours, images
and graphics state"), and two good records cover a Separation's `scn 0` (white) and
`scn 1` (ink) before a fill and a `DI`. Between them
the vectors use every allowed operator, `REF`, negative coordinates and multi-byte
varints. The directory is under `testing/`, which `test-engineer` usually owns; it is
handed over explicitly to P-1 (`content-engineer`), which writes it with the builder's
encoder and checks it. The Dart tests decode every vector and compare the dump byte for
byte. Both sides first check these three, computed with the spike's `codec.py` and
`export.py`:

- Table T: `05010322161ea01f0000a01f9f1f00009f1f` (one entry: `l 2000 0`,
  `c 2000 2000 0 2000 0 0`, `h`).
- Record R1 with table T, 51 bytes:
  `02042f4d4330032f4f43080811022133331b261a06d00fa01fa09c010087a4018727a01fb81701000300000000000000020000`.
  Its dump (SHA-256 `7cfbb611b97ee1d8fd4df856d083fe9206b070e74d3ce4f64d4f077616adeefe`):

  ```
  BDC /2f4f43 /2f4d4330 3
  k 0e0 0e0 0e0 1e0
  m 1000 2000
  l 3000 2000
  c 3000 4000 1000 4000 1000 2000
  h 
  m 11000 2000
  l 13000 2000
  c 13000 4000 11000 4000 11000 2000
  h 
  f* 
  re 500 -500 2000 1500
  f 
  EMC 
  ```

  The same list encoded with no table:
  `02042f4d4330032f4f430e0e2902212322161e2322161e1b261a06d00fa01fa01f0000a01f9f1f00009f1fa09c0100a01f0000a01f9f1f00009f1f87a4018727a01fb8170100030000000000000002`.
- Record R2, no `REF`, 96 bytes:
  `04042f435330042f466d30042f475330042f496d300e0e0425172f1d182b232212243130320c0000010e0002000000000002010a0231010002000000000002000000000000000000c801006402000100020308010101020002000001a500030e`.
  Its dump (SHA-256 `8d59e473c73e7e6d88ffb4caa27f1c79b81dbcec020f157b9f2f96788a61c318`):

  ```
  q 
  cm 1e0 0e0 0e0 1e0 5e1 -25e2
  BX /2f466d30 1e0 0e0 0e0 1e0 0e0 0e0 0e0 0e0 100e0 50e0
  gs /2f475330
  cs /2f435330
  scn 1e0
  m 0 0
  l -1 7
  W 
  n 
  DI /2f496d30 8 1 1 1 [1e0,0e0] /a5
  EX 
  LY 3 14
  Q 
  ```

- Record R3, no `REF`, 20 bytes, an `l` after `re`:
  `0004040c26221e1ad00fa01fef2ec03ee807c801`. The `l` is written as `e807 c801`
  (500, 100) against `re`'s `x y` (1000, 2000). Its dump (SHA-256
  `8699f67f1c14244cbea6282062ef1f1b378781399eb291123b8c8bf2a0852495`):

  ```
  re 1000 2000 -3000 4000
  l 1500 2100
  h 
  f 
  ```

Each dump line above ends with a line feed; the lines of operators with no operand
end in a space before it. Until P-1's directory lands, P-2's tests carry these vectors
as hex.

### Colours, images and graphics state

The builder interprets the graphics state as it flattens (colour space and fill
colour, saved and restored by `q`/`Q` and around forms) and checks, at every `f`, `f*`
and `DI`, that the fill is one of (decided here; S2a met these and no other painted
fill):

| Fill set by | Kind |
| --- | --- |
| `k 0 0 0 1`, `g 0`, or none yet on the page (PDF's initial black) | ink |
| `cs` naming a `Separation` colour space, then `scn 1` | ink (S2a: "Light Green" in the ornaments; "All" on page 7) |
| `k 0 0 0 0`, `g 1` | white (S2a: one path each on pages 50 and 77) |
| `cs` naming a `Separation` colour space, then `scn 0` | white (P-1: page 7's eight image masks, in "All" at tint 0, which paints no colorant) |

After a `cs`, painting (`f`, `f*`, `DI`) before the next `scn` stops the build
(decided here: S2a counts `cs` and `scn` as pairs, 607 on 604 pages, and reports no
painted fill set by `cs` alone; so `cs` never sets the fill kind). Any other painted
fill, colour space, pattern, shading, or a stroke stops the build (D-263: a gradient,
image or transparency stops it). An image may only be an image mask: `ImageMask`
true, 1 bit per component, no `SMask`, `Mask` or colour space, `Decode` absent or two
numbers, `FlateDecode` without a predictor or no filter, and its data exactly
ceil(`Width` / 8) × `Height` bytes; it is drawn with the current fill (S2a: page 7's 8 draws,
0.01 pt square). Any other image stops the build. A `gs`
resource may hold only `Type`, `CA` and `ca` equal to 1, `BM` `/Normal`,
`/Compatible` or `/Darken`, `SMask` `/None`, `AIS` false, and `OP`, `op`, `OPM`, `SA`, `SM`,
`FL`, which change nothing on a screen; any other key or value stops the build (decided
here). `/Darken` is in every 1441H file and set inside the layer runs of every page, but
no fill is painted while it is in effect (P-1's run on all 604 pages): it is accepted only
so, and an `f`, `f*` or `DI` while the blend mode is `/Darken` stops the build (decided by
P-1, since the app paints every shape with the plain fill of its kind). Optional content: all four layers are drawn,
and the builder stops if the document's default configuration turns a used layer off
(decided here; not reported by S2a).

### How the app paints

- Decoding runs off the UI isolate. The part's table is decoded once per part per
  session and kept with the part. `PageDrawing` is the decoded, joined operator list
  as flat typed arrays (operator codes, coordinates, other operands, names and image
  bytes); the UI isolate turns it into paths and records a picture, as S2c measured.
- The list is painted in order with PDF's model for these operators: `m l c v y h re`
  build the current path in the current matrix; `f` fills it nonzero, `f*` even-odd;
  `W` makes the current path, nonzero, a clip that the next painting operator (`n`;
  S2a counts them as pairs) applies after painting; `q`/`Q` save and restore matrix, clip
  and fill; `cm` concatenates (`a b c d e f` as PDF orders them); `BX` saves,
  concatenates its `Matrix` and clips to its `BBox`, `EX` restores; `DI` paints the
  mask over the unit square of the current matrix where the sample, read through
  `Decode` (`[0 1]` when empty), is 0. `gs`, `cs`, `TL`, `BDC`, `EMC` and `LY` draw
  nothing; `k`, `g` and `scn` set the fill kind of the table above. Coordinates are
  `value / 1000` points, decimals `digits / 10^places`; the page is placed by one
  transform from page space (y up, `page_size`) to the view, which with the zoom
  (RD-07) is the only transform applied outside the drawing's own operators.
- Colour (D-263): an ink fill is the theme's `quran-ink`, a white fill the theme's
  `ground`, in all four themes. Shapes, fill rules and order never change; only the
  paint colour does. KFGQPC's own colours are never painted.
- Nothing outside the decoder transforms, simplifies, merges, splits, re-orders or
  drops a path or an operator, and the drawing is never drawn in part.
- Ayah highlight and selection (D-262) use `AyahSpan`: for an ayah with
  `ayah_line (page, s, e)` and mark `M`, and `P` the mark of the ayah before it in
  mushaf order (across surahs: 2:286 is before 3:1) when that mark is on the same
  page, one rectangle per line `L` from `s` to `e`, with the `top` and `bottom` of
  `L`'s `line` row, `right` equal to `P.left` when `L = s` and
  `P.line = s`, else the line's `right`, and `left` equal to `M.left` when `L = e`,
  else the line's `left`. The highlight is painted under the drawing; padding, corners
  and colour are the identity's. A tap acts on the ayah whose span holds the point.

### Lines and marks (how the builder measures them)

Measuring reads geometry; it changes neither the drawing nor `hafsData`, and nothing is
fitted to make a check pass (`docs/plans/B03_PAGES.md`). Boxes are computed in IEEE
double from the stored values, matrices applied, Bézier control points included, as
S2a's `content.py`; a stored box edge is the value times 1000, `left` and `bottom`
rounded down, `right` and `top` up (decided here: the box holds the shape).

- **Line grid** (S2a's `lines.py` and `probe.py`, adopted). A band is a run of 0.25 pt
  rows whose summed text-layer subpath width is at least 0.4 of the page's densest row,
  runs less than 3 pt apart joined. For pages 3 to 604 the 15 line centres are, line by
  line, the median band centre over the pages with exactly 15 bands; pages 1 and 2 use
  their own 8-line grid (`own_grid`). Line `k`'s `top` and `bottom` are the midpoints to
  the centres of lines `k-1` and `k+1`, and for the first and last line the centre plus
  or minus half the gap to its neighbour, in thousandths rounded half to even, so the
  lines of a page touch and do not overlap (decided here: S2a found bands missing or
  split on some pages, so a line's extent comes from the grid, not its band).
- **Line width** (decided here; S2a did not measure it): `left` and `right` are the
  extremes of the text-layer subpath boxes and the rosettes whose vertical centre lies
  in `[bottom, top)`.
- **Marks** (S2a's third detector, adopted: it matched all 604 pages). A rosette is a
  painted path of the ornaments layer (the subpaths of one fill) whose box is at least
  10 pt and less than 25 pt in both width and height. Its line is the one whose
  `[bottom, top)` holds the box's vertical centre, which must lie within a quarter of
  the median gap between the page grid's line centres from that line's centre. A
  page's rosettes, ordered by line, then right to left by horizontal centre, are
  matched in order to the page's `hafsData` rows by `id`.

### Verification by the builder

`pack.py pages` builds and checks; `pack.py verify <pack> --text-pack <dir>
--hafs-data <file>` (and `pack.py sign` with the same options) runs the independent
verifier `verify_pages.py`, which decodes the pack itself and measures again. Any
mismatch stops the build and writes no pack:

- The zip's size and SHA-256 equal D-260's and the pins of `tools/release/sources.json`
  (the zip and its 604 members); the members are `001___Hafs39__DM.ai` to
  `604___Hafs39__DM.ai` in order; `hafsData`'s SHA-256 equals its pin; the text pack
  verifies, and `text_pack` equals its manifest.
- Each file is a PDF the builder's strict reader (`pdf_objects.py`) accepts: the header
  line is exactly `%PDF-1.5` (the next byte an end of line); one revision with a classic
  `xref` table, its trailer without `/Prev`, `/XRefStm` or `/Encrypt`, so that
  cross-reference streams and object streams are refused; every stream it reads
  unfiltered, `FlateDecode`, or `ASCII85Decode` then `FlateDecode`, and an image mask
  unfiltered or `FlateDecode` only (S2a met no other).
- Each file is one page with MediaBox `0 0 382.677 547.086`; only the operators,
  layers, fills, images and graphics states above occur.
- Pages 1 to 604 in order, each in exactly one part, the parts cut as above.
- Every record decodes to the flattened source exactly, its re-encoding gives the same
  bytes, and `drawing_sha256` is the hash of its dump.
- D-261, per page: the rosettes match in number and order the ayat `hafsData` ends on
  the page; each rosette's line is its ayah's `line_end` (`ayah_mark.line`); each ayah
  spans `line_start`..`line_end`, every line of it having a `line` row; `ayah_line`
  equals `hafsData`'s page, `line_start` and `line_end`, unchanged; `ayah_line.page`
  equals the page the base pack gives the ayah (the last `page` division whose first
  ayah is at or before it); every ayah of the base pack is placed exactly once.
- Lines lie in 1 to 15 (1 to 8 on pages 1 and 2), line `k+1` below line `k`, with
  `top > bottom` and `right > left`; every box of `line` and `ayah_mark` lies within
  `page_size`; the painted ink of every page lies within the MediaBox, each painted box
  cut to the clip it is painted in (`W n`, `BX`'s `BBox`, saved by `q` and `BX`; P-1: page
  7's masks sit 0.0002 pt below the MediaBox inside a 0.01 pt clip); every rectangle of
  every ayah span is not empty.
- `counts`, `parts[].bytes` and `parts[].sha256` match the files; two builds give the
  same bytes.

Bands that disagree with `hafsData` (S2a: 17 pages split a line; page 1 line 8 falls
below the threshold) are listed in the build report, not a stop, since the grid and the
marks carry the checks (decided here). The report `holyquran-pages-report` (input
hashes, counts, part sizes, the band list; ASCII, no drawing data) is written beside the
pack as `<id>/<version>.pages-report.json`.

### Verification by the app

1. Signature and strict parse of the manifest, as for every kind (steps 1 and 2).
2. `parts` has 30 entries, `pages-01.sqlite` to `pages-30.sqlite` in order, the first
   beginning on 1, each beginning on the page after the one before ends, the last
   ending on `counts.pages` = `edition.pages` = 604.
3. At install, each part's size, then SHA-256.
4. The pack is used only with the active base pack whose `id` and 114 digests equal
   `text_pack`; otherwise page mode does not offer it, as a timing pack that does not
   bind (`docs/PACK_CATALOGUE.md`).
5. The first time a part is opened in a session: its SHA-256 against the manifest
   (D-264 (3)); then open read-only and immutable; header, `application_id`,
   `user_version` 5 and the exact schema (step 4); `part` holds one row equal to its
   entry; `page` holds exactly `first_page`..`last_page`; every row of `line`,
   `ayah_line` and `ayah_mark` lies on those pages, each ayah with one mark on its
   `line_end`, each `drawing_sha256` 64 lowercase hex digits.
6. Each decode (off the UI isolate) refuses exactly the following, no more and no
   less (D-269, D-270: `hqpath_decode.py` and the Dart reader refuse the same set, and
   each item has a `.bad` vector in `testing/packs/pages_vectors/`):
   - xz: a container whose stream header is not that of a CRC32 check or fails its
     CRC32; of more than one stream or block; with stream padding or bytes after it;
     whose index or block does not fit or whose index fails its CRC32; whose data
     fails its check or is truncated; whose filter chain is not exactly one LZMA2
     filter (a BCJ filter, x86 included, or a delta filter); whose LZMA2 dictionary is
     over 64 MiB; whose data, as its index records it, is over 64 MiB;
   - varints: a uvarint over 9 bytes or not in its shortest form (`80 00`) (which also
     keeps a decimal's `digits` within -2^62..2^62-1);
   - streams: a page drawing, record or table stream that is truncated or does not
     end exactly where the next begins or where its page drawing, record or table ends;
     `ops_length` not equal to `op_count`;
   - names: a name that does not begin with `/`; names unsorted or repeated; a name
     index out of range; a record listing a name no operator uses;
   - operators: a code outside the allowed set, and in the table any code but
     `l c v y h`; a table entry with fewer than 8 coordinate numbers; a `REF` index
     out of range; a record of more than 2^20 operators after `REF` expansion, refused
     before the expansion that would pass the limit;
   - operands: a path coordinate, a `REF`'s expansion included, or `re`'s `w` or `h`
     outside the signed 32-bit range; a relative coordinate of the shared table of
     2^32 or more in magnitude, used by a `REF` or not; a decimal with more than 9 places; an `scn`
     whose stored count is not 1; an `EX` whose stored count is not 0; a `BDC` whose
     first operand is not `/OC`; a `BDC` or `LY` layer above 3;
   - images: a `DI` of width or height 0 or of 2^31 or more, bits per component or mask flag other than
     1, a `Decode` count `n` other than 0 or 2, or data of other than ceil(width / 8)
     × height bytes;
   - the page: a `BDC` or `EMC` in the scaffold; an `LY` that does not take one whole
     run (from its `BDC` to its `EMC`, nothing nested) of its own layer; a layer record
     holding operators no `LY` takes; a joined list of more than 2^20 operators, refused
     before the run that would pass the limit is joined; in the joined list, a `Q` or
     `EX` when nothing is saved (`q` and `BX` save, `Q` and `EX` restore one save each);
     an `f`, `f*` or `DI` painted with no fill kind ("Colours, images and graphics
     state"): after a `cs` with no `scn` since, or after a `k` whose first three values
     are not all 0 or whose fourth is neither 0 nor 1, a `g` neither 0 nor 1, or an
     `scn` neither 0 nor 1 (a decimal is 0 when its `digits` are 0 and 1 when they are
     10^`places`).

A failure in 5 or 6 shows the integrity alert and no page of that part is drawn for
the session; the other parts still draw. A failure in 1 to 4 makes the pack unusable.

### Install, update and rollback (D-264 (1))

- The pack is installed whole: page mode uses it only when all thirty parts are
  installed and verified (PRD §10.7: downloaded on first use of page mode). No part is
  offered alone.
- Before the download the size is shown: the sum of `parts[].bytes` still to fetch.
  Parts are fetched in order, 01 to 30. A part is whole when its size and SHA-256
  match; whole parts are kept across an interruption, and a resumed install fetches
  only the rest. A part that fails its hash is fetched again, alone (OF-05); a part cut
  off mid-file is fetched again from its start (decided here: parts are under 2 MB).
- The Wi-Fi-only setting governs the pages pack (D-248: it is not one of the small
  packs that follow their recitation).
- Activation is atomic: the new version becomes active after its last part verifies;
  until then the version before stays active. The version before is kept as the
  rollback copy, and OF-03's storage summary counts it.
- An update reuses an installed part whose SHA-256 equals a new entry's: it is copied
  locally, checked again, and not fetched. The size shown counts only what is fetched.

### Text safety

The pages carry no text: the 1441H files hold outlines only, with no font and no text
object (D-260, S2a). The pack stores no character of the Quran text, no search form, no
word or glyph data, and derives none: no recognition, no word position, no cutting of
the drawing into words or lines. The drawing is shown whole, as KFGQPC drew it, and
never exported, shared or copied as an image (`allows_export` false); copying, sharing
and search in page mode act on the ayah through the base text pack, by address. Lines
and marks are geometry checked against `hafsData` and the base pack, never text.

### Open points

- Settled by P-1's run on all 604 pages (2026-12-15): the `ExtGState` keys are `Type`,
  `CA`, `ca`, `BM` (`/Normal`, `/Darken`), `SMask`, `AIS`, `OP`, `op`, `OPM`, `SA`, allowed as
  above; no used layer is off by default; with clips applied all painted ink lies within
  the MediaBox. The build stops if a later file differs.
- The horizontal line extents and the line grid's top and bottom were not measured by
  S2a; the 20-page highlight check (pending human check, B0.3) covers them.
- S2c measured decoding on a server CPU only; NF-02 frame times, memory and the
  UI-isolate build cost on the reference devices wait for the device harness. D-265's
  zlib fallback would be `drawing.version` 2.
- The licence `text`, `permission_ref` and `notice` of the `pages` source are the base
  pack's KFGQPC text source's, which come from the rights register's KFGQPC record "Hafs
  text, riwayat texts, fonts, page fonts" (D-268 (3)); if any is missing, P-1 stops (a pack is built only for an item whose
  rights record is complete).
- `docs/PACK_CATALOGUE.md` does not yet list kind `pages`; P-2 adds it with the
  installer.
