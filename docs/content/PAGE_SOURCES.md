# Page-mode sources (B0.3, D-243 (1))

Task B0.3 under D-243 (1): pin the KFGQPC 1421H Madani page fonts (one font per
page, 604 pages) from KFGQPC's own developer platform, and QUL's 1421H line layout
with its per-word glyph data, in `tools/release/sources.json`; record QUL's terms;
then check the files against the base text pack `text-hafs-kfgqpc-2`.

**Result, 2026-12-14: nothing is pinned and no check ran.** Both sources stopped
at the first step, for the reasons below. Nothing was published and nothing
downloaded was committed. Until both are settled, and until the owner confirms
that KFGQPC's permission covers distributing the page fonts (O-19), page mode
(S2, M1.5) has no source.

## QUL: the 1421H layout and its glyph data. Stopped: no terms

The rule of D-243 (1): if QUL states no terms for the resource, or terms that
forbid bundling in a free app, the layout is not used.

| Resource | Page | Files QUL lists (name, bytes, MD5) | Licence QUL states |
| --- | --- | --- | --- |
| KFGQPC V2 layout (1421H print) | `https://qul.tarteel.ai/resources/mushaf-layout/kfgqpc-v2-layout-1421h-print` | `qpc-v2-15-lines.db.zip`, 99,483, `462dcac6f1b4413010cff9eeb837f641`; `pages.zip` (docx), 3,735,731, `f5f1a73b7f688870accf1d255307bacd` | none (`licence: null`; "Not yet confirmed") |
| QPC V2 Glyph - Word by Word | `https://qul.tarteel.ai/resources/quran-script/qpc-v2-glyph-word-by-word` | `qpc-v2.json.zip`, 1,133,859, `13ad0a2659b7388d4c8bf31b06ba98ca`; `qpc-v2.db.zip`, 1,197,952, `c2bc740fb760a178cdda8a7d278aaa48` | none (`licence: null`; "Not yet confirmed") |
| QPC V2 Font (604 page fonts, for reference) | `https://qul.tarteel.ai/resources/font/qpc-v2-font` | `QPC V2 Font.ttf.bz2`, 136,208,148, `f29f58da628e17c19e4831f3593af5db` | none (`licence: null`; "Not yet confirmed") |

- Each resource's licence field is empty and the page shows "Licence: Not yet
  confirmed". `source` and `release.version` are also empty. QUL's FAQ defers to
  each resource's own licence. The words are stored, generated from the fetched
  pages and never retyped, with the fetch time and page hashes, in
  [`QUL_PAGE_LAYOUT_TERMS.txt`](QUL_PAGE_LAYOUT_TERMS.txt). The page footer's
  "Terms of use" links to `https://www.tarteel.ai/terms`, Tarteel's app terms,
  which are rendered by script and say nothing that could be read here about QUL
  data.
- Every download needs a QUL account: `/download/18` answers 302 to
  `/users/sign_in`. An account is the owner's decision, so none was made and no
  file was fetched. The sizes and MD5s above are QUL's statements, not
  measurements, and there is no SHA-256.
- So, under D-243 (1), **the QUL layout and glyph data are not used.** This
  disagrees with `docs/SOURCES.md` row 3, which marks the layout `Ready` "under
  QUL's terms": QUL states none for these resources.

## KFGQPC: the 1421H page fonts. Stopped: no official download found

What was tried, on 2026-12-14, from the runner:

