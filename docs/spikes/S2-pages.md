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

# S2b Sizes of lossless encodings (D-264)

Status: **measured; numbers only.** Task S2b-size of B0.3: candidate lossless
encodings of all four layers of all 604 pages, before the `pages` pack encoding is
frozen. Probe: `spike/pages_probe/s2b.py` with `flatten.py` and `codec.py` (standard
library; round-trip tests on synthetic paths in `test_s2b.py`). Same inputs as S2a,
fetched again 2026-12-14 into new directories outside the repository; size and
SHA-256 of the zip and of hafsData matched before use. Nothing derived from the
pages was written into the repository.

## What is encoded

- Each page is flattened in painting order: the page stream with every form's
  operators in place (`Do` of a form becomes begin-form with its name, Matrix and
  BBox, then the form's operators, then end-form; `Do` of an image carries its size,
  bit depth, mask flag, Decode array and bytes). Then it is cut into five records:
  the four layers (each from its `BDC` to its `EMC`) and a scaffold of the
  operators outside every layer, holding where each layer's run belongs.
- Path operands are integers at 0.001 pt (none was finer); every other number is
  kept as its digits and decimal places. All fills (`k`, `cs`/`scn`, `g`), `gs`,
  clips, `q`/`Q`, `cm`, `TL`, page 7's 8 image-mask draws and the white fills of
  pages 50 and 77 are in the records. Nothing is rounded, merged or dropped.
- Operators counted over the flattened pages equal S2a's table: `c` 10,366,236,
  `m` 849,013, `l` 543,405, `y` 58,551, `v` 20,270, `h` 11,933, `re` 3,162, `f*`
  14,500, `f` 1,939, `q`/`Q` 27,402, `cm` 15,843, `gs` 18,950, `k` 9,214, form draws
  9,129 + image draws 8 = `Do` 9,137.
- Every candidate decoded every record of all 604 pages and gave back the source
  operators and operands exactly (the run stops on any difference); the layers of
  each page join back into the page.
- Parts: 30, cut at the first page of each juz in hafsData (`jozz`): 1–21, 22–41,
  42–61, …, 582–604 (table below). Each record is compressed alone; a part's
  dictionaries or shared table are built from its own pages, stored in the part and
  counted in its size.
