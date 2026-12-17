# Release builds

`.github/workflows/release.yml` runs one script from this folder, named by the
lead (`dispatch_release`), and publishes what it makes to a GitHub Release
(D-203). Content packs and APKs live only in Releases, never in Git.

The contract for a script `tools/release/<name>.sh`:

- It is called as `bash tools/release/<name>.sh OUT` from the repository root,
  on `ubuntu-24.04` with Flutter (pinned), Java 21, Python 3 and the network.
- It writes **flat files** to `OUT`: no folders, since Release assets have
  none. Bundle many files (for example a recitation's audio) into archives.
  GitHub allows at most 2 GiB per file and 1,000 files per release.
- It lists in `OUT/to-sign.txt`, one name per line, the files to sign (each
  pack's `manifest.json` under its published name, a `catalogue.json`). The
  publish job writes `<name>.sig` beside each: the raw 64-byte Ed25519
  signature of the file's exact bytes (`docs/CONTENT_PACKS.md`, D-024).
- It never sees the signing key. The publish job adds
  `pack-signing-public-key.b64`, the base64 of the 32-byte public key, which
  the app's `manifestPublicKeys` must hold.
- Every integrity check of the pack pipeline runs inside the script; a failed
  hash or count stops it (CLAUDE.md, "Quran text").

## Pinned sources (`sources.json`, `fetch_sources.py`)

Release scripts that need an upstream source (the KFGQPC Hafs files, Tanzil's
text and metadata) take it through one tool, never through their own `curl`:

```
python3 -I tools/release/fetch_sources.py OUT
```

`OUT` must be missing or an empty folder. The tool needs only Python 3 and the
network, runs nothing it downloads, and writes only inside `OUT`.

`sources.json` pins each source: `url` (https), `size` in bytes and the SHA-256,
plus the MD5 and SHA-1 that the publisher gives where there are any. A `file`
source is one file (`file` is its name). A `zip` source lists `members`: each
has `path` (the exact name inside the zip), `out` (the name written under
`OUT/<id>/`), `size` and `sha256`. The KFGQPC zip's member names begin with
`UthmanicHafs_v2-0 ` (a space, not a folder), so `path` and `out` differ.
The KFGQPC URL is the Internet Archive capture of KFGQPC's developer page; the
Tanzil URLs are those of `tools/test_copy/README.md`, with no `rub` parameter.

`quran-align` (W1c, D-222) is the zip of release 2016-11-24 of cpfair/quran-align (5,807,871 bytes, the
SHA-1 and SHA-256 of D-222) with two members, `Minshawy_Murattal_128kbps.json` and
`Abdul_Basit_Mujawwad_128kbps.json`, pinned by size and SHA-256 (bare names inside the zip). The text-pack and
recitation scripts do not use it, but `text-pack.sh` fetches every pin, so it fetches this zip too.

`kfgqpc-pages-1441` (B0.3, D-260) is KFGQPC's `1441-mushaf-hafs-ai.zip` (443,825,492 bytes,
the SHA-256 of D-260) of kind `archive`: kept whole as `file`, never extracted, its 604 members
(`path`, `size`, `sha256`; no `out`) checked in place, in order, with nothing else in the zip but
its folder. The member hashes were computed from a download matched to D-260 on 2026-12-15. An
archive is fetched only when named: `fetch_sources.py OUT --only kfgqpc-hafs --only
kfgqpc-pages-1441` fetches exactly those two; without `--only` every source but the archives.

The tool refuses, naming the pin that failed and exiting non-zero:
a size or hash (download or member) that differs; a redirect to plain http; a
zip that cannot be read; anywhere in the zip an absolute path, a `..`, empty or
`.` component, a backslash, a symbolic link, an encrypted member or a duplicate
name; a pinned member that is missing or whose size, in the zip or when read,
differs. Members that are not pinned (the zip holds eight others: csv, html,
xml, docx, pdf and so on) are listed and never extracted.

Downloads go to `OUT/.staging`. Only when every source has matched are the
folders moved to `OUT/<id>/` and `OUT/SOURCES-VERIFIED.json` written. On any
failure `OUT` is emptied again, so a folder without that marker is not a result.
The files are the originals: nothing is converted. Never commit them.

Changing a pin is a decision about a source (`docs/SOURCES.md`): the new value
comes from the publisher or from a verified download, and is recorded.

Tests use synthetic zips and files only, with no network:

```
python3 -m unittest discover -s tools/release/tests -t tools/release
```

## `text-pack.sh`: the KFGQPC Hafs base text pack (R1b, D-206)

```
bash tools/release/text-pack.sh OUT
```

Builds the pack `hafs-kfgqpc` version 2 (format 3; version 1 stays as published,
D-216) from the pinned sources, for signing. `OUT` must be missing or empty and
outside the repository. The lead runs it with `dispatch_release`: script
`text-pack.sh`, tag `text-hafs-kfgqpc-2` (never dispatch `text-hafs-kfgqpc-1`
again: it is published), pre-release. It stops, naming the reason and exiting
non-zero, at the first
failure, and then empties `OUT`; the work folder (`mktemp -d` under `$TMPDIR`,
never inside the repository) is always removed.

Steps:

1. The unit tests of `tools/release` and of `tools/packs` (CI does not run the
   former); any failure stops.
2. `fetch_sources.py` into `<work>/src`: every pin (zip MD5 and SHA-1, sizes,
   SHA-256 of each member) must match. No other network use.
3. `text_pack.py describe` writes `<work>/build.json` from `sources.json` and
   constants of `text_pack.py` (versions the files state about themselves, licence
   wording, edition): every file hash in it is a pin's. `base_marks.json` is copied
   beside it as `marks.json`. Then `pack.py build` (with
   `known_differences.json`) and `pack.py verify` (with the table and
   `base_marks.json`). The comparison with Tanzil is a report, not a stop (D-203 (5)).
4. `flutter test test/integrity --dart-define=HOLYQURAN_PACK_DIR=<work>/packs/hafs-kfgqpc/1`
   on the unsigned pack. It runs **without** `HOLYQURAN_REQUIRE_SIGNATURE`: the
   signature is made after the script, by the publish job. The signed check
   (`--dart-define=HOLYQURAN_REQUIRE_SIGNATURE=true`) is done by the APK script (R2)
   on the downloaded signed pack before bundling, and nowhere else.
5. `text_pack.py collect` writes into `OUT` exactly:

   | File | What |
   | --- | --- |
   | `hafs-kfgqpc-2-manifest.json` | The pack's `manifest.json`, unsigned |
   | `hafs-kfgqpc-2-text.sqlite` | Its `text.sqlite` |
   | `hafs-kfgqpc-2-comparison.json` | The comparison report; the manifest binds its SHA-256 |
   | `SHA256SUMS` | `sha256sum`-style lines for those three |
   | `to-sign.txt` | The manifest and the comparison report: the publish job signs these two |

6. `text_pack.py check-out` refuses anything else in `OUT`, and in particular any
   `.ttf` or `.zip` and `font.ttf`: KFGQPC's licence forbids a loose copy of its
   font (D-206 (2)), so the APK script takes it from the zip later.

`TEXT_PACK_DRY_RUN=<folder>` runs steps 3, 5 and 6 on synthetic sources (no unit
tests, no network, no integrity suite) for the script's own test.
`tests/dry_run_support.py sources <folder>` writes such a folder; `pack` runs
`pack.py` with the `hafs` profile shaped like the synthetic source.

Tests: `tests/test_text_pack.py` (build description, `SHA256SUMS`, the `OUT`
allow-list including a `.ttf`, a zip, a link and a changed file) and
`tests/test_text_pack_script.py` (the whole script on the synthetic sources: exactly
the five files, same bytes twice, the work folder gone, a source that fails stops it
and leaves `OUT` empty).

## `apk.sh`: the first APK with the signed base pack (R2, D-206)

```
bash tools/release/apk.sh OUT
```

Builds the pre-release APK with the pack named by the pin bundled (`hafs-kfgqpc`
2). `OUT` must be missing or empty and outside
the repository. The lead runs it with `dispatch_release`: script `apk.sh`, tag
`apk-<apk_version>`, pre-release (the tag follows `apk_version` from the pin; today `apk-0.8.0`). It writes into
`OUT` exactly `holyquran-<version>.apk`, `holyquran-<version>.apk.sha256` and
`holyquran-<version>.size.json` (the size check, below; no
`to-sign.txt`: nothing in it is signed by the publish job). The pack, its font
and the KFGQPC zip are never written to `OUT`; the script refuses them.

**The APK is signed with the debug key.** `android/app/build.gradle.kts` has no
release signing config, so `flutter build apk --release` uses the debug key. That
is acceptable for this pre-release, installed on the owner's phone; store signing
keys are the owner's (O-11) and are not added here. This signature is Android's
and has nothing to do with the pack key. The build passes `--build-name` and
`--build-number` from `apk_version` and `apk_build_number` in the pin (today
`0.8.0` and `11`, as read from `base_pack.json`) so the APK's version matches its file name.

### The K1 dependency

K1 is done (D-212). The script relies on two things it provided:

1. `tools/release/base_pack.json`, the pin: `tag` (`text-hafs-kfgqpc-2`), `id`,
   `version`, `manifest_sha256`, and `apk_version` (a name such as `0.1.0`) and
   `apk_build_number` (an integer of 1 or more; either one wrong stops the script).
   `manifest_sha256` is the SHA-256 of the signed manifest published in that
   Release. A placeholder in its place stops the script at once with
   "K1 not done".
2. The Release's public key (`pack-signing-public-key.b64`) in `manifestPublicKeys`
   of `lib/config/signing_keys.dart`. Without it step 7 (the integrity suite with the
   signature required) fails, which is correct.

### Steps

1. The unit tests of `tools/release`; any failure stops.
2. `apk_pack.py pin` reads the pin file and refuses a placeholder or malformed hash.
3. `apk_pack.py download` fetches the pack's assets and their `.sig`, `SHA256SUMS`
   and the key from `https://github.com/mohiyaldeenCS/Holy-Quran/releases/download/<tag>/<name>`
   (public addresses, no token). `apk_pack.py verify` then checks: the manifest's
   SHA-256 against the pin; format 3 text pack for the pinned id and version; the text
   sqlite against `files[0]` of the manifest; `SHA256SUMS` against the three files it
   lists; the comparison report against the hash the manifest binds; both signatures
   are 64 bytes and verify (with `openssl`) under the Release's key. That last check
   only shows the Release is consistent: the trust anchor is the app's embedded key,
   checked in step 7.
4. `fetch_sources.py` re-fetches only the KFGQPC zip (`--sources` with a file holding
   just that pin, so a change at Tanzil cannot stop the build); the font member's SHA-256 is checked
   against the manifest's `font.sha256` (D-206 (2): the font is never committed or a
   loose Release asset).
