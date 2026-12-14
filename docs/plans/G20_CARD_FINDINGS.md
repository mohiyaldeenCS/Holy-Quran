# G20 — card findings (RD-14)

Report only. No file under `lib/ui` was changed. It compares the app's two
list cards with the identity's ayah cards:

- the **search-result card**: `SearchResult` (`lib/ui/core/widgets/search_result.dart`),
  used by `lib/ui/features/search/views/search_results.dart:126`;
- the **bookmark and note card**: `AnnotationCard`
  (`lib/ui/core/widgets/annotation_card.dart`), used by
  `lib/ui/features/bookmarks/views/bookmarks_screen.dart:287`. It wraps `SearchResult`.

Identity sources, in the order D-087 gives them (the component reference wins over the
boards when they differ):

- `REF` = `design/design-system/components/src/index.jsx` (`AyahRow` at line 212,
  `SearchResult` at line 433) and `design/design-system/components/bundle.css`
  (`.qk-ayah-row` line 71, `.qk-result*` lines 179–190, `.qk-hl-search` line 60,
  `.qk-quran-compact` line 53).
- `BOARD-S` = `design/identity-boards/Search.dc.html` (result cards: lines 37–50, 73–86;
  list: `padding:12px 20px 0`, `gap:10px`).
- `BOARD-Y` = `design/identity-boards/System.dc.html` lines 125–134 (the `AyahRow`).
- `README` = `design/design-system/components/{SearchResult,AyahRow}/README.md`.

Verdicts: **Match** (same value), **Decided** (differs, a recorded decision covers it),
**Reading** (the sources disagree and the app takes the reference), **Gap** (the identity
does not draw it, composed from tokens), **Open** (needs the owner).

## A. Search-result card (`SearchResult`)