- Two full runs gave the same sizes for every candidate (the second run, after
  making (c)'s dictionary order independent of hashing, is reported). About 215 s
  wall time each on four cores. Times below are Python CPU seconds summed over all
  records on one core; they include compression and, for (c) and (d), building the
  part tables.

## Candidates

- (a) S2a's layout: operator byte followed by its operands, coordinates as zigzag
  varints of the difference from the previous point; zlib level 9.
- (b) The same values split into three streams per record: operators, path
  coordinates, other operands; zlib 9. Uncompressed: 126,132,059 bytes.
- (c) (b) with a zlib preset dictionary per part and layer (up to 32 KB, from byte
  pieces of 24 that recur across the part's pages; 120 dictionaries, stored
  deflated). The scaffold has no dictionary.
- (d) (b) where a subpath that recurs exactly (same operators, same coordinates
  relative to its start, at least 8 numbers after the `m`) anywhere in the part is
  stored once in a part table and referenced by index and start point; the rest
  stays as in (b); zlib 9. 7,012 table entries over the 30 parts; 31,225 of 849,013
  subpaths are references. Uncompressed: 119,880,437 bytes.
- (e) (b) and (d) with xz (LZMA2, preset 9 extreme, raw stream without the xz
  container), for comparison.

## Results (bytes)

| Candidate | Total | vs (d) | Page median | Page max | Encode CPU s | Decode CPU s | Decode per page, median / max s |
| --- | --- | --- | --- | --- | --- | --- | --- |
| (a) S2a layout, zlib 9 | 78,351,887 | +11.5 % | 129,263 | 175,180 | 22.5 | 32.8 | 0.052 / 0.089 |
| (b) split streams, zlib 9 | 74,846,926 | +6.5 % | 123,614.5 | 167,305 | 24.1 | 32.3 | 0.051 / 0.102 |
| (c) (b) + dictionary per part | 73,179,502 | +4.1 % | 119,379.5 | 163,708 | 58.7 | 31.8 | 0.051 / 0.097 |
| (d) (b) + shared subpaths | 70,270,283 | 0 | 114,978.5 | 158,413 | 53.4 | 32.3 | 0.051 / 0.083 |
| (e) (b) with xz | 56,085,245 | −20.2 % | 92,550 | 121,956 | 148.2 | 37.0 | 0.060 / 0.090 |
| (e) (d) with xz | 52,423,404 | −25.4 % | 85,781 | 114,963 | 177.6 | 36.7 | 0.058 / 0.091 |

Page sizes are the five records of a page; part tables are not shared out to pages.

| Candidate | Scaffold | Ornaments | Header | Marks | Text | Part tables |
| --- | --- | --- | --- | --- | --- | --- |
| (a) | 16,728 | 3,869,143 | 4,823,644 | 1,309,044 | 68,333,328 | 0 |
| (b) | 17,294 | 3,727,693 | 4,540,897 | 1,256,738 | 65,304,304 | 0 |
| (c) | 17,294 | 3,039,517 | 3,286,814 | 1,033,152 | 65,102,301 | 700,424 |
| (d) | 17,294 | 1,320,388 | 1,767,547 | 1,255,149 | 65,257,696 | 652,209 |
| (e) (b) | 15,520 | 2,745,304 | 3,956,019 | 1,082,309 | 48,286,093 | 0 |
| (e) (d) | 15,520 | 1,006,737 | 1,596,943 | 1,081,619 | 48,264,330 | 458,255 |

| Part | Pages | (a) | (b) | (c) | (d) | (e) (b) | (e) (d) |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 1 | 1–21 | 2,396,832 | 2,291,162 | 2,217,092 | 2,153,820 | 1,721,157 | 1,611,375 |
| 2 | 22–41 | 2,482,126 | 2,372,600 | 2,305,147 | 2,226,613 | 1,767,992 | 1,652,011 |
| 3 | 42–61 | 2,501,316 | 2,390,564 | 2,334,802 | 2,240,133 | 1,780,594 | 1,662,507 |
| 4 | 62–81 | 2,512,133 | 2,401,700 | 2,335,586 | 2,250,191 | 1,792,784 | 1,672,237 |
| 5 | 82–101 | 2,474,661 | 2,365,356 | 2,290,680 | 2,217,035 | 1,769,241 | 1,651,401 |
| 6 | 102–120 | 2,390,285 | 2,285,973 | 2,238,343 | 2,141,001 | 1,709,210 | 1,593,708 |
| 7 | 121–141 | 2,716,578 | 2,595,990 | 2,525,517 | 2,440,175 | 1,936,292 | 1,811,742 |
| 8 | 142–161 | 2,569,045 | 2,452,064 | 2,387,833 | 2,301,702 | 1,834,522 | 1,713,807 |
| 9 | 162–181 | 2,528,656 | 2,416,035 | 2,348,815 | 2,262,262 | 1,808,420 | 1,684,679 |
| 10 | 182–201 | 2,507,475 | 2,393,517 | 2,343,185 | 2,245,190 | 1,793,503 | 1,675,804 |
| 11 | 202–221 | 2,593,474 | 2,477,666 | 2,417,017 | 2,319,609 | 1,842,953 | 1,717,098 |
| 12 | 222–241 | 2,617,578 | 2,499,338 | 2,439,577 | 2,348,241 | 1,863,889 | 1,743,240 |
| 13 | 242–261 | 2,570,520 | 2,454,243 | 2,411,963 | 2,300,088 | 1,840,088 | 1,716,187 |
| 14 | 262–281 | 2,566,777 | 2,451,588 | 2,393,809 | 2,296,496 | 1,850,317 | 1,725,607 |
| 15 | 282–301 | 2,651,793 | 2,532,256 | 2,484,197 | 2,374,559 | 1,897,724 | 1,769,355 |
| 16 | 302–321 | 2,620,488 | 2,504,028 | 2,454,333 | 2,350,294 | 1,882,962 | 1,758,958 |
| 17 | 322–341 | 2,534,622 | 2,419,409 | 2,360,040 | 2,256,581 | 1,829,799 | 1,699,430 |
| 18 | 342–361 | 2,730,349 | 2,607,958 | 2,557,569 | 2,447,843 | 1,955,896 | 1,827,677 |
| 19 | 362–381 | 2,714,197 | 2,592,959 | 2,547,599 | 2,427,935 | 1,951,725 | 1,818,645 |
| 20 | 382–401 | 2,531,931 | 2,418,328 | 2,359,082 | 2,271,135 | 1,815,296 | 1,698,195 |
| 21 | 402–421 | 2,615,063 | 2,498,214 | 2,453,300 | 2,344,324 | 1,877,254 | 1,751,874 |
| 22 | 422–441 | 2,623,702 | 2,506,596 | 2,455,146 | 2,347,187 | 1,874,281 | 1,746,395 |
| 23 | 442–461 | 2,749,407 | 2,625,531 | 2,585,488 | 2,477,081 | 1,976,347 | 1,856,270 |
| 24 | 462–481 | 2,553,621 | 2,439,375 | 2,385,302 | 2,272,229 | 1,832,174 | 1,697,109 |
| 25 | 482–501 | 2,696,410 | 2,574,834 | 2,516,615 | 2,413,017 | 1,929,895 | 1,800,699 |
| 26 | 502–521 | 2,765,109 | 2,640,777 | 2,591,842 | 2,488,131 | 1,975,126 | 1,851,006 |
| 27 | 522–541 | 2,754,695 | 2,631,262 | 2,595,693 | 2,490,767 | 1,959,544 | 1,847,086 |
| 28 | 542–561 | 2,788,962 | 2,662,053 | 2,606,463 | 2,496,756 | 1,984,163 | 1,850,728 |
| 29 | 562–581 | 2,796,914 | 2,671,911 | 2,624,046 | 2,527,099 | 2,008,883 | 1,893,947 |
| 30 | 582–604 | 2,797,168 | 2,673,639 | 2,613,421 | 2,542,789 | 2,023,214 | 1,924,627 |
| min / max | | 2,390,285 / 2,797,168 | 2,285,973 / 2,673,639 | 2,217,092 / 2,624,046 | 2,141,001 / 2,542,789 | 1,709,210 / 2,023,214 | 1,593,708 / 1,924,627 |

## Against the target

- Target 60,000,000 bytes or less: no zlib candidate meets it. The smallest zlib
  layout is (d), 70,270,283 bytes (17.1 % over).
- A codec other than zlib counts only at 15 % or more below the best zlib layout:
  xz is 20.2 % below with (b) and 25.4 % below with (d), so both are admitted.
- **Smallest admitted candidate: (e) with (d), shared subpaths per part with xz,
  52,423,404 bytes** (median page 85,781, largest page 114,963, parts 1,593,708 to
  1,924,627). It needs an LZMA2 decoder in pure Dart; that decoder's speed and size
  are not measured here. The xz container would add a few dozen bytes per record
  (3,020 records).

## Surprises

1. The text layer is 86–93 % of every candidate, and neither a dictionary
   (−0.3 %) nor shared subpaths (−0.07 %) shrink it: exact repeats of a glyph
   outline are rare in the text body. Most of xz's gain is in the text layer
   (65.3 MB to 48.3 MB), from its larger window.
2. Shared subpaths do their work in the ornaments and header layers (−65 % and
   −61 % against (b)): the frame, rosettes and header pieces recur exactly. The
   digit forms do not (marks −0.1 %).
3. Page 7's image masks are FlateDecode with a `DecodeParms` that names no
   predictor; they are kept as their decoded bytes.