5. `apk_pack.py assemble` builds a pack folder in the work folder with exactly the
   four files the app reads: `manifest.json`, `manifest.json.sig`, `text.sqlite`,
   `font.ttf`.
6. The folder is copied to `assets/packs/hafs-kfgqpc/1/` and one line,
   `- assets/packs/hafs-kfgqpc/1/`, is added to `flutter: assets:` of `pubspec.yaml`
   (`apk_pack.py pubspec-add`). It refuses unless that is exactly one insertion: the
   line already present, no `flutter:` or `assets:` (or more than one), or no entries
   in the list. `assets/packs/` is ignored by Git. Both changes are in the runner's
   checkout only: a trap puts `pubspec.yaml` back byte for byte and removes the folder
   on success and on failure, and the script checks that nothing it touched is staged.
7. `flutter test test/integrity --dart-define=HOLYQURAN_PACK_DIR=<abs pack folder>
   --dart-define=HOLYQURAN_REQUIRE_SIGNATURE=true`.
8. `flutter build apk --release --dart-define=HOLYQURAN_BASE_PACK=hafs-kfgqpc/1`.
9. `apk_pack.py check-apk`: the APK holds the four pack files, byte for byte, and no
   other pack asset. Then the checkout is restored.
10. The size check (NF-06, below): `apk_size.py fetch-catalogue`, then `apk_size.py measure`.
11. `apk_pack.py collect` writes the three files into `OUT`; `check-out` refuses
    anything else, any `.ttf`, `.zip`, `.sqlite` or `manifest.json`.

