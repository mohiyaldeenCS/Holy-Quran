# Content packs — formats 1, 2 and 3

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