| Component | App `file:line` | Board / reference value (source) | App value | Verdict |
| --- | --- | --- | --- | --- |
| Card radius | `search_result.dart:20` | 20 px (`bundle.css:179`; `BOARD-S` line 38 `border-radius:20px`) | 20 | Match |
| Card fill and border | `search_result.dart:169-173` | `surface`, 1 px `line` (`bundle.css:179`; `BOARD-S:38` `#FFFBF2`, `#DDD2B8`) | `colors.surface`, `Border.all(colors.line)` | Match |
| Card padding | `search_result.dart:21,174-179` | `12px 16px 14px` (`bundle.css:179`; `BOARD-S:38`) | `space3 / space4 / space4 / 14` (12/16/16/14) | Match |
| Gap between rows | `search_result.dart:224` | `gap: 4px` (`bundle.css:179`) | `SizedBox(space1)` (4) between top row and ayah | Match |
| Reference text | `search_result.dart:53-60,195` | 15 px, weight 600, `primary` (`bundle.css:181`; `BOARD-S:39`) | 15, w600, `colors.primary`, surah name plus ayah number | Match |
| Action buttons | `search_result.dart:25,206-217` | 48 × 48 round, icon 22, stroke 1.75 (`index.jsx:439-440`; `BOARD-S:40`) | `IconButton` at the 48 target, `iconSize` 22 | Match |
| Gap between actions | `search_result.dart:23,204` | `gap: 2px` (`bundle.css:182`; `BOARD-S:40`) | 2 | Match |
| Ayah text size | `quran_text.dart:218-226` | 22 px, `Amiri Quran`, colour `quran-ink` (`bundle.css:53`) | 22, `QuranTextSize.compact` | Match |
| Ayah line height | `quran_text.dart:225` | `line-height: 2.2` in `bundle.css:53`; **2.1** in `BOARD-S:45` and `:81` | 2.2 | Reading (D-087: reference wins; the board differs by 0.1) |
| Inline ayah marker after the text | `search_result.dart:75` (the text is one ayah with no inline marker) | A 24 px marker, 1.2 px `#B8862B` ring, inside the text (`BOARD-S:45`); `index.jsx:433` takes it as part of `children` | None; the pack text carries no marker | Decided (D-087: "search results have no inline marker"; D-088) |
| Match highlight | `highlight_painter.dart:12,15,56,67-81` (via `match_highlight.dart`) | `search-match` tint (`rgba(30,79,160,0.12)`), radius 6, 2 px `info` line under (`bundle.css:60`; `BOARD-S:45`) | `searchMatch` tint with a 6 px radius and a 2 px `info` line, painted behind the glyphs | Match (colours are the generated tokens; no pixel comparison, which is for the golden task) |
| Clamp height | `search_result.dart:31,144-151` | `max-height: 92px` (`bundle.css:184`; `BOARD-S:45`); README says "about three lines" | 92, scaled with the text scaler | Match (the concrete value wins over the README's words; documented at `:26-31`) |
| Fade | `search_result.dart:33,524-536` | 40 px, `linear-gradient(transparent, surface)` (`bundle.css:185`; `BOARD-S:45`) | 40, `surface` at alpha 0 to `surface` | Match |
| «الآية طويلة · اعرضها كاملة» link | `search_result.dart:35,62-69,565-571` | 14 px, 600, `primary`, `min-height: 32px`, 48 hit area (`bundle.css:186,190`) | 14, w600, `primary`, `minHeight` 32, 8 px outset | Match |
| Gap between cards | `search_metrics.dart:46` | `gap: 10px` (`BOARD-S` list) | 10 | Match |
| List padding | `search_metrics.dart:40-44` | `12px 20px 0` (`BOARD-S` list) | `20, 12, 20, space5` (the end is a token: the board draws no end) | Match, end is a Gap (chosen token, recorded at `:38-39`) |
| Dark and high-contrast surfaces | `search_result.dart:169-173` | Tokens swap `surface`, `line` per theme (`tokens.css:68-71,162-165`) | Colours read from `context.colors` | Match |

## B. Bookmark and note card (`AnnotationCard`)

| Component | App `file:line` | Board / reference value (source) | App value | Verdict |
| --- | --- | --- | --- | --- |
| Which card the list uses | `annotation_card.dart:14-18,129-140`; `bookmarks_screen.dart:287` | `docs/DESIGN_SYSTEM.md` ("Mushaf", `AyahRow`): "Ayah as a card for lists, search and bookmarks"; `README` of `AyahRow`: «لوضع الدراسة والبحث والعلامات»; the identity draws no bookmarks list (`bookmarks_metrics.dart:7-9`) | The `SearchResult` card with extra buttons, a note box and tags | **Open**: two identity cards fit a bookmark (`AyahRow`: marker, play, bookmark, study; `SearchResult`: reference, context, open). The code chose `SearchResult` in a comment; no entry in `docs/DECISIONS.md` names it |
| Card chrome, radius, fill, padding, text | `annotation_card.dart:129` → `search_result.dart:169-179` | As section A | Same widget | Match |
| Delete and edit buttons | `annotation_card.dart:95-109` | `IconButton` 48, icon 22 beside context and open (`index.jsx:439-440`) | `IconButton`, `SearchResult.actionIconSize` (22), same gap | Match (icons `delete`, `note` are the owner-approved ones, D-051) |
| Note box | `annotation_card.dart:196-219`; `sheet_rows_metrics.dart:8-17` | `.qk-sheet-rows`: `surface-sunk`, 1 px `line`, radius 20, padding `4px 18px` (`bundle.css:158`) | Same values, reused | Gap (the identity draws no note on a card; the box is the nearest component). A sunk box inside a `surface` card is not drawn anywhere |
| Note and tag spacing | `search_result.dart:240-248`; `annotation_card.dart:110-124` | Not drawn | `space2` above the footer and between note and tags | Gap (spacing tokens) |
| Card without the base pack | `annotation_card.dart:142-193` | Not drawn | No surface, no border, no radius: a bare column with the reference, the buttons, the note and the tags, on the page background | **Open**: it stops looking like a card among cards that are. The identity's rule for a field with no data is to hide it, not to drop the card; the owner or the identity auditor should say whether the empty card keeps its frame |
| Gap between cards, list padding | `bookmarks_metrics.dart:32-37,41` | `gap: 10`, `padding: 12px 20px 0` (`BOARD-S` list) | `20, 0, 20, 10` per item; end `space5` | Match |
| Marker and the three `AyahRow` actions (play from here, bookmark, study) | not on the card | `AyahRow` carries them (`index.jsx:212-226`) | The card offers context and open instead | Open (same question as the first row) |

## C. For comparison: the identity's ayah card (`AyahRow`) in the app

`lib/ui/core/widgets/ayah_row.dart` is used by the tafsir page
(`tafsir_body.dart:68`) and the ayah sheet (`ayah_sheet_view.dart:65`), not by a list.

| Component | App `file:line` | Board / reference value (source) | App value | Verdict |
| --- | --- | --- | --- | --- |
| Radius, fill, border | `ayah_row.dart:14,66-70` | 20, `surface`, 1 px `line` (`bundle.css:71`; `BOARD-Y:125`) | Same | Match |
| Padding | `ayah_row.dart:72-77` | `var(--space-2) var(--space-5) var(--space-3)` = 8 / 24 / 12 (`bundle.css:71`); **`8px 20px 12px`** in `BOARD-Y:125` | 8 / 24 / 12 | Reading (D-087: reference wins; the board is 4 px narrower at each side) |
| Marker | `ayah_row.dart:18-20,91-95` | 36 px, 1.5 px ring (`index.jsx:218`; `bundle.css:74`; `BOARD-Y:127`) | 36, 1.5 | Match |
| Action buttons | `ayah_row.dart:105-112` | `IconButton` default 48 × 48, icon 24 (`index.jsx:134`); **44 × 44** in `BOARD-Y:127-129` | 48 (the app's touch minimum), icon 24 | Reading (reference wins; the board's 44 is under the 48 minimum of AX) |
| Gap between buttons, between rows | `ayah_row.dart:16,103` | `space-1` (4) and `gap: 2px` (`bundle.css:72-73`; `BOARD-Y:125-128`) | 4 and 2 | Match |
| Ayah text | `ayah_row.dart:120-124` | 34 px, line height 2.3, start aligned (`bundle.css:51`; `BOARD-Y:134`) | `QuranTextSize.ayah` | Match |

## Summary

- The search-result card matches the reference in every measured value. The only
  differences are the ones D-087 already records (line height 2.1 on the board against 2.2,
  no inline marker).
- The bookmark and note card is the same widget with additions the identity does not draw.
  Those additions are made from tokens and the approved icons.
- Two questions are the owner's and are left open (RD-14):
  1. Whether bookmarks (and search) are to use `AyahRow` as `docs/DESIGN_SYSTEM.md` says
     ("for lists, search and bookmarks") or the `SearchResult` card the code uses. Either
     choice needs an entry in `docs/DECISIONS.md`.
  2. Whether the card shown without the base pack keeps its frame.
- Not measured: pixel comparison. That belongs to the golden task (D-056).