The script stops at the first failure with its reason and empties `OUT`; the work
folder (`mktemp -d`, never inside the repository) is always removed.

`APK_DRY_RUN=<folder>` runs steps 2, 3 (from `release/`), 4 (from `src/`), 5, 6, 9,
10 (from `catalogue.json` and `size_targets.json`, signature not checked) and 11 on
synthetic files, skipping the unit tests, the network, the integrity suite
and the build. The folder holds `base_pack.json`, `release/`, `src/`,
`app/pubspec.yaml`, `app.apk`, `catalogue.json` and `size_targets.json`; the dry run edits `app/`, never the repository's
`pubspec.yaml` or `assets/`. `tests/apk_support.py` makes such a folder with a
throwaway Ed25519 key (`openssl`).

### The size check (NF-06)

NF-06 gives 60 MB for «حجم تنزيل التطبيق الأساسي» as a **target**, to be fixed after the
Phase 0 measurement (D-247). `size_targets.json` holds it twice, one for each figure kind,
both `60000000` (decimal megabytes). The check never stops a release for size: a figure over
its target is printed as a `WARNING:` line (naming `NF-06`) and recorded as
`over_target: true`; a test APK still publishes. What stops it is an APK that cannot be
measured (not a zip). A catalogue that is missing, unreachable, badly signed, unreadable or
lacking a field does not stop it: a `WARNING:` names the cause, and the size file holds the APK
and per-ABI figures with `base_download: null` and a short `base_download_error`; base-download
figures are never taken from an unverified catalogue.
The file is reviewed like code; there is no environment override.

- **The APK's size** is the byte size of the built (universal) file.
- **The base download** is what a new user fetches before first reading: the APK, plus the
  packs the app installs by itself before the user chooses anything (D-227): the *default
  recitation*, which is the first recitation of the catalogue (`catalogue-2`) whose
  `rights_complete` is true, its signed recitation pack, and its timing pack when it has
  one (D-242 (2)). A pack counts as its manifest's bytes plus its data files' bytes as the
  catalogue states them; the 64-byte signature is left out. The first-use tafsir
  (`role: first-use-tafsir`, TF-06) is fetched only when the user opens a tafsir, after first
  reading: it is reported in the file beside the base download and not added to it.
- **Per ABI (an estimate).** The universal APK holds every ABI's native libraries; a store
  delivers one. For `arm64-v8a` and `armeabi-v7a` the script sums the compressed sizes of
  all entries except the other ABIs' `lib/<abi>/` ones, plus the zip overhead (local header,
  central record, end record). It is not a built split APK, and the JSON says so. The base
  download per ABI is that figure plus the same packs.
- **The catalogue** is downloaded from the Release `catalogue-2` with `catalogue.json.sig`
  and the Release's key; the key must be one in `lib/config/signing_keys.dart` and the
  signature must verify.
- **`holyquran-<version>.size.json`** is published with the APK:

```
{"format": "holyquran-apk-size", "format_version": 2, "apk_version": "0.3.0",
 "catalogue_date": "YYYY-MM-DD",
 "apk": FIGURE, "base_download": FIGURE,
 "per_abi_estimate": {"note": "estimate: ...",
   "abis": {"arm64-v8a": {"apk": FIGURE, "base_download": FIGURE}, "armeabi-v7a": {...}}},
 "components": [{"role": "apk" | "recitation-pack" | "timing-pack", "id", "kind", "version", "bytes"}],
 "first_use_tafsir": {same shape} | null}
FIGURE = {"bytes": N, "target_bytes": N, "over_target": true | false}
```

  Keys are sorted, so the same inputs give the same bytes. It is not signed (the APK's own
  checksum is not either); it is a report, not a trust anchor.

Code: `apk_size.py`; tests: `tests/test_apk_size.py` (synthetic catalogues, targets, the per-ABI estimate on synthetic zips, the signed
fetch from a local server) and the size cases of `tests/test_apk_script.py`.

Tests (no network beyond a local HTTP server): `tests/test_apk_pack.py` (the pin, the
pubspec helper, the Release checks, the download, the assembled pack, the APK and the
`OUT` allow-list) and `tests/test_apk_script.py` (the whole script on the synthetic
folder: exactly the three files, same bytes twice, `pubspec.yaml` and the pack folder
back as before, each refusal leaves `OUT` empty).

## Recitation packs and the catalogue (A2, AU-13, D-167, D-203 (9), D-211, D-213)

