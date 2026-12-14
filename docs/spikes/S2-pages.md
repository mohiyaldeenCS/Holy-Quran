# S2a Measurements of the 1441H vector pages

Status: **measured; numbers only.** Task S2a of the B0.3 page-mode work (D-260):
what KFGQPC's 1441H vector mushaf holds, how large a lossless vector form would be,
and whether line bands and end-of-ayah marks agree with KFGQPC's `hafsData`.
Rendering, zoom and memory (the rest of S2) are not measured here.

Probe: `spike/pages_probe/` (standard-library Python, tests on synthetic PDFs). It
reads the zip in place; no member, render or path data was written into the
repository. Two full runs gave byte-identical reports (SHA-256 `403074c0…4088ef`,
kept outside the repository); about 70 s each on four cores. No page was rendered.

## Inputs (fetched 2026-12-14, outside the repository)

| | |
| --- | --- |
| Pages | `1441-mushaf-hafs-ai.zip`, 443,825,492 bytes, SHA-256 `c2fa8d93…2224fb`: equal to D-260 |
| Members | 604 files `NNN___Hafs39__DM.ai`, in order, plus one folder entry |
| hafsData | `hafsData_v2-0.json` SHA-256 `d2960b32…c872ca`, fetched by `tools/release/fetch_sources.py` from `tools/release/sources.json` (all pins matched) |
| hafsData read | 6,236 rows, pages 1–604, lines 1–15; no row with `line_end` < `line_start`; every page ends on an ayah end |

## File sizes

| | min | median | max | total (604) |
| --- | --- | --- | --- | --- |
| File (bytes) | 393,966 | 1,294,948 | 1,610,450 | 768,981,578 |
| Deflated in the zip | 206,987 | 734,590 | 899,667 | 443,710,558 |
| Decoded content streams (page + forms) | 229,746 | 848,537 | 1,058,046 | 513,882,670 |
| XMP metadata | 31,980 | 46,899 | 48,606 | 28,226,904 |
| Thumbnail image (`/Thumb`) | 305 | 701 | 834 | 423,956 |

## PDF structure

- 604 of 604: `%PDF-1.5`, one revision, classic xref table, no xref stream, no
  object stream; MediaBox `0 0 382.677 547.086` on all.
- Objects per file 46 / 75 / 417 (min / median / max); streams 17 / 37 / 181.
- Filters, over 23,031 streams: none 11,320; FlateDecode 10,503;
  ASCII85Decode+FlateDecode 1,208. All three occur in every file. The large text
  forms are mostly stored unfiltered (the zip does the compressing).