| Where | Result |
| --- | --- |
| `https://fonts.qurancomplex.gov.sa/` | Redirects (307) to `https://qurancomplex.gov.sa/` (a new site, "إطلاق تجريبي", v0.4.0) |
| `https://qurancomplex.gov.sa/fonts` | 22 general fonts (naskh, kufi, kingdom, screens, decorative, jalil, sindhi). No page fonts |
| `https://qurancomplex.gov.sa/mushaf-computer-publishing` | Windows app "Mushaf Publisher 3.16": `/files/downloads/Mushaf-Publisher-3.16.zip`, 141,137,813 bytes, SHA-256 `16e7dc5e91c6118f9fceb87244862afac2a616adc6472adac84e2836ac39e28a`, which matches the hash KFGQPC states. It holds `setup.exe` and an MSI whose cabinet has 103 TrueType files (140 KB to 2.3 MB), not one font per page. Read with `7z l` only; nothing run |
| `https://qurancomplex.gov.sa/mushaf-desktop-publishing` | Windows app "NashrMaktabi" 2.6, one Unicode font by KFGQPC's description. Not fetched |
| `https://download.qurancomplex.gov.sa/resources_dev/` (the developer files of the pinned `kfgqpc-hafs` source), live and in the Internet Archive's index | Text data and Unicode fonts per riwaya, tafsir files. No page fonts |
| `https://qurancomplex.gov.sa/TTF/QCF_P001.TTF` and `/Downloads/Fonts/AllPartsFonts.zip` (the old addresses third parties cite) | 404 today |
| Internet Archive: `http://qurancomplex.gov.sa/font.asp` (2015, "تحميل خطوط المصحف") | Links `AllPartsFonts.zip` and `FontsPart01.zip` to `FontsPart30.zip`. Capture `20150329213048` of `AllPartsFonts.zip`: 57,604,958 bytes, SHA-256 `a62941e91935d7dda381c762ddaa9f61c445459f916fcdca92dfc10ed8e5c6bb`, MD5 `3fad544da51c8d4835ce13f2f09922ea`. It holds one member, `Fonts.exe` (2005), an InstallShield installer whose bytes name `QCF_P` 604 times. The page states no edition. Third-party mirrors (for example `nuqayah/qpc-fonts`) file the `QCF_P` fonts as the first mushaf set, which QUL calls "V1" and pairs with the **1405H** print, not 1421H (not verified against the fonts themselves) |
| Internet Archive: `dm.qurancomplex.gov.sa` (the digital mushaf) | Per-riwaya zips of 417 to 551 MB (`1441-AI-hafs.zip` and others): page artwork of the 1441H and 1442–1443H prints, by their names and KFGQPC's announcements; no page fonts. Not fetched |

No KFGQPC address was found that serves the 1421H page fonts as fonts. Two
candidates were left unpinned:

1. The 2015 `AllPartsFonts.zip` is KFGQPC's own, but it is a Windows installer.
   Its fonts can be reached only by unpacking InstallShield cabinets, which
   `fetch_sources.py` does not do ("runs nothing it downloads"; a zip directory
   only). Its edition is not stated, and the name `QCF_P` suggests the 1405H
   print, against D-004 (1421H).
2. The 604 "QPC V2" fonts (1421H by QUL's label) are found only through QUL,
   which needs an account and states no licence, and through third-party GitHub
   mirrors. Neither is KFGQPC's own platform.

The brief speaks of "1421H 'V1' page fonts". In QUL's naming V1
is 1405H and V2 is 1421H. Which set the app means is a question for the lead.

## The fetch-and-check step: not written

The step was to fetch the pinned files into a new empty folder, check the pins,
and on the real files check 604 pages of 15 lines (with the exceptions the data
defines), map every layout word by `surah:ayah:word` to the `word` table of
`text-hafs-kfgqpc-2` (from its signed Release, checked as `apk_pack.py` checks
it), and record the first and last word of each line. It needs the layout's
format. That format could not be seen: the file needs an account and was not
downloaded. A parser written to an unseen format, and tests on fixtures shaped by
guesswork, would be the "guess" the pipeline rules forbid. So
`tools/release/pages_sources.py` was not written and `sources.json` is unchanged.
When a layout is pinned, the step reuses `fetch_sources.py` (with `--sources`
holding only the page pins, so `text-pack.sh` and `timing.sh` do not fetch them)
and `apk_pack.download_release` / `verify_release` for the base pack.

## Check results

None. No page source was pinned, so no count could be taken.

## Open

- **O-19**: the owner's word that KFGQPC's permission covers distributing the
  page fonts in the app. Until then nothing is published.
- **QUL terms** for "KFGQPC V2 layout (1421H print)" and "QPC V2 Glyph - Word by
  Word": none stated. The layout stays unused until QUL states terms that allow
  bundling in a free app, or another source of the 1421H line layout is chosen
  (for example, KFGQPC itself, if the owner asks KFGQPC for it).
- **A QUL account**, if the owner wants one: needed for any QUL download.
- **The edition and its font set**: 1421H (QUL's V2) as D-004 says, or the `QCF_P`
  set (V1, 1405H by QUL's label) that KFGQPC once published as an installer.
- **An official KFGQPC download of the 1421H page fonts**: none found. KFGQPC can
  be asked through `info@qurancomplex.gov.sa`, the contact on its site.