A recitation pack indexes the files of one everyayah.com folder by size and SHA-256; the
audio stays at `https://everyayah.com/data/<folder>/` and is never published by us. Each
pack is built by one script, published as its own Release, and signed by the publish job.
`tools/release/recitations.json` is the committed description of the four recitations: for
each `id` (also the pack id), `pack`, `version`, the everyayah.com `folder`, `quality_kbps`,
`riwaya`, `reciter`, `style`, `credit` (copied from the rights register, whose four rows a
test compares), `rights_complete: true` (D-203 (9)), `word_timing: false` (until W1) and `irregular_files`
(D-220): the exact list of the folder's irregular MP3 files, each `{"file": "040078.mp3",
"shape": "lead_in", "bytes": 183}`, with `shape` one of `lead_in`, `inner_tag` or
`truncated_tail` and `bytes` the reader's `lead_in_bytes`, `inner_tag_offset` or
`truncated_tail_bytes`, in file-name order; `[]` for none. The lists were measured by reading
every file of each folder (Abdul Basit murattal 14 lead-ins, Abdul Basit mujawwad 4 inner
tags, Minshawy mujawwad one truncated tail, Minshawy murattal none). `recitation_release.py` reads it strictly and refuses a recitation whose `rights_complete`
is not true.

| Script | Folder | `quality_kbps` | Pack | Tag |
| --- | --- | --- | --- | --- |
| `recitation-minshawy-murattal.sh` | `Minshawy_Murattal_128kbps` | 128 | `minshawy-murattal` 1 | `recitation-minshawy-murattal-1` |
| `recitation-abdulbasit-murattal.sh` | `Abdul_Basit_Murattal_64kbps` | 64 | `abdulbasit-murattal` 1 | `recitation-abdulbasit-murattal-1` |
| `recitation-abdulbasit-mujawwad.sh` | `Abdul_Basit_Mujawwad_128kbps` | 128 | `abdulbasit-mujawwad` 1 | `recitation-abdulbasit-mujawwad-1` |
| `recitation-minshawy-mujawwad.sh` | `Minshawy_Mujawwad_192kbps` | 128 (D-213) | `minshawy-mujawwad` 1 | `recitation-minshawy-mujawwad-1` |

The Minshawi mujawwad folder is named 192 but ships as one pack whose quality is its lowest
measured file rate, 128 (D-213); `pack.py recitation` re-measures every file and refuses a
declared number that is not that minimum, so a wrong value in `recitations.json` or in the
script stops the build (the quality is never adjusted).

### `recitation.sh FOLDER QUALITY_KBPS OUT` (the four scripts are one line over it)

```
bash tools/release/recitation-<name>.sh OUT        # or: bash tools/release/recitation.sh FOLDER QUALITY OUT
```

`OUT` must be missing or empty and outside the repository. It ends up holding exactly:

| File | What |
| --- | --- |
| `<id>-1-manifest.json` | The pack's `manifest.json`, unsigned |
| `<id>-1-recitation.sqlite` | Its index (6,236 rows, well under 1 MB) |
| `SHA256SUMS` | `sha256sum`-style lines for those two |
| `to-sign.txt` | The manifest: the publish job writes `<id>-1-manifest.json.sig` |

Steps (a failure stops at once, names its reason, exits non-zero and empties `OUT`; the work
folder, `mktemp -d` under `$TMPDIR` outside the repository, is always removed):

1. The unit tests of `tools/release` and `tools/packs`.
2. `recitation_release.py lookup` finds the folder in `recitations.json` and refuses a quality
   that is not its own; `describe` writes the `pack.py recitation` description. Only the date
   and the folder (only in `base_url`; the shown source is `everyayah.com`, `https://everyayah.com/`,
   `fetched <date>`) are not the register's words. The source is registry row 7; its grade is `A`
   (a named reciter's own recording, published with his heirs' permission, D-215), `licence.text` is
   the register's credit line, `permission_ref` names the paper of 2026-10-30, and
   `allows_export` is `false` because the paper says nothing about export.
3. `recitation_release.py download` fetches all 6,236 `SSSAAA.mp3` (names from
   `testing/reference/kfgqpc-hafs-counts.json`) into `<work>/audio`: six at a time, each file
   to `.part` and renamed when whole, six attempts (a 429 or 503 waits its `Retry-After`, at most 120 s, else 5, 15, 45, 90 s), https only (a redirect
   to http is refused; plain http is accepted only for 127.0.0.1, which the tests use). A file
   is refused, with the download stopped and the folder emptied, when the server answers 404,
   sends a `text/*`, html or json type, sends an empty body, sends a body that does not begin
   like MP3 (`ID3` or a frame sync), or ends short of its `Content-Length` after every attempt.
   It stops when under 256 MiB of disk would remain, and before the first request when less than
   5 GiB is free. `pack.py recitation` then reads every frame of every file.
4. `pack.py recitation`, then `recitation_release.py check-irregular`, then `pack.py verify`
   (with the P5 counts). The gate parses the irregular-file lines the pack build printed and
   compares them, file by file, with the folder's `irregular_files`; a file irregular in the
   folder and not listed, a listed file that is regular, a different shape or a different byte
   count stops the build, naming each file, before step 6 writes anything to `OUT`. A line it does
   not know also stops it.
5. The audio folder is deleted at once, before the output is written.
6. `recitation_release.py collect` writes the four files; `check-out` refuses anything else,
   in particular any `.mp3`.

**Disk and time.** `pack.py` needs the whole folder on disk, so nothing is deleted while it
downloads: the folder is the need. Minshawi mujawwad is 4,910,148,380 bytes (D-213), so the
script wants 5 GiB free; ubuntu-24.04 runners have roughly 14 GB free. The other three folders
are smaller (estimate from their bit rates, not measured: well under 4.9 GB each). A real run of
20 files of `Abdul_Basit_Murattal_64kbps` took about 2 s at six in parallel; the full run is an
estimate of ten to twenty-five minutes per folder, and the frame walk adds seconds.

`RECITATION_DRY_BASE=<url>` and `RECITATION_DRY_COUNTS=<file>` (both) replace the download
address and the counts file, and skip the unit tests, for the script's own test.
`RECITATION_DRY_IRREGULAR=<file>` then stands in for the committed `irregular_files` list (a JSON
list of the same items; none when unset), since the synthetic folder is not the real one.

### `catalogue.sh OUT`

```
bash tools/release/catalogue.sh OUT
```

Run after the four Releases exist. `OUT` ends up holding exactly `catalogue.json` and
`to-sign.txt` (naming it; the publish job writes `catalogue.json.sig`). Steps:

1. The unit tests of `tools/release` and `tools/packs`.
2. `catalogue_release.py fetch` downloads, for each recitation, from
   `https://github.com/mohiyaldeenCS/Holy-Quran/releases/download/recitation-<id>-<version>/`
   (public addresses, no token) the manifest, its `.sig`, the index, `SHA256SUMS` and
   `pack-signing-public-key.b64`. The Release's key must be one of the keys of
   `manifestPublicKeys` in `lib/config/signing_keys.dart` (read from the file), the signature
   must be 64 bytes and verify with `openssl` under that key, `SHA256SUMS` must match the two
   files, and the index's reciter, style, unit, address and quality must be `recitations.json`'s.
3. `pack.py verify` on each downloaded pack (manifest, signature file and index).
4. `catalogue_release.py describe` and `pack.py catalogue`: the pack titles are the register's
   credit lines, the source summary is `everyayah.com`, and every URL is the public Release
   address of its asset; the date is the day of the run.
5. `pack.py verify-catalogue --packs` compares the result with the downloaded packs.
6. `catalogue.json` and `to-sign.txt` go to `OUT`.

