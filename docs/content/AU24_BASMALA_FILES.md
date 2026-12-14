# AU-24: basmala and isti'adha files in the four pinned everyayah folders

Checked on 2026-12-14 for task C1 (AU-24, `docs/ARCHITECTURE.md` "Audio", `docs/CONTENT_PACKS.md`
"Recitation pack": the `basmala` and `istiadha` parts). A report only: no code, pack or format was
changed, and no audio was kept. Nothing was listened to: every statement below comes from file names,
byte sizes, HTTP headers and the first 256 bytes of a few files.

**AU-24:** the basmala and the isti'adha are heard as the reciter recorded them and are never built
from another reciter's recording.

## What was checked

Pins: `tools/release/recitations.json` (`folder`). For each folder:

- The folder's index page, `https://everyayah.com/data/<folder>/` (one request each; 3.5 MB of HTML).
  It lists every file and its size in bytes.
- `HEAD` requests for the candidate names `bismillah.mp3`, `audhubillah.mp3`, `isti3aza.mp3`,
  `000000.mp3`, `000001.mp3`, `001000.mp3`, `002000.mp3` and `001001.mp3` (status, `Content-Length`).
- A 256-byte range request of `001000.mp3`, `002000.mp3` and `001001.mp3` for the ID3 tag.
- For Abdul Basit murattal only, the SHA-256 of four small files (`bismillah.mp3`, `001001.mp3`,
  `001000.mp3`, `002000.mp3`, 36 KB each) to compare them.
- The data root, `https://everyayah.com/data/`: `HEAD` of `bismillah.mp3` and `audhubillah.mp3`.

URLs: `https://everyayah.com/data/Minshawy_Murattal_128kbps/`,
`https://everyayah.com/data/Abdul_Basit_Murattal_64kbps/`,
`https://everyayah.com/data/Abdul_Basit_Mujawwad_128kbps/`,
`https://everyayah.com/data/Minshawy_Mujawwad_192kbps/`, and the files named above under each.

## Findings

All four folders hold the 6,236 ayah files `SSSAAA.mp3` (surah, ayah) and no file named for an
isti'adha. The things that are not ayah files are:

| Recitation (id, folder) | `SSS000.mp3` ("ayah 0") files | Other basmala / isti'adha names in the folder |
| --- | --- | --- |
| `minshawy-murattal`, `Minshawy_Murattal_128kbps` | 113: surahs 1–8 and 10–114 (none for 9) | none (`bismillah.mp3`, `audhubillah.mp3`, `isti3aza.mp3` answer 404) |
| `abdulbasit-murattal`, `Abdul_Basit_Murattal_64kbps` | 16: surahs 1–16 only (none from 17 to 114) | `bismillah.mp3`, 35,734 bytes, **byte-identical to `001001.mp3`** (same SHA-256, i.e. ayah 1:1 under another name); no `audhubillah.mp3` |
| `abdulbasit-mujawwad`, `Abdul_Basit_Mujawwad_128kbps` | 113: surahs 1–8 and 10–114 (none for 9) | none |
| `minshawy-mujawwad`, `Minshawy_Mujawwad_192kbps` | 113: surahs 1–8 and 10–114 (none for 9) | none |

Sizes of `001000.mp3`, `002000.mp3` and `001001.mp3` (bytes), with the duration the size would give at
the folder's nominal bit rate (an estimate: Minshawi mujawwad's rates vary, D-213):

| Folder | `001000` | `002000` | `001001` |
| --- | --- | --- | --- |
| Minshawy_Murattal_128kbps | 115,067 (7.2 s) | 77,450 (4.8 s) | 79,540 (5.0 s) |
| Abdul_Basit_Murattal_64kbps | 36,988 (4.6 s) | 36,152 (4.5 s) | 35,734 (4.5 s) |
| Abdul_Basit_Mujawwad_128kbps | 97,809 (6.1 s) | 101,153 (6.3 s) | 101,152 (6.3 s) |
| Minshawy_Mujawwad_192kbps | 122,890 (5.1 s) | 124,938 (5.2 s) | 215,050 (9.0 s) |

Across the 112 or 15 `SSS000.mp3` files of surahs 2 onward the size is not constant: for example
Minshawi murattal 40,252–177,343 bytes (median 76,197), Abdul Basit mujawwad 98,229–360,289
(median 141,758), Minshawi mujawwad 94,218–276,490, Abdul Basit murattal 30,301–81,501.
The ID3 tags of the two folders that have them name the reciter and a copyright line of
VerseByVerseQuran.Com (Minshawi mujawwad: "Original MP3s from MP3Quran.net") and nothing about the
content; Abdul Basit mujawwad's tags have no readable text value.

The data root holds two single files whose voice nothing states: `bismillah.mp3` (26,773 bytes,
modified 2025-09-16) and `audhubillah.mp3` (109,214 bytes, modified 2023-01-19). `docs/content/RECITATION_CANDIDATES.md`
already records them. Under AU-24 they cannot stand in for any reciter's own.

## What this does and does not show

1. **No folder has a file whose name says "isti'adha"** for its reciter. The only isti'adha file on the
   host is the root `audhubillah.mp3`, of unknown voice. For all four recitations the isti'adha is
   therefore, as far as the host's names tell, **not available as the reciter's own recording**.
   Whether `SSS000.mp3` of surah 1 (the one surah with no basmala to precede, and a larger file in
   Minshawi murattal) is an isti'adha is not established by sizes.
2. **A basmala recorded separately for the first ayah of a surah** is what `SSS000.mp3` is probably
   for, but that is a reading of the naming and of sizes, not something the host documents. The wide
   spread of sizes within one folder says the files are not copies of one fixed recording, and sizes
   alone cannot tell a bare basmala from a basmala followed by something else. **A person must listen**
   to `001000`, `002000` and `003000` of each folder (and to a few of the large ones) before any of
   them is named `basmala`, `istiadha` or left out.
3. **Abdul Basit murattal** is the one folder with a file named for the basmala; it is `001001.mp3`
   copied, so it adds nothing beyond ayah 1:1 and says nothing about the 16 surahs that have an
   `SSS000.mp3` or the 98 that do not.
4. The built packs index the numbered ayah files only (`docs/CONTENT_PACKS.md` allows optional
   `basmala` and `istiadha` parts, at most one of each per quality). This report did not change what
   the pipeline or the app does with `SSS000.mp3`; whether an ayah's own file already starts with the
   basmala (the usual case for the first ayah of a surah in such sets) is also unmeasured here.

## Questions for the lead and the owner

- Listening check (a person, the owner or a reciter-literate reviewer): for each folder, play
  `001000.mp3`, `002000.mp3`, `003000.mp3` and the largest `SSS000.mp3`, and say for each whether it is
  the basmala, the isti'adha, both, or something else. Until then no `basmala` or `istiadha` part is
  built from them, and AU-24's "as the reciter recorded" cannot be claimed for the isti'adha of any
  of the four.
- Policy, the owner's: for a recitation without the reciter's own isti'adha, the player says nothing
  where the isti'adha would be (the reading of AU-24 that fits `docs/ARCHITECTURE.md`), or the option
  is not offered for it. PRD AU-24 has no wording for the case.
- For Abdul Basit murattal: the 16 `SSS000.mp3` files cover surahs 1–16 only; whether the pack lists
  a basmala for surahs 17–114 as "none" is a pack-listing question (`docs/CONTENT_PACKS.md`, "Whether a
  quality must cover the whole mushaf is not fixed by the format").
