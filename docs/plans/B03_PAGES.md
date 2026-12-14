# B0.3: page mode from KFGQPC's 1441H vector mushaf (D-260)

Planned by run 49327118810 (opus, read-only, $1.05), lead cycle 13. Replaces
`docs/plans/PHASE1_GAPS.md` section 4, which assumed 1421H page fonts and QUL's layout.

## Corrections to earlier records

- Ayah highlight and selection in page mode come from PRD §7.2 («الآية والكلمة»), SY-01 to
  SY-03 and D-097; RD-05 is the position bar. Page-turn smoothness is NF-02; NF-04 is audio
  start.
- `hafsData`'s `page` already gives the base pack's page divisions (D-207). Its
  `line_start` and `line_end` are type-checked by `kfgqpc.py` but not stored.

## Decisions proposed (to be recorded once S2a confirms the facts)

1. **Shipped format: exact vector paths drawn by Flutter, not images.** Images would need
   about 5,800 px per page width for RD-07's 4x zoom, or tiles, and theming them means
   filtering pixels. Encoding `hqpath` v1 keeps the PDF content stream's path, fill-rule,
   transform and clip operators, each number a fixed-point integer at the file's own
   precision; nothing is rounded, simplified, merged or flattened; a finer number stops the
   build; decoding must return the parsed operator list exactly. The app decodes in an
   isolate, records a `Picture` once, keeps the current page and one either side, and
   rasterises the visible part while zoomed. Fallback if NF-02 is missed: on-device tiles
   from the same data, no pack change. The pack is downloaded on first use of page mode
   (PRD §10.7), outside NF-06's base download.
2. **Conversion tool:** a standard-library-only reader `tools/packs/hqpack/pdf_pages.py`
   (xref and object streams, FlateDecode, page content and Form XObjects; ignores
   `AIPrivateData`; refuses any operator, filter or colour space the spike did not list;
   deterministic). Poppler's `pdftoppm` only in the spike, to compare renders.
3. **A spike first** (S2a, S2b).
4. **Pack kind `pages`, format 5:** one file `pages.sqlite`; manifest adds `text_pack` (id
   and the 114 `surah_sha256`), `edition` (KFGQPC Madinah mushaf, 1441, 604 pages, 15
   lines), `page_size` in thousandths of a point (382677, 547086), `drawing` (`hqpath`, 1,
   scale); source roles `pages` (zip SHA-256, row 3, trust A, `allows_export: false`) and
   `page_lines` (`hafsData`, row 2); counts `{pages, ayat, lines, marks}`; tables
   `page(number, drawing, drawing_sha256)`, `line(page, line, top, bottom)` (measured),
   `ayah_line(surah, ayah, page, line_start, line_end)` (from `hafsData` unchanged),
   `ayah_mark(surah, ayah, page, line, left, right, top, bottom)` (measured). The
   independent verifier stops on: pages not 1-604, a page's hash, decoding or bounds
   against the MediaBox; an ayah not placed exactly once; `ayah_line.page` differing from
   the base pack's page; lines outside 1-15 or out of order; a page whose band count is not
   15 (pages 1 and 2 by counts fixed in the spike); an ayah line with no band; not exactly
   one end-of-ayah mark per ayah on its `line_end`, in right-to-left order; an unmatched
   mark.
5. **Ayah highlight and selection:** a line band alone would light neighbouring ayat, so
   spans are measured from the drawn end-of-ayah marks (next ayah starts past the previous
   mark, or at line start after a header). Measuring reads geometry and changes neither
   the drawing nor `hafsData`; every measurement is checked against KFGQPC's counts and any
   mismatch stops the build; nothing is fitted. Highlights are painted under the ink. Word
   positions cannot be measured reliably, so page mode highlights the ayah only (owner
   question 2).
6. **Themes:** every path is filled in the theme's `quran-ink` on its ground; only the
   paint colour changes. If the spike finds more than one source colour, shapes are grouped
   by colour and the mapping is an owner question (3).

## Tasks

| ID | Agent | Owns | Cost | Checks |
| --- | --- | --- | --- | --- |
| S2a | content-engineer | `docs/spikes/S2-pages.md` (numbers only, no drawings) | $6-8 | All 604 pages: operators, filters, colours, number precision, segment counts, encoded size, line bands against `hafsData`, detectable end-of-ayah marks; stops at the first mismatch |
| S2b | ui-builder | `spike/pages/` (throwaway) | $8-10 | Synthetic pages with S2a's segment counts: memory, frame times turning pages and at 4x zoom |
| - | lead | `docs/CONTENT_PACKS.md` format 5, DECISIONS, SOURCES row 3, rights register | - | Review |
| P-1 | content-engineer | `pdf_pages.py`, `pages_build.py`, `verify_pages.py`, `pack.py pages`, `sources.json` pin (zip and 604 members), `tools/release/pages-pack.sh`, tests | $12-16 | Synthetic PDFs; round trip; every refusal; same bytes twice; the `OUT` allow-list |
| P-2 | data-builder | format-5 manifest, `pages_pack_database.dart`, `mushaf_page_repository.dart`, domain `PageDrawing` and `AyahSpan`, installer and catalogue kind | $8-10 | Unit tests on synthetic packs; schema and binding refusals |
| P-3 | ui-builder | page reader view and view model, painter, 4x zoom and pan (RD-07), swipe with reduced motion (RD-11, D-097), both orientations (RD-10), page number in the RD-05 bar, ayah selection | $14-18, two runs | Widget tests; goldens on synthetic paths |
| P-4 | ui-builder | RD-04 mode switch keeping the ayah, pack download prompt, setup choice | $6-8 | Widget tests |
| P-5 | audio-builder | SY-01 and SY-03 in page mode (follow the recitation, turn pages, «عُد إلى موضع التلاوة») | $5-7 | Unit and widget tests |
| P-6 | test-engineer | `test/integrity/pages_pack_integrity_suite.dart` (run by `pages-pack.sh`), page-turn performance scenario, guards (no transform of drawings outside the decoder; colour only from tokens) | $6-8 | Full suite |

## Order

1. S2a, then S2b.
2. The lead writes format 5 in `docs/CONTENT_PACKS.md` and records the decisions.
3. P-1 and P-2 in parallel on synthetic fixtures; P-6's integrity suite joins P-1.
4. P-3, then P-4 and P-5 in parallel; then the rest of P-6.
5. The lead dispatches `pages-pack.sh` (tag `pages-kfgqpc-1441-1`) and adds the pack to
   the catalogue.

## Pending human checks

60 pages compared with a printed 1441H mushaf (pages 1-2, surah openings, sajda pages, the
last pages, random pages); highlight placement on 20 pages; 4x zoom sharpness; NF-02 frame
times and memory on both reference devices; the four themes; screen reader.

## Owner-level points

- If `hafsData`'s pages or lines differ from the 1441H drawings, the build stops and the
  question goes to the owner with the details.
- Q1: the vector pages carry no text or word data, so PRD §7.2's check "first and last word
  of every line match the layout data" cannot run; proposed replacement: each ayah's lines
  and end mark on each page match KFGQPC's data, plus 60 pages compared with print.
- Q2: word highlight in page mode needs word positions the drawings do not give; proposed:
  ayah-only highlight in page mode in Phase 1, word highlight in surah mode.
- Q3 (only if the pages carry more than one colour): proposed: the whole page in the
  theme's `quran-ink` in every theme.