`CATALOGUE_DRY_RUN_BASE`, `CATALOGUE_DRY_KEYS` and `CATALOGUE_DRY_COUNTS` (all three) point the
downloads at a local server, the key check at a file of throwaway keys and the verifier at
synthetic counts, and skip the unit tests. A catalogue lists the recitations only: the base
text pack is bundled in the APK (D-206) and is not in it.

### `dispatch_release` order (A4)

Each is one `dispatch_release` run of `release.yml` with the script and tag below, as a
pre-release. A tag that has been published is never dispatched again (`release.yml` overwrites
assets; D-210 (4)).

| Run | Script | Tag |
| --- | --- | --- |
| 3 | `recitation-minshawy-murattal.sh` | `recitation-minshawy-murattal-1` |
| 4 | `recitation-abdulbasit-murattal.sh` | `recitation-abdulbasit-murattal-1` |
| 5 | `recitation-abdulbasit-mujawwad.sh` | `recitation-abdulbasit-mujawwad-1` |
| 6 | `recitation-minshawy-mujawwad.sh` (last, D-213) | `recitation-minshawy-mujawwad-1` |
| 7 | `catalogue.sh` | `catalogue` |

Run 7 needs all four Releases, so it comes after run 6. Its tag `catalogue` is the one Release
whose assets are replaced on purpose when a pack is added or withdrawn: its `catalogue.json`
and `catalogue.json.sig` are what `catalogueAddress` will point to (C1).

### Tests

`tests/test_recitation_release.py` (the committed description against the rights register, its
refusals, the pack description, the download against a local server: a missing file, an error
page by type and by bytes, an empty file, a body that is not MP3, an interrupted download
retried, a download always cut, the disk and address guards, the `OUT` allow-list),
`tests/test_recitation_script.py` (the shared script and each of the four, on a synthetic
folder at its own bit rate: exactly the four files, same bytes twice, no audio in `OUT`, the
work folder gone, each refusal leaves `OUT` empty), `tests/test_catalogue_script.py` (four
synthetic signed Releases under throwaway keys: the catalogue's content and URLs, a signature
that does not verify, one by another key, a manifest changed after signing, a key the app does
not hold, a missing Release, a changed index) with `tests/recitation_dry_support.py` and
`tests/local_server.py`. All synthetic: tiny files of valid MPEG frames with zero audio and a
three-surah edition; no real audio, no Quran text.

## Word timing and catalogue format 2 (W1c, SY-02, D-221, D-222)

Word timing is one pack per recitation, kind `timing`, format 4 (`docs/CONTENT_PACKS.md`), built from
quran-align release 2016-11-24 for the two recitations of D-182 that passed the drift measurement.
Release `timing-<recitation id>-<version>`; catalogue format 2 is Release `catalogue-2`; the Release `catalogue`
(format 1) is not touched, so installed APKs keep reading it.

`tools/release/timings.json` is the committed description: for each of the two folders, `folder`,
`member` (`<folder>.json`, a pinned member of `sources.json`'s `quran-align`), `version` (the timing pack's),
`recitation_pack` `{id, version}` (read against `recitations.json`, which must agree) and `dropped`: the ayat
left without word timing, each `{"address": "hafs:S:A", "kind": ...}`, exactly the lists of D-222. A change of
a list is a new decision. Any folder not in the file is refused before anything is created or downloaded.

| Script | Folder | Pack | Tag |
| --- | --- | --- | --- |
| `timing-minshawy-murattal.sh` | `Minshawy_Murattal_128kbps` | `minshawy-murattal-timing` 1 | `timing-minshawy-murattal-1` |
| `timing-abdulbasit-mujawwad.sh` | `Abdul_Basit_Mujawwad_128kbps` | `abdulbasit-mujawwad-timing` 1 | `timing-abdulbasit-mujawwad-1` |

### `timing.sh FOLDER OUT` (the two scripts are one line over it)

```
bash tools/release/timing-<name>.sh OUT        # or: bash tools/release/timing.sh FOLDER OUT
```

`OUT` must be missing or empty and outside the repository; on any failure it is emptied and the work folder
removed. Steps:

1. The unit tests of `tools/release` and `tools/packs`.
2. `fetch_sources.py` into the work folder: every pin (Tanzil, KFGQPC, the quran-align zip and its members).
3. `timing_release.py check-source`: the folder's member is checked again against `sources.json`, by size and
   SHA-256, whatever fetched it.
