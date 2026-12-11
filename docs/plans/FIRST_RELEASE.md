# Plan: the first GitHub Release with real content (D-203, D-206)

Written read-only by an agent acting as `flutter-architect` (run 48703506228,
2026-12-11, from `main` at `17fdd14`) and kept here by the lead. Goal: the owner's
phone runs a release APK built from `main` that reads the signed KFGQPC Hafs text
pack; then the four recitations. T-numbers are those of
`docs/plans/D195_KFGQPC_BASE_TEXT.md`; new tasks are R (release scripts), K (keys),
A (audio) and W (word timing).

## 1. Tasks, in order

| # | Task | Agent | Files it owns | Done means | Runs with |
| --- | --- | --- | --- | --- | --- |
| 1 | T2 port (`agent/kfgqpc-text-path-v2`): the Tanzil comparison is a report, the rights and basmala stops removed (D-203 (5), (6)) | content-engineer | `tools/packs/` | Merged; a synthetic KFGQPC `hafs` build writes the pack and the report and exits 0 | 2, 3, 4 |
| 2 | T9: the app reads format 3 (section 2): manifest, schema check, presentation spans, the repository serving each ayah's own span, a font service that checks the pack font's SHA-256 before `FontLoader`, the base pack named by the define `HOLYQURAN_BASE_PACK=<id>/<version>`; a release build refuses a bundled base pack whose signature is not `valid` (D-108) | data-builder | `lib/domain/models/pack_*`, pack files in `lib/data/`, `testing/packs/`, `lib/config/base_pack.dart`, `lib/config/providers/quran_providers.dart`, format 3 in `docs/CONTENT_PACKS.md` | Tests pass on synthetic format-3 packs; formats 1 and 2 still read; a test-copy define with a base-pack define throws | 1, 3, 4 |
| 3 | T8: the Quran-text family token becomes the KFGQPC family loaded from the pack (D-198 Q2); `tokens.g.dart` regenerated | content-engineer | `tools/gen/`, `lib/ui/core/theme/tokens.g.dart` | Generator tests pass | 1, 2, 4 |
| 4 | R1a: `tools/release/sources.json` (the pins of section 4) and `fetch_sources.py`: download into a new empty folder, check size, MD5, SHA-1, SHA-256; extract only `data/hafsData_v2-0.json`, `data/read.me`, `font/uthmanic_hafs_v20.ttf`, each checked; refuse any other or unsafe member | content-engineer | `tools/release/` | Tests on synthetic zips, one per refusal | 1, 2, 3 |
| 5 | T3: pipeline to format 3: manifest roles `text`, `edition_map`, `witness`; `counts.presentations`; `search_forms: {}`; `font.copyright` (name ID 0 verbatim); font pinned by SHA-256 and family; divisions, sajdas and surah facts from Tanzil metadata; the comparison report a build output | content-engineer | `tools/packs/` (after 1) | A synthetic format-3 build passes `pack.py verify` | 6, 7 |
| 6 | T10: font guards (the pack-loaded family exempt from the `pubspec` check; `QuranText` never paints before its font loads); the integrity suite reads format 3 and takes `HOLYQURAN_REQUIRE_SIGNATURE=true`; a perf launch check | test-engineer | `test/guards`, `test/integrity`, `integration_test/` | Pass on synthetic packs | 5, 7 |
| 7 | T11: the reader on the KFGQPC font: `reader_style.dart` (Amiri's x-height constants go), `quran_text.dart` (pack family, no fallback paint), the basmala line, source credits from the manifest; goldens from CI only | ui-builder | `lib/ui`, `lib/l10n` | Widget tests pass; identity audit CONFORMS | 5, 6 |
| 8 | R1b: `tools/release/text-pack.sh OUT`: fetch (4), `build.json` from the pins, `pack.py build` and `verify`, the integrity suite on the pack; output `hafs-kfgqpc-1-manifest.json`, `hafs-kfgqpc-1-text.sqlite`, `hafs-kfgqpc-1-comparison.json`, `SHA256SUMS`; `to-sign.txt` lists the manifest and the report; the font is not in the output | content-engineer | `tools/release/` | Merged after 5 and 6 | 9 |
| 9 | R2: `tools/release/apk.sh OUT`: download the pack assets and `.sig` from Release `text-hafs-kfgqpc-1`, check the manifest hash against `tools/release/base_pack.json`; re-fetch the zip (4) for the font and check it against `manifest.font.sha256`; place all in `assets/packs/hafs-kfgqpc/1/` and add that one asset line to `pubspec.yaml` in the runner's checkout only (a tested helper refusing anything but one insertion); integrity suite with `REQUIRE_SIGNATURE`; `flutter build apk --release --dart-define=HOLYQURAN_BASE_PACK=hafs-kfgqpc/1`; output `holyquran-0.1.0.apk` and its `.sha256` | content-engineer | `tools/release/` | Helper tests and a dry run on a synthetic signed pack pass | 8 |
| 10 | Run 1 (lead): `dispatch_release` `text-pack.sh`, tag `text-hafs-kfgqpc-1`, pre-release | lead | | The Release holds the signed manifest, the report and `pack-signing-public-key.b64` | |
| 11 | K1: `manifestPublicKeys` gets Run 1's 32-byte key; `base_pack.json` pins Run 1's tag and manifest SHA-256 | data-builder | `lib/config/signing_keys.dart`, `tools/release/base_pack.json` | The key decodes to 32 bytes; CI green | |
| 12 | Run 2 (lead): `apk.sh`, tag `apk-0.1.0`, pre-release; the Arabic check list in #130 (D-203 (10)) | lead | | **First release** | |
| 13 | T4: search forms from `aya_text_emlaey` into `search_form`, with a recorded rule for the 61 ayat with one more emlaey token; pack version 2, APK 0.1.1 | content-engineer | `tools/packs/` (after 5) | Every word has one form; the verifier agrees | |
| A1 | `pack.py recitation` (format-2 recitation pack indexing one everyayah folder by size and SHA-256; refuses missing, empty, non-MP3 files or a wrong count) and `pack.py catalogue` (`docs/PACK_CATALOGUE.md`), with verifiers and tests on a local HTTP server | content-engineer | `tools/packs/` (after 5 or 13) | Synthetic runs and refusals tested | A3 |
| A2 | `tools/release/recitation-<id>.sh` per folder over a shared `recitation.sh`; `catalogue.sh` from a committed `tools/release/catalogue.json` (ids, reciter and style from `RIGHTS_REGISTER.md`, `rights_complete` true by D-203 (9), `word_timing: false` for now) | content-engineer | `tools/release/` | Dry run passes | A3 |
| A3 | Streaming and download from a real catalogue (redirects, sizes, ayah highlighting from the plan's ayah events, D-112); close the gaps of P1-28 and P1-33 this exposes | audio-builder | audio files in `lib/data`, `lib/domain` | Integration test against a local catalogue passes | A1, A2 |
| A4 | Runs 3 to 7 (lead): four recitation Releases, then tag `catalogue`; C1 (data-builder): `catalogueAddress` to the `catalogue` Release's `catalogue.json`; Run 8: `apk-0.2.0` | lead, data-builder | `lib/config/catalogue_config.dart` | The four recitations play on the phone | |
| W1 | Split into W1a–W1e by D-221 (W1a built, cycle 7; D-222). Originally: #127 moved to a branch from `main`; the D-201 entry shape for joined words and a rule for `past_the_ayah` at 10:1 and 14:1; a timing pack kind, `pack.py timing` from quran-align 2016-11-24 pinned by SHA-1; SY-02; `word_timing: true` only for `Minshawy_Murattal_128kbps` and `Abdul_Basit_Mujawwad_128kbps` (D-182) | several | | After Run 8 | |

Dropped: T6 (the signed pack replaces the test copy for the owner; the test copy stays local
on Tanzil). Replaced: T7 (the font is never committed, section 2). T12 becomes CI goldens,
reviews and D-203 (10)'s check list.

## 2. How the APK gets the pack (D-206)

The base pack is bundled in the APK at build time from the signed Release; it is never
committed and the app does not download it. The publish job signs only after the build job,
so an APK built in the same run cannot hold the signature or know the key: two runs are
needed (pack, then APK), with the key and the manifest hash committed and reviewed between
them. This reuses D-030, D-061, D-108 and `BasePackService`, works offline from the first
launch, and keeps content out of Git (D-203 (7), D-159 (5)).

The font travels beside the pack, never in Git or as a loose Release asset: its name table
(ID 0) forbids reproduction without KFGQPC's approval, and the permission covers embedding
(D-203 (6)). `apk.sh` takes `uthmanic_hafs_v20.ttf` from the hash-verified zip; the signed
manifest's `font.sha256` pins it; the app checks it before registering the font, and Quran
text is shown only in it. `pubspec.yaml` and `assets/fonts/` on `main` do not change.

Format 3 (T9 writes it into `docs/CONTENT_PACKS.md`; T3 conforms):

| Part | Rule |
| --- | --- |
| Version | `format_version` and `user_version` 3, kind `text` |
| Tables | Format 2's seven tables plus T2's `presentation` table |
| `counts` | Format 2's, with `presentations` after `marks`; `search_forms` may be `{}` |
| Source roles | `text` (registry row 2), `edition_map` (row 4), `witness` (row 1, build only, none of its text stored), `search_forms` (row 2, from T4) |
| `font` | `family`, `version`, `sha256`, plus `copyright` (name ID 0 verbatim, or null); the font file is not in `files` |
| Shown, copied, searched | Each ayah's own span, from the end of its opening presentation span to the start of its ending span; word offsets shifted by the span's start; nothing trimmed or rejoined |

## 3. The first pre-release and what follows

`apk-0.1.0` (text only): surah-mode reading of the signed KFGQPC pack in its own font,
index and navigation, bookmarks and notes, copy and share, credits from the manifest, the
release-mode signature check. Search finds nothing until T4 (`apk-0.1.1`). Not in it: page
mode (B0.3), RD-19's second script (D-205), tafsir.

Recitations (A1–A4): packs index the everyayah files by hash; audio streams from their
`base_url` and is not stored in Releases (at most 1,000 files per release). All four play
with ayah highlighting; word timing follows as W1, labelled «توقيت كلمات» only for the two
that passed drift (D-182).

Zaydi tafsir packs are blocked: the approved honorific table (D-197) and the extraction
output exist only on the owner's machine, and raw extraction never enters Git. Once they are
reachable at fixed URLs with pinned SHA-256, a `tafsir-<book>.sh` runs `pack.py tafsir`,
verify and sign.

## 4. Source pins (verified from a GitHub runner, 2026-12-11)

| Source | Value |
| --- | --- |
| KFGQPC zip URL | `https://web.archive.org/web/20250901042942id_/https://download.qurancomplex.gov.sa/resources_dev/UthmanicHafs_v2-0.zip` |
| KFGQPC zip size | 10,729,285 bytes |
| Zip MD5 (KFGQPC's published value) | `cf6841aea5b1d1fd70d032b43ff08278` |
| Zip SHA-1 (KFGQPC's published value) | `36ea5ab0d7ea1702f17ff43f9b50924cccd77ebf` |
| Zip SHA-256 | `a7b0e5591945712ec5e4d6142938ae4d1e9b49bdc89dff06222789bfebdfd72c` |
| `data/hafsData_v2-0.json` SHA-256 | `d2960b3217962e7e4252abdcece67bea3d6b48271e4cd3af45bbbb2dd5c872ca` |
| `font/uthmanic_hafs_v20.ttf` SHA-256 | `d560bbbc7a90a4f4d416d206a5ac48bd8a1ad00273d64d232f16ca54941bd041` (family `kfgqpc_hafs_uthmanic _script`, `Version 2.0`) |
| `data/read.me` SHA-256 | `d334f9ad7c70c3a95778509ba7b705b25bcc7a76fea51af135559b93ee60cdb8` |
| Tanzil text | `…index.php?quranType=uthmani&outType=xml&marks=true&sajdah=true&agree=true`, SHA-256 `5ea5cbab9b4d031613a819a70822aff75e7c4500dea4946fc554b1bf84b7468a` (adding `rub=false` gives another file: Tanzil reads the parameter's presence) |
| Tanzil metadata | `https://tanzil.net/res/text/metadata/quran-data.xml`, SHA-256 `8867c1d88191472adec9db694b3cd9f135b1a2ef580574d32cf888dcb22c5c7a` |

The zip holds no licence file; `read.me` has no credit wording, only a header (data name,
version 2.0, 2022-09-07, update 13.0); the EULA is the font's name ID 13.

## 5. What stops the build

Any pin failing or an unexpected or unsafe zip member; any pipeline count or check (114
surahs, 6,236 ayat, divisions, 15 sajdas, spans, font coverage, read-back, the independent
verifier); the integrity suite; a missing `PACK_SIGNING_KEY`; in `apk.sh`, a manifest hash
not the pin, a signature not `valid` for `manifestPublicKeys`, or a font hash not the
manifest's; for a recitation, a missing, empty or non-MP3 file or a wrong count; any build
carrying `HOLYQURAN_TEST_PACK`. The Tanzil comparison does not stop the build (D-203 (5));
it is published, signed. A structural mismatch (ayah counts) still stops it.

Risks: a source moving or changing (the pins stop the build; nothing is adjusted); an
everyayah file changing after its pack is made (the app refuses it by hash); the font not in
the repository (goldens cannot show it; line heights were tuned for Amiri: the owner's phone
check); each pre-release APK signed with a fresh debug key (uninstall first, user data lost);
Releases are public (the text pack is allowed, D-203 (7); the font only inside the APK).
