# Phase 1 gaps: what is left, and in what order

Planning run 49241654319 (agent `none`, opus, read-only, $2.83), 2026-12-14, recorded by
the lead in cycle 11. It checked the code at `origin/agent/c2-w1e-v2` `bf3da020` (main
plus #189) without running the app or the tests. "Done" below means the code exists and is
wired up, not that it was checked on a device. Where this file and the "partial" notes in
`docs/PROJECT_STATUS.md` disagree, this file is newer.

## 1. Gaps already closed in the code

- **P1-12:** all three copy forms exist (`copy_form.dart`).
- **P1-14:** margin marks, the pinch gesture and tap targets are wired into the reader; the
  position bar opens go-to; RD-17's surah facts sheet exists (`surah_info_text.dart`).
- **P1-15:** the setup has its display-mode and recitation steps (D-224); the report sheet
  sends mail and opens from the mini ayah sheet and the source-details sheet (D-127).
- **P1-22:** a screen reader can reach an ayah marker (`reader_block.dart:104`).
- **P1-23:** the reader golden test exists.
- **P1-26:** the base pack is bundled through `HOLYQURAN_BASE_PACK` (D-206), so the home
  alert can show.
- **P1-27:** AU-01 rows can be chosen (D-227); `fileMissing` and `playbackFailed` are
  shown (D-219).
- **P1-28:** AU-03 has a default; AU-09 has its unlimited option (#146); AU-17 "add to
  queue" exists; AU-07 and AU-08 (sleep timer, stop-after) are built in
  `sleep_sheet.dart`. PHASE1 §4 and the code comments swap the two IDs against the PRD.
- **P1-30:** `TafsirRepository` is provided.
- **P1-31:** "play from this ayah" exists on the mini ayah sheet.
- **P1-32:** SY-02 word highlighting is built (W1e, D-242); a phone check is pending.
- **P1-33:** the recitation storage bar exists.
- **P1-40:** installed packs are listed.
- **Met in the code:** WQ-01, RD-12, RD-15, RD-16, AU-04, AU-12–16, AU-22, AU-23, NF-12
  (setup), NF-15, NF-19, OF-05, OF-07.

Out of Phase 1, not gaps: the word sheet's word-level fields (LX-02…10, Phase 3; Phase 1
needs only the basic word sheet); surah-file timing (none of the four recitations is served
as surah files).

## 2. Gaps still open

"Buildable" means the source is `Ready`, the wording exists in `app_ar.arb` or the lead may
write it under D-128 (5) (interface wording only, never credits or religious text), and the
identity draws it.

| # | Requirement | What is missing | State |
| --- | --- | --- | --- |
| G1 | AU-05 controls | Stop and next/previous surah buttons missing from `PlayerPanel`; icons, repository methods and keys `playerStop`, `nextSurah`, `previousSurah` exist unused | Buildable (D-139) where the player board places them; otherwise an identity gap |
| G2 | AU-05 seek, elapsed time | No seek track for ayah-file plans (`player_view_model.dart:73`); no time shown | Seek within the ayah file buildable (extends D-135); the time format needs a string |
| G3 | AU-15 buffering | `PlayerState.buffering` set, no UI reads it | Needs a word (lead) |
| G4 | AU-09 spoken counter | `repeatCounter` unused; nothing announces the count | Buildable |
| G5 | AU-02 ranges | Only single units; `AyahSpan`, `SurahSet`, `ToEndOfMushaf` have no UI; `rangeFrom`, `rangeTo` unused | Ayah-to-ayah, page-to-page buildable; two labels (lead) |
| G6 | AU-17 empty queue | `queueEmpty` unused | Buildable |
| G7 | AU-01 riwaya line | Catalogue has no riwaya name; `recitationDownloadedLine` unused | Needs a catalogue field (lead decision), value from the pack manifest |
| G8 | AU-24 reciter's basmala, isti'adha | Locator returns null for `BasmalaFile`, `IstiadhaFile` (omitting is compliant) | Investigation buildable; serving needs the files and a pack version |
| G9 | OF-02 stop/pause for tafsir, text packs | `pack_row.dart:51` gives a downloading row no action | Buildable (`resourceStop`, `resourceResume`) |
| G10 | OF-03 used/free figures | `storageSummary` unused | Buildable |
| G11 | OF-04 Wi-Fi only | Tafsir downloads hard-code `wifiOnly: false` | Buildable |
| G12 | OF-06 update, rollback | `resourceUpdate` unused; `rollback` has no UI | Update buildable; rollback needs a label and confirmation (lead) |
| G13 | TF-07 tafsir search | `provideTafsirSearch` never called; `searchModeTafsir` only in the gallery | Buildable (six tafsir packs published) |
| G14 | TF-10 tafsir share | `ShareService` shares images only | Buildable with `tafsirCopyFormat`; the credit must be D-190's |
| G15 | LV-01 first-run redirect | `startup_redirect.dart:19` `_firstRunSetupEnabled = false` | Buildable |
| G16 | LV-04 "always show" line | `levelAlwaysShow` unused; no route flag | Buildable |
| G17 | D-133 in-memory notice | `userDataNotSaved` only in the tafsir picker | Buildable |
| G18 | UD-05 note on the ribbon | Nothing in `bookmark_ribbon.dart` | Buildable if the Mushaf board draws it; otherwise an identity gap |
| G19 | NV-05 context sheet line height | `context_sheet.dart:74` has 2.3, board 2.2 | Buildable |
| G20 | RD-14 ayah cards in lists | Search and bookmark cards unverified against the board | Check first, then fix |
| G21 | SH-01 copy several ayat | No code, no string, no identity drawing | Blocked: identity and string |
| G22 | SH-02/03 1:1 card | Built, not offered | Closed by D-170 |
| G23 | Stand mode entry (D-152) | `setStandMode` has no caller; no string | Blocked: identity gap |
| G24 | AU-20 play one word | No code; registry row 6 `Verify` | Blocked: row 6 and a string |
| G25 | WQ-02, WQ-03 | Row 19 `Verify` (B0.8) | Blocked: source |
| G26 | UD-01 «تفسير» category, user colours | O-14 | Blocked: owner |
| G27 | NF-07, NF-21 | O-18 | Blocked: owner |
| G28 | NF-04, NF-09 measurement; NF-06 size | No audio-start or 60-minute locked scenario; nothing measures size | Harness and size report buildable; figures need devices |
| G29 | NF-01/02/03/05, AX-01…09, NF-10/11/17/18, NF-20 device runs; icon and splash; D-182's listening check | Code and harness exist | Device checks |
| G30 | O-01 application id, O-11 signing and store | Placeholder id, debug signing | Blocked: owner |
| G31 | Page mode: RD-03, RD-04, page parts of RD-05/07/10/11, the setup's second mode, page-turn following and performance | No `pages` pack kind, no page reader | Blocked: B0.3 (section 4) |

## 3. Buildable tasks

Each is one agent, base `main`, ending with `dart format .`, `flutter analyze` and
`flutter test --exclude-tags golden test tools/gen/test`. UI tasks get `code-reviewer` and
`identity-auditor`; others `code-reviewer`. Each reports its pending human checks.

### Wave 0 (parallel; files do not overlap)

- **L0 — lead.** Word under D-128 (5), and record in S1's task: the player time format
  (elapsed / total), a buffering word, a rollback action and its confirmation, labels for
  "set of surahs" and "to the end of the mushaf". Fix the AU-07/AU-08 swap in
  `docs/plans/PHASE1.md`.
- **S1 — ui-builder, strings batch 3 ($3–5).** L0's keys exactly, with descriptions, in
  `lib/l10n/app_ar.arb` and the generated localisations; `phase1_strings` test lists them
  and A6's three missing keys. D-128 (5), D-115.
- **D1 — data-builder ($6–8).** `TafsirSearchRepository` through `provideTafsirSearch`
  (`lib/config/providers/search_providers.dart`); `ShareService.shareText` with its fake,
  privacy guard still passing; a `wifiOnly` argument on the pack-install path the resources
  view model can pass. D-145, D-150, D-151, D-158 (4). Done: a synthetic tafsir pack returns
  matches through the provider graph; `shareText` unit-tested; `test/guards/` pass.
- **A1 — audio-builder ($8–12).** Position and duration within the current ayah file and
  seek within it for ayah-file plans (AU-05; extends D-135); expose `buffering` and the
  current repeat count. Files: `player_repository.dart`, `lib/domain/models/player_*`,
  `audio_engine_service.dart` if needed. D-112, D-135, D-152, D-242 (3). Done: a seek keeps
  ayah events and the spoken range consistent; the repeat count follows D-204; tests include
  seek during repeat and at speed 1.5.
- **C1 — content-engineer ($5–8).** `tools/release/apk.sh` prints and saves the APK and
  base-download size against NF-06 (PRD §11) and fails above it; a report of whether each
  pinned everyayah folder holds the reciter's own basmala and isti'adha (AU-24), report
  only; a proposed catalogue field for the riwaya name from each pack's manifest (G7), no
  format change. D-206, D-213, D-215.
- **E1 — test-engineer ($6–10).** NF-04 (audio start) and NF-09 (60 minutes locked, with a
  README protocol) scenarios in `integration_test/perf/`; an OF-07 test (deleting a pack
  keeps bookmarks and notes) that fails against a mutant deleting user rows; a findings
  table comparing search-result and bookmark cards with the board's ayah card (G20), report
  only. D-156, D-157.

### Wave 1 (U1 after S1 and A1; U2 after S1 and D1; U3 after D1; U4 any time)

- **U1 — ui-builder, player completion ($10–12).** G1–G6 in `lib/ui/features/listen/**`,
  `player_panel.dart`, `mini_player.dart`. D-135, D-139, D-140 (2), D-204, D-219, D-227.
- **U2 — ui-builder, resource manager completion ($8–10).** G9–G12 in
  `lib/ui/features/resources/**`, every state in the gallery. D-137, D-151, D-155,
  D-227 (3), D-242 (2) (timing packs stay hidden).
- **U3 — ui-builder, tafsir in search and share ($8–10).** G13, G14 in
  `lib/ui/features/{search,tafsir}/**`, `lib/ui/core/tafsir/**`; stop and report if the
  credit is not the manifest's source line. D-145, D-150, D-190, D-228.
- **U4 — ui-builder, level, first run, notices, reader nits ($10–12).** G15–G19 in
  `lib/routing/**`, `lib/ui/features/{onboarding,settings,bookmarks,start}/**`, the context
  sheet, `bookmark_ribbon.dart`, `block_margin.dart`. D-127, D-133, D-134, D-136, D-146,
  D-147, D-151. G18 only if the Mushaf board draws it.

### Wave 2

- **U5 — ui-builder ($5–8):** the RD-14 cards from E1's findings (G20).
- **D2 — data-builder, then content-engineer ($6–10 each), only if C1 finds the files:**
  the catalogue's riwaya field (new catalogue format, with a decision), then the locator
  serving the reciter's basmala and isti'adha (G7, G8).
- **E2 — test-engineer ($8–10):** critical-path flows for tafsir search, tafsir share,
  range play with seek and first run; the whole suite.
- **Lead:** whole-branch review and audit; an APK with an Arabic check list for one device
  session covering G29.

## 4. B0.3 page mode

Page mode belongs to M1.5 and to the Phase 1 gate (RD-03, RD-04); it is the largest piece
left. Row 3 of `docs/SOURCES.md` is `Ready`, but `RIGHTS_REGISTER.md` still lists the
KFGQPC page fonts ("still to confirm") and QUL's layout terms ("to confirm per resource
when fetched") as open, and `SOURCES.md` requires both before a pages pack is built.
Nothing is fetched or pinned; spike S2 has not run; no `pages` pack kind exists (D-110 left
it proposed). Order once settled:

1. **B0.3 — content-engineer ($6–10):** pin the 1421H page fonts and QUL layout by SHA-256
   in `tools/release/sources.json`; a `docs/content/` note; a check that every page has 15
   lines and each line's first and last word maps to KFGQPC word ids, any mismatch stops
   the build. Fonts never enter Git (D-206 (2)).
2. **S2 — ui-builder spike ($10–12):** 604 pages from the fonts and layout, pinch zoom to
   4×, memory measured; throwaway code under `spike/`.
3. **Lead:** the pages format (extends D-110): font per page, line table, word ids.
4. **P-1 — content-engineer ($10–12):** `pack.py pages` with its verifier; a signed Release.
5. **P-2 — data-builder ($8–10):** the `pages` kind in the installer, catalogue and a page
   repository.
6. **P-3 — ui-builder ($12, maybe two runs):** the page reader with RD-11 swipe and reduced
   motion (D-097), RD-07 zoom and pan, RD-05 in page mode, RD-10 both orientations.
7. **P-4 — ui-builder ($6–8):** RD-04's mode switch keeping the ayah; the setup's second
   choice; «وضع الصفحة» worded by the lead.
8. **P-5 — audio-builder ($6–8):** page turn while following the recitation.
9. **P-6 — test-engineer ($6):** a page-turn performance scenario.
10. **Human check:** 60 pages compared with print.

## 5. Order

1. Wave 0: L0 then S1; D1, A1, C1, E1 together.
2. Wave 1: U1, U2, U3, U4 in parallel.
3. Wave 2: U5, D2, E2; review, audit, an APK and the device session.
4. B0.3 in parallel once its question is settled.

Merge S1 before U1 and U2, D1 before U2 and U3, A1 before U1; image-carrying pull requests
last.

**Gate 1** (PRD §12.2, `docs/IMPLEMENTATION_PLAN.md`): every item of section 2 closed or
moved by a recorded decision under §12.3; every G29 device check done; O-01, O-11 and O-18
answered; the owner's sign-off; tag `phase-1-complete`. The gate suggests at least five
recitations; there are four.

## 6. Questions the plan raised

Page-mode rights (KFGQPC page fonts, QUL layout terms); four recitations at the gate; where
stand mode's entry goes and its name; crash reporting (O-18) for NF-07 and NF-21; WQ-02 and
WQ-03 if row 19 is not ready at the gate; a selection pattern for copying several ayat
(SH-01); approving word timing (row 6) and AU-20. Under D-203 these go to an expert
decision; the answers are recorded in `docs/DECISIONS.md`.