4. `timing_release.py fetch`: the base text pack of `base_pack.json` (`apk_pack.py`'s checks: manifest pin,
   hashes, both signatures; its font from the verified KFGQPC source, assembled as for the APK) and the
   recitation pack of `recitations.json` (`catalogue_release.py`'s checks); each Release's public key must be
   one in `lib/config/signing_keys.dart`.
5. `timing_release.py describe` writes the description and the dropped list (`{"<folder>": [...]}`), taken from
   `timings.json` and nothing else.
6. `pack.py timing`, which stops on any problem that is not in the dropped list, and on any listed ayah in
   which it finds no such problem (D-221 (2)); nothing is clamped or guessed.
7. `pack.py verify --text-pack --recitation-pack`.
8. `timing_release.py collect` and `check-out`: `OUT` holds exactly

| File | What |
| --- | --- |
| `<pack>-<v>-manifest.json` | The pack's `manifest.json`, unsigned |
| `<pack>-<v>-timing.sqlite` | Its `timing.sqlite` |
| `<pack>-<v>-timing-report.json` | The report `holyquran-timing-report` (hashes, counts, joins, dropped ayat; ASCII, no text) |
| `SHA256SUMS` | For those three |
| `to-sign.txt` | The manifest and the report |

Signing is the publish job's (`pack.py sign` needs the key, which a script never sees): it writes
`<name>.sig` beside both files named in `to-sign.txt`. Dispatch with script `timing-<name>.sh` and tag
`timing-<recitation id>-1`, after Releases `text-hafs-kfgqpc-2` and `recitation-<id>-1` exist.

`TIMING_DRY_RUN=<folder>` and `TIMING_DRY_BASE=<url>` (both) run steps 3 to 8 on synthetic inputs served from a local
server, skipping the unit tests and the network; the folder holds `sources.json`, `timings.json`,
`recitations.json`, `base_pack.json`, `known_differences.json`, `word_boundaries.json`, `signing_keys.dart` and
`src/`. `tests/timing_dry_support.py dry <folder>` writes one (the base text pack is `text-pack.sh`'s own dry run).

### `catalogue-2.sh OUT`: catalogue format 2

```
bash tools/release/catalogue-2.sh OUT
```

Called with tag `catalogue-2`, after the four recitation Releases and the two timing Releases, and, while
`tafsirs.json`'s `in_catalogue` is true, the six tafsir Releases (below); a missing one stops it. While `in_catalogue`
is false (today, until the six are published) no tafsir Release is fetched and none is listed, so `catalogue-2` can be
built for the timing packs without waiting for B0.7; setting it to true is a one-value change and a new run. `OUT` holds exactly
`catalogue.json` and `to-sign.txt`. It fetches and checks the four recitation Releases as `catalogue.sh` does,
each timing Release (both signatures against the app's keys, `SHA256SUMS`, and the manifest: id, version, kind
`timing`, format 4, exactly `timing.sqlite`, whose size and hash it records) and each tafsir Release (`fetch-tafsirs`:
the Release's key one the app holds, the manifest's 64-byte signature under it, `SHA256SUMS`, and the manifest: id,
version, kind `tafsir`, format 2, exactly `tafsir.sqlite` with its size and hash). `pack.py verify` runs on every
recitation pack and on every tafsir pack (with the P5 counts and the tafsir font). `catalogue2_release.py describe`
writes the description of the recitation and tafsir packs; `pack.py catalogue` and `verify-catalogue` build and check
it under format 1's rules, then `catalogue2_release.py build` makes format 2 from it:

- `packs[].kind` may be `timing` (`title` is the recitation's register credit, `source` is `quran-align`, `role` null);
- each `recitations[]` has `timing_pack` (the id of a timing pack in `packs`, or null) after `pack`, and `word_timing` is
  true exactly when it is not null (`recitations.json`'s own `word_timing` is not read);
- a timing pack whose manifest's `recitation_pack` is not that recitation's pack id and version is refused;
- each tafsir pack is `kind` `tafsir`. Its `title` is the title its `tafsir.sqlite` stores for the book (a tafsir
  manifest has no title field; the signed manifest binds that file by its SHA-256), its `source` the `name` of the
  manifest's one `tafsir` source, its `changes` the changelog entry of its version: nothing is written by hand;
- `role` is `first-use-tafsir` on the pack `tafsirs.json`'s `first_use_tafsir` names, and null everywhere else.
  It is null today (no pack has the role) and waits for an expert decision (D-225 (5), TF-06); setting it is a
  one-value change of `tafsirs.json` and a new `catalogue-2` run. It is refused while `in_catalogue` is false.

`catalogue2_release.py verify` checks these rules again on the file written (a role only on a tafsir pack, at most
one), and each timing pack's listed manifest and files against the downloaded ones. The full verification of a timing pack against its text and recitation packs
was done by `timing.sh` before it was published; the app checks the digests at install (D-221 (3)).
`CATALOGUE_DRY_RUN_BASE`, `CATALOGUE_DRY_KEYS` and `CATALOGUE_DRY_COUNTS` give the same dry run as `catalogue.sh`;
With them, `CATALOGUE_DRY_TAFSIRS=<file>` may stand in for `tafsirs.json` (refused outside the dry run).
`tests/catalogue2_dry_support.py releases <dest> <keys>` writes the synthetic Releases, the six tafsir ones through
`tests/tafsir_dry_support.py`. The Release `catalogue` (format 1, `catalogue.sh`) still lists the recitations only:
`docs/PACK_CATALOGUE.md` allows a tafsir pack in format 1 but does not require one, and installed apps read it.

### Tests

`tests/test_timing_release.py` (the committed `timings.json` and the D-222 lists and pins written out in the test,
each refusal of the reader, the member check by size, hash, missing file, link and unpinned member, the description,
the `OUT` allow-list), `tests/test_timing_script.py` (the whole script on synthetic packs: exactly the five files,
same bytes twice, an unlisted folder, a member of another size or hash, a dropped list that lacks an ayah, lists one
that is not found or has another kind, a base pack that is not the pinned one, a key the app does not hold, a missing
Release), `tests/test_catalogue2_script.py` (synthetic signed Releases: format 2's content, `word_timing` and
`timing_pack`, a timing pack bound to another recitation pack or version, a manifest of another id, kind or format, a
database that is not the manifest's, a bad signature, an unknown key, a missing Release; and the format-2 rules on a
hand-made catalogue). All synthetic: no real timing, no audio, no Quran text.

### `catalogue-3.sh OUT`: catalogue format 3 (B0.3, D-264, D-269)

```
bash tools/release/catalogue-3.sh OUT
```

Called with tag `catalogue-3`, after the Release `catalogue-2` and the Release `pages-kfgqpc-1441-1`
(`pages-pack.sh`, signed and published) exist. `OUT` holds exactly `catalogue.json` and `to-sign.txt`; the publish
job writes `catalogue.json.sig`. The Releases `catalogue` and `catalogue-2` are not touched, so installed apps keep
their catalogue until `lib/config/catalogue_config.dart` moves to `catalogue-3`. Steps (`catalogue3_release.py`):

1. The unit tests of `tools/release` and `tools/packs` (skipped in the dry run).
2. `fetch`: `catalogue-2`'s own `catalogue.json`, `.sig` and `pack-signing-public-key.b64`. The key must be one in
   `lib/config/signing_keys.dart` and the 64-byte signature must verify under it. Then the pages Release: the manifest,
   the report, their signatures (both verified under a key the app holds), `SHA256SUMS` (the manifest, the thirty
   parts and the report), and the manifest itself: id, version 1, kind `pages`, format 5, no `files`, exactly the
   thirty `parts` `pages-01.sqlite` to `pages-30.sqlite` in order, covering pages 1 to 604 without a gap, each with a
   size and a hash, one changelog entry of the version, and the facts D-272 names: `riwaya` `hafs`, `edition.id`
   `kfgqpc-madinah-1441`, exactly one `pages` source whose `publisher` is `King Fahd Glorious Quran Printing Complex`
   and `version` `1441H`; any difference stops the build with a message naming D-272. Each downloaded part's size
   and SHA-256 must equal the manifest's. The parts are not copied to `OUT`.
3. `build`: format 3 is catalogue-2 as published, parsed and written again with the same serialisation, plus the
   pages entry; packs stay in order of `id`, and `recitations` are carried over exactly. It is refused if catalogue-2
   does not hold format 2's rules (`catalogue2_release.py verify`) or already lists a pages pack. `date` is the day of
   the run (`CATALOGUE_DATE` in the dry run).
4. `verify`: format 2's rules on everything but the pages pack, exactly one `pages` pack, and that pack against the
   downloaded manifest: its `manifest` size and hash, its `signature` address, its `files` equal to the manifest's `parts`
   in its order (name, size, hash), the rest as below.
5. `collect` and `check-out` of `catalogue_release.py`.

The pages entry, every field from the signed manifest or the Release's addresses, except `source` and `title`, which are
D-272's two strings, written only after the manifest check above:

| Field | From |
| --- | --- |
| `id`, `version` | the manifest's: `pages-kfgqpc-1441`, 1 |
| `kind` | `pages` (the manifest's kind, checked) |
| `manifest.url`, `signature` | `https://github.com/<repository>/releases/download/pages-kfgqpc-1441-1/pages-kfgqpc-1441-1-manifest.json` and that with `.sig` |
| `manifest.bytes`, `manifest.sha256` | the size and SHA-256 of the manifest's exact bytes as downloaded |
| `files[]` | one per manifest `parts` entry, in order: `name` = `file`, `bytes` and `sha256` as the manifest, `url` = the Release asset `pages-kfgqpc-1441-1-<file>` |
| `source` | `PAGES_SOURCE` in `catalogue3_release.py`: «مجمع الملك فهد» (D-272; the manifest's source name is English) |
| `title` | `PAGES_TITLE`: «صفحات المصحف برواية حفص، طبعة ١٤٤١هـ» (D-272; a pages manifest has no title and its parts store none) |
| `changes` | the changelog entry of the manifest's version |
| `role` | `null` |

`catalogue.json` of a later catalogue-2 (a new tafsir, a changed role) is not picked up by an old catalogue-3: run
`catalogue-3.sh` again. The pack's full verification (counts, drawings, binding to the text) was `pages-pack.sh`'s before it was
published; the app checks every part's hash at install and the text binding before it offers page mode.

`CATALOGUE_DRY_RUN_BASE` and `CATALOGUE_DRY_KEYS` (both) point the downloads at a local server and the key check at a
file of throwaway keys, for the script's own test. `tests/catalogue3_dry_support.py releases <dest> <keys>` writes the
two synthetic Releases (a signed format 2 catalogue with a recitation, a timing pack and tafsir packs; a signed format 5
manifest over thirty placeholder parts).

Tests: `tests/test_catalogue3_release.py` (the manifest rules, the entry's fields, build and verify in process:
catalogue-2 carried over, the result read under the format-3 rules by `tests/format3_parser.py`, a mirror of
`lib/data/models/catalogue_json.dart`, a manifest hash, size, part list, order or address that disagrees refused) and
`tests/test_catalogue3_script.py` (the whole script on the synthetic Releases: exactly the two files, same bytes
twice, catalogue-2's entries unchanged, the pages entry's fields, a bad or foreign signature on catalogue-2, the
manifest or the report, a missing Release or part, a part that `SHA256SUMS` or the manifest does not match, a signed
manifest with another part list or hash, the work folder removed and `OUT` emptied on every refusal). All synthetic:
no real page, no Quran text.

## Zaydi tafsir packs (B0.7, TF-04, TF-05, D-224 (4), D-225, D-226)

The six linked books of the Zaydi Library were built as tafsir packs (format 2) on the owner's machine, where the
extraction stays (D-224 (4)): `tafsir-ziydia-183`, `-276`, `-440`, `-471`, `-473` and `-514`, version 1, unsigned, each
passing `pack.py verify` and the app's tafsir integrity suite against `text-hafs-kfgqpc-2`. Their files were put in a
GitHub Release, never in Git. These scripts publish each one, signed, as its own Release; they build nothing.

`tools/release/tafsirs.json` is the committed description: `source_release` (the one tag of the Release holding the
unsigned packs, `tafsir-ziydia-unsigned`), `in_catalogue` (false; true once the six Releases exist) and
`first_use_tafsir` (null; both read by `catalogue-2.sh`, see "Catalogue format 2") and, per book, `book`,
`id` (`tafsir-ziydia-<book>`), `version`, and two pins, `manifest` and `database`, each `{name, bytes, sha256}`: the
file's name in that Release, its size and its SHA-256. A pin is either filled in completely or all null.
`tafsir_release.py` reads it strictly.

**The pins are null today.** The draft Release could not be read from the run that wrote these scripts (no token,
and a draft's assets are not public: `https://github.com/mohiyaldeenCS/Holy-Quran/releases/download/tafsir-ziydia-unsigned/<name>`
answers 404). The session that holds the files copies each name, size and SHA-256 from the Release into
`tafsirs.json`; until then `tafsir.sh` refuses the book before it creates anything.

**The Release must be public.** The release workflow's build step runs the script without a token
(`permissions: contents: read`, `persist-credentials: false`, no `GH_TOKEN`), and the script uses public download
addresses only. A draft Release's assets are not reachable that way, so `tafsir-ziydia-unsigned` has to be published
as a (non-draft) pre-release first. Its files are not signed; the trust comes from the pins in `tafsirs.json`, which
are reviewed in Git, and from the checks below.

| Script | Pack | Tag |
| --- | --- | --- |
| `tafsir-ziydia-183.sh` | `tafsir-ziydia-183` 1 | `tafsir-ziydia-183-1` |
| `tafsir-ziydia-276.sh` | `tafsir-ziydia-276` 1 | `tafsir-ziydia-276-1` |
| `tafsir-ziydia-440.sh` | `tafsir-ziydia-440` 1 | `tafsir-ziydia-440-1` |
| `tafsir-ziydia-471.sh` | `tafsir-ziydia-471` 1 | `tafsir-ziydia-471-1` |
| `tafsir-ziydia-473.sh` | `tafsir-ziydia-473` 1 | `tafsir-ziydia-473-1` |
| `tafsir-ziydia-514.sh` | `tafsir-ziydia-514` 1 | `tafsir-ziydia-514-1` |

### `tafsir.sh BOOK OUT` (the six scripts are one line over it)

```
bash tools/release/tafsir-ziydia-<book>.sh OUT        # or: bash tools/release/tafsir.sh BOOK OUT
```

`OUT` must be missing or empty and outside the repository; on any failure it is emptied and the work folder
(`mktemp -d`, outside the repository) removed. A book not in `tafsirs.json`, or one with a pin not filled in, is
refused before anything is created. Steps:

1. The unit tests of `tools/release` and `tools/packs`.
2. `tafsir_release.py fetch`: the book's two files from
   `https://github.com/mohiyaldeenCS/Holy-Quran/releases/download/<source_release>/<name>` (public, no token). A file
   longer than its pin stops the download; a size or SHA-256 that is not the pin's, a 404, or a manifest that is not
   the format 2 `tafsir` pack of that id and version recording exactly that `tafsir.sqlite` (size and SHA-256) stops
   the build. The two files become `<work>/packs/<id>/<version>/manifest.json` and `tafsir.sqlite`, byte for byte.
3. `pack.py verify` with `testing/reference/kfgqpc-hafs-counts.json` (every range) and
   `assets/fonts/IBMPlexSansArabic-Regular.ttf` (the pinned tafsir font: every code point).
4. `fetch_sources.py` re-fetches only the KFGQPC zip (`tafsir_release.py kfgqpc-sources` writes a sources file with
   just that pin), for the text pack's font.
5. `tafsir_release.py fetch-text`: the base text pack of `base_pack.json` with `apk_pack.py`'s checks (manifest pin,
   hashes, both signatures), its Release key one of `lib/config/signing_keys.dart`, its font from the verified zip,
   assembled under `<work>/text-pack/` (`timing_release.fetch_text_pack`, shared with `timing.sh`).
6. `flutter test test/integrity/installed_pack_integrity_test.dart --plain-name HOLYQURAN_PACK_DIR` with
   `HOLYQURAN_PACK_DIR` the tafsir pack and `HOLYQURAN_TEXT_PACK_DIR` the text pack: the app's tafsir suite, every
   passage against the ayat of the text pack. No `HOLYQURAN_REQUIRE_SIGNATURE`: the manifest is signed after the script.
7. `tafsir_release.py collect` and `check-out`: `OUT` holds exactly

| File | What |
| --- | --- |
| `tafsir-ziydia-<book>-1-manifest.json` | The pack's `manifest.json`, unsigned, as fetched |
| `tafsir-ziydia-<book>-1-tafsir.sqlite` | Its `tafsir.sqlite`, as fetched |
| `SHA256SUMS` | For those two |
| `to-sign.txt` | The manifest: the publish job writes `tafsir-ziydia-<book>-1-manifest.json.sig` |

Dispatch with script `tafsir-ziydia-<book>.sh` and tag `tafsir-ziydia-<book>-1`, pre-release, after the Release
`text-hafs-kfgqpc-2` exists and `tafsir-ziydia-unsigned` is public; once all six exist, set `in_catalogue` to true and
run `catalogue-2.sh` with tag `catalogue-2`.

`TAFSIR_DRY_RUN=<folder>` and `TAFSIR_DRY_BASE=<url>` (both) run steps 2, 3, 5 and 7 on synthetic inputs served from a
local server (step 4 copies the folder's `src/`), skipping the unit tests, the network and the integrity suite. The
folder holds `tafsirs.json`, `base_pack.json`, `signing_keys.dart`, `counts.json` and `src/`;
`tests/tafsir_dry_support.py dry <folder>` writes one, with a synthetic pack for each of the six books (Latin words and
a synthetic Arabic-script phrase; no tafsir, no Quran text) and the base text pack of `text-pack.sh`'s own dry run.

### Tests

`tests/test_tafsir_release.py` (the committed `tafsirs.json`: the six books, not in the catalogue, no role, each pin
whole or empty; each
refusal of the reader; the pin gate; the KFGQPC-only sources file; the manifest's identity; the `OUT` allow-list) and
`tests/test_tafsir_script.py` (each of the six wrappers on the synthetic folder: exactly the four files, the fetched
bytes unchanged; same bytes twice; an unknown book and an unfilled pin refused before anything is made; a file longer
or shorter than its pin, another SHA-256, a file changed on the server, a missing file, another book's files, a pack the
verifier refuses, a base text pack that is not the pinned one, a key the app does not hold; `OUT` inside the
repository or not empty). `tests/test_catalogue2_script.py` covers the six tafsir Releases in catalogue format 2 (their
entries, a signature that does not verify, a manifest changed after signing, another book's Release, a missing
Release, the role, and none fetched or listed while `in_catalogue` is false).

## The pages pack (B0.3, D-260 to D-265)

### `pages-pack.sh OUT`

Builds `pages-kfgqpc-1441` 1 for Release `pages-kfgqpc-1441-1`. Steps: the unit tests of both
folders, and a stop if the app's pages integrity suite (`test/integrity/pages_pack_integrity_suite.dart`,
task P-6) is missing; the zip and hafsData fetched with `--only` and every pin checked; the base
text pack's Release (`base_pack.json`) fetched and its signature checked against
`lib/config/signing_keys.dart`; `pages_release.py describe`; `pack.py pages --jobs $(nproc)`;
`pack.py verify`; the integrity suite; `pages_release.py collect` and `check-out`. `OUT` ends up
holding exactly `pages-kfgqpc-1441-1-manifest.json`, `-pages-01.sqlite` to `-pages-30.sqlite`,
`-pages-report.json`, `SHA256SUMS` and `to-sign.txt` (the manifest and the report); anything
else, a zip or a page file among them, is refused. On any failure `OUT` is emptied.

### Tests

`test_pages_release.py` (the description, the release names, the `OUT` allow-list) and
`test_pages_script.py`, which runs the script with `PAGES_DRY_RUN` and `PAGES_DRY_BASE` on
`tests/pages_dry_support.py`'s synthetic inputs (four synthetic page files, the synthetic base
pack's signed Release on 127.0.0.1): no network, no real page.