- Form XObjects per file 4 / 13 / 169 (9,127 in all).
- `AIPrivateData` (Illustrator's own copy of the artwork) is present in 61 files
  (pages 1–4, 6–41, 50–59, 64, 101, 110, 116, 144, 153, 231, 293, 406, 441, 485):
  24,302,855 bytes; where present it is 29.8 % / 32.4 % / 50.5 % of the file.
- Image XObjects drawn: page 7 only, see surprises.

## Layers (optional content)

Every page puts its drawing into four marked-content layers, drawn in this order on
602 pages: ornaments > header > marks > text; pages 1 and 2 have no header layer.

| Layer (role) | Names met (pages) | Holds | Fill |
| --- | --- | --- | --- |
| ornaments | `Ornaments` 453, `Ornament` 150, `  Ornaments` 1 | frame, surah-header frames, the end-of-ayah rosettes; paths in the page stream (a form on pages 1–2) | Separation "Light Green" (CMYK 0.25 0 0.25 0) tint 1 |
| header | `Header & Marks & Page No.` 602 | page number, top names, margin marks: forms per page 0×2, 1×1, 2×26, 3×340, 4×232, 5×3 | CMYK 0 0 0 1 |
| marks | `Aya No.` 604 | the digits inside each rosette, one form each: 6,235 forms, 1 / 8 / 40 per page; box 1.37–9.07 pt wide, 2.71–4.73 pt high | CMYK 0 0 0 1 |
| text | `Quran Text` 599, `QuranText` 1, `Layer 1` 4 | the text body, including basmala lines and some surah names | CMYK 0 0 0 1 |

The catalogue lists the four layer names two to four times over on many pages (16
distinct OCG lists; leftovers such as `Layer 2`–`Layer 4`, `Border`, `Side Marks`,
`Aya Numbers`, `Header & Page No.` appear in lists but no content uses them). The
text body is one filled compound path on 598 pages (1,306 subpaths median), two
paths on 4 pages, 146 and 162 paths on two pages.

## Operators, colour spaces, fills (per page: min / median / max; pages present)

| Operator | min | median | max | pages | total |
| --- | --- | --- | --- | --- | --- |
| `c` | 4,470 | 17,135.5 | 21,465 | 604 | 10,366,236 |
| `m` | 352 | 1,402 | 1,793 | 604 | 849,013 |
| `l` | 483 | 746.5 | 2,191 | 604 | 543,405 |
| `y` | 56 | 95 | 168 | 604 | 58,551 |
| `v` | 15 | 29 | 121 | 604 | 20,270 |
| `h` | 4 | 17 | 48 | 604 | 11,933 |
| `re` | 3 | 5 | 21 | 604 | 3,162 |
| `f*` | 4 | 19 | 179 | 604 | 14,500 |
| `f` | 0 | 3 | 5 | 602 | 1,939 |
| `W` / `n` (clip) | 3 | 4 | 20 | 604 | 2,430 |
| `q` / `Q` | 14 | 39 | 355 | 604 | 27,402 |
| `cm` | 6 | 22 | 182 | 604 | 15,843 |
| `gs` | 10 | 27 | 341 | 604 | 18,950 |
| `Do` | 4 | 13 | 169 | 604 | 9,137 |
| `k` | 5 | 13 | 171 | 604 | 9,214 |
| `cs` / `scn` | 1 | 1 | 2 | 604 | 607 |
| `g` | 0 | 0 | 103 | 44 | 215 |
| `BDC` / `EMC` | 3 | 4 | 4 | 604 | 2,414 |
| `TL` | 0 | 0 | 13 | 4 | 43 |

No other operator occurs: no stroke, no text object, no shading, no inline image.
`TL` occurs on 4 pages; on pages 1 and 2 it is `0 TL` before a `Do`, outside any
text object. Fill rule, from every seventh page: `f*` for ornaments, marks and text;
`f` for most header paths.

Colour spaces set: DeviceCMYK (604 pages), Separation "Light Green" (604),
DeviceGray (44 pages, nothing painted in it), Separation "All" (page 7, nothing
painted in it). Painted fills: CMYK 0 0 0 1 (black) in header, marks and text; Light
Green tint 1 in ornaments; **CMYK 0 0 0 0 (white) once in the text layer on pages 50
and 77.**

## Precision

Path operands (65,310,184 numbers): 3 decimals 58,779,579; 2 decimals 5,791,477; 1
decimal 580,287; 0 decimals 158,841. None is finer than 0.001 pt (trailing zeros
are dropped, so all lie on one 0.001 pt grid). `cm` operands are finer: 4 decimals
28,580, 5 decimals 2, 6 decimals 3, 7 decimals 8.

## Segments and a lossless fixed-point size

Segments (`l c v y`, `re` = 4) per page: 5,194 / 18,166 / 23,033; 10,991,390 in all.
Text layer 4,664 / 15,784 / 20,422 (9,536,680); ornaments 337 / 1,029 / 2,746;
header 0 / 778.5 / 2,465; marks 34 / 210.5 / 998.

Encoding every content stream with numbers scaled by 10^D (D = the stream's largest
decimal count), path points delta-coded, zigzag varints and one byte per operator;
every stream decoded again and compared exactly (all 604 pass):

| Bytes | min | median | max | all 604 |
| --- | --- | --- | --- | --- |
| Whole page, raw | 64,305 | 246,522 | 306,425 | 148,995,152 |
| Whole page, zlib 9 | 36,339 | 148,847 | 200,462 | 90,072,659 |
| Text forms only, raw | 0 | 216,074 | 281,041 | 122,052,216 |
| Text forms only, zlib 9 | 8 | 129,618 | 177,199 | 73,267,472 |

"Text forms only" counts the text drawn inside forms; on 42 pages the text layer
has no form and its paths are counted under the page stream.

## One group or separable parts

Separable by structure on every page: the four layers, each with one fill colour
(ornaments green, the rest black). Inside a layer, the rosettes are separate paths,
the digits separate forms, header items separate forms. The text body is not
separated into lines or words: one compound path on 598 pages.

## Line bands against hafsData

Bands are runs of 0.25 pt rows whose summed subpath width is at least 40 % of the
page's densest row, joined across gaps under 3 pt (`lines.py`).

- Bands per page: 15 on 494 pages; 14 on 81; 13 on 9; 12 on 2; 16 on 15; 17 on 1;
  7 on pages 1 and 2.
- One grid fits pages 3–604: slot centres from the 494 fifteen-band pages
  460.20, 433.30, 406.51, 379.56, 352.69, 325.81, 298.99, 272.17, 245.34, 218.56,
  191.65, 164.82, 138.07, 111.18, 84.28 pt (pitch 26.75–26.955, median 26.856).
  Band centre to nearest slot over pages 3–604: median 0.677 pt, max 9.183 pt;
  11 bands on 10 pages lie more than a quarter pitch from a slot (pages 41, 121, 183,
  192, 225, 229, 265, 324, 388, 555); 17 pages have one line split into two bands.
- Pages 1 and 2: eight lines (hafsData lines 1–8), pitch 21.1 and 21.5 pt; line 1
  (surah name) at about 400 pt; page 1's band at 401 pt, page 2's below the band
  threshold.
- Every hafsData line that holds part of an ayah has a band in that slot on 603
  pages; the exception is page 1 line 8 (a short last line below the threshold).
- The 226 lines no ayah covers (surah headers and basmalas) have a band in 119 cases;
  bands outside ayah lines occur only on such lines.

## End-of-ayah marks against hafsData

Marks were placed on the grid above (own grid on pages 1–2), read by line then
right to left, and compared with the `line_end` of each ayah in `id` order.

| Detector | Marks | Count = ayat on the page | Line sequence = `line_end` | Far from a slot |
| --- | --- | --- | --- | --- |
| Digit forms in the marks layer | 6,235 | 603 pages | 603 pages | 0 |
| Green paths under 25 × 25 pt | 6,258 | 599 pages | 599 pages | 0 |
| Green paths at least 10 pt each way (rosettes) | 6,236 | 604 pages | 604 pages | 0 |

Small green paths by size (rounded pt): 13×17 5,932; 12×17 292; 10×14 12 (the three
rosette sizes); 4–7×5 22, each lying over a rosette's digits, on pages 23, 297, 330,
474, 567.
All 6,235 digit forms lie inside a rosette.

## Surprises

1. **Page 86, ayah 4:45:** its rosette is in the ornaments layer, but its digits
   are three subpaths of the text layer, not a form of the marks layer. Digit forms
   are 6,235, not 6,236.
2. **Page 7:** 8 draws of 6 image masks (1 bit, 1 px high, 80–312 px wide), each
   placed into a 0.01 × 0.01 pt square at the origin inside a text-layer form whose
   box covers no area. Invisible, but not pure outlines.
3. **White fills** in the text layer on pages 50 and 77 (one path each): the page is
   not "black on nothing"; painting order matters there.
4. **Layer names vary** (`Ornament`/`Ornaments`/`  Ornaments`, `QuranText`,
   `Layer 1` for the text on pages 10, 11, 545, 598), and stale layer names fill the
   catalogues. The probe maps them through a table of every name met;
   any other name stops it.
5. `AIPrivateData` in 61 files only; 22 small green shapes over rosette digits.

## Feasibility

- **Vector format:** feasible and lossless at 0.001 pt: about 149 KB per page and
  90 MB for 604 pages after zlib (text alone 73 MB), against 444 MB for the source
  zip. Size, not fidelity, is the question for the plan's budget.
- **Mark-based ayah spans:** feasible. Green rosettes of the measured size, placed on
  the 15-line grid, give one mark per ayah and the line of every ayah end that
  hafsData gives, on all 604 pages. The digit layer alone misses one (page 86).
  Line bands confirm hafsData's lines but split or miss a few, so spans should come
  from hafsData lines checked against marks, not from bands alone.
