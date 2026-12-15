# Pack catalogue — formats 1 to 3

This file defines `catalogue.json`, the signed list of the content packs and
recitations the app can download (D-109). A pack or recitation is added, updated or
withdrawn by publishing a new catalogue, never by an app release (`NF-19`). The app
reads it in `lib/data/models/catalogue_json.dart`; the pipeline in `tools/packs/`
writes it. Written in P1-13.

Format 2 (W1d, D-221 (3)) adds word-timing packs; "Format 2" below says what changes.
Format 3 (B0.3, D-264) adds the page-mode `pages` pack; "Format 3" below says what
changes. Everything else in this file holds for all formats. Nothing in this file is Quran
text, a tafsir, a reciter or a recitation. Every value shown below is a placeholder.

## Files and address

```
catalogue.json        UTF-8 without BOM; its exact bytes are what is signed
catalogue.json.sig    detached signature over catalogue.json
```

- The app fetches `catalogue.json` from the one HTTPS address in
  `lib/config/catalogue_config.dart`, and `catalogue.json.sig` from the same address
  with `.sig` appended to its path. Until the address is set the catalogue is "not
  configured": the app offers no download.
- The test catalogue is a release asset of this repository's GitHub Releases (O-08),
  beside the test packs. Release download URLs redirect to GitHub's storage host; the
  app follows a redirect only when it keeps the scheme (`https`) and has a host, at
  most five times. Every URL inside the catalogue follows the same rule when it is
  downloaded.
- TLS 1.2 or later (`NF-15`). A response over 4 MiB is refused.

## Signature

The scheme of D-080 and D-108, the same as a pack manifest's: `catalogue.json.sig` is
the raw 64-byte Ed25519 signature (RFC 8032) of the exact bytes of `catalogue.json`,
made by the CI task that signs packs (O-03, `docs/plans/PHASE1.md` §3.1) once
`tools/packs` can verify a catalogue. The app accepts a signature made with any key
in `lib/config/signing_keys.dart`.

| Check | Release build | Debug and profile builds |
| --- | --- | --- |
| Valid | accepted | accepted |
| Invalid | refused | refused |
| Not checked: no key in the app, or no `catalogue.json.sig` (HTTP 404) | refused | accepted, for testing |

A refused catalogue changes nothing: the app keeps the last catalogue it accepted.

## Format

```json
{
  "format": "holyquran-catalogue",
  "format_version": 1,
  "date": "YYYY-MM-DD",
  "packs": [
    {
      "id": "<pack id>",
      "kind": "tafsir",
      "version": 1,
      "title": "<title as shown>",
      "manifest": {"url": "https://<host>/<path>/manifest.json", "bytes": 1, "sha256": "<hex>"},
      "signature": "https://<host>/<path>/manifest.json.sig",
      "files": [
        {"name": "tafsir.sqlite", "url": "https://<host>/<path>/tafsir.sqlite", "bytes": 1, "sha256": "<hex>"}
      ],
      "source": "<source summary for the badge>",
      "changes": "<what this version changes>",
      "role": "first-use-tafsir"
    }
  ],
  "recitations": [
    {
      "id": "<recitation id>",
      "reciter": "<reciter as shown>",
      "riwaya": "hafs",
      "style": "<style as shown>",
      "unit": "ayah",
      "qualities": [64, 128],
      "pack": "<id of its recitation pack>",
      "rights_complete": true,
      "word_timing": false
    }
  ]
}
```

Every field is required; `signature` and `role` may be `null`. Unknown fields are
refused at every level, so a field is added only with a new format version.

### Top level

- `format` is `holyquran-catalogue`. `format_version` is `1`, `2` or `3`; any other value
  makes the catalogue unsupported, and the app keeps the last one it accepted. A new
  format is published at a new address, so that apps already installed keep reading
  theirs: format 2 is Release `catalogue-2`, and `catalogue` stays at format 1. Since
  C2 the app's address is `catalogue-2`.
- `date` is the day the catalogue was published, `YYYY-MM-DD`, a calendar date.
- `packs` and `recitations` are lists; either may be empty.

### Packs

- `id` is lower-case letters, digits and `-`, beginning with a letter or digit
  (`^[a-z0-9][a-z0-9-]*$`): it becomes a directory name (D-107). Each id appears
  once: the catalogue offers one version of each pack.
- `kind` is a pack kind of `docs/CONTENT_PACKS.md`: `text`, `tafsir` or
  `recitation`; `timing` too in format 2, and `pages` in format 3. `version` is the manifest's integer, at
  least 1.
- `manifest` is where `manifest.json` is, with its size and lowercase hex SHA-256.
  The installer refuses a manifest that differs from them (P1-07); the manifest holds
  the hash of every file, so this hash pins the whole pack.
- `signature` is where `manifest.json.sig` is, or `null` when the pack has none. A
  pack without one is installed only where the signature policy of D-108 allows it.
- `files` lists the data files, at least one, with bare names (no `/`, `\` or `..`)
  that are unique, each with its URL, size (at least 1) and SHA-256. They repeat what
  the manifest says, so that the size is known before anything is fetched; the
  installer checks every file against the manifest. The size shown for a pack is the
  sum of `files[].bytes`; it is not stored a second time.
- `title`, `source` and `changes` are non-empty strings, shown as the catalogue gives
  them: the pack's name in the resource manager (`OF-02`), the summary of its sources
  for the badge, and what this version changes, shown with an update (`OF-06`). The
  badge itself is built from the installed manifest's `sources`.
- `role` is `null`, or `first-use-tafsir` on the one short tafsir fetched the first
  time the user opens a tafsir (`TF-06`). At most one pack has a role, and it is a
  `tafsir` pack.
- Every URL is absolute, with a scheme and a host, and no user or fragment. The app
  refuses a catalogue with a URL its download policy refuses (`https` only).

### Recitations

- `id` has the form of a pack id and appears once.
- `reciter` and `style` are non-empty strings, shown as given. `riwaya` has the form
  of the riwaya of an address (`QuranAddress.riwayaPattern`). `unit` is `ayah` or
  `surah`.
- `qualities` lists the bit rates in kbit/s the recitation pack offers, at least one,
  each at least 1, rising, without repeats. Each is the pack's `quality_kbps`: the
  lowest average bit rate of that quality's files (D-213).
- `pack` is the id of a `recitation` pack in `packs`; no two recitations share one.
- `rights_complete` says whether the recitation's rights record is complete
  (`docs/content/RIGHTS_REGISTER.md`). **A recitation whose record is not complete is
  never listed, never played, and its pack is not offered for download** (`AU-01`);
  it may stay in the catalogue while its record is being completed.
- `word_timing` says whether the recitation has word timing that passed measurement
  (`SY-02`).

## Format 2

Format 2 is format 1 with these changes, and no other.

```json
{
  "format": "holyquran-catalogue",
  "format_version": 2,
  "packs": [
    {"id": "<recitation id>-timing", "kind": "timing", "version": 1, "...": "as any pack",
     "files": [{"name": "timing.sqlite", "url": "...", "bytes": 1, "sha256": "<hex>"}]}
  ],
  "recitations": [
    {"id": "<recitation id>", "...": "as in format 1",
     "pack": "<id of its recitation pack>", "timing_pack": "<id of its timing pack>",
     "word_timing": true}
  ]
}
```

- `packs[].kind` may be `timing` (`docs/CONTENT_PACKS.md`, "Format version 4"). In
  format 1 it may not.
- Each recitation has a new required field `timing_pack`: the `id` of a `timing` pack
  in `packs`, or `null` when the recitation has no word timing. `word_timing` is `true`
  exactly when `timing_pack` is not `null`; any other pairing refuses the catalogue.
  In format 1 `timing_pack` does not exist and `word_timing` stands alone.
- A timing pack is named by exactly one recitation, and every `timing` pack in `packs`
  is named by one: a timing pack no recitation names, a name that is not a `timing`
  pack, and two recitations naming one pack are refused. Its manifest times the
  recitation's own pack (`recitation_pack.id` equals the recitation's `pack`).
- A timing pack is offered for download only with its recitation: it is not offered
  while the recitation's `rights_complete` is `false` (`AU-01`).
- **In the app** (W1e) a timing pack is never a row of the resource manager and is
  never asked for by the user. Once its recitation's pack is installed at the
  catalogue's version, the app installs the timing pack at the catalogue's version, over
  any connection as it installs that small pack (D-227 (2)). Each timing pack version
  is asked for once per install of its recitation pack, so a refused install is not
  retried in a loop; a failed one is retried when the recitation pack is installed
  again (D-242 (2)). A timing pack whose recitation pack is no longer installed nor
  queued is deleted, as before: a delete that fails is not tried again in that
  session, only at the next launch.
- **Install.** The installer refuses a `timing` pack whose manifest `recitation_pack.id`
  is not the `pack` of the recitation that names it in this catalogue, and refuses
  any other pack named as the pack a recitation pack is expected for. A refused
  install changes nothing.

A format 1 catalogue reads as before.

## Format 3

Format 3 is format 2 with this change, and no other (D-264).

```json
{
  "format": "holyquran-catalogue",
  "format_version": 3,
  "packs": [
    {"id": "pages-kfgqpc-1441", "kind": "pages", "version": 1, "...": "as any pack",
     "files": [
       {"name": "pages-01.sqlite", "url": "...", "bytes": 1, "sha256": "<hex>"},
       {"name": "pages-30.sqlite", "url": "...", "bytes": 1, "sha256": "<hex>"}
     ]}
  ]
}
```

- `packs[].kind` may be `pages` (`docs/CONTENT_PACKS.md`, "Format version 5"). In formats
  1 and 2 it may not. Recitations are as in format 2, `timing_pack` included.
- A `pages` pack's `files` are its thirty parts, `pages-01.sqlite` to `pages-30.sqlite`,
  in the manifest's order; the manifest's `parts` repeats their sizes and hashes.
- The `pages` entry's fields are read from its signed manifest and the Release's addresses
  (`tools/release/catalogue-3.sh`): `files` are the manifest's `parts` (name, size, hash) at the Release's asset
  addresses, `changes` is its changelog entry, `role` is null. `title` and `source` are D-272's strings
  («صفحات المصحف برواية حفص، طبعة ١٤٤١هـ» and «مجمع الملك فهد»), since a pages manifest has no title and its source
  name is English; they are written only after the manifest is checked to say `riwaya` `hafs`, `edition.id`
  `kfgqpc-madinah-1441` and exactly one `pages` source of publisher `King Fahd Glorious Quran Printing Complex`,
  version `1441H`, and any difference stops the build. Every other entry is catalogue-2's, carried over unchanged.
- A format 3 catalogue is published at its own address, `catalogue-3`, so that apps that
  read formats 1 and 2 keep their own; the app's address moves to it when the first
  `pages` pack is published (`lib/config/catalogue_config.dart`).
- **In the app** a pages pack is one resource, installed whole:
  - The size shown before the download is what is still to fetch: the sum of the parts
    whose SHA-256 and size no installed version of the pack already lists. An update
    copies such a part from the installed version, checks it again, and does not fetch
    it.
  - Parts are fetched in order, 01 to 30. A whole part (size and SHA-256) is kept across
    an interruption, so a resumed install fetches only the rest; a part that fails its
    hash is fetched again alone (`OF-05`); a part cut off is fetched again from its
    start.
  - Wi-Fi only governs it: the request carries the user's setting (D-248), as for text
    and tafsir packs, not the exemption of the recitation and timing packs.
  - Activation is atomic after the last part verifies; the version before is kept as the
    rollback copy, and the storage the resource manager reports counts it
    (`InstalledPack.keptBytes`, `OF-03`).
  - The pack is used for page mode only while the installed text pack's `id` and 114
    digests equal its manifest's `text_pack`; otherwise page mode does not offer it.

A format 1 or 2 catalogue reads as before.

## Joining with the installed packs

The catalogue offers every pack it lists except a recitation pack whose recitation is
not listed (`AU-01`). An offered pack's state in the resource manager (`OF-02`,
`TF-01`) follows from the catalogue and the installer:

| Installed version | Install job | State |
| --- | --- | --- |
| any | queued, waiting, downloading, paused, verifying or stopped for space | downloading, with a percent once the size is known |
| none | none, or failed | available |
| older than the catalogue's | none, or failed | update available, with `changes` |
| the catalogue's, or newer | none, or failed | downloaded |

A failed job is shown beside the state it leaves. A pack that is installed but not
offered, because the catalogue withdrew it or its recitation's record is not
complete, is not offered for download and can still be deleted.

## A recitation at playback

A recitation is played from its recitation pack (`docs/CONTENT_PACKS.md`,
"Recitation pack"), which must be installed. On the first use of a pack version in a
session the app verifies it in full (signature, manifest, file hash), checks that its
file count is `counts.files` and that every row is well formed, and records the
outcome with the integrity repository. A pack that fails serves nothing for the rest
of the session.

The installed pack must also be the one the catalogue describes: a `recitation` pack
of the recitation's riwaya and, when it is at the catalogue's version, of its unit and
qualities. An older version may differ until it is replaced, and serves by its own
unit and qualities. A pack that differs serves nothing, and its integrity is not
touched: the pack is sound, the catalogue disagrees with it.

The audio file of a surah or ayah at a quality is taken from the device when it is
there with the size the pack states, and otherwise streamed from `base_url` + `path`.
On the device a file is named by its hash, keeping the extension of its path:
`<application support>/recitations/<pack id>/<sha256><extension>`. A file that a new
pack version changes therefore has a new name, and one it keeps is not fetched again.
Whoever downloads a file checks its size and hash before giving it that name.

## Word timing at playback

A recitation has word timing in the app only when `timing_pack` names a timing pack
that is installed and every binding of D-221 (3) holds: the installed text pack's `id`
and all 114 `surah_sha256` digests equal the timing manifest's `text_pack`, and the
installed recitation pack's `id` and `version` equal its `recitation_pack`. If any
differs, or a pack is not installed, there is no word timing and the app highlights
by ayah only; the timing pack's integrity is not touched, because the pack may be
sound. On the first use of a timing pack version in a session the app verifies it in
full (signature, manifest, file hash), checks that its ayat and segments are
`counts.ayat` and `counts.segments` and that every row follows the order rules, and
records the outcome with the integrity repository. A pack that fails serves nothing
for the rest of the session. An ayah with no row has no word timing.

The words being spoken (`SY-02`, D-221 (4)) are those of the segment of the playing
ayah with `start_ms` ≤ the player's position in that ayah's file < `end_ms`; none
between segments, without word timing, outside an ayah's own file (a basmala, an
isti'adha, a silence) and once playback stops. A pause keeps them. Between the
player's position reports the app moves them at each segment boundary, in real time
divided by the playback speed (`SY-04`).

## Offline

The app keeps the last catalogue it accepted, both files, under
`<application support>/catalogue/`, and checks the copy again, signature and format,
each time it reads it. It serves that copy while it fetches the catalogue, and goes on
serving it when the catalogue cannot be fetched or the fetched one is refused.
