# Project status

Keep this file true. Update it with the work, in the same branch, every session
(`session-handoff` skill). If it disagrees with Git, Git is right and this file is
corrected first.

## Snapshot

| | |
| --- | --- |
| Updated | 2026-12-15 (lead cycle 25) |
| Phase | 1 — opened before Gate 0's content items by the owner (D-099). Phase 0's engineering is merged |
| Stream A — app | Phase 1 runs as the 40 tasks of `docs/plans/PHASE1.md`. **All 40 merged** (P1-35 as #91, 2026-11-09), of which 20 are partial (P1-12, P1-14, P1-15, P1-17, P1-22 to P1-34, P1-36, P1-37, P1-40). The composition root is wired (#72, D-151). **A local test copy with real text runs on the owner's phone (`HANDOFF.md` section 0); no real content is in `main` or any APK built from it** |
| Stream B — content | In progress, by the planning session and the owner |
| Working branch | One branch per task (`agent/*`), worked by agents in GitHub Actions (D-159) |
| Last session | 2026-12-15, twenty-fifth cycle of the autonomous lead: closed #248 (cycle 24's records, behind main, carried by this records branch); no owner results from `apk-0.5.0` in #130; no run started; **the lead paused itself with `finish`** so that idle cycles stop spending the last ~$16 of the cap, which stays for fixes from the owner's phone results; see "Next actions — stream A". Before that, 2026-12-15, twenty-fourth cycle of the autonomous lead: merged #244 (P-6's rest: page-drawing guards and the `page_turn` scenario, D-281), so B0.3's tasks P-1 to P-6 are all merged; closed #247 (cycle 23's records, carried by this records branch with D-280 to D-282); no new work started, the last ~$16 of the cap kept for the owner's `apk-0.5.0` results; see "Next actions — stream A". Before that, 2026-12-15, twenty-third cycle of the autonomous lead: merged #245 (cycle 22 records) and #243 (D-280, page mode governs every way into the mushaf); D-281 (page turning measured, amends D-157), D-282 (declining the pages download; an unplaced ayah); merged #246 (decline from the tab root, D-282 (2)); **published `apk-0.5.0`** (page mode); #244 (P-6 rest) in its last short review; see "Next actions — stream A". Before that, 2026-12-15, twenty-second cycle of the autonomous lead: merged #241 (APK pin 0.5.0 build 8), #239 (P-4: mode switch, pages download prompt, catalogue-3, RD-12 in page mode) and #242 (D-277, recitation line in page mode); D-277 to D-280; PRD §7.2, RD-03 checks and SY-01 amended; #243 (Back and links in page mode, D-280) and #244 (P-6 rest) in flight; see "Next actions — stream A". Before that, 2026-12-15, twenty-first cycle of the autonomous lead: merged #235 (`catalogue-3` builder), #234 (P-3, the page reader), #237 (its test gaps) and #238 (P-5, recitation follow in page mode); **published the signed `catalogue-3`**; D-274 to D-276; P-4 (mode switch, download prompt) awaiting main's merge and its final review; see "Next actions — stream A". Before that, 2026-12-15, twentieth cycle of the autonomous lead: merged #230 (P-2, the pages reader), #233 (D-270, one refusal set and an operator limit), #232 (P-6, the pages integrity suite); **published the signed pages pack `pages-kfgqpc-1441-1`** (604 pages, 30 parts, 54 MB, the integrity suite passed on the real pack); D-270, D-271; P-3 (page reader) built and in final review, `catalogue-3` script in flight; see "Next actions — stream A". Before that, 2026-12-15, nineteenth cycle of the autonomous lead: the owner raised the total cap to 599 USD (D-224 (1)); merged #228 (format 5, the `pages` pack spec); D-267 (stand mode), D-268 (format 5, D-265's condition, the pages credit); P-1 and P-2 of B0.3 and SY-05 in flight; see "Next actions — stream A". Before that, 2026-12-15, eighteenth cycle of the autonomous lead: merged #223 (overlapping-rollback test, OF-06) and #224 (pin 0.4.1); published `apk-0.4.1`; see "Next actions — stream A". Before that, 2026-12-14, seventeenth cycle of the autonomous lead: merged #220 (cycle 16's records) and #221 (OF-06, a queued second rollback no longer shows the failure alert); see "Next actions — stream A". Before that, sixteenth cycle of the autonomous lead: merged #219 (OF-06 rollback fixes, #211's should-fix); D-266; see "Next actions — stream A". Before that, fifteenth cycle of the autonomous lead: `apk-0.4.0` failed at `apk.sh` step 1 (stale pin test), fixed by #217, published and hash-checked; see "Next actions — stream A". Before that, fourteenth cycle of the autonomous lead: merged #210, #211 (U1 + U2, ported together); D-265 (pages encoding); S2c spike; `apk-0.4.0`; see "Next actions — stream A". Before that, thirteenth cycle of the autonomous lead: merged #204 (flaky streaming test), #200 (U4) and #207 (U3, ported from #199); U1 (#208), U1 (#201), U2 (#205) in final review; D-251 to D-255, D-261 to D-263; B0.3 re-planned from D-260 (`docs/plans/B03_PAGES.md`), S2a measured the 604 pages (marks match hafsData; pack about 90 MB); see "Next actions — stream A". Before that, twelfth cycle of the autonomous lead: merged #192 (A1), #195 (S1), #197 (C1), #198 (E1); U3, U4, U1 built and in review; D-247 to D-250; see "Next actions — stream A". Before that, eleventh cycle of the autonomous lead: merged #190, #189 (C2 + W1e); `apk-0.3.0`; `docs/plans/PHASE1_GAPS.md`; D-243 to D-245; S1, A1, D1 built and in review; B0.3 blocked on page-mode sources; see "Next actions — stream A". Before that, tenth cycle of the autonomous lead: merged #186, #184 (B0.7), #183 (D-224 follow-ups); Releases `tafsir-ziydia-{183,276,440,471,473,514}-1`, `catalogue-2` (12 packs), `apk-0.2.1`; D-241; #187 (D-240 picker pieces); D-242; C2 + W1e built (#188), being ported; see "Next actions — stream A". Before that, 2026-12-13/14, ninth cycle of the autonomous lead: D-224 (2) fixed (#181) with follow-ups; W1c (#180) and W1d (#182) ported and merged; Releases `timing-*-1` and `catalogue-2`; D-227, D-228; see "Next actions — stream A". Before that, 2026-12-11, seventh cycle of the autonomous lead: merged #169, #170 (A8); D-221 (W1 plan), D-222; merged #171 (W1a); W1b built, in review; see "Next actions — stream A". Before that, sixth cycle of the autonomous lead: merged #166, #165 (A5), #163 (A6), #168 (A7, D-220), #167 (C1); Releases of the three remaining recitation packs, `catalogue`, `apk-0.2.0`; see "Next actions — stream A". Before that, fifth cycle of the autonomous lead: merged #160 (cycle 4 records), #159 (R3), #158, #146 (AU-09 display), #164 (K2); Releases `text-hafs-kfgqpc-2` and `apk-0.1.1` (search); D-217 to D-219; see "Next actions — stream A". Before that, second cycle of the autonomous lead: merged #141 (T9), #139 (SH-01), #147 (T10), #145 (T3; the real KFGQPC pack builds and passes the app's integrity suite); D-207 to D-209; see "Next actions — stream A". Before that, the same day, first cycle of the autonomous lead (issue #130): merged #131 (AU-09/AU-17, from #119) and #135 (D-198 T2, from #126); expert decisions D-204, D-205; the first-release plan D-206 (`docs/plans/FIRST_RELEASE.md`); see "Next actions — stream A". Before that, the same day, cloud session: the new Console key works (D-202); the owner handed the project to an autonomous lead in GitHub Actions with a 199 USD cap (D-203), followed in issue #130. The cloud session wrote the lead and release workflows and stopped. Before that, 2026-11-20, local lead: base text is KFGQPC (D-195, D-198); D-196 to D-200 under the owner's delegation; merged #116, #125, #114, #123; open #115, #117 to #122, #124, drafts #126, #127 (see "Next actions — stream A"). Before that, 2026-11-06 to 2026-11-11, local lead |

## What is in the repository

- The Flutter app (package `holyquran`, Flutter 3.47.9 pinned, D-154, placeholder id
  `com.example.holyquran`, six platform folders of which only Android and iOS are
  built): an Arabic, right-to-left app whose Phase 1 screens are built on the
  design system and tested on synthetic packs. **It ships no Quran text, recitation or
  tafsir yet:** `assets/` holds fonts and licences, `bundledBasePack` is null, and there
  are no manifest keys, catalogue address or recitation locator. `lib/ui/core/theme/` (generated tokens and ramps, the four
  themes, follow-system dark), `lib/ui/core/widgets/` (the 13 widgets of M0.2, the 19 of M0.5,
  `SurahName`, `Pressable`, `PlayerButton`, `AppIconTile`, `RevealOnFocus`, and the
  generated icon paths), `lib/ui/core/tab_shell.dart` with the identity's
  `TabBar`, a debug-only gallery at `/gallery` (More tab, debug builds) in
  six parts (D-086), `lib/ui/core/l10n/` (Arabic-Indic digits, ayah and times counts), `lib/l10n/app_ar.arb`.
  Fonts and OFL texts in `assets/`.
- The domain core and pack reader (M0.3): `lib/domain/models/` (addresses, ranges,
  `PackText`, manifest, verified pack, surah info, word spans, edition map, pack
  failures, reading theme), `lib/utils/result.dart`, and `lib/data/` (manifest
  parser, signature seam, file service, the read-only `PackDatabase`, the pack and
  text repositories). Synthetic pack builder and independent reader in
  `testing/packs/`. The integrity suite in `test/integrity/`.
- About 1,690 tests: 1,631 that run anywhere (unit, widget, integrity, guards for
  fonts, imports, literals, design numbers, type rules, contrast, pack text, pack
  writes) and 57 golden tests with 168 images made on `ubuntu-24.04`. No content pack
  or feature yet.
- Tooling: strict `analysis_options.yaml` (D-046); CI in `.github/workflows/ci.yml`
  (D-043), with hand-started tasks `apk` (D-049) and `goldens` (D-056, D-059); the
  token and icon generator `tools/gen/` (D-054); the cloud-session setup hook
  `.claude/hooks/session-start.sh` (D-048). Milestone plans in `docs/plans/`. The
  pack format, version 1, in `docs/CONTENT_PACKS.md` (D-064), with the planning
  session's review and the two changes it asks for (D-077).
- `docs/` — PRD export, plan, architecture, design-system mapping, sources, rights
  register, decisions, workflow, Zaydi-library notes, the prompts for starting a
  session.
- `design/` — the approved identity: design system (tokens, 31 components, fonts in
  WOFF2 and pinned TTF), the ten identity boards, and a script that builds offline
  previews of both.
- `.claude/` — eight agents, five project skills, twenty vendored official Flutter
  and Dart skills, the SessionStart hook. `.mcp.json` — the Dart and Flutter MCP
  server.
- `tools/ziydia/` — the extraction tool for the Zaydi Library, and the ayah linker
  `ziydia_link.py` with its tests (135, run by hand: Python, no Flutter).

Not in the repository: any content pack; any Quran text as data (the PRD and the
design files show a few sample words and ayat as illustration, never to be copied);
raw extraction output; signing keys. The 13 logo SVG files are in
`design/design-system/assets/Logos/` (hashes in `design/README.md`).

## Done

- **PRD** complete: 49 raw requirements analysed into 21 modules with IDs, acceptance
  criteria, five phases with gates, source registry, deferred features. Exported at
  revision 151 to `docs/prd/PRD.ar.md`.
- **Sources**: the owner holds written permissions for every source that needed one
  (D-012). Registry: 9 ready, 9 awaiting our own verification, 1 deferred.
- **Identity** copied into `design/`. App fonts pinned and verified identical to the
  identity's (D-026). The rules for reproducing it are fixed (D-032).
- **Zaydi Library**: category index of 39 books; the eight first-release books
  extracted completely and checked (183, 471, 473, 514, 737, 165, 276, 440: about
  6,500 pages; results in `docs/content/ZIYDIA_LIBRARY.md`); structure of book 466
  inspected (fixed sub-headings, including النزول).
- **Project foundation**: this document set, agents, skills. Reviewed twice by an
  independent agent; its findings were applied before the merge.
- **M0.1 Repository and tooling** (pull request #2): environment recorded, Flutter
  pinned, kickoff answers applied (D-040 to D-045), strict lints, the Arabic
  five-tab shell, single ARB file, CI (Android build by hand, D-049), README, cloud
  setup hook. Logo files fetched from the identity artifact; the repository's copy of
  the identity verified byte-identical to the live artifacts. Pending: launch on an
  Android device (below).
- **M0.2 Design-system foundation** (pull request #3): generated tokens and icons,
  four themes and follow-system dark, fonts with hash guards, the three type answers,
  13 widgets, the debug gallery, golden images in four themes made on the golden
  platform, contrast and code guards; owner decisions D-050 to D-053 and D-058;
  engineering decisions D-054 to D-057, D-059, D-060. Reviewed by `code-reviewer`
  and `identity-auditor`, findings applied. Partial: the page size of `QuranText`
  does not centre its last line (S1, M1.2). The owner saw the gallery images in the
  four themes and approved them as matching the identity on 2026-10-07. Pending: the
  device checks below.
- **M0.3 Domain core and pack reader** (pull request #4): `QuranAddress` and
  `QuranRange` (D-063); pack format v1 in `docs/CONTENT_PACKS.md` (D-064); manifest
  parsing and verification with SHA-256, the signature as a seam that reports "not
  checked" (D-065); one read-only, immutable SQLite file per pack through `sqlite3`
  (D-061); `PackText` with its guards, replacing D-036 (D-062); `Result` and the
  sealed pack failures (D-066); the integrity suite on three targets (D-067).
  `QuranText` takes `PackText`; a display test proves that every ayah of a synthetic
  pack reaches it byte for byte. Golden images unchanged. Reviewed by
  `code-reviewer`; its findings were applied (schema check on open, word-span
  checks, pack location, source rules) or carried to M1.2, M1.4 and M1.5
  (`docs/plans/M0.3.md`). Pending: the checks below.
- **M0.4 Spikes, part 1** (pull request #6; plan `docs/plans/M0.4.md`; D-068 to
  D-072, owner answers on where spike code lives, one profile APK, Android 8.0 and
  iOS 15, the page mark inside the line). Spike code was built in `spike/`, run on
  Linux and in CI, and removed before the merge; it is kept at `be4fbc2` (the APK was built from `be7aed9`) (D-068).
  - S1 (`docs/spikes/S1-surah-rendering.md`): the Tanzil file read strictly on the
    CI runner gives a pack that passes the whole integrity suite, reproducibly; the
    font covers every code point; a surah-mode text block with markers, word
    hit-testing, highlights, last-line centring and page blocks. Findings for M1.2:
    SkParagraph reorders inline placeholders on right-to-left lines (worked around);
    ink leaves its line band, so nothing is clipped; Amiri Quran shapes a word by the
    word before it, so no line is laid out alone; a pause mark can start a line cut
    off from its word, which M1.2 must prevent without changing the text; 4,578
    letterless tokens (input to D-038).
  - S5 (`docs/spikes/S5-downloads.md`): resumable downloads, verify then activate,
    rollback, against a local server with faults.
  - S3 (`docs/spikes/S3-background-audio.md`): background playback of a generated
    tone with lock-screen, notification and headset controls.
  - The profile APK for every pending device check (D-069) is the artefact
    `holyquran-spike-apk` of CI run 68 (`actions/runs/37602557411`), kept until 2027-01-05.
  - Partial: everything on the device (below); S2, S4, S6, S7 and the S3 highlight
    part are not started.

- **Pack format reviewed by the planning session** (pull request #7): format
  version 1 accepted with two changes for stream A to apply, a `mark` table and
  `sources[].options` (D-077); P1 to P7 answered in `docs/CONTENT_PACKS.md`; the word
  and mark rule (D-078), the Tanzil file of the base pack (D-079) and a signature
  scheme (D-080) proposed. The answers that rest on the published structure of the
  Tanzil and KFGQPC files, not on the files themselves, are marked so; the pipeline
  checks them in B0.2.

- **Ayah linker for the Zaydi Library** (pull request #8): `tools/ziydia/ziydia_link.py`
  links books 183, 514, 276 and 471 from what each book prints, and checks the
  quotation each link rests on against the text of the Quran as book 514 prints it
  (D-081, D-082). 183: 2,721 linked passages, 2,647 confirmed by the check. 514:
  5,488 and 5,306. 276: 123 of 146 items, 116 confirmed. 471: 302 of 361 items, 291
  confirmed; much of that book can be linked to a surah only. Partial: no link has
  been seen by a reviewer or compared with a printed copy; the step that applies a
  reviewer's corrections is not written.
  The honorific codes were recounted from their markup: sixteen, not eleven. PRD §5.5
  updated and re-exported at revision 147. An independent agent reviewed the tool in
  two rounds and its findings were applied; what it verified, and what it did not, is
  stated in `docs/content/ZIYDIA_LIBRARY.md`, "Results".
- **Pack format review applied** (pull request #9, D-083): the `mark` table with
  `counts.marks` and `sources[].options` of D-077 are in `docs/CONTENT_PACKS.md`, the
  manifest parser, `PackDatabase`, the text repository (`MarkSpan`; word and mark
  spans checked together on a surah's first read), the synthetic pack builder and
  the integrity suite (marks, gaps made only of U+0020, words with a letter and marks
  without one, options).

- **Books 473 and 440 linked** (pull request #11, D-090). 473: 2,443 linked
  passages, 2,357 confirmed by the check; the surah comes from the book's own order
  (1, then 114 down to 2), and nearly half of its explanations print no ayah number
  and stay linked to the surah only. 440: 244 of 250 questions linked by the footnote
  that names the surah and ayah, 200 confirmed (37 quotations are too short to
  compare). Books 737 and 165 get no profile: from what they print they cannot be
  linked to ayat. An independent agent checked both profiles; what it verified is in
  `docs/content/ZIYDIA_LIBRARY.md`, "Results". PRD §5.5 re-exported at revision 151.

- **M0.5 Remaining design-system widgets** (pull request #10; plan
  `docs/plans/M0.5.md`; D-084 to D-089 and D-091). Foundations: `QuranText` colour
  roles and card form, `SurahName` (surah names travel as `PackText`), `SurahHeader`
  on `PackText`, `Pressable`, `timesCount`, the gallery's sample producer. Nineteen
  widgets: `AyahRow`, `SurahListItem`, `Tag`, `Stepper`, `ProgressBar`, `MiniPlayer`,
  `ContinueCard`, `ResourceRow`, `ReaderPlayerBar`, `WordSheet`, `SearchField`,
  `ModeChips`, `SearchSummary`, `SearchResult`, `HomeHeader`, `HomeDoor`,
  `ContinueListeningRow`, `ShareCard` (emerald, paper and night, 4:5) and `Splash`.
  The gallery shows them in five sections, one golden image per section per theme. Contrast pairs for every new colour pair; a test that the widgets draw
  a synthetic pack's bytes unchanged; the ramp allow-list kept current. `Match`,
  `ContextSheet` and the copy sheet moved to M1.2, M1.3, M1.8 and M1.6 (D-088). Built
  from two accounts: the first wrote the plan, 0a, 0b and batches A, B and D; the
  second finished batch C and steps E to G. `code-reviewer` and `identity-auditor`
  read every batch until both passed it; their findings were applied (`b815f96`,
  `ecb71f6`, `b8e671d`, `6871ead`) and the readings recorded in D-091. Golden images
  by CI runs 103 and 110. The owner confirmed D-089 and D-091 on 2026-10-11.
  Pending: the checks below.

## In progress

**M0.4 is complete** (part 2 on `claude/great-hamilton-9n23mt`, pull request #14). The
owner ran the device session on 2026-10-12 with the APK of CI run 38190527706 and
reported every check done and ready (no measurements sent); D-096 and D-097 close S4
and S7. The spike code is deleted in the cleanup commit; the last commit holding it is
`25d684c`. The M0.4 part 1 and M0.5 device checks were covered by the same session.

**Phase 1 is open (D-099)** and planned in `docs/plans/PHASE1.md` with one task text
per task in `docs/plans/tasks/`. Requirements whose registry rows are not `Ready` stay
unbuilt.

**Resumed 2026-10-28 from a local session (D-128).** Merged since: #54 (status and
D-128, D-129), #55 (the suite runs on Windows: `.gitattributes` LF, the generator's
`dart format` through a shell, separators, closed packs), #44 (P1-12, below), #51 (P1-15, below), #50 (P1-28, below).

- **P1-12 merged (#44), partial.** Copy sheet with the board's preview (Share.dc.html
  l.54) drawn from the pack, `QuranText.quoted` and `SurahName.span` (D-130); share
  sheet and 4:5 share card with PNG export at 1080 px; clipboard and share services
  provided in `share_providers.dart`. Partial: one copy form (the other two wait for
  P1-38 to add their Appendix B formats); 4:5 only, no size choice (D-089 (2): the
  owner sees 1:1 and 9:16 first); the share sheet's states are not in the gallery;
  SH-01's clause on copying several consecutive ayat, each with its number, has no
  task yet. Reviewed by `code-reviewer` (twice) and `identity-auditor` (twice).
- **P1-15 merged (#51), partial.** Settings screen (level, theme, follow-system),
  first-run setup frame with its level step, report sheet (address, pack id, version
  and source on one line), More hub. The user database and the settings repository are
  provided from `user.sqlite`; if it cannot be read the app starts on in-memory
  defaults and leaves the file untouched (D-133); Android keeps it out of backup
  (D-133; before user data is wired, a failed settings read must also put the user database in memory); More shows only entries whose screen has a route (D-134). RD-08 and LV-02
  are met in the app (visual checks pending); LV-01 partial (the first-run redirect is
  off until the continue button has wording); LV-04 not met. Follow-ups: LV-04's route
  flag in `routes.dart`; the setup's strings, continue button and redirect switched on
  (no task owns `startup_redirect.dart` before P1-26); the display-mode step with one
  choice (D-127, D-134), the recitation step hidden until a recitation is `Ready` (D-136); the mail send action of «أبلغ عن خطأ» (D-127); a shared
  sheet-frame widget (word, copy, report and player sheets each copy `.qk-sheet`);
  `LevelSwitch` and the theme switch at 320 wide and 200% (P1-35); user-data screens
  saying when the database is in memory (D-133). Reviewed by `code-reviewer` (once, then fixes) and
  `identity-auditor`.
- **P1-25 merged (#52), partial.** Resource manager at `/more/resources` with tafsir
  and riwaya sections, download, delete, re-download and update states, storage bars,
  the integrity alert, and the first-use tafsir sheet (D-137). OF-01 partial
  (recitations go to P1-33; page-mushaf, tajweed and linguistic packs have no kind
  yet); OF-02 partial (no stop or pause; the size, source and version line is met);
  OF-03 partial (bars met; the free and used figures need the new strings); OF-06
  partial (the change summary shows; no update word or action; no rollback); TF-06 as
  far as the installer allows. The installer is wired into `lib/config` by #72 (D-151). Follow-ups in
  D-137. Reviewed by `code-reviewer` and
  `identity-auditor` (twice).
- **P1-38 merged, the second batch of strings.** 83 keys in `lib/l10n/app_ar.arb`: 38 from
  Appendix B as the owner approved them (D-128 (4)), 45 worded by the lead (D-128 (5);
  the table is in `docs/plans/tasks/P1-38-strings-owner-batch.md`). Checked by script
  against the plan and the task, character for character. They unblock the setup's
  prompts and continue button, the report sheet's send and note, the integrity alerts,
  the go-to errors, the player's stop-after, sleep timer, unlimited repeat and
  add-to-queue, the resource manager's update, Wi-Fi, space and size lines, and the
  empty states. Not worded: source credits (D-128 (6)), copying several ayat, gallery
  titles, the sources screen's headings. For the owner's optional look: the lead's
  wording (owner's linguist, when he wishes).
- **Player sheets reachable (#59).** `PlaybackPlanBuilder` provided by the Quran area with the
  index; `SheetNeeds` closes a sheet whose base-pack objects are absent; a graph test opens every
  sheet through the real providers (D-138). D-135's preconditions for P1-27 are met.
- Merged since: #56 (the gallery test sized to the gallery; D-136), #57 (P1-39, the eight
  project icons in the generator), #58 (P1-38), #52 (P1-25), #59 (player sheets reachable),
  #60 (`HANDOFF.md`), #53 (P1-27). A CI run after the bot's golden commit waits for approval
  (`action_required`); a push by the lead starts a normal run.
- **P1-27 merged (#53), partial.** Full player at `/listen` (the Screens2 emerald card:
  reciter card, surah and ayah, page, gold track, five buttons, range, repeat, speed and
  silence chips), the mini player above the tab bar through a `MiniPlayerSource` from the
  router, and the recitation picker at `/listen/recitations` (D-139). AU-06 met. AU-01
  partial (rows cannot be chosen yet; the riwaya is hidden until the catalogue names it,
  P1-33). AU-05 partial (no seeking until the plan carries timings, D-135; stop and
  next/previous surah wait for their buttons). LV-03 partly met (hidden for whole-surah
  plans without timing). Nothing can play in the app yet: the recitation locator in
  `lib/config/providers/audio_providers.dart` returns null until P1-33 wires it. Follow-ups
  in D-139: the player's ayah block (P1-32), elapsed time on the position line, the
  catalogue's riwaya name, wording for `fileMissing` and `playbackFailed`, buffering.
  Reviewed by `code-reviewer` (twice, the second opus) and `identity-auditor` (twice).
- **P1-28 merged (#50), partial.**
  Range, play-options, repeat, silence and queue sheets (D-135). AU-11 met; AU-02
  partial (ayah to ayah, several pages, a set of surahs and to the end of the mushaf
  need «من»/«إلى»); AU-03 partial (empty until something has played; the recitation
  chosen in the first-run setup will fill it); AU-09 partial (1 to 99 met; unlimited and
  the spoken counter not built); AU-17 partial (reorder and remove met; add not built);
  AU-07 and AU-08 not built. Follow-ups in D-135: the `PlaybackPlanBuilder` provider and
  a route test before any screen opens the sheets; timings in the plan; the sleep timer,
  stop-after, unlimited repeat and add-to-queue task. Reviewed by `code-reviewer` and
  `identity-auditor`.
- **P1-22 merged (#61), partial.** Reader targets and tap resolution by D-097's one rule, hit
  zones of 48, highlights (selected ayah, recited ayah with its filled marker, spoken word,
  search match) each with a frame or line besides colour, `InteractiveSurahSliver` and the
  pinch handler `ReaderPinchStepper` (D-141). AX-02 met for markers and marks (words keep the
  in-text exception of M0.4-5). Partial: the 6, 12 and 18 px taps on the synthetic pack only;
  the selected marker state (P1-23, D-140 (5)); no screen-reader route to a marker. Pending
  human check: how taps and pinch feel on a device. Follow-ups in D-141. Reviewed by
  `code-reviewer` (opus, twice; then a verification) and `identity-auditor`.
- **P1-14 merged (#63), partial.** The reader in surah mode: one scroll of whole surahs
  opened at an address and extended as it is read, the position bar, the surah header that
  opens «مقدمة السورة», the footer page number, the reading position saved per ayah, a
  stacked reader returning to the place read above it (D-142). Partial: margin marks
  (D-140 (1)), the pinch and P1-22's targets not wired into the reader, the position bar's
  go-to tap (D-140 (11)). Pending human checks: scroll feel, the bar under the status bar,
  screen-reader order on a device, and the position bar's «الحزب» against the reader board's
  «صفحة» (D-142 (5)). Reviewed by `code-reviewer` (opus, twice, and a verification) and
  `identity-auditor`.
- **P1-17 merged (#64), partial.** The surah, juz and hizb indexes with all 240 rubs and the
  «آخر قراءة» badge (NV-01, NV-02), the «اذهب إلى» sheet from a button under the index header
  with both digit systems and a sentence for each refusal (NV-03), and the ayah context sheet
  (NV-05) (D-143). Partial: RD-14's ayah cards in lists (P1-24, P1-29); the reader's position
  bar does not open go-to yet (P1-23); the context text's line height 2.3 against the board's
  2.2 (D-143 (5)). Pending human checks: the index, go-to and context sheet on a device.
  Reviewed by `code-reviewer` (opus; then a sonnet verification) and `identity-auditor`.
- **P1-40 merged (#65), partial.** The sources and licences screen under More: the base
  pack's and installed packs' sources as their manifests give them, the three fonts' OFL texts,
  and the link service (D-144). Partial: the installed packs are not provided yet, so only the
  base pack and the fonts show. Pending human checks: opening a link and reading the licence
  texts on a device.
- **P1-30 merged (#66), partial.** The tafsir reader `/study/tafsir/:address` and sheet
  `/sheet/tafsir/:address`: ayah by ayah, a passage over several ayat once with its range, the
  default book chosen from the downloaded ones, the source badge and details, and copy with
  attribution (D-145). Partial: TF-10 share (no text share in `ShareService`); `TafsirRepository`
  is not provided yet; the copy's credit wording waits on the owner. Pending human checks: the
  reader and sheet on a device with a real tafsir pack.
- **P1-23 merged (#67), partial.** Reader taps, long press, margin tap, pinch across surahs,
  the ayah toolbar, the selected marker, the bookmark ribbon with two-tap bookmarks and undo,
  margin marks over the edge, the position bar opening go-to, and keep-awake (D-147; the owner's
  answers in D-146). Partial: the ribbon's note indicator; no reader-screen golden. Pending human
  checks: how taps and pinch feel, the toolbar over the player bar, the margin marks covering the
  first words of a line (D-146 (2)), the focus ring and screen-reader order on a device.
  Reviewed by `code-reviewer` (opus, twice; then a verification) and `identity-auditor`.
- **P1-26 merged (#69), partial.** Start-up at the last reading position (RD-13), the listening
  position saved while playing and «أكمل الاستماع» on home (AU-16), the bookmarks door, and the
  base-pack integrity alert on home (D-148). Partial: the home alert cannot show in the app until
  the base pack is bundled (B0.2). Pending human checks: start-up, resume and the alert on a device.
  Reviewed by `code-reviewer` (opus; then a sonnet verification) and `identity-auditor`.
- **P1-24 merged (#68), partial.** The bookmarks and notes list at `/more/bookmarks` with order,
  filter, search and undo (UD-03), and notes on an ayah with tags in `/sheet/note/:address`
  (UD-04), on the compact search-result card (D-149; the owner's answers in D-146). Partial: D-133's
  in-memory warning on these screens. Pending human checks: the list, the note editor, drafts and
  undo on a device, in the four themes and at 200%; how faint the «حفظ» dot is in night.
  Reviewed by `code-reviewer` (opus; then a sonnet verification) and `identity-auditor`.
- **P1-29 merged (#70), partial.** The search screen at `/study/search`: scattered-words search on
  submit, chips from the forms the pack declares, matches painted from the pack's word offsets,
  a scope row (whole, surah, juz) with a number field, live counts, history with clear, and the
  study hub (D-150). Partial: TF-07 tafsir search, SR-02's phrase and whole-ayah modes, the 300 ms
  budget. Pending human checks: search on a device in the four themes and at 200%, TalkBack on the
  results and the scope, the 300 ms budget on a mid-range phone. Reviewed by `code-reviewer` (opus),
  `identity-auditor` (sonnet) and two verifications (opus, sonnet).
- **Composition-root wiring merged (#72).** `lib/config/` now provides user data (bookmarks,
  notes, tags, categories, listening position, search history, integrity log, keep-awake), the
  pack installer (started, Ed25519 verification, the base pack's id reserved), `BasePackGuard`,
  tafsir, search, address input, recitations and `FreeSpaceService`. The user database is checked
  once at start and any failure puts every area on one in-memory database, so a damaged file is
  never written (D-151, extending D-133 (1)). Not wired: tafsir search (TF-07). Pending human
  check: a start on a device with user data, an installed pack and the keep-awake setting.
  Reviewed by `code-reviewer` (opus) and three verifications (sonnet).
- **P1-32 merged, partial.** The reader follows the recitation: the recited ayah highlighted with
  its marker filled from the plan's ayah events, auto-scroll with «عُد إلى موضع التلاوة» after a
  user's scroll, the player bar in the reader in place of the mini player, and stand mode (hide the
  interface, follow, keep awake) (D-152). Partial: page-mode page-turn, SY-02 and surah-file timing
  (row 6), no entry point for stand mode (identity gap, asked of the owner). Pending human checks:
  the 250 ms highlight deviation on a device, following and the bar in the four themes and at 200%,
  stand mode keeping the screen on. Reviewed by `code-reviewer` (opus, twice), `identity-auditor`
  and two verifications (sonnet).
- **P1-31 merged, partial.** The word sheet at `/sheet/word/:address` (text tab with the word
  drawn from the pack at its stored offsets, tafsir tab while a tafsir is installed) and the mini
  ayah sheet at `/sheet/ayah/:address` (ayah, tafsir with its source, my notes, play from this
  ayah, report) (D-153). Partial: no word-level fields (no word-level source is `Ready`); the
  report sheet's send action; the audio section waits for a `Ready` recitation. Pending human
  checks: the owner's look at the mini ayah sheet and the «مركز الدراسة» label, both sheets on a
  device in the four themes and at 200%, NF-05's 200 ms on a device. Reviewed by `code-reviewer`
  (opus) and `identity-auditor` (sonnet).
- **The session of 2026-10-29 stopped on an authentication failure** (403, 08:57 on the
  owner's clock), which ended the agents of P1-34's review, P1-35, P1-36 and P1-37 in
  mid-work. Their worktrees were in the temp folder and are gone; every commit of those
  two days is on `main` or on a pushed branch (checked 2026-11-02). See `HANDOFF.md`.
- Work those agents had not committed was replayed from their transcripts on 2026-11-02
  and pushed as `wip` commits, not yet compiled or run: P1-33 `f573aa6`, P1-36 `475188b`
  (the whole harness, 21 files), P1-37 `1032347`. P1-34 lost nothing; P1-35 had written
  nothing. 27 unreachable commits of 2026-10-27 to 2026-10-29, stashes of finished work,
  are kept on GitHub under `refs/archive/2026-10-orphans/`.
- **Follow-ups merged (#85, #86).** #85 closes the third review's notes on the performance harness
  (a launch that fails before the reader shows restores the saved position; run ids carry the device
  label). #86 closes the re-review's notes on the NF-14 guards: a settings stop file's re-exports are
  followed, a settings-only file may not take the database out of a DAO (a name-based scan, D-158
  (4)), Clarity, Appodeal and Bugfender wrappers by their pub.dev names, `@android:color/` refused.
  Left for a later small task: drift's inherited `custom*` and `transaction` in that scan;
  `clarity_web`, `clarity_support`.
- **P1-33 merged (#82, which replaced #71), partial.** Recitation downloads by surah, juz or the
  whole mushaf with the quality choice (AU-13, AU-14, D-155): one shared `DownloadService` for the
  installer and the recitations, every file checked by SHA-256 and size before its final name, a
  relaunch that never re-issues a stopped task id, deleting refused while a job of the pack runs,
  catalogue paths confined; the player prefers the chosen quality on disk, then another on disk,
  then streams. Surah names label the buttons through `SurahName.labelled` (D-160); delete sheets go
  through the shared `sheetRoute`. The wording of `resourceStop`, `recitationDownloadWhole` and
  `recitationQualityKbps` approved by the owner (D-162 (2)). Partial: no real recitation yet (D-167,
  rights form pending); OF-03's storage bar; the reciter's own basmala and isti'adha find no file; a
  real download, resume after a kill and Wi-Fi only on a device. Reviewed by `code-reviewer` (opus)
  twice and once more after the merges (sonnet), `identity-auditor` twice. Follow-ups: the track's
  spoken value untested; `SurahName.labelled`'s `template` can leak the name.
- **P1-36 merged (#78), partial.** The performance harness (D-157): cold start to the saved ayah,
  a 15,000 px scroll of the longest surah, offline search, and the word and ayah sheets, each
  publishing JSON; `flutter drive --profile` with a `PERF_DEVICE` label; failures published and
  counted as misses, minimum run counts (INCOMPLETE below them), figures only from a labelled phone
  in profile or release, devices judged apart. **A phone run rewrites the app's data** (README
  warning, `pm clear` step). Partial: every budget is a pending human check on the two reference
  devices; page turning, NF-04, NF-09 and the whole-process cold start are not measured. Reviewed by
  `code-reviewer` (opus) three times; a follow-up closes the third review's S-1 (a launch that fails
  before the reader shows leaves the saved position moved) and notes.
- **The local test copy is complete on `main` (#83, #84, #87, #90; D-163 to D-165).** The pipeline's
  test-copy mode and the owner's script (`tools/test_copy/`), the banner «نسخة تجريبية غير معتمدة» on
  every screen, and the app reading the signed pack from the phone's files (`DevicePackBundle`,
  `SignatureRequired` with a throwaway key, production keys refused, release builds refused at start
  and by Gradle), copy with its final marking line, no share card. The owner builds it on his machine
  by `tools/test_copy/README.md`; T4 (guards, a flow test) follows. The audio fix (#80, D-161) and the
  share sizes (#89, D-170) are merged too.
- **The test copy's pipeline merged (#83, D-165).** `tools/packs` builds a Hafs pack marked as an
  unapproved test copy (id prefix `unapproved-`, no reviews, output outside any Git tree), skipping
  only the KFGQPC comparison, with a provisional mark table from the Unicode chart (D-162 (13)).
  `tools/test_copy/` holds the owner's script (`pack`, `install`: throwaway key removed on every
  exit, both APK copies deleted, dirty-tree checks, profile only) and his steps. Reviewed twice by
  `code-reviewer` (opus); the follow-up #84 that closes the re-review's notes is merged. Nothing runs end to end until T1 and T2 (D-163,
  D-164) are merged; the real build is on his machine only.
- **P1-37 merged (#77), partial.** Android release readiness (M1.11): adaptive launcher icon and
  monochrome layer from the logo SVGs, launch screen in `emerald-700` with the lockup, bars in
  all four style folders, native colours generated by `tools/gen/`, and the NF-14 privacy guard
  (`test/guards/privacy_test.dart`: forbidden packages by their real pub.dev names, native SDKs,
  network surfaces, user data never reaching a network service; the tafsir repository's
  settings-only exception named in D-158 (4)). Partial: the icon, themed icon, launch screen and
  Android 12 splash on a device (the splash accepted by the owner, D-162 (5)); NF-06 size;
  NF-10 Android 8.0; application id, signing and store items wait for O-01 and O-11 (D-162 (7),
  (8)). Reviewed by `code-reviewer` (opus) twice; a follow-up branch closes the re-review's
  should-fix (a re-export from a settings stop file) and three notes.
- **P1-34 merged (#76), partial.** Whole-app flow tests over synthetic packs (NF-20): last position,
  search, play a range with repeat 3, two-tap bookmark, pack delete and re-download with a
  launch in between that keeps bookmarks and notes (a mutant that wipes them at that launch
  fails the test), copied text equal to the pack for every ayah, and the same over any text
  pack under `assets/packs/` or `HOLYQURAN_PACK_DIR`. `integration_test` added (D-156).
  Partial: the device runs of `integration_test/critical_paths_test.dart`, which **erase the
  app's data for `com.example.holyquran`** (run only on a phone with nothing to keep); its
  play-range and download entries stay skipped on a device (no recitation file, no host).
  Reviewed by `code-reviewer` (opus) twice; nits left: one comment line over 80 characters
  in `test/ui/core/share/ayah_copy_text_test.dart:26`.
- Since merged: **AU-01** (#80), **T2** (#87) and **P1-35** (#91, 2026-11-09).
- Local checks use `C:/SDK/flutter`, Flutter 3.47.9 (D-154); no second SDK is kept.

Agent runs so far (estimates from the SDK): about $160 across both keys for M0.4
part 2 and B0.11, plus the Phase 1 runs until the credit ran out.

Stream B: the owner is extracting book 466. B0.11 (the pack pipeline) is on `main`
(D-098).

## Next actions — stream A (the implementing account)

**O-19 and O-20 answered, 2026-12-14 (D-260).** Page mode (B0.3) is built from KFGQPC's official 1441H vector mushaf (`1441-mushaf-hafs-ai.zip`, URL and SHA-256 in D-260), with ayah positions from KFGQPC's `hafsData`. Correct `docs/SOURCES.md` rows 3 and 19 and close O-19 and O-20. The waqf-mark meanings (WQ-02, WQ-03) move to Phase 2.

**Owner's orders, 2026-12-14 (D-224): do these first.** The total cap is now 399 USD; mention the owner in #130 when it runs out. (1) Before W1c to W1e: the owner found `apk-0.2.0` empty on his phone (no place to choose a reciter, empty listening tab, an empty small sheet when he plays an ayah); diagnose and fix per D-224 (2), then an APK and an Arabic check list. (2) Zaydi tafsir packs are built by the local session on his machine (D-224 (4)); general tafsirs stay deferred. (3) Spend with care, never at the cost of quality (D-224 (1)).

**Owner's delegation, 2026-12-14 (D-240).** A local session does every step listed for the owner in #130 except money and app stores. Done: `tafsir-ziydia-unsigned` is a public pre-release. The two identity gaps are settled: the identity's `ProgressBar` while a recitation pack downloads; `ModeChips`' selected pattern (`primary-soft` fill and `check`) on the chosen reciter card.

**Zaydi tafsir packs, 2026-12-14 (D-225): built.** The local session built the six linked books on the owner's machine (183, 276, 440, 471, 473, 514; version 1, unsigned, verifier and integrity suite passed) and put their files in the draft Release `tafsir-ziydia-unsigned`; rebuilt the same day with surah-level commentary shown (D-226), so 90% to 97% of each book ships. Next for the lead, after the D-224 (2) fix: `tools/release/tafsir.sh`, one signed Release per book, the six in the catalogue, the `first-use-tafsir` role, an APK (D-225 (5)).

**Lead cycle 25, 2026-12-15 (autonomous lead, D-203).** Ledger at the start: $577.93 of $599 spent; the lead's own cap $5.27; $15.80 available for runs.
- Closed #248 (cycle 24's records): its head was behind main by 8, so `merge_pr` would refuse it; this records branch contains all its commits and main. **Merge this records pull request first next cycle.**
- #130 carried no results from the owner for `apk-0.5.0`. No run started, as cycle 23 told the owner in #130: the remaining money is kept for fixes he reports from the phone, and continuing beyond it needs a higher total cap.
- **The lead called `finish`.** Every idle cycle costs up to about $5 of the lead's own model time, so three or four cycles waiting for the owner would spend the reserve on nothing. Pausing keeps the ~$16 for real fixes; the owner resumes the lead when he posts his `apk-0.5.0` results in #130 or raises the cap.
- **Next (when resumed):** merge this records pull request; read #130 for the owner's `apk-0.5.0` results and fix what he reports (one run per fault, review, audit for `lib/ui`, merge, then an APK). If he raised the cap instead, the remaining Phase 1 partial tasks by priority (`docs/plans/PHASE1_GAPS.md`), each with its review.

**Lead cycle 24, 2026-12-15 (autonomous lead, D-203).** Ledger at the start: $576.66 of $599 spent; the lead's own cap $5.58.
- Closed #247 (cycle 23's records): behind main by 9; this records branch contains its commits (D-280 to D-282 and cycle 23's status). **This records pull request must be merged first next cycle: main's code and #244 cite D-281 and D-282, which are only here.**
- **#244 (P-6's rest):** review 49663818180 had a READY verdict but the run ended in failure (exit 1 after the report), so `merge_pr` refused it. New review 49666731049 (sonnet, medium, $0.15) READY on dc0a8ccc (11 files under `integration_test/perf/`, `test/guards/`, `test/perf/`; no `lib/`; planted violations fail both guards; 7791 passed); CI 49663686104 green: **merged #244**; CI on main after it (49669080411) green. B0.3's P-1 to P-6 are all merged; what stays open are the pending human checks on the phone (`apk-0.5.0` check list in #130; page-turn figures on the real pack on the two reference devices).
- No other run started: the cap has about $16 left, and cycle 23 proposed to the owner to keep it for fixes from his `apk-0.5.0` results.
- **Next (cycle 25):** merge this records pull request. Read #130 for the owner's `apk-0.5.0` results and fix what he reports (one run per fault, review, audit for `lib/ui`, merge, then an APK). Without results, the remaining Phase 1 partial tasks by priority (`docs/plans/PHASE1_GAPS.md`), only if the ledger allows a review after each build; mention the owner in #130 when the cap runs out (D-224).

**Lead cycle 23, 2026-12-15 (autonomous lead, D-203).** Ledger at the start: $564.22 of $599 spent; the lead's own cap $8.44.
- **Merged #245** (cycle 22's records, CI 49616438749 green).
- **#244 (P-6's rest):** review 49612169799 NOT READY only for the missing D-157 amendment (recorded as **D-281**: page turning measured on the synthetic pages pack, 59 fps, at most 1% of frames over 32 ms, every turn completed, one burst per turn; real-pack figures a pending human check; the two guards). Fix run 49616899923 ($0.31, b18c33b8): `burstsOffTurns` check, so a stall that splits a turn fails (review 49598503188's should-fix). Main merged twice (49631930523, 49642400472); review 49636341243 READY ($0.23) on 53e98676, before #243 merged; head now 2809fe33.
- **#243 (D-280):** main merged (49618941232); review 49628372377 NOT READY ($1.37; must-fix: declining the pages prompt after a link opened the surah reader at the last position and lost the caller). Fix run 49631861476 ($1.12, 115aaa0d): decline at the ayah, `pushReplacement` when pushed; an unplaced ayah opens the surah reader; `state.fullPath` instead of hand parsing. Review 49639307513 READY ($1.03; should-fix: a decline from the tab root stacks two surah readers), audit 49639355749 CONFORMS: **merged #243**. **D-282** records the decline and unplaced-ayah rules.
- **#246** (`agent/b03-decline-tab-root`, run 49642352084, b72a4b6a): a decline from the tab root or the start gives one surah reader; review 49654331006 READY (sonnet), audit 49654382079 CONFORMS: **merged #246**.
- **Published `apk-0.5.0`** (release run 49656848699, `apk.sh` from main at b72a4b6a, pin 0.5.0 build 8): `holyquran-0.5.0.apk` 73,663,964 bytes, SHA-256 `884e76756f64089e2ee3d87352512f09a66b8f60544b87c4e34773d5c02a5e94`; the published `.sha256` file and GitHub's asset digest agree (the lead checked). The Arabic check list is in #130 (download prompt and size, resume after a cut, 60 pages against print incl. 7, 50, 77, 4x zoom, highlights in four themes, recitation line and follow, the switch keeping the ayah and the remembered mode, links and Back in page mode, the decline after a link, TalkBack, turning smoothness).
- **#244:** main merged again after #246 (49656891462, dc0a8ccc); short review 49663818180 ended in failure (not read: the lead's money ran short) and CI on dc0a8ccc was still running. Next cycle: read `run_report 49663818180`; if it has no READY verdict, dispatch a new short review (sonnet, low, about $0.8) of dc0a8ccc (or after a main merge if main moved), then merge; it changes no app behaviour.
- **Next (cycle 24):** merge this records pull request; then #244 as above. Then the owner's results from `apk-0.5.0`. The ledger has about $25 of the $599 cap left: spend it on fixes the owner reports from the phone, then the remaining Phase 1 partial tasks by priority (`docs/plans/PHASE1_GAPS.md`); mention the owner in #130 before the cap runs out (D-224).
- Pending human checks added: open the reader from home, index, search, bookmarks and notes in page mode and press Back; decline the pages prompt after a link and from the tab; page-turn figures on the real pack on the two reference devices.

**Lead cycle 22, 2026-12-15 (autonomous lead, D-203).** Ledger at the start: $536.31 of $599 spent; the lead's own cap $15.
- Closed #240 (cycle 21's records): behind main by 28; this records branch contains its commits (D-274 to D-276, `docs/spikes/S2-pages.md`).
- **P-4, #239:** goldens run 49563122181 on 8410e522 changed nothing (the lead looked at `mushaf_reader_paper`, `page_reader_page_night`, `go_to_sheet_paper`: the chips row; the page fixture drawn clipped at the left is the synthetic pack, as on main). Review 49564725881 READY ($2.25; should-fixes: system Back from a page reader reached by the tab redirect showed the surah reader; dead `ReaderModeViewModel.opensIn`; untested once-guard), audit 49564777891 **DOES NOT CONFORM** ($0.30; must-fix: a bare 24 beside tokens in `modeSwitchPadding`; questions settled as **D-279**). Expert decision 49564826577 ($1.46) → **D-277** (page mode marks the recited ayah with the background plus the identity's 2 px recitation line under each line of its span; the drawn mark is never filled) and **D-278** («مصحف الصفحات غير متاح» when the prompt has nothing to offer). Fix run 49568591193 (ui-builder, sonnet, $2.32): `space-5`; page routes as separate routes of the mushaf tab so Back leaves the tab (`test/routing/reader_back_test.dart`); D-278 and the update row; dead code; semantics tests. Main merged (49580690576, $0.12). Review 49585749478 READY ($1.32; six mutations caught; should-fix left: Back from `/mushaf/index` or `/mushaf/read/...` reached by `go` in page mode lands on the surah reader), audit 49585802632 CONFORMS ($0.12): **merged #239**.
- **APK pin, #241** (run 49564941046, content-engineer, sonnet, $0.10): `base_pack.json` 0.5.0 build 8, the README's two "today" sentences. Review 49569246545 READY ($0.06; 426 Python tests OK): **merged #241**.
- **PRD amended (lead):** §7.2's page-mode text cell (the 1441H drawn pages, D-260) and recitation cell («الآية», D-262); RD-03's acceptance and the build check (end-of-ayah marks against `hafsData`, D-261); SY-01's page-mode form (D-277). `docs/DESIGN_SYSTEM.md`: the page-mode row of the highlights table (D-277); the unselected `ModeChips` border joins the contrast exceptions under O-12 (D-279).
- **D-277 build** (`agent/b03-d277-recited-line`, run 49566211022, ui-builder, sonnet, $0.58): `HighlightKind.recitedLine`, `PageRecitationLinePainter`, order background → selection → line → page; 10 pixel tests at 1x and 4x; four new goldens `page_reader_page_recited_*` (CI 49572837649; the lead looked at paper and night: a line under each line of the span). Merge of main after #239: run 49589615957.
- **D-277, #242:** main merged (49589615957, $0.3); goldens 49594504636 remade the four recited images with the chips row (the lead looked at sepia); review 49596387517 READY ($0.92; 9 of 9 mutants killed; notes: the `recitedLine` rectangle duplicates `_underlined`'s geometry; no golden shows an ayah both recited and selected), audit 49596438835 CONFORMS; CI 49600101661: **merged #242**. SY-01 in page mode is built; pending human check: the line on real pages in four themes at 1x and 4x, pages 7, 50, 77.
- **Back in page mode, #243** (`agent/b03-back-page-mode`): run 49589672935 ($0.71, cfa92737): the `/mushaf` tab root builds the page reader when page mode is remembered, so Back from the index or a surah reader reached by `go` lands on the page reader (5 tests). Its question settled as **D-280** (lead): in page mode `/mushaf/read/:address` opens the page reader at the ayah; run 49597268798 (cap $2.5) builds it; its result is not read yet.
- **P-6's rest, #244** (`agent/b03-p6-rest`, run 49589723670, test-engineer, $2.10): 28b06265 guards (`page_drawing_transform_guard_test.dart`: the hqpath decoder and painter internals reached only from their folders and the pages repository; `pages_colour_guard_test.dart`: tokens only, no filter or blend, page ink in `quran-ink`, white fill in `ground`); 14ec783e `page_turn` scenario in `integration_test/perf/` (20 turns each way on the synthetic pack, 60 fps / 99% under 32 ms, `summariseBursts`). Review 49598503188 finished, not read by the lead (merge_pr checks its verdict). After #242 merged it is behind: main-merge run dispatched at the cycle's end.
- Runs this cycle cost about $19 (ledger $536.31 → about $555); the lead about $13.
- **Started at the cycle's end, not read:** #243 got D-280 built (cf83fd5b, run 49597268798) and a merge of main (run 49604314813); #244's merge of main finished (run 49603479733) and its re-review is run 49612169799 (sonnet).
- **Next (cycle 23):** merge this records branch's pull request first (it carries D-274 to D-280; main's code cites them). Then: read 49597268798 (#243, D-280); merge main into #243 if behind; review (opus) + identity audit (lib/routing only changes, but `lib/ui` may too), merge. Read the main-merge run on #244 and review 49598503188; if READY and #244 is not behind after the merge, a new review is still needed (the head changed): a short sonnet review, then merge. Then **`apk-0.5.0`**: `dispatch_release` script `apk.sh`, tag `apk-0.5.0` (pin already 0.5.0 build 8, #241), check the hash, and post the Arabic check list (page mode: download prompt and its size; pages 7, 50, 77 highlights; 60 pages against print; 4x zoom; the switch keeping the ayah; Back in page mode; recitation follow with the underline; screen reader; resume after a cut download). Notes left: #239's metrics test reads the source by regex; the prompt's delete button tested only through the view model.

**Lead cycle 21, 2026-12-15 (autonomous lead, D-203).** Ledger at the start: $504.74 of $599 spent; the lead's own cap $15.
- Closed #236 (cycle 20's records): behind main; this records branch contains its commits (D-268 to D-273).
- **`catalogue-3`, #235:** review 49509405402 READY (sonnet, $0.57): **merged #235**. **Published `catalogue-3`** (release run 49517530731, `catalogue-3.sh` from main, signed): every catalogue-2 entry plus the pages entry (D-272's title and source). The app still points at catalogue-2 until P-4.
- **P-3, #234:** fix run 49506776850 (ui-builder, sonnet, $3.90) did D-273's five points; goldens 49521209328 changed the four `page_reader_page_selected_*` images (an empty toolbar pill, see below); main merged by run 49522435674 ($0.08); review 49526316575 READY ($1.87; should-fixes: the selected goldens draw an empty toolbar because the golden rig has no tools, bookmarks or router; «اذهب إلى» from page mode opens the surah reader; no tests of the page view model's bookmark wiring or of the screen-reader texts' reload on a page turn; notes: cached texts not dropped on a base-pack integrity failure, PRD §9.5), audit 49526360631 CONFORMS ($0.20; notes: page mode folds the ayah number into the ayah node's value where the surah reader has a separate marker node; no keyboard focus test in page mode): **merged #234**. **D-274** (lead): the screen-reader label in page mode is the stored text with the ayah number as value.
- **P-3 test gaps, #237** (run 49529027990, test-engineer, sonnet, $0.95): the golden rig gives the toolbar its tools, bookmarks and router (goldens 49534046994: the four `page_reader_page_selected_*` images now show the real toolbar; the lead looked at paper and night); bookmark wiring and screen-reader text reload tests. Review 49534972462 READY ($0.23; every test fails under a matching mutation): **merged #237**.
- Closed #206 and #214 (spikes S2a-S2c); their `docs/spikes/S2-pages.md` is kept in this records branch.
- **P-5** (`agent/b03-p5-page-follow`; run 49521441928, audio-builder, sonnet, $1.76; fix 49529167475, $0.44, applying **D-275**): recited-ayah highlight (`highlight-ayah`, under the ink), turning to the recited page, «عُد إلى موضع التلاوة» in `page_reader_controls.dart`. Review 49534509389 READY ($1.14; should-fixes: a turn lost while the pack loads or reloads; SY-01's filled end-of-ayah mark is not drawn in page mode), audit 49534546771 CONFORMS ($0.16; note: the recited ayah is then marked by colour alone, AX-05). Its pull request had been opened against P-3's branch and closed when that branch was deleted, so fix run 49537533600 (cap $3, base main) opens a new one.
- **P-4** (`agent/b03-p4-mode-switch`; run 49521360488, ui-builder, sonnet, $6.50): catalogue-3 is the app's catalogue; the pages row in resources; `ModeChips` switch in both readers; `reader.mode`; the pages download prompt; recorded as **D-276**. Fix run 49537621351 (cap $7, base main): «اذهب إلى» from page mode, RD-12 position saving in page mode, a cached catalogue without the pages entry; then goldens (the reader and sheet goldens change with the chips row).
- P-5's fix 49537533600 ($3 cap; 48a353e5: the reader reconciles with the recitation whenever the pack becomes ready; stronger reduce-motion test) opened **#238**; main merged by 49541904472 (7e3aa4b3). Final review 49552834961 READY ($0.52; four mutations of the reconciliation each fail tests; notes only) and audit 49552878720 CONFORMS: **merged #238**. SY-01 in page mode is partial: background only, no filled end-of-ayah mark (the drawing cannot be altered).
- P-4's fix 49537621351 (cap $7): «اذهب إلى» from page mode, RD-12 saver, catalogue refresh; goldens run on `agent/b03-p4-mode-switch` committed 195f8c3d (the lead has not looked at the images). Its pull request is not open yet (it was opened against P-3's branch and closed): the next run with commits on base main opens it.
- **Next (cycle 22):** merge this records branch's pull request first. Then P-4: run 49555372732 merged main (#238) into `agent/b03-p4-mode-switch` (8410e522, contains main; its pull request should now be open against main: find it with list_prs); a CI goldens run was started on it at the cycle's end: read it and look at every changed image, CI goldens if images change, look at the changed reader and sheet goldens (the chips row), review + identity audit, merge. Then: the rest of P-6 (page-turn performance scenario, guards naming `lib/ui/core/pages/`); amend PRD §7.2's page-mode cells per D-261/D-262; an APK with page mode (`apk.sh`, next `apk-0.5.0`) and an Arabic check list (pages 7, 50, 77 highlight; 60 pages against print; 4x zoom; the switch keeping the ayah; download prompt; recitation follow; screen reader). Open for decision: SY-01's filled end-of-ayah mark in page mode (the drawing cannot be altered; the recited ayah is marked by colour alone, AX-05) — an expert decision under D-203.
- Earlier starts: P-4 (run 49521360488, ui-builder, sonnet, cap $9, `agent/b03-p4-mode-switch`, from P-3's head: catalogue-3 in `catalogue_config.dart`, the pages row in resources, the RD-04 switch in both readers, the download prompt); P-5 (run 49521441928, audio-builder, sonnet, cap $7, `agent/b03-p5-page-follow`: SY-01/SY-03 in page mode); P-3 test gaps (run 49529027990, test-engineer, sonnet, cap $3, `agent/b03-p3-test-gaps`: the golden rig with a real toolbar, bookmark wiring and text reload tests).

**Lead cycle 20, 2026-12-15 (autonomous lead, D-203).** Ledger at the start: $457.34 of $599 spent; the lead's own cap $15.
- Closed #231 (cycle 19's records): behind main; this records branch contains its commit.
- **P-2, #230:** the review fix run 49463391756 had already fixed page 7's `scn 0` and the five refusals; run 49469431554 (data-builder, sonnet, $0.45) merged main (P-1's `testing/packs/pages_vectors/`) and added `test/data/services/hqpath/pages_vectors_file_test.dart` (every listed vector file decoded or refused from disk; the folder must hold exactly the listed files). Review 49472909133 READY ($4.66; a differential fuzz of about 21,000 mutants found Dart never accepting what Python refused), audit 49472940584 CONFORMS: **merged #230**.
- **D-270** (lead): the Dart reader's extra refusals kept and given to Python, each with a vector; both decoders refuse more than 2^20 operators after `REF` expansion, before memory is spent. Run 49477225095 (content-engineer, opus, $3.45; `agent/b03-hqpath-limits`): x86 BCJ was accepted by `package:archive` and is now refused; 14 new `.bad` vectors (63 in all); 1,421 Python tests. Review 49482539464 READY ($2.55; 15,469 fuzz cases, 0 disagreements): **merged #233**. Notes left: the two `DI` size-limit vectors are also refused by the data-length rule, so they cannot fail on their own; the "33 bits" wording for -2^32.
- **P-6, #232** (`test/integrity/pages_pack_integrity_suite.dart`, run by `pages-pack.sh` step 7): run 49477256560 (test-engineer, sonnet, $1.46); review 49480989412 NOT READY (the across-pages order check could not fail; one define alone skipped silently; swallowed exceptions; checks without fault tests); fix run 49481760800 ($1.02); main merged (49486488928); review 49492251141 READY ($1.60, each check proven by mutation): **merged #232**. Notes: a few checks are only backed by the reader's own `check()`.
- **Published `pages-kfgqpc-1441-1`** (release run 49494402131, `pages-pack.sh` from main after #232, signed, pre-release): 30 parts, 54,369,135 bytes in 36 assets; report counts 604 pages, 6,236 ayat and marks, 8,820 lines; 110 pages whose bands differ from their line count (reported, D-268 (1)). The app's integrity suite ran on the real pack in step 7 and passed. Not yet in a catalogue.
- **P-3, page reader** (`agent/b03-p3-page-reader`): run 49477333603 (ui-builder, sonnet, $7.45): painter in `lib/ui/core/pages/` (D-271), `PageReaderViewModel`, `PageReaderScreen`/`PageDeck`/`PageSlot`, routes `/mushaf/page/:page` and `/mushaf/page-of/:address`, `pagesProviders`; swipe in RTL order, cross-fade under reduce motion, RD-05 bar with the page number. Run 49488076287 ($3.71): zoom to 4x with pan (RD-07), both orientations (RD-10, one page), an ayah tap selecting the ayah by its spans and opening the ayah sheet (D-262). Goldens 49496379360 (20 images; the lead looked at paper, night with a selection, sepia landscape). **D-271** (lead): painter location, picture cache, ignored no-op notifications, a blank unavailable state until P-4's prompt.
- P-3's final review 49503538022 READY (one should-fix: record neighbour pictures before a swipe, NF-02); identity audit 49503577584 **DOES NOT CONFORM** (the bar not wrapped in `PositionBarButton`; no screen-reader access to ayat in page mode; points recorded in **D-273**). Fix run 49506776850 (ui-builder, sonnet, cap $7) started at the cycle's end; its result is not read yet.
- **`catalogue-3`** (`agent/b03-catalogue-3`, #235): run 49496633478 (content-engineer, sonnet, $1.41): `catalogue-3.sh`, `catalogue3_release.py`, 46 new tests, dry run on synthetic Releases; the title question went to an expert decision 49502076963 ($1.10) → **D-272** (title «صفحات المصحف برواية حفص، طبعة ١٤٤١هـ», source «مجمع الملك فهد», constants written after checking four manifest facts); fix run 49503679376 (2d0a8865). Review 49509405402 started at the cycle's end.
- **Next (cycle 21):** merge this records branch's pull request first (it carries D-268 to D-273, which main's code already cites). Read 49506776850 (#234); regenerate goldens if it changed any; then a new review and identity audit started after the head, and merge #234. Read review 49509405402 (#235); merge; dispatch the `catalogue-3` release (`catalogue-3.sh`, tag `catalogue-3`). Then P-4 (RD-04 mode switch keeping the ayah, the download prompt and its wording, the resources row replacing `PackKind.pages => throw UnsupportedError`, `keptBytes`/`bytesToFetch`, `lib/config/catalogue_config.dart` to `catalogue-3`) and P-5 (follow the recitation in page mode, SY-01/SY-03) in parallel; then P-6's rest (page-turn performance scenario, guards naming `lib/ui/core/pages/`), amend PRD §7.2's page-mode cells per D-261/D-262 (the pack is now built), an APK with page mode and an Arabic check list, and close #206 and #214 (spike branches).
- Runs this cycle cost about $40 (ledger $457.34 → about $498); the lead about $12.

**Lead cycle 19, 2026-12-15 (autonomous lead, D-203).** Ledger at the start: $393.49 of $599 spent (the owner raised the cap to 599 USD, #226); the lead's own cap $15.
- Closed #222 and #225 (cycles 17 and 18's records): behind main; this records branch contains both.
- **B0.3 format 5** (`agent/b03-format5`, #228): run 49440475337 (content-engineer, opus, $3.62) wrote "Format version 5" in `docs/CONTENT_PACKS.md` from S2a/S2b/S2c; review 49445289896 READY with six should-fixes ($1.63); fix run 49446744241 ($1.81: `re`'s `w h` do not move the base with vector R3, one `digits` bound, non-shortest varints refused, the shared table's exact ends, the pages credit from the KFGQPC record, the notes); re-review 49449804801 READY ($0.24); CI 49449744279 green: **merged #228**. **D-268** (lead): format 5's "(decided here)" choices; D-265's decode condition accepted on S2c's runner figures with the device run pending before Gate 1; the pages take the KFGQPC record's credit, never exported (the register's row now names the 1441H page files, D-260 (1)).
- **P-1 built** (`agent/b03-p1-pages-builder`, run 49451264264, content-engineer, opus, $17.84): strict PDF reader, hqpath encoder and an independent decoder, `pages_build.py`, `verify_pages*.py`, `pack.py pages`, the zip and 604 member pins (new `archive` source kind fetched only with `fetch_sources.py --only`, so other release scripts do not fetch the 444 MB zip), `pages-pack.sh` (tag `pages-kfgqpc-1441-1`), shared vectors in `testing/packs/pages_vectors/`. **Real dry run in the runner passed every D-261 check:** 604 pages decoded back exactly, 6,236 ayat and marks, 8,820 line rows, 30 parts of 1.65-2.01 MB, 54,333,440 bytes in all; 2 min 54 s; two builds byte-identical; 110 pages with a band count unlike their line count (reported, not a stop, D-268 (1)). Spec additions from the real data: `BM /Darken` accepted only when nothing is painted under it; Separation tint 0 is white (page 7's masks); clips applied in the ink check. Its review-fix commit was not re-run on the real pages. `pages-pack.sh` needs P-6's integrity suite (`HOLYQURAN_PAGES_PACK_DIR`). Review 49461176477 READY ($2.45) with six should-fixes (image data length, tests for the clip handling, unbalanced `Q`/`EX`, the refusal set shared with P-2, the licence paragraph, the PDF strictness in the spec); fix run 49463364920 (opus, $3.94) applied them after merging main: 49 `.bad` vectors, good vectors `r5-white` and `r6-ink` with `fills` in `vectors.json`; a real run of part 1 (pages 1-21) passed the new checks (page 7's eight masks are 1-bit, height 1, exact length). Re-review 49467702593 READY, CI green: **merged #229**.
- **P-2 built** (`agent/b03-p2-pages-reader`, run 49451297851, data-builder, sonnet, $10.89): `PackKind.pages`, the format-5 manifest parser, the pure-Dart decoder in `lib/data/services/hqpath/` (`archive` 4.7.1 `XZDecoder`, in `Isolate.run`), `PagesPackDatabase`, `PackMushafPageRepository` (part hash on first open, page mode unavailable unless the active text pack's 114 digests match), `AyahSpan` per D-262, installer (parts in order, resume, refetch, reuse by hash), catalogue format 3 with kind `pages` (`catalogue-3` when the first pages pack is published), `InstalledPack.keptBytes`, `CatalogueEntry.bytesToFetch`; 7,212 tests pass. Left: provider wiring, the resource manager's sizes (P-4), the file-based vector test once P-1 merges, agreeing with P-1's spec additions. Review 49462005816 NOT READY ($2.05): the decoder refused page 7's tint-0 fill (part 1 would draw nothing); five refusals differed from P-1's; `bytesToFetch` counted reuse unlike the installer. Decoder matched P-1 on every shared vector otherwise, `LY` counts agree. Fix run 49463391756 (sonnet, cap $7) after merging main; its result was not read by the lead this cycle (the lead's own budget ran out). **D-269** records P-1's format-5 additions, the one refusal set, the `archive` source kind and package, catalogue format 3.
- **SY-05 stand-mode entry** (`agent/sy05-stand-mode-button`, #227): run 49440574160 (ui-builder, sonnet, $1.04) added «وضع الحامل» (`standMode`) to `ReaderPlayerBar` as a `PlayerButton`; expert decision 49445080258 ($1.03) → **D-267** (keep `PlayerButton` with the board's 12 px gap; any tap leaves stand mode without opening a sheet; backgrounding only releases the keep-awake claim); fix run 49446064107 ($0.63); goldens 49449481075. Review 49450164127 NOT READY (a queued plan hand-over ended stand mode; an unavailable pack left the tab bar hidden); fix run 49451552016 ($0.93: the follower treats `endOfPlan` with a plan queued as a hand-over; D-267's addendum); review 49457063481 READY, audit 49457090827 CONFORMS; main merged in (49458277303); confirming review 49461908530 READY, audit 49461937701 CONFORMS, CI 49461862394 green: **merged #227**. Pending human checks: stand mode on a phone (back, keep-awake on a stand, background and return, a queued hand-over).

- Runs this cycle cost about $54 (P-1 $21.8, P-2 $10.9 plus its fix, reviews and decisions); the lead about $12.
- **Next (cycle 20):** read P-2's fix run 49463391756 (#230); P-2 then merges main (which now has P-1's `testing/packs/pages_vectors/`) and adds the file-based vector test reading every good vector's dump and `fills` and refusing all 49 `.bad` vectors; re-review, merge #230. Then P-6's integrity suite `test/integrity/pages_pack_integrity_suite.dart` reading `HOLYQURAN_PAGES_PACK_DIR` (the name `pages-pack.sh` uses), so `pages-pack.sh` can release `pages-kfgqpc-1441-1`; P-3 (page reader UI), P-4 (mode switch, download prompt, the resources row replacing `PackKind.pages => throw UnsupportedError`, `keptBytes`, `bytesToFetch`), P-5 (following in page mode); `catalogue-3` with the pages pack; amend PRD §7.2's page-mode cell per D-261/D-262. Close #206 and #214 (spike branches) once P-3 no longer needs them.

**Lead cycle 18, 2026-12-15 (autonomous lead, D-203).** Ledger at the start: $390.79 of $399 spent; this cycle's cap $3.00 (lead and runs). No answer from the owner on the cap yet.
- #222 (cycle 17's records) is behind main by #221's merge; this records branch contains its commit, so it closes as merged once this cycle's records merge (or close it by hand).
- **#221's should-fix, OF-06** (`agent/test-rollback-overlap`, #223): run 49424700674 (test-engineer, sonnet, $0.27): test "a failed rollback from a first rollback ending late is cleared by a second that worked" (two `Completer`s); fails with the `Ok` branch's clearing removed, passes with it. `testing/fakes/fake_pack_install_repository.dart`'s `rollbacks` is now `FutureOr`. Review 49428617150 READY ($0.04), CI 49428522520 green: **merged #223**.
- **`apk-0.4.1`** (so the owner can try #219, #221 on his phone): pin bumped to 0.4.1 build 7 with the README's two "today" sentences (#224, run 49430309112, content-engineer, sonnet; review 49435654379 READY; CI 49435475472 green): **merged #224**. **Published `apk-0.4.1`** (release run 49437059177, from main): `holyquran-0.4.1.apk` 72,497,380 bytes, SHA-256 `1d4dd3ce…b8e6` (the lead downloaded it and checked the hash), with `.sha256` and `.size.json`; debug-signed, pre-release. Arabic check list in #130. Pending: the owner's phone checks.
- Runs this cycle cost about $0.5 (lead about $2.1 more).
- **Next:** the remaining #211/#219 notes; the owner's answer on the cap; the format-5 entry in `docs/CONTENT_PACKS.md` (lead, D-264, D-265); P-1 and P-2 of `docs/plans/B03_PAGES.md` when money allows.

**Lead cycle 17, 2026-12-14 (autonomous lead, D-203).** Ledger at the start: $388.55 of $399 spent; this cycle's cap $3.00 (lead and runs). No answer from the owner on the cap yet.
- Merged #220 (cycle 16's records) on green CI.
- **#219's should-fix, OF-06** (`agent/fix-rollback-queued`, #221): run 49409079832 (ui-builder, sonnet, $0.58, 9f952499): `rollback` treats `AlreadyQueued` as no failure and clears the pack's alert on success; three view-model tests. Main merged in by run 49418251293 ($0.13). Review 49422545685 READY (sonnet): should-fix left: the test "is cleared by a later rollback that worked" passes without the fix, because `rollback()` already forgets the alert before it starts; the case the `Ok` branch covers is two overlapping rollbacks where the first fails after the second started (test it with two `Completer`s). Audit 49422582004 CONFORMS, CI 49422355375 green: **merged #221**. Runs this cycle cost $0.79 (lead about $1.5 more); total cap left about $9.7.
- **Next:** the overlapping-rollback test above (small, test-engineer); the other #211/#219 notes; an APK once fixes gather (#219 and #221 are not in `apk-0.4.0`); the owner's answer on the cap; the format-5 entry in `docs/CONTENT_PACKS.md` (lead, D-264, D-265); P-1 and P-2 of `docs/plans/B03_PAGES.md` when money allows.

**Lead cycle 16, 2026-12-14 (autonomous lead, D-203).** Ledger at the start: $382.68 of $399 spent ($12.24 left for runs); lead's own cap $4.08. No answer from the owner on the cap yet.
- Closed #218 (cycle 15's records): behind main by the #217 merge; this records branch contains its commit.
- **#211's should-fix, OF-06** (`agent/fix-rollback-update`): run 49392507423 (ui-builder, sonnet, $0.84, ecfd861a): «تحديث» after a rollback rolls forward to the kept newer version; a row offers rollback only to an older version; a failed rollback shows a title-only `IntegrityAlert` (`resourceRollbackFailed`). Review 49398754809 NOT READY ($0.67: a damaged kept copy still failed silently; a check-then-act race; the string's approval); audit 49398796425 CONFORMS ($0.13). Fix run 49400832219 (data-builder, sonnet, $0.73, a944cf69): a kept copy failing any check is discarded (`InstalledPacksStore.discardKept`, never the active version) and the version downloaded; request checks shared by both paths; no await between the state read and `_changing.add`. Second review 49406184223 READY ($0.96), audit 49406227929 CONFORMS, CI 49406086836 green: **merged #219**.
- **D-266** (expert decision 49398895042, $0.31): `resourceRollbackFailed` «تعذّر الرجوع إلى الإصدار السابق» approved as worded; ARB description cites D-266.
- Still open from #211: the storage line's used figure leaves out kept versions (OF-03); identity notes on «رجوع», `playerTimeProgress` and «التحميل» (cycle 14's entry). A discarded kept copy is not restored if the following download fails (accepted: the download can be retried).
- Follow-ups from #219's second review: (should-fix) a second rollback confirmed while the first runs gets `AlreadyQueued`, which sets the failure alert even if the first succeeds (`resources_view_model.dart:124-130`; ignore `AlreadyQueued` or clear on success); notes: any exception while checking the kept copy discards it; no progress shown while the kept copy is hashed; if the catalogue goes back to v1 while v2 is kept, the row offers neither rollback nor update.
- Runs this cycle cost about $3.8 (lead about $2.1 more).
- **Next:** the `AlreadyQueued` should-fix above; an APK once more fixes gather (#219 is not in `apk-0.4.0`); the owner's answer on the cap; the format-5 entry in `docs/CONTENT_PACKS.md` (lead, D-264, D-265); P-1 and P-2 of `docs/plans/B03_PAGES.md` when money allows.

**Lead cycle 15, 2026-12-14 (autonomous lead, D-203).** Ledger at the start: $380.62 of $399 spent; lead's own cap $4.59. No new feature work: what is left of the total cap is kept for the next cycles to merge records and react once the owner answers about the cap.
- `apk-0.4.0` release run 49381779148 failed at `apk.sh` step 1: `tools/release/tests/test_apk_script.py` still asserted the pin `("0.3.0", 5)` after #215 bumped `base_pack.json` (diagnosis run 49382694833, $0.13; the release log needs a token the agents do not have either, so the cause was reproduced locally). The second time a pin bump broke this test.
- **Merged #217** (`agent/fix-apk-pin-test`, run 49383604577, content-engineer, $0.20): the test checks the pin's form (`X.Y.Z`, build >= 1) and that `tools/release/README.md`'s two "today" sentences agree with the pin, so **a pin bump must update those two README sentences in the same commit**. Review READY 49387974893 (notes: `\d` also matches non-ASCII digits, use `[0-9]`; the README's sample `size.json` still says 0.3.0). The lead kept the README check (the agent asked).
- **Published `apk-0.4.0`** (release run 49389889860, from main after #217): `holyquran-0.4.0.apk` 72,513,760 bytes, SHA-256 `97b383ee…53a6` (the lead downloaded it and checked the hash), with `.sha256` and `.size.json`; debug-signed, pre-release. Arabic check list in #130. Pending: the owner's phone checks.
- Closed #216 (cycle 14's records): behind main, and this records branch contains its commit.
- **Next:** the owner's answer on the cap (#130). Until then: #211's should-fix (update after rollback) and its two notes; the format-5 entry in `docs/CONTENT_PACKS.md` (lead, D-264, D-265); then P-1 and P-2 of `docs/plans/B03_PAGES.md`. #206 and #214 stay open as spike branches for P-1.

**Lead cycle 14, 2026-12-14 (autonomous lead, D-203).** Ledger at the start: $371.51 of $399 spent (about $27 left of the total cap; B0.3 alone is estimated at $70-90 in `docs/plans/B03_PAGES.md`, so the owner was asked in #130 to raise the cap). Lead's own cap $6.87.
- Merged #210 (cycle 13's records).
- **U1 and U2 merged together as #211** (`agent/u12-player-resources`): instead of porting each again after every merge (agent.yml's golden-image guard), one port run 49362193663 ($0.13) applied #208's and #209's diffs without images onto main and fixed the cause of #208's failed goldens task (the 'audio' gallery section overflowed 61-69 px with the player's new second row; height 2200 → 2300). CI goldens (the lead looked at `player_screen_paper` and `pack_row_states_paper`), CI check, review READY 49368382631 (opus, $0.73), audit CONFORMS 49368427201 ($0.43). Closed #201, #205, #208, #209.
- **Follow-ups from #211's review and audit:** (should-fix) after a rollback the row offers «تحديث» to the kept version and `install` fails silently with `AlreadyInstalled` (`pack_category_section.dart:63`, `resources_view_model.dart:103`, `pack_install_repository.dart:166-174`): update should roll forward or the row should offer one button; a failed rollback shows nothing (`resources_view_model.dart:119`); the storage line's used figure leaves out kept versions (OF-03). Identity notes: `resourceRollbackConfirmAction` «رجوع» reads like the back button; `playerTimeProgress` «elapsed / total» extends the board's elapsed-only time (D-128 (5), D-244); `playerBuffering` says «التحميل» where downloads say «التنزيل».
- **D-265** (lead): the pages pack encoding is xz over S2b-size's candidate (d), on condition that a pure-Dart decoder (`archive`'s `XZDecoder`) is fast enough; fallback zlib over (d). **S2c done** (run 49362423723, ui-builder, sonnet, $2.57; commit 0023181c on `agent/s2c-pages-render`, pull request #214 into `agent/s2a-pages-probe`, spike code only, not for merge; section "S2c" of `docs/spikes/S2-pages.md`): real pages, 52.12 MB plus 0.46 MB of part tables; Dart decode equals Python byte for byte on 25 pages and by SHA-256 on all 604. AOT decode (`XZDecoder` plus parse) on an EPYC 7763 runner: largest page (77) 11.5 ms median, p99 under 14 ms; median page about 9 ms; slowest of 604 13.1 ms. **D-265's decode condition is met** (55 ms p99 on a worker isolate at an assumed 4x slower phone). Open: building paths and recording on the UI isolate is 1.9 ms median, 5.9 ms p99 on the runner, about 24 ms p99 at 4x, close to the 32 ms frame: the device harness (unrun, steps in its README) must settle it; if it fails, build paths off the UI isolate or cache rasters. **Next for B0.3:** the format-5 entry in `docs/CONTENT_PACKS.md` (lead), then P-1 and P-2.
- `apk-0.4.0`: pin bumped on `agent/apk-0.4.0-pin` (run 49371318152), review run 49374490295; #213 fell behind when the owner's local session merged #212 (agent.yml's golden-image guard now passes images equal to main's copy, so branches can take merges of main again), so it was redone from main as #215 (run 49376476382, review READY 49379172231). **Merged #215**; release `apk-0.4.0` dispatched from main (`apk.sh`) at the cycle's end, not yet checked: the next cycle confirms the Release (APK, `.sha256`, `.size.json`), checks the hash, and posts the Arabic check list in #130 (player: stop, previous/next surah, unlimited repeat counter, buffering, seek, ranges by page, surah set and to the end; resources: stop/resume, low-space alert, used/free line, Wi-Fi only, update and rollback; from #200 and #207: one-time setup, tafsir search and share).
- **Next:** confirm `apk-0.4.0` and post its check list; #211's should-fix (update after rollback) and the two notes; the format-5 entry in `docs/CONTENT_PACKS.md` (lead, D-264, D-265); then P-1 and P-2 of `docs/plans/B03_PAGES.md` when the cap allows (about $20 of the total cap was left at this cycle's end; B0.3 needs about $70-90; the owner was asked in #130 to raise it); then the remaining items of cycle 13's "Next" list. #206 and #214 are spike branches kept for P-1, not for merge.

**Lead cycle 13, 2026-12-14 (autonomous lead, D-203).** Ledger at the start: $342.05 of $399 spent. Lead's own cap this cycle $13.24; each wake-up after a wait over five minutes costs the lead about $0.5 to $0.8 in uncached context, so later cycles should wait in long windows and batch dispatches.
- **Merged #204** (`agent/t-flaky-streaming-e2e`, runs 49302002737, 49320287926): `recitation_streaming_e2e_test` was flaky because `playThrough` finished tracks after a fixed `pumpEventQueue()` while the player still looked up the next file; now waits on `RecordingEngine.hasNext` (bounded, clear message) and a listener. Reviews READY 49314337911, 49326578058. Reviewer's note for a later audio task: production has the same ordering (`player_repository.dart` `_refreshNext` sets the next track only after a disk lookup; a track ending first has no next track; recovery not traced).
- **Merged #200 (U4):** review 49297904780 NOT READY (upgrade from `apk-0.3.0` would send every user to setup); fix run 49300989939: user database v2 marks v1 databases as set up, `AppSettingsRepository.isInMemory`, no redirect on in-memory settings (D-255). Review READY 49309063015; after merge-main runs 49320238460, 49329334049: confirming review READY 49337762864 (an earlier one, 49334864351, said NOT READY only because it cut off its own analyze output), audit CONFORMS 49335472699. LV-04 is partial (offered only in the word sheet); G17 can now use `isInMemory`; G18 per D-250 (4).
- **U3 (#199):** D-250 (3) applied (run 49297866610: `SourceBadge` book line, `SearchResultLink`, numbers when no surah name); goldens by CI (looked at: results paper, books night). Review READY 49314765756, confirming review READY 49335164172; audit 49337350299 DOES NOT CONFORM: the «في التفاسير» row of the book filter has no colour (`tafsir_search_books.dart:30-33`) and is nearly unreadable on paper; fix run 49338764953 done (ink colour, as other `RadioRow` callers); goldens made by CI (the lead looked at `search_tafsir_books_paper`: the label is now ink). **Merge-main refused by the workflow's guard** (run 49345741920): main now carries #200's golden images, and agent.yml's guard (`git diff --name-only "$start" HEAD`, `.github/workflows/agent.yml:187-200`) counts files arriving in a merge from main as the run's own golden images. Ported instead (run 49348449673, new branch `agent/u3b-tafsir-search-share` from main, `git diff origin/main...origin/agent/u3-tafsir-search-share -- . ':(exclude)*.png'`); pull request #207; CI goldens (the 16 images are byte-identical to #199's); review READY 49354201745, audit CONFORMS 49354244657; a CI check was started on its head (goldens commits by the workflow token start no CI). **Merged #207** after a CI check on its head (run 49357283382); closed #199 pointing to it. Not built: share/copy failure feedback (needs a string), long-passage clamp, saving tafsir queries.
- **U1 (#201):** expert decision run 49301069087 gave D-251 (stop and previous/next surah in a second row of the full player; the eight icons of `docs/plans/icons/` were already approved by D-128 (7), README corrected), D-252 (`repeatCounterUnlimited` «التكرار {current}»), D-253 (a set of surahs is a consecutive run), D-254 (`ModeChips` scrolls the selected chip into view). Built by run 49304950258 (G1 done; `revealInScrollable` made public from `reveal_on_focus.dart`). Merge-main run 49329439437; goldens task started on the branch; then look at the player images, review and audit.
- **U2 (#205, `agent/u2-resource-manager`, run 49314451233, $2.22):** G9 stop/resume for tafsir and text rows (also a low-space alert with resume), G10 used/free line via `storageSummary`, G11 Wi-Fi only passed from settings (D-248), G12 update and rollback with a confirmation sheet; `SmallButton` gained `semanticLabel`. Goldens made by CI (not yet looked at). Open: `ScopeRow` likely lacks the focus action too; a failed rollback shows nothing. Next: look at images, merge main, review, audit.
- **B0.3 page mode re-planned** after the owner's D-260 (local session, #203: KFGQPC's 1441H vector mushaf; waqf meanings to Phase 2; O-19, O-20 closed; `docs/SOURCES.md` rows 3 and 19 updated). Plan run 49327118810 → `docs/plans/B03_PAGES.md` (lossless vector paths `hqpath`, pack format 5 kind `pages`, ayah spans from end-of-ayah marks checked against `hafsData`). Expert run 49328420660 → D-261 (replacement acceptance check; RD-03 partial until 60 pages are compared with print), D-262 (ayah-only highlight in page mode; SY-02 partial), D-263 (all ink in `quran-ink`; white paths in the ground colour, lead's amendment). **S2a done** (run 49328464948, content-engineer, opus, $4.35; branch `agent/s2a-pages-probe`, commit ea7afe8e, `docs/spikes/S2-pages.md` and a standard-library probe in `spike/pages_probe/`; not yet reviewed or merged). Both pins matched (zip per D-260; `hafsData_v2-0.json` per `tools/release/sources.json`). 769 MB unpacked; PDF 1.5, classic xref, filters none/Flate/ASCII85+Flate; `AIPrivateData` in 61 files only. Four layers per page (green ornaments, header, ayah numbers, text); fills black plus one green; text body one filled path on 598 pages. Coordinates at most 3 decimals; median 18,166 segments per page. **Lossless fixed-point size: median 149 KB per page compressed, about 90 MB for 604 pages (73 MB text alone), 149 MB raw.** One 15-line grid (26.86 pt pitch) fits pages 3-604; pages 1 and 2 have 8 lines; every hafsData line has a band except page 1 line 8. **The green rosettes give 6,236 end-of-ayah marks whose lines equal hafsData's `line_end` on all 604 pages**, so D-261's check and D-262's spans are feasible. Surprises to settle in P-1's refusal list: page 86 draws 4:45's number in the text layer; page 7 has 8 invisible one-pixel images (not pure outlines); white fills in the text layer on pages 50 and 77 (D-263's lead amendment: fill in the ground colour); layer names vary; 22 small green shapes over rosette numbers. **Pack size settled by D-264** (expert run 49341266721): one `pages` pack of thirty juz-range files installed whole; a size-only spike **S2b-size** (target 60 MB, exact round trip) before the encoding is frozen; all four layers in the pack. **S2b-size done** (run 49343829960, $2.34, commit 188c48e9 on `agent/s2a-pages-probe`; `flatten.py`, `codec.py`, `s2b.py`, `test_s2b.py`, section in `docs/spikes/S2-pages.md`): every candidate round-trips all 604 pages exactly. Totals: (a) S2a layout zlib 78.4 MB; (b) split streams zlib 74.8 MB; (c) + per-part dictionary 73.2 MB; (d) + shared subpaths 70.3 MB (best zlib, 17% over target); (e) xz on (b) 56.1 MB; **xz on (d) 52.4 MB (-25.4% vs best zlib; parts 1.59-1.92 MB; page median 85.8 KB, max 115 KB)**, the only one under 60 MB. The text layer is 86-93% of every candidate (glyph outlines hardly repeat); shared subpaths cut ornaments 65% and headers 61%. **Next for B0.3:** a decision freezing the encoding as xz on (d), conditional on a pure-Dart xz/LZMA2 decoder (a new package, e.g. `archive`'s `XZDecoder`, needs a DECISIONS entry) decoding a 115 KB page fast enough off the UI isolate on a reference device (fold into the render spike S2c); review the S2a branch; the format-5 entry in `docs/CONTENT_PACKS.md` (lead, per D-264); P-1 seams in parallel; the render spike (frame times, memory; was S2b in `docs/plans/B03_PAGES.md`, now S2c).
- **Next:** finish U1 (#208, port of #201) and U2 (port of #205, `agent/u2b-resource-manager`, goldens started) (merge one at a time; merge main into the rest before each confirming review); S2b-size and the format-5 entry (D-264), then the render spike S2c and the format-5 entry in `docs/CONTENT_PACKS.md`; amend PRD §7.2 per D-261/D-262 when the pages pack is built; then the remaining items of cycle 12's "Next" list (D-250 (2) card frame, A1 and D1 follow-ups, D-243's stand-mode button, SH-01 multi-ayah copy, AU-20 word clip, the crash record) and `apk-0.4.0` with an Arabic check list. Closed #196 and #202 (this records branch contains both). **Workflow blocker for every image-carrying branch (U1 #201, U2 #205, any later UI branch): merging main into it is refused while main has golden images the branch lacks.** Fix for the owner or a local session (only they edit `.github/`): in agent.yml's guard, test for golden images only among files that differ from origin/main, e.g. filter `changed` with `git diff --quiet origin/main HEAD -- "$f"`. Until then, port such branches from main without images (as for U3) instead of merging main. Ported at the cycle's end: U1 as #208 (`agent/u1b-player-completion`, run 49351977987; CI goldens started; then look at the player images, CI check, review, audit, close #201) and U2 as `agent/u2b-resource-manager` (run 49352025236, running at the cycle's end; then goldens, look at the images, CI check, review, audit, close #205). After a goldens task, start a CI check on the branch: the merge tool needs CI on the head. #206 is S2a and S2b-size (`agent/s2a-pages-probe`): not for merge as is (spike code under `spike/`, D-068); review its `docs/spikes/S2-pages.md` and keep the probe for P-1. Lessons: a review task must say to read `flutter analyze`'s whole output (one confirming review cut it with `tail` and answered NOT READY); every merge into main makes each open pull request behind, so merge the readiest first and batch the merge-main runs; the records branch is not on origin during the cycle, so expert tasks must carry the decisions they need in their text.

**Lead cycle 12, 2026-12-14 (autonomous lead, D-203).** Ledger at the start: $308.74 of $399 spent. #196 (cycle 11's records) could not merge (behind main; the merge tool needs the branch to contain main); this cycle's records branch contains it, so close #196 once this cycle's records pull request merges.
- **Merged #192 (A1):** fix run 49262800567 (opus, $1.61) restored "continue listening" at its saved offset through `PlayerRepository.play(from:)` (A1's seek rule had made the old play-then-seek a no-op); full review READY run 49266662880 (opus, $1.73; ran on a separate branch, so the merge tool refused it: **reviews must run on the pull request's own branch**); confirming review READY run 49268800550; audit CONFORMS run 49267557301. D-245 amended with the final seek rule and the start offset. A1 follow-ups (audio-builder, not yet started): `player_state.dart:140` `seekable` is true for a surah clip while its file is looked for and after a cut-short lookup; a lock-screen seek across a gapless boundary is untested; one notification with position > length when `from` exceeds the file (`player_repository.dart:909-913`); stale comment `record_listening_position.dart:13`. Device checks pending: seek to the end while paused; VBR lengths; a lock-screen seek in a basmala.
- **Merged #195 (S1, strings batch 3)** after merge-main runs 49262838808, 49269596826 and reviews READY 49267106687, 49273198015. Closed #191.
- **C1** (`agent/c1-size-basmala-riwaya`, runs 49262913720, 49268501602, 49273642127): `apk.sh` reports NF-06 sizes (universal, per-ABI estimates, base download with the default recitation and timing packs) in `holyquran-<v>.size.json`, warning only (D-247); publishes even when the catalogue cannot be read. `apk-0.3.0`: 72.3 MB, of which native libraries for three ABIs are 68.1 MB; arm64-v8a about 26.9 MB. AU-24 and G7 findings in D-247. Review READY 49271882727; after merge-main, confirming review run 49283243585.
- **E1** (`agent/e1-perf-of07-cards`, run 49263901070, $2.65): NF-04 and NF-09 device scenarios in `integration_test/perf/` with a README protocol; OF-07 test (deleting a pack keeps bookmarks and notes; fails against a mutant); `docs/plans/G20_CARD_FINDINGS.md`. Review READY 49271844477 (should-fix: D-157 (8) is out of date; two RD-14 identity questions: which identity card a bookmark uses, `SearchResult` or `AyahRow`, and whether the card without the base pack keeps its frame). Merge-main run 49280786113.
- **U3** (`agent/u3-tafsir-search-share`, run 49273736453, $2.09): tafsir mode in search (TF-07) and a share action on a tafsir passage with its attribution (TF-10); not built: a book filter, the long-passage clamp, saving tafsir queries to history. Goldens by CI (11 images; the lead looked at results and share in paper). Merge-main run 49280879724; then review and audit.
- **U4** (`agent/u4-level-firstrun-notices`, run 49268017559, $3.13): G15 (first-run redirect), G16 (LV-04 always show), G19 (context sheet line height) committed; G17 blocked (reason in the pull request's report); G18 an identity gap (no note mark drawn on the ribbon). Goldens task started; then review and audit.
- **U1** (`agent/u1-player-completion`, run 49277391706, opus, $10 cap): G1-G6 of the player; running at this writing.
- **Flaky test identified** by U3's builder: `recitation_streaming_e2e_test` (fails in the full suite, passes alone). To fix: a test-engineer task.
- Decided D-247 (NF-06 size is a target; AU-24 files; G7 deferred), D-248 (OF-04: timing pack and recitation index follow the recitation pack's network rule; Wi-Fi only governs the rest).
- **End state of cycle 12.** **Merged #197 (C1)** on confirming review READY run 49283243585. **U3 (#199):** review 49284280697 NOT READY (should-fix: TF-07 also asks for search inside one chosen tafsir; failed share is silent) and audit 49284695653 DOES NOT CONFORM (tafsir-mode hint still «ابحث في القرآن»; duplicated card constants); fix run 49286303115 (hint `searchFieldHintTafsir`, D-249; book filter with the existing tafsir picker; constants from `SearchResult`) running at the cycle's end. Fix run done ($0.95): hint, book filter (`RadioRow`s, hidden under two books), constants from `SearchResult`; share-failure feedback not built (needs a string, e.g. `tafsirShareFailed`, worded by the lead). D-250 (3) run 49297866610 (book line as `SourceBadge`; «قارئ التفسير» in `.qk-result-more` style; null surah name shows numbers) running at the cycle's end; then CI goldens (new `search_tafsir_books_*`, changed `search_tafsir_empty_*` and results), review and audit. **U1 (#201, run 49277391706, opus, $3.46):** G2-G6 built (seek track on `seekLength`/`seekable`, time with a new `clockTime` helper, buffering word, repeat counter announced on change and hidden for unlimited repeat, ayah-to-ayah, page-to-page, a consecutive set of surahs, to the end of the mushaf, empty queue); G1 (stop, next/previous surah) an identity gap: `design/identity-boards/Screens2.dc.html:105-113` draws none, icon proposals wait in `docs/plans/icons/README.md`. Goldens task started (new `player_screen_buffering_*`, `range_sheet_surah_set_*`, `queue_sheet_empty_*`; changed `player_screen_*`, `player_screen_unlimited_*`, `range_sheet_*`): look at them, merge main, review, audit. Open for an expert decision: G1's buttons and icons; a counter string for unlimited repeat (U1 proposed «التكرار {current}»); U1's two choices (a set of surahs is a consecutive run; no counter for unlimited repeat). **Merged #198 (E1)** after merge-main run 49292352143 and confirming review run 49297158511 (the first merge-main run 49280786113 did not land). **U4 (#200):** goldens made by CI (not yet looked at); merge-main run 49292390916; review run 49297904780 and audit run 49297942922 started before #198 merged, so read them, then merge main again and a short confirming review (the audit stands if no lib/ui change); G17's blocker not yet known (the review was asked); D-250 (4) says the UD-05 note mark is composed (the `note` icon beside the ayah's first line), a follow-up for U4 or a new task. **D-250** (expert run 49286389793): bookmarks keep `SearchResult` (owner's D-146 (5)); the card without the base pack keeps its frame; the tafsir result card accepted with three changes; the note mark composed. `docs/DESIGN_SYSTEM.md:279` amended. E1's should-fix: D-157 (8) is out of date (lead, next cycle).
- **Next:** finish U3, U1, U4 (merge one at a time; merge main into the rest before each final review; review on the pull request's own branch); then U2 (resource manager, with D-248's `wifiOnly` and D1's should-fixes), the D-250 (2) card frame, A1 follow-ups, D1 data follow-ups (a deleted pack mid-search fails the search, `tafsir_search_repository.dart:55-63`; tests for a pack installed late or deleted mid-search; non-`PackFailure` exceptions escape `search`), the flaky `recitation_streaming_e2e_test`, an expert decision on U1's G1 and counter questions, D-243's stand-mode button, SH-01 multi-ayah copy, AU-20 word clip, the crash record; then `apk-0.4.0` with an Arabic check list.

**Lead cycle 11, 2026-12-14 (autonomous lead, D-203).** Ledger at the start: $273.11 of $399 spent.
- Merged #190 (cycle 10's records, first). **#189 (C2 + W1e) merged:** fix run 49234005154 (opus, $1.53, `508605af`) fixed all four findings of review 49231764051; merge-main run 49237874117; final review READY run 49241524663 (opus, $1.32), audit CONFORMS run 49241557442. Closed #188 pointing to #189. The review's should-fixes went into A1 (below). Open follow-ups from D-242: the recitation's delete size leaves out the timing pack; no flow test with a real-format timing pack over the local server.
- **Published `apk-0.3.0`** (release run 49246165594, from main after #189): `holyquran-0.3.0.apk` 72,284,388 bytes, SHA-256 `3fb414fa…5408` (the lead downloaded it and checked the hash), debug-signed. Arabic check list in #130 (tafsirs in resources, first-use offer, a tafsir with its source, word highlighting for the two timed recitations and its lag, ayah-only highlighting for the others, speed change, the D-240 picker pieces). Pending: the owner's phone checks, including SY's 150 ms / 95 %.
- **Phase 1 gaps plan:** planning run 49241654319 (opus, $2.83) → `docs/plans/PHASE1_GAPS.md` (31 gaps G1–G31, waves 0–2, B0.3 track). It supersedes the stale "partial" notes in "In progress" above.
- **D-243** (expert run 49243011948, opus xhigh, $2.45): page mode starts up to publication (O-19); four recitations suffice; stand mode per D-162 (3) with tap-to-exit; O-18 answered by a local crash record the user mails himself; WQ-02/03 move to Phase 2 if row 19 is not Ready (O-20); SH-01 by a `Stepper` in the copy sheet; row 6 Ready for the two drift-passed recordings (`docs/SOURCES.md` updated) and AU-20 may be built. **D-244** (lead): strings batch 3. **D-245** (lead): seek within an ayah file (A1).
- **S1** (strings, D-244): built on `agent/s1-strings-batch3` (#191, run 49243131779) but it could not take main (main's golden images); ported to `agent/s1-strings-v2` (second port run 49249785916, without the generated files, regenerated); review run 49253605395 running at this writing. Close #191 once the v2 pull request merges.
- **A1** (`agent/a1-player-seek-state`, run 49244763304, opus, $4.20): seek state, buffering and repeat number exposed; spoken range placed at the current position after a slow timing load or pack change; `docs/PACK_CATALOGUE.md` sentence fixed. The builder once saw 1 unexplained test failure (the known flaky one?). Review run 49251575722 (opus) running.
- **D1** (`agent/d1-tafsir-search-share`, run 49244727079, sonnet, $1.11): tafsir search provided (TF-07); `ShareService.shareText` (TF-10). OF-04: the install path already honours `wifiOnly`; the hard-coded `false` is in two `lib/ui` view models, so U2 fixes it. Review run 49251820275 (opus) running.
- **B0.3 blocked** (`agent/b03-page-sources`, run 49246229512, opus, $3.78): QUL states no licence for its 1421H layout and glyph data (`licence: null`, account needed), so under D-243 (1) it is not used; no official KFGQPC download of 1421H page fonts exists now (old addresses 404; an archived `AllPartsFonts.zip` holds the `QCF_P` set QUL pairs with the 1405H print). Nothing pinned; findings in `docs/content/PAGE_SOURCES.md` and `QUL_PAGE_LAYOUT_TERMS.txt` on that branch; review run 49253517404 running. `docs/SOURCES.md` row 3's "under QUL's terms" is wrong (there are none). Questions for the owner in #130: which print the page fonts follow (1421H per D-004), and whether to ask KFGQPC (info@qurancomplex.gov.sa) for the page fonts and line data with distribution permission.
- **End state of cycle 11.** Merged **#193 (D1)** on review READY run 49251820275 (opus; read its should-fixes and notes into U2/U3) and **#194 (B0.3 findings, docs/content only)** on review READY run 49258391266 after merge-main and the terms-file line (run 49255458000). `docs/SOURCES.md` row 3 is back to Verify (D-246). **S1 (#195, `agent/s1-strings-v2`):** review 49253605395 finished before merge-main run 49255420036; re-review run 49262109979 was running at the cycle's end, but #194 merged after it started, so the branch is behind main again: an agent merges main, then a short re-review, then merge; then close #191 (`agent/s1-strings-batch3`) pointing to #195. **A1 (#192):** review 49251575722 NOT READY (blocking: `_seek` ignores `seekable`, so lock-screen and queued seeks bypass D-245; should fix: a seek queued across a gapless boundary applies to the next track; missing tests). Fix run 49255164606 (opus, $6 cap) finished at the cycle's end, not yet read: read its report (it states the final seek rule; amend D-245 if it differs), merge main (behind after #194), then an opus review, then merge. **Then** C1 and E1 (Wave 0), Wave 1 (U1 after S1 and A1; U2 after S1, with OF-04's `wifiOnly` in the two `lib/ui` view models; U3; U4), D-243's stand-mode button, SH-01 multi-ayah copy (the lead words its template, label and title first), AU-20 word clip, crash record (M1.11). Merge one branch at a time and merge main into the others before their final review, to avoid re-reviews. Money: about $112 of $399 left at the cycle's end; spend with care (D-224 (1)).

**Lead cycle 10, 2026-12-14 (autonomous lead, D-203).** Ledger at the start: $243 of $399 spent.
- Merged #186 (cycle 9's records, first). #184 (B0.7): pins filled by run 49200402236; merge-main and D-241 listing (`in_catalogue` true, `first_use_tafsir` `tafsir-ziydia-183`) by run 49204042633; review READY run 49206102729 (opus, $0.59), which ran `tafsir-ziydia-440.sh` end to end without publishing (integrity suite 11 passed; files byte-identical to the pins). Its notes, follow-ups: `catalogue2_release.py:123-149` does not compare a fetched tafsir manifest's SHA-256 with its pin; `:321` allows at most one role where D-228 says exactly one (guaranteed upstream by `tafsir_release.py:82-86`); release.yml does not check the tag matches the script's book (all release scripts).
- **Published:** `tafsir-ziydia-183-1`, `-276-1`, `-440-1`, `-471-1`, `-473-1`, `-514-1` (release runs 49210783032, 49210785081, 49210787204, 49210789151, 49210791212, 49210793619). The lead downloaded the six manifests and `.sig` files: SHA-256 prefixes equal the pins, and all six Ed25519 signatures verify with the key in `lib/config/signing_keys.dart`. Then `catalogue-2` again (release run 49211530320): 14,499 bytes, signature verified, 12 packs (4 recitations, 2 timing, 6 tafsir), role `first-use-tafsir` on `tafsir-ziydia-183` only. Never dispatch the six tafsir tags again.
- #183 (D-224 follow-ups): merge-main and the flaky-test fix by run 49204015680 (`settle` and `waitUntil` fail loudly after a bound instead of returning silently); merge-main again after #184 by run 49211207967; final review READY run 49213005482, audit CONFORMS run 49213027207. **Merged.** The review's should-fixes (unbounded `until` at `pack_install_repository_test.dart:412` and `notifiedUntil` at `sheets_harness.dart:315`; 30 s bounds beaten by the runner's 30 s timeout) went into C2/W1e's task (item 4).
- **Published `apk-0.2.1`** (release run 49215709099, from main after #183): `holyquran-0.2.1.apk` 72,169,700 bytes, SHA-256 `95c52e4c…59a6`, debug-signed (D-214); it still reads `catalogue` (format 1), so tafsirs appear only from C2's APK. The Arabic check list (8 items: setup reciter with default, listen tab surahs and picker, play from an ayah shows the player, the four recitations, first play installs the small pack with working controls, no network shows the connection error, a Wi-Fi-only download does not block playing on mobile data, a failed save keeps the picker open) is in #130. Pending: the owner's phone checks.
- **C2 + W1e** (#188, `agent/c2-w1e-timing`): data/audio half by run 49215782344 (opus, $9.62): `catalogueAddress` to `catalogue-2`; the real catalogue-2 parsed by the app's parser in a throwaway test (signature valid, 12 packs, first-use `tafsir-ziydia-183`, both timing packs bound); the timing pack installs with its recitation (D-242); `PackWordTimingRepository` wired; `PlayerSpokenRangeRepository`; `MushafViewModel.follow.spokenRange` (`ValueListenable<SpokenRange?>`); the integrity suite's timing case; the four test waits bounded at 20 s by Stopwatch. UI half by run 49221518774 (opus, $2.55, `cf8c2a97`): `spoken_words_layer.dart` paints the range under the text with the existing `.qk-hl-word` painter (one rect per line for a range, as D-141 (5)); 6,667 passed; goldens to make: `reader_spoken_range_{paper,night,sepia,contrast}.png`. #188 could not take `main` after #187 brought images, so port run 49225259910 applies it to `agent/c2-w1e-v2` without images. Port done (run 49225259910, `d0818436`); APK 0.3.0 build 5 by run 49228670482; goldens by CI (`309b4037`, four `reader_spoken_range_*` images; the lead looked at paper: the range's fill and 2 px line across two lines, inside the ayah highlight). Review run 49231764051 (opus) **NOT READY**: blocking, `timing_pack_follower.dart:54,82-83` never retries a failed timing pack after the recitation is reinstalled (D-242 (2)); should fix, `word_timing_repository.dart:156,182` keeps removed packs' databases open; notes, `spoken_range_repository.dart:83` late timer after a speed change, `catalogue_providers.dart:48` long line. The live catalogue-2 parsed cleanly with the app's parser. Audit run 49231790374 (on `309b4037`) was still running. Fix run 49234005154 (opus, $5 cap) was running at the cycle's end. **Next cycle first:** merge this records PR; read the fix run; then a new opus review and an identity audit started after its head (the audit of `309b4037` no longer counts), CI green, level with `main`; merge its pull request (find the number with `list_prs`; if `agent/c2-w1e-v2` has none, a run must open one); close #188 pointing to it, then `apk-0.3.0` with an Arabic check list (tafsirs in the resources manager, the first-use tafsir offer, word highlighting for Minshawi murattal and Abdul Basit mujawwad, SY's 150 ms / 95 % as a phone check, the two D-240 pieces). Follow-ups from the data half: the recitation's delete size leaves out the timing pack; no flow test with a real-format timing pack over the local server; every installer notification re-reads the ayah's timing.
- **D-240 (2) picker pieces, merged #187:** build run 49215825833 (opus, $1.42); goldens by CI (eight images; the lead looked at paper and night); review READY run 49219570373; audit run 49219591284 DOES NOT CONFORM (the card's `ProgressBar` had no label for screen readers); the lead decided the card takes ModeChips' radio semantics (`checked`, `inMutuallyExclusiveGroup`) per D-240 (2) "with its semantics"; fix run 49221326841; review READY run 49223823966, audit CONFORMS run 49223850016.
- Decided D-241 (lead): the six books listed in catalogue-2 inside B0.7's own pull request; `catalogue-2` published only after the six Releases. D-242 (lead): catalogue-2 in the app; the timing pack's install, delete and retry rules; the spoken range.

**Lead cycle 9, 2026-12-13/14 (autonomous lead, D-203).** Ledger at the start: $193.16 of $399 spent.
- **D-224 (2), the empty app:** fix run 49172456697 (opus, $14.24) found five causes: the catalogue was never fetched at start (`catalogue_providers.dart`); playback needed a recitation pack only the resources screen installed; setup stored no choice and had no default; the listen tab had no surahs and the picker no tap action; the play sheets needed an existing plan. Review READY run 49181840009, audit CONFORMS run 49181857868. **Merged #181.** Decided D-227 (default = first Ready recitation in catalogue order, today Abdul Basit mujawwad; setting `listening.recitation`; the ~800 KB recitation pack installs when chosen or first played, over any connection).
- Follow-ups (`agent/d224-followups`, run 49183131527, opus, $7.56): buffering state during the install, error kinds (connection vs missing vs failed), a Wi-Fi-held download no longer blocks the recitation pack (the downloader lets a job whose network is available go first; D-227 (3)), picker keeps open on a failed save, one riwaya check for both sheets, the play-options sheet listens to the choice, the latest play request wins; plus `base_pack.json` APK 0.2.1 build 4 (run 49191734072, whose workflow check saw 1 intermittent failure of 6,596; CI on the same head passed). Review run 49194578904 (opus) **NOT READY**: a download that loses Wi-Fi mid-file still blocks the recitation pack (`pack_install_repository.dart:551,590-616`), so the player buffers 60 s then shows a connection error; 403/5xx shown as connection errors; small notes. Fix run 49196746585 (opus, $2.60, commit 66c77571): a job waiting for its network, idle or mid-file, yields its turn and keeps its partial file; error kinds per D-227 (4); disposal ends a wait; `until`'s 20 s timer and the sheet tests' polling removed; 6,602 passed twice in the agent's run. **Flaky test:** twice the agent workflow's own check saw exactly 1 failure of about 6,600 (runs 49191734072, 49196746585) while agents and CI passed; not yet identified. At the cycle's end, review run 49200306234 (opus, asked to run the suite three times and name the flaky test) and audit run 49200326342 were running on 66c77571. **Next cycle first:** read both; if READY, CONFORMS and CI green, merge, then `dispatch_release` `apk.sh` tag `apk-0.2.1` and post the Arabic check list (choose a reciter in setup and in the listening tab, the listening tab's surahs, play from an ayah streams it with the player in the sheet, the four recitations, no network shows the connection error, a Wi-Fi-only download in progress does not block playing on mobile data). D-227 gained (3) download order and (4) error kinds.
- **B0.7 release scripts** (`agent/b07-tafsir-release`, run 49189612053, opus, $6.65, commit 0f1ca124): `tafsirs.json`, `tafsir.sh`, six wrappers (fetch, size and SHA-256 pin check, `pack.py verify`, the app's integrity suite bound to `text-hafs-kfgqpc-2`, manifest in `to-sign.txt`); `catalogue-2` lists the six behind a switch `in_catalogue` (false) with titles from each pack's stored book title (tafsir manifests have no title field); `first_use_tafsir` empty (set it to 183 per D-228); tools/release 339, tools/packs 1,319, flutter 6,574 passed. **Blocked:** the release job has no token, so the draft `tafsir-ziydia-unsigned` is unreadable (asset URLs 404) and the six pins (file names, sizes, SHA-256) are null. **Owner action asked in #130, done by the local session (D-240 (3)):** `tafsir-ziydia-unsigned` is a public pre-release. Pin run 49200402236 (sonnet: merge `main`, pins from the public assets, `first_use_tafsir` 183) was running at the cycle's end; then one review, merge, six `tafsir-ziydia-<book>-1` Releases, `in_catalogue` true, `catalogue-2` again. Not yet reviewed (deliberately: one review after the pins).
- **Identity gaps, settled by D-240 (2):** while a recitation pack downloads its row shows the identity's `ProgressBar` (tone `primary`) filled by bytes received; the selected reciter card takes `ModeChips`' selected pattern (`primary-soft` fill, `check` icon, semantics). **To build (ui-builder, then audit)** after the follow-ups merge, since both touch the picker.
- **W1c and W1d ported** (main's `.github/` changed, so #174 and #175 could not take `main`; both closed): W1c as #180 (port run 49172474671, review READY run 49174329779, merge-main 49176374395, re-review READY 49178123582); W1d as #182 (port run 49183151100, review READY run 49185234023, audit CONFORMS run 49185253881). W1d's should-fix for W1e: `test/integrity/installed_pack_integrity_test.dart:26` and `installed_packs.dart:38` have no `timing` case (a real timing pack falls into the text suite); `docs/PACK_CATALOGUE.md:84-86` unclear sentence on refusing a non-timing pack. `docs/CONTENT_PACKS.md` still calls the timing reader a later task.
- **Published:** `timing-minshawy-murattal-1` (release run 49179721352), `timing-abdulbasit-mujawwad-1` (49179723226), `catalogue-2` (49181875492; the lead downloaded it: 8,321 bytes, 64-byte `.sig`, six packs, `word_timing` true for exactly the two D-182 recitations; the W1d reviewer parsed it with the app's parser). The app still reads `catalogue` (format 1) until C2.
- Decided D-228 (expert run 49189634187): `tafsir-ziydia-183` is the `first-use-tafsir`, with its conditions.
- **Next, in this order:** merge the follow-ups (if READY and CONFORMS), Release `apk-0.2.1` with `apk.sh` and an Arabic check list in #130; D-240 (2)'s two identity pieces (ui-builder, review, audit; can go into 0.2.1 if quick, else 0.2.2); review and merge B0.7's release scripts (pins and the D-228 role), publish the six `tafsir-ziydia-<book>-1` Releases, then the catalogue; W1e with C2 (the app reads `catalogue-2`; the timing pack installs with its recitation; highlight) and the integrity-suite timing case; APK 0.3.0.

**Lead cycle 8, 2026-12-11/12 (autonomous lead, D-203).** Ledger at the start: $186.04 of $199 spent.
- Merged: #172 (cycle 7's records, first); #173 (W1b, after fix run 48891440444 and merge-main run 48893946799; review READY run 48895917369 (opus, $0.37); its should-fix: `tools/packs/tests/test_manifest.py:354` `TimingManifestRefusalTest` sits after `unittest.main()`, so it runs only under discover; notes: `timing_build.py:289-292` `left_out_segments` does not count defects in dropped ayat, `timing_build.py:317-319` a redundant variable).
- W1c (#174, `agent/w1c-timing-release`, run 48897349230, sonnet, $2.47): pins, `timings.json` with D-222's lists, `timing.sh` and the two wrappers, `catalogue-2.sh`; 298 release tests, 1,318 pack tests, full `flutter test` passed; both wrappers ran end to end on the real files without publishing; signing stays in the publish job. **Not reviewed yet.**
- W1d (`agent/w1d-timing-reader`, run 48897375319, sonnet, $2.59): format-4 manifest and `TimingPackDatabase`, `timingBinds`, `PackWordTimingRepository` (not yet wired in `lib/config`), catalogue format 2, installer refusal, `docs/PACK_CATALOGUE.md` format 2. It touched one line of `lib/ui/features/resources/views/sections/pack_category_section.dart` (a `PackKind.timing` switch case) and `testing/packs/raw_pack.dart`, so it needs an identity audit as well as review. The agent did not re-run `test/ui` outside `features/resources`; CI decides. `docs/CONTENT_PACKS.md` still says the reader is a later task (fix in the records once W1d merges). **No pull request seen yet, not reviewed.**
- Decided: D-223 (lead: the timing pack's catalogue title is the recitation's attribution line; W1c and W1d details).
- **Stopped by the ledger:** after W1c and W1d it showed $191.67 spent and $15 reserved with no active run, so `available_for_new_runs_usd` was negative and the W1c review was refused. **Next cycle first:** merge this records PR; then, if the ledger allows, opus review of #174 (behind-main check first), and review plus identity audit of W1d (its PR, merging `main` first if behind); then C2/Releases per D-221 (4).

**Lead cycle 7, 2026-12-11 (autonomous lead, D-203).** Ledger at the start: $172.16 of $199 spent; about $19 left for agent runs, so the whole of W1 does not fit in the remaining cap.
- Merged: #169 (cycle 6's records, first), #170 (A8: the 040078 description, `tools/release/README.md`'s APK values, `test_irregular_list.py` checks each entry; review READY run 48867906270).
- Decided: D-221 (expert run 48864743026: W1 split into W1a–W1e; `tools/packs/word_boundaries.json` for joined words, accepted on automatic checks and review; a listed problem drops that ayah's word timing only; pack kind `timing`, format 4; catalogue format 2 as Release `catalogue-2`), D-222 (lead: W1a's measured dropped lists and the quran-align pins).
- W1a (`agent/w1a-word-map`, run 48868106964, $2.59): #127 ported onto a branch from `main`, `word_boundaries.json` (joins 15:7, 27:20, 36:22; unmapped 24:21), `--boundaries` and `--dropped`; both D-182 folders exit 0 on the real files with D-222's lists; 1,250 pack tests. Review run 48877145702 (opus) NOT READY: a marks-only segment merged into the previous one was never checked for time going back; fix run 48877823118 reports it as `out_of_order` (real-file lists unchanged, 1,253 tests); review READY run 48885032866. **Merged #171** (`304748f`). Closed #127 (ported).
- W1b (`agent/w1b-timing-pack`, run 48885458140, $2.19): `pack.py timing` (also takes `--table` and `--config`), the independent verifier `verify_timing.py` (`verify` and `sign` take `--text-pack` and `--recitation-pack`), "Format version 4" in `docs/CONTENT_PACKS.md`; 1,311 pack tests. Merge-main run 48890884752; opus review run 48890911112 ran beside it (two runs on one branch do not always queue) and was **NOT READY** only because the branch lacked `main`, with should-fixes: untested refusals (`timing_build.py:242-243` riwaya, `manifest.py:241-251` three, `timing_database.py:37` no segment), one message for two conditions (`test_timing_build.py:189-192`), the verifier not checking the bound text pack is format 3 (`verify_timing.py:218-252`). Fix run 48891440444 (merge `main` if needed, those tests and the check) was running at the cycle's end. **Next cycle first:** read its report, then a new opus review started after its head, CI, merge. Never dispatch a review in the same breath as a run that commits to that branch. The agent's suggestion for W1c (lead's call, not the owner's): check that the quran-align file's folder name equals the last part of the recitation pack's `base_url`.
- Next, in this order: W1b (`pack.py timing`, verifier, format 4 in `docs/CONTENT_PACKS.md`); W1c (`tools/release/` pins from D-222, `timings.json`, `timing-*.sh`, catalogue format 2); W1d (app reads format 4 and catalogue format 2; may run beside W1b–W1c); Releases `timing-minshawy-murattal-1`, `timing-abdulbasit-mujawwad-1`, `catalogue-2`; C2; W1e (SY-02 highlight); APK 0.3.0. The owner's phone checks of `apk-0.2.0` (cycle 6, items 1–18 in #130) are still pending.
- Follow-ups still open: the set-repeat disc's paper and sepia contrast (about 2.83:1); the English changelog summaries of version 1 packs; `testing/flows/flow_session.dart:80` over 80 columns; `test/l10n/phase1_strings_test.dart` does not list A6's three keys.

**Lead cycle 6, 2026-12-11 (autonomous lead, D-203).** Ledger at the start: $159.52 of $199 spent.
- Merged: #166 (cycle 5's records, first), #165 (A5: D-217 and D-218 in `tools/packs/hqpack/mp3.py`; fix run 48821911773 refuses a whole Layer III frame at byte 0 of a lead-in and a lead-in starting with a container signature; final review READY run 48828834763 (opus); its note: `tools/packs/README.md:68` says a lead-in is "not whole frames", which claims more than the code checks; follow-up).
- Also merged: #163 (A6: player errors with D-219's wording; review READY run 48837793291, audit CONFORMS run 48837827360).
- **Published:** `recitation-abdulbasit-mujawwad-1` (release run 48832776356), `recitation-minshawy-mujawwad-1` (release run 48836022343). With `recitation-minshawy-murattal-1` (cycle 4), three of four recitation packs are out.
- **Failed:** `recitation-abdulbasit-murattal-1` (release run 48832772754; nothing published, tag unused): `040078.mp3`'s lead-in starts with a whole MPEG-2 frame (diagnosis run 48835607155). Decided D-220 (lead): per-folder lists of irregular files gate the build; a foreign stub frame may open a lead-in. Merged #168 (A7, run 48839528404: `irregular_files` in `tools/release/recitations.json`, `check-irregular` in `recitation.sh`; final review READY run 48852725522 (opus), whose should-fix: the comment at `tools/packs/hqpack/mp3.py:264` and `docs/CONTENT_PACKS.md:454` call 040078's 38 bytes "0xFF and zeros" while they are five 0xFF then other data; follow-up). `recitation-abdulbasit-murattal-1` dispatched again after the merge.
- Merged #167 (C1: `catalogueAddress` = `https://github.com/mohiyaldeenCS/Holy-Quran/releases/download/catalogue/catalogue.json`, `catalogueProviders` always configured; `tools/release/base_pack.json` `apk_version` 0.2.0 build 3; review READY run 48859444884).
- **Published:** `recitation-abdulbasit-murattal-1` (release run 48854271511; all four recitation packs are out), `catalogue` (release run 48859475453; the lead downloaded `catalogue.json`, 5,856 bytes, four recitation packs, and its 64-byte `.sig`). `apk-0.2.0` (release run 48861835278): `holyquran-0.2.0.apk` 71,940,320 bytes, SHA-256 `5735b07a…89eb`, debug-signed (D-214); the Arabic check list is in #130.
- Running at the cycle's end: A8 (`agent/a8-release-doc-followups`, run 48861923247; follow-up 2's first part below). Review it (sonnet) after main is merged in, then merge.
- Open at the cycle's end, in this order:
  1. The owner's phone checks of `apk-0.2.0`: the four recitations stream and download, ayah highlighting, the irregular files 2:76, 25:20, 40:78 (lead-ins), 3:49, 3:52, 3:153, 31:5 (inner tags), 30:51 (truncated tail) play to their ends; the player's three error sentences (D-219).
  2. Follow-ups (small, one content-engineer run): `tools/packs/hqpack/mp3.py:264` and `docs/CONTENT_PACKS.md:454` misdescribe 040078's 38 bytes; `tools/release/README.md:133`, `:144` still say 0.1.1 and build 2; `tools/release/tests/test_irregular_list.py:82`'s name claims more than it checks. One ui/data run: `testing/flows/flow_session.dart:80` comment over 80 columns; `test/l10n/phase1_strings_test.dart` does not list A6's three keys (it needs a docs path as source; D-219 lives in DECISIONS.md).
  3. Earlier follow-ups still open: the set-repeat disc's paper and sepia contrast (about 2.83:1); the English changelog summaries of version 1 packs.
  4. Next stream-A work per `docs/plans/FIRST_RELEASE.md`: W1 (#127 ported to a branch from `main`: word timing for the two D-182 recitations), then the remaining partial Phase 1 tasks and B0.3 (page mode). Zaydi tafsir packs stay blocked (section 3 of that plan).

**Lead cycle 5, 2026-12-11 (autonomous lead, D-203).** Ledger at the start: $142.55 of $199 spent.
- Merged: #160 (cycle 4's records, first), #159 (R3: text pack version 2, APK version from the pin; reviews READY runs 48793662898, 48798602163), #158 (B0.2 read-time token rule, `FontRejected`, font cache; reviews READY runs 48798634188, 48802515187), #146 (AU-09 «تكرار بلا نهاية»; the lead looked at all 12 images; review READY run 48807813410, audit CONFORMS run 48808246037), #164 (K2, ported from #161: pin `text-hafs-kfgqpc-2`, APK 0.1.1 build 2, v2 manifest fixture; review READY run 48813892928, which built the real APK: `holyquran-0.1.1.apk` 71,940,320 bytes, integrity suite passed with the signature required). Closed: #161, #162 (ported).
- **Run done:** Release `text-hafs-kfgqpc-2` (release run 48800067560): manifest SHA-256 `32469809…a800d`, equal to R3's reproducible build; the lead verified its Ed25519 signature with OpenSSL. Never dispatch `text-hafs-kfgqpc-1` or `-2` again.
- **Run done:** Release `apk-0.1.1` (release run 48816881136): `holyquran-0.1.1.apk` 71,940,320 bytes, SHA-256 `38a76989…010f` (the reviewer's local build had the same size; debug keys differ per machine). The Arabic check list (0.1.0's plus three search checks) is in #130. `recitation-minshawy-mujawwad-1` failed (release run 48802921429, about 15 minutes): 30:51 ends with a truncated frame (diagnosis run 48805888719); the tag is unused.
- **Abdul Basit diagnosis** (runs 48792246932, 48798160192): not a bit-rate problem. Murattal 64: 14 files are the 192 folder's files with a 182–485-byte cut-frame lead-in. Mujawwad 128: four files hold one 128-byte `TAG` block mid-file. ffmpeg decodes all of them.
- Decided: D-217 (expert run 48801738737: reader accepts a lead-in and one mid-file `TAG` block; packs keep their folders and rates; order), D-218 (lead: a truncated last frame), D-219 (expert run 48815177377: A6's error wording; `resourceFileRejected` «الملف لم يجتز التحقق»).
- **Rule learned:** once a merge brings golden images into `main`, no older agent branch can take a merge of `main` (the workflow refuses pushes that carry .png). Port such a branch with `git diff --binary origin/main...origin/<old> -- . ':(exclude)*.png'` onto a new branch from `main` (done for K2 → #164 and A5 → `agent/mp3-reader-irregular-files-v2`). Merge image-carrying pull requests last, or port the others right after.
- Open at the cycle's end, in this order (see the cycle's last lines below for what finished):
  1. A6 #163 (`agent/player-error-states`): the player shows `fileMissing` and `playbackFailed`, and the rejected-file alert gets a title. Review READY run 48813786858, audit CONFORMS run 48813821663 were on the head before D-219's wording fix (run 48815647217). Fix run 48815647217 was still running at the cycle's end. It needs a new review and audit after its head, plus a merge of `main` (K2 merged after it started; no .png in K2), then CI, then merge.
  2. A5 (`agent/mp3-reader-irregular-files-v2`, run 48810804968; main merged in by run 48818356564): D-217 re-applied from #162, plus D-218; real files read: 30:51 `truncated_tail_bytes` 231 (its frames are 192, not 128), 3:52 `inner_tag_offset` 18,686. Final review run 48821026794 (opus): **NOT READY** — a lead-in of whole frames that change sample rate or MPEG version is skipped past instead of refused (`mp3.py:235`, `:248-254`); up to 1,440 bytes of anything (a frame plus junk, a `RIFF` header) pass as a lead-in; `recitation_audio.py:11-13` omits D-218. Fix run 48821911773 was running at the cycle's end (refuse any complete frame and container signatures in a lead-in; real files 002076, 040008, 009012, 003052, 030051 re-read). Then a new opus review after its head; if READY and CI green, merge, then `dispatch_release` `recitation-abdulbasit-murattal.sh` tag `recitation-abdulbasit-murattal-1`, `recitation-abdulbasit-mujawwad.sh` tag `recitation-abdulbasit-mujawwad-1`, `recitation-minshawy-mujawwad.sh` tag `recitation-minshawy-mujawwad-1`, then `catalogue.sh` tag `catalogue`, C1, `apk-0.2.0`. Phone checks: 2:76, 25:20, 40:78, 3:49, 3:52 (all 63 s), 3:153, 31:5, 12:77, 30:51.
  3. Follow-ups: the paper and sepia contrast of the set-repeat disc (about 2.83:1, reproduced from the board; not in `docs/DESIGN_SYSTEM.md`'s contrast exceptions; audit run 48803658276); the English changelog summaries of version 1 packs; «توقيت كلمات» follows the catalogue's `word_timing` alone until W1 (#127).

**Lead cycle 4, 2026-12-11 (autonomous lead, D-203).** Ledger at the start: $113.86 of $199 spent. The lead's own cycle cap ($15) is reserved apart from the agents' runs.
- **Records:** #154 (cycle 3's records) was behind `main` and was closed; its commits are in this cycle's records branch `lead/records-48772023150`. **Rule from now on:** the lead's last step in a cycle is `git fetch origin && git merge origin/main` into its records branch, so the records pull request opens level with `main`; the next cycle merges it before any other merge.
- Merged: #153 (`22a1a4b`, R2 `tools/release/apk.sh` + K1; review READY run 48770304439, which ran the real script: integrity suite with the signature required, release APK 71.2 MB, the four pack files inside byte for byte), #152 (`584c1df`, A1 `pack.py recitation` and `pack.py catalogue` with D-213's measured rate; final review READY run 48774440855 measured seven real Minshawi mujawwad files: 1:1 and 2:255 at 128, 4:8 VBR 182, 42:27 129, the rest 192).
- **Run 2 done:** Release `apk-0.1.0` (release run 48774560849; the first try, 48772347710, failed in under two minutes, most likely because it started before the merge reached `main`): `holyquran-0.1.0.apk` (71,246,448 bytes, SHA-256 `e1e8c5d9…27a5`) and its `.sha256`. Debug-signed (D-214). The Arabic phone check list is in #130. Phone checks pending: KFGQPC sizes and line heights, the ayah marker's 0.5em placement, « » in the copy preview, the sources screen.
- Decided: D-214 (R2 and K1: debug-signed pre-releases until O-11; the release manifest fixture as an exception to D-030). D-213 (3) applied to `docs/CONTENT_PACKS.md` and `docs/PACK_CATALOGUE.md`.
- Also merged: #155 (`0c0d94b`, A3: no production change was needed; `test/data/recitation_streaming_e2e_test.dart`, a loopback end-to-end test of catalogue, signed pack install, the redirect walk by `HttpUrlCheck`, ayah resolution, downloads refused on size or hash, engine ayah events; reviews READY runs 48777023562, 48780102452), #156 (`43b9305`, T4: emlaey search forms per D-216, real build 77,430 forms, 61 two-token words, integrity suite 415 passed; reviews READY runs 48781146872, 48784489625).
- Decided: D-215 (recitation pack manifests: ids, grade A, no export, credit line, no folder or bit rate in shown fields, release order), D-216 (the emlaey search-form rule).
- Also merged: #157 (`5ff7f94`, A2: `recitation.sh`, four `recitation-*.sh`, `recitations.json`, `catalogue.sh`; reviews NOT READY run 48781540789, READY runs 48784878464, 48788155915).
- **Run 3 done:** Release `recitation-minshawy-murattal-1` (release run 48789610800). **Runs 4 and 5 failed** in "Run the build script": `recitation-abdulbasit-mujawwad-1` (run 48789626643, after 15 minutes) and `recitation-abdulbasit-murattal-1` (run 48789623437). The lead could not read the logs (no token; the public API was rate-limited). Diagnosis run 48792246932 (agent/diagnose-abdulbasit-mujawwad, commits nothing) was still running at the cycle's end: **read its report first**. If the cause is a measured bit-rate mismatch, apply D-213's rule (declare the lowest measured rate) in `tools/release/recitation-abdulbasit-*.sh` with a decision entry, review, merge, and dispatch the tags again (a failed build published nothing, so the tags are unused). Run 6 (`recitation-minshawy-mujawwad.sh`) only after 4 and 5 succeed (D-213, D-215 (6)); then Run 7 `catalogue.sh` tag `catalogue`, C1, `apk-0.2.0`.
- Open at the cycle's end, in this order:
  1. #158 (`agent/pack-read-followups`): review READY run 48782606137; a separator inside a span is now refused too (`PackText.hasSpace`); merge-main run 48789590690. Needs a re-review started after its head (sonnet is enough when only a merge was added), CI, merge.
  2. R3 (`agent/r3-text-pack-v2`, pull request not yet numbered here): `text_pack.py` version 2 with an Arabic v2 changelog summary, the v1 entry unchanged; `apk.sh` reads `apk_version` and `apk_build_number` from `base_pack.json`; review run 48793662898 was running. After merge: Run `text-pack.sh` tag `text-hafs-kfgqpc-2`; K2 (data-builder: pin the new manifest SHA-256 and tag in `base_pack.json`, `apk_version` 0.1.1, build 2, the v2 manifest and `.sig` as the test fixture); Run `apk.sh` tag `apk-0.1.1`; tell the owner search works.
  3. #146 AU-09 display last (images): merge `main`, look at every image, review, identity audit, merge.
  4. Follow-ups: UI wording for `fileMissing`, `playbackFailed` and `RecitationFileRejected` (below); the English changelog summaries of version 1 packs (shown only when a newer version exists).
- UI gaps found by A3 (no task yet): the player shows nothing for `fileMissing` and `playbackFailed` (`player_view_model.dart:61`, `player_screen.dart:119-129`); the `RecitationFileRejected` alert has no message (`scope_row.dart:177`); «توقيت كلمات» follows the catalogue's `word_timing` alone (`recitation_picker_screen.dart:75`), so the catalogue says `false` until W1. Device checks: the downloader plugin's redirects and real streaming.

**Lead cycle 3, 2026-12-11 (autonomous lead, D-203).** Ledger at the start: $82.49 of $199 spent.
- **Records first:** the records of cycles 1 and 2 never reached `main` (#150 fell behind `main` and was closed; its commits are in `lead/records-48750433274`). `docs/plans/FIRST_RELEASE.md` and D-206 to D-213 exist only in the records branch, and reviewers keep reporting them missing. **The next cycle merges the records pull request before any other merge**, since any merge makes it fall behind.
- Merged: #149 (`572717c`, R1b `tools/release/text-pack.sh`; reviews READY runs 48752917090, 48756311985; manifest strings per D-210), #151 (`0d65fd0`, the integrity suite's format-3 token rule: only a mark after its word may touch it; review READY run 48760634043). Closed: #150.
- **Run 1 done (D-212):** Release `text-hafs-kfgqpc-1` (release run 48758198362) holds the signed manifest (SHA-256 `2db4dc69…9188`), text sqlite, comparison report, `SHA256SUMS` and `pack-signing-public-key.b64` (`Fui5AAbj…npQ=`); the lead verified the signature with OpenSSL. Never dispatch that tag again (D-210 (4)).
- Decided: D-210 (the manifest's user-facing licence text and KFGQPC link; sharing covers export), D-211 (recitation pack choices of A1), D-212 (Run 1), D-213 (expert: Minshawi mujawwad ships at its lowest measured rate, 128 kbit/s; the folder mixes 192 and 128 and has VBR files).
- Also merged: #148 (`ccb4dfc`, T11: Quran text in the font paired with its pack; no scope means no Quran text; bundled family names refused ASCII-case-insensitively; FontManifest read in `bundled_font_service.dart`; review READY run 48764608839, identity audit CONFORMS run 48764635750). Phone checks: KFGQPC sizes, line heights, the ayah marker's 0.5em placement, « » glyphs in the copy preview.
- Open at the cycle's end, in this order:
  1. #153 `agent/r2-apk-script` (R2 `apk.sh` + K1: key `Fui5AAbj…npQ=` in `signing_keys.dart`, pin in `base_pack.json`, the real manifest and `.sig` committed as a test fixture in `testing/packs/release_text_hafs_kfgqpc_1/`, an exception to D-030 since it holds no Quran text). The first review (run 48765049250) ran the real script: with the comparison report's size cap raised, the integrity suite passed with `HOLYQURAN_REQUIRE_SIGNATURE=true` (435 tests) and the release APK built (71.2 MB, the four pack files inside byte for byte). Fixes in run 48767742129; final review run 48770304439 finished (read its verdict); at the cycle's end `merge_pr` refused only because CI was still running on head `ba46b03`. If READY and CI green, merge, then **Run 2**: `dispatch_release` script `apk.sh`, tag `apk-0.1.0`, pre-release (debug-signed: store keys are the owner's, O-11), and the Arabic phone check list in #130.
  2. #152 A1: D-213's measure applied (`d6f02ae`; 1,114 Python tests); the run ended with exit 1 in a workflow check step after the agent's report: read run 48764662334's log. Behind `main` (T11): merge `main`, final review, merge. Then A2 (`recitation-<id>.sh`, `catalogue.sh`), A3, A4 (Minshawi mujawwad last, `quality_kbps` 128, D-213).
  3. #146 AU-09 display: last (images); merge `main` in, look at every image, review, identity audit, merge.
  4. Then T4 (search forms, `apk-0.1.1`), the follow-ups below, W1 (#127).
- Follow-ups: the app's own read-time check is looser than the suite (`pack_quran_text_repository.dart:403, 411-418`: `_expectSpaces` accepts two touching words); #141's (font failure type, unused `supportedPackFormatVersion`, `load` cache, installer and `font.ttf`); T10's guard exemption by shape (`font_family_guard_test.dart:34`); `tools/release` tests are not run by CI (`ci.yml:71`, only changeable from outside Actions); A2 must state `quality_kbps` 128 for Minshawi mujawwad (D-213) and list A3's encodings in its integration test; risk: everyayah replaces files over time (LAME 3.100 files), a replaced file is refused by its hash.

**Lead cycle 2, 2026-12-11 (autonomous lead, D-203).** Ledger at the start: $36.13 of $199 spent.
- Merged: #141 (`446018d`, T9: the app reads text pack format 3, `PackText.slice`, the pack font repository, `HOLYQURAN_BASE_PACK`; review READY run 48724216842), #139 (`d43f122`, SH-01 three copy forms, re-applied from #133/#115 with goldens remade; reviews READY, identity audits CONFORMS). Closed: #128 and #140 (their commits are in this records branch), #136, #133, #115.
- Decided: D-207 (juz starts from KFGQPC's quarter signs; `jozz` a witness with two exceptions, expert run 48722758981), D-208 (`PackText.slice`; the witness's `options.comparison_sha256`).
- T3 on the real pinned files (run 48725825889): the hafs build writes format 3 and `pack.py verify` passes: 114 surahs, 6,236 ayat, 77,430 words, 4,287 marks, 6,435 presentation spans, 30 juz, 60 hizb, 240 rub, 604 pages, 15 sajdas; juz differences against Tanzil 0; 56 page and 2 quarter differences reported (15:49 against 15:50), not stops (D-203 (5)). The build used `tools/test_copy/provisional_marks.json` as its mark table: the review checks whether the release pack may use it. Ported to `agent/t3-pipeline-format-3-v2` because `main` gained SH-01's goldens.
- Also merged: #147 (`cd3250d`, T10: the integrity suite reads format 3 through an independent reader of presentation spans and takes `--dart-define=HOLYQURAN_REQUIRE_SIGNATURE=true`, which fails a real pack whose signature is not `valid`, also when `manifestPublicKeys` is empty; a font-family guard exempting the pack family; review READY run 48732527130). Release command: `flutter test test/integrity --dart-define=HOLYQURAN_PACK_DIR=<id>/<version> --dart-define=HOLYQURAN_REQUIRE_SIGNATURE=true`. Should-fix follow-ups: the suite's format-3 token rule lets two words touch (`pack_integrity_suite.dart:1064-1066`; only a mark may touch its word); the guard's exemption matches any `x.y.family` (`font_family_guard_test.dart:34`). Closed: #142, #143, #144 (ported to #145, #146, #147).
- Also merged: #145 (`e0bf643`, T3: `tools/packs` builds the KFGQPC Hafs base pack in format 3; D-207 juz rule with `jozz` as witness, both D-207 pairs reported as reviewed; the verifier checks juz and hizb on quarters; `tools/packs/base_marks.json` (D-209); re-review READY run 48743392557). The re-review built the real pack from the pins: 114 surahs, 6,236 ayat, 77,430 words, 4,287 marks, 6,435 presentation spans, 30 juz, 60 hizb, 240 rub, 604 pages, 15 sajdas, and **the app's integrity suite passed on it: 408 passed, 1 skipped, 0 failed**. Closed: #142. Follow-ups: `tools/packs/README.md:466-467,473` stale lines (CONTENT_PACKS row and `sources.json` now on main).
- Open at the cycle's end, in this order:
  1. `agent/t11-reader-pack-font` (T11): review READY (run 48743413849), identity audit run 48743434289 (read its verdict). A fix run 48744886231 merges `main` (T3) and applies the review's should-fix items (no Amiri default outside the `QuranFont` scope; tests for the context sheet and share card in the pack font; refuse an empty pack family or a bundled one in `LocalPackFontRepository`; the synthetic pack's default family). Then a new review and audit started after its head, CI, merge. The 0.5em x-height for the pack font is a stand-in until the phone check.
  2. `agent/r1b-text-pack-script` (R1b): `tools/release/text-pack.sh OUT` written (run 48744913524). Review NOT READY (run 48749458361) only for a `permission_ref` naming a rights row that did not exist (it goes into the signed manifest), plus the promised signed re-run of the integrity suite that nothing performs (now R2's job) and nits. The review's real run passed: pack verified, integrity suite 408 passed, OUT holds the manifest (14,239 bytes), text sqlite (2,957,312), comparison report (15,556,377), `SHA256SUMS`, `to-sign.txt`, no font. Fix run 48750316831 was running at the cycle's end. Then re-review, merge, and **Run 1**: `dispatch_release` script `text-pack.sh`, tag `text-hafs-kfgqpc-1`, pre-release. Then K1 (public key and manifest SHA-256 pinned), R2 `apk.sh` (which also runs the integrity suite with `HOLYQURAN_REQUIRE_SIGNATURE=true` on the downloaded signed pack), Run 2 (first APK) with the Arabic check list. The KFGQPC row of `RIGHTS_REGISTER.md` is now filled from D-203 (6), (7).
  3. #146 AU-09 display (`agent/au-09-unlimited-display-v2`): golden errors fixed (run 48733241471), goldens rerun started; merge it **last** (images): merge `main` in, look at every image, review and identity audit, merge; port any branch open after that.
  4. Follow-ups: T10's two should-fix items (format-3 token rule lets two words touch, `pack_integrity_suite.dart:1064-1066`; guard exemption by shape, `font_family_guard_test.dart:34`); #141's (font failure type, unused `supportedPackFormatVersion`, `load` cache, installer and `font.ttf`).
- SH-01 audit, open point decided by the lead: the preview's reference wraps where the text engine breaks it, as in a browser (the board draws one short line only).
- Follow-ups from #141's review: a font-specific failure instead of `ManifestUnreadable` when the engine refuses the font (`pack_font_repository.dart:55-57`); `supportedPackFormatVersion` unused; `PackFontRepository.load` caches the first pack's result; the installer does not fetch `font.ttf` for a downloaded format-3 pack.
- **Order rule:** a merge that brings golden images into `main` forces every open branch to be ported (`agent.yml` compares the tree at the run's start with its head). Merge image-free pull requests first, a pull request with images last.

**Lead cycle 1, 2026-12-11 (autonomous lead, D-203).** Ledger at the start: $0.06 of $199.
- Merged: #131 (`46f211e`, AU-09 unlimited repeat and AU-17 add to the play list, ported from #119; review READY, identity audit CONFORMS; AU-09 stays partial until D-204's player display), #135 (`6c678e6`, D-198 T2 in `tools/packs` with D-203 (5), (6): the Tanzil comparison is a report beside the pack; the basmala verified independently; ported from #126). Closed: #119, #126, #132.
- Decided: D-204 (unlimited repeat display), D-205 (RD-19's second script to Phase 2; PRD, ARCHITECTURE and PHASE1 amended), D-206 (the first-release path: base pack bundled at build time from the signed Release, the KFGQPC font never in Git, format 3, source pins). #128's D-201 row is in this records branch; close #128 when it merges.
- Also merged: #137 (`0a5d1f1`, AU-07 sleep timer and AU-08 stop-after in one sheet, ported from #120; review READY, identity audit CONFORMS). Closed: #113, #120.
- In flight at the cycle's end (each re-applied on a branch from `main`, since `main` gained golden images): `agent/t9-pack-format-3-v2` (T9 with its review's fixes; the review of #136 was NOT READY: format 3 differed between app and pipeline, which D-206 (3) settles for the app's definition, and the pack font has no consumer until T11), `agent/sh-01-copy-forms-v3` (supersedes #133 and #115; goldens to remake), `agent/t3-pipeline-format-3` (T3: the pipeline writes the app's format 3, font pinned, divisions from KFGQPC, read.me header as the notice). Each needs CI, a review started after its head (and an identity audit for SH-01) and merge; then close #133, #136, #115. Merged at the cycle's end: #138 (`92761aa`, R1a pinned source fetching, `tools/release/sources.json` and `fetch_sources.py`); #134 closed. Not yet ported: #127 (T5, plan task W1).
- Next (plan `docs/plans/FIRST_RELEASE.md`): T3 (pipeline to format 3: divisions from KFGQPC, roles, font pin, credit), T10, T11 with T8, R1b `text-pack.sh`, R2 `apk.sh`, Run 1, K1, Run 2 (first APK); then D-204's display, A1 to A4 recitations, W1 word timing.
- Follow-ups: `tools/release` tests do not run in CI (`ci.yml` runs only `tools/packs`; `.github/` changes only from outside Actions), so the release scripts run their own tests first; review should-fix items of #131 (a `canEnqueue` test for surah files at a later ayah; `unitHolding` returns `AyahSpan` where `SingleAyah` or `WholeSurah` fits); `RIGHTS_REGISTER.md` still shows KFGQPC "To confirm" though D-203 (6) answers it.
- **Lesson:** `agent.yml` refuses any push whose commits since the run's start include a golden image, so an agent cannot merge `main` into a branch once `main` gained golden images after the branch started. Such a branch is re-applied on a new branch from `main` (`git diff origin/main...origin/<old> -- . ':(exclude)*.png'`) and its goldens remade. Merge pull requests without images first, and a pull request with images last, then port the others.
- Blocked on the owner: the Zaydi tafsir packs need the approved honorific table (D-197) and the extraction output, which exist only on his machine.


Since 2026-12-11 the autonomous lead runs the work (D-203): `HANDOFF.md` section 1, issue #130. Slot 1 (`ANTHROPIC_API_KEY`) holds a working key from the owner's Console organisation, with a $200 credit; slot 2 is untested. Agents run in GitHub Actions again, as `HANDOFF.md` section 2 says (D-202). Spend so far on the new key: $0.06.

State on 2026-11-20 (local lead). Both API secrets were then dated 2026-10-11, so agents ran locally (D-191). The owner asked for as many parallel agents as the machine allows; about 4 GB of 31.7 GB was free, so nine ran. The Agent tool's worktree isolation refuses this repository (it resolves `d:` and `D:` as different paths), so the lead makes worktrees by hand in `D:/projects/hq-wt/<name>` (`git worktree add D:/projects/hq-wt/<name> -b agent/<name> origin/main`) and points each agent there.

Done on the owner's machine, outside Git: the P5 counts file (`$HOME/holyquran-test-copy/kfgqpc/counts/`, 114 surahs, 6,236 ayat; committed as `testing/reference/kfgqpc-hafs-counts.json`); the linker rerun on 183, 514, 276, 471, 473, 440 (139 tests pass; every count and every `passages.jsonl` hash equals `docs/content/ZIYDIA_LIBRARY.md` "Results"), with review pages in `D:/projects/New folder/ziydia_review_2026-11-20/book_<id>/`; the sixteen honorific codes drawn from the site's font (`D:/projects/New folder/Scheherazade-Regular.ttf`, SHA-256 `4fa8365c…f9c3a`) in `D:/projects/New folder/honorifics/` (`honorifics.html`, one PNG per code, `honorific_table_DRAFT.json` with empty phrases). Every code has its own non-empty glyph, each a whole phrase.

Merged after an independent review and green CI: #116 (`757ee6c`), #125 (`e3315d5`, the reader read bookmarks after disposal — the perf-test flake; the audio stall checked and not real at that head; follow-up: `CategoryRepository` also catches only `Exception`), #114 (`87a1f23`, re-review "ready to merge"; note: a query that repeats a word counts too many appearances), #123 (`63f6956`, review "ready to merge"; book 440 page 74 is the only `page_after_missing` on real data).

Open pull requests (agents ran no Flutter locally for lack of memory; CI runs the full suite; each needs an independent review and green CI before merge, D-176 (4)). State at the last update of 2026-11-20:
- #113 AU-07/AU-08 view models: review "ready after fixes"; superseded by #120, which carries it plus the fixes. Close #113 when #120 merges.
- Follow-up from #114's test-guard: `search_hit_test.dart:7-43` lacks a valid-hit control.
- #115 SH-01 three copy forms: code review and test-guard "ready after fixes", identity audit "does not conform" (no golden test for the two new previews; gallery showed one form). Fixed in `1435dda`, `d8065ee`; the new images `copy_sheet_forms_{paper,night,sepia,contrast}.png` and the changed `home_share` gallery images must be made by the CI goldens task. Decision D-199.
- #117 failed start: code review "ready to merge" at `444369a`; identity audit "does not conform" (always the paper theme; no system bars). Being fixed: the saved theme when settings were read, the system bars, the body text without «أو أعد تثبيته» (D-196 (1) amended), the PR body. Merge after #118.
- #118 records (this branch): review "not ready" on record errors; fixed in the commit after this text.
- #119 AU-09/AU-17: identity audit "conforms" with checks; the lead decided the add button is `tonal` and the Stepper is disabled while «بلا نهاية» is on. The mid-range restart is fixed (`2278593`); CI failed and is being fixed. AU-09 stays partial: with unlimited repeat the player shows no repeat badge or chip (owner's question, below). Code review not yet recorded.
- #120 the sleep-timer sheet with stop-after (AU-07/AU-08, D-196 (2)), with #113's fixes: review "ready after fixes" (#113's findings closed; the minutes row shows the stepper value as if set; no golden case for the sheet), being fixed; CI red only on the intended mini-player goldens (goldens task run); identity audit pending.
- #121 the three-step first-run setup (LV-01): CI failed (a semantics label «وضع العرض» not found), being fixed; needs review and identity audit.
- #122 `pack.py kfgqpc-measure` (D-198 T1): review "ready to merge" after a README fix (`1e87a4f`); merging when CI passes. Report (counts only, on the owner's machine): 6,236 ayat; pause marks joined to letters in 4,272 tokens of 2,611 ayat, none standing alone; U+00A0 only at 6,235 ayah ends (2:286 uses U+0020) and 199 quarter openings; every `aya_text` code point is in the KFGQPC font (`aya_text_emlaey` uses U+0622, absent from it); emlaey has one more token than the Uthmani text in 61 ayat; the 15 U+06E9 ayat equal Tanzil's sajdas; Tanzil has more tokens than KFGQPC in 2,655 ayat.
- Merged since: #117 (`91d7b9a`, the failed start; identity audit and re-review passed), #118 (records), #122 (`pack.py kfgqpc-measure`).
- In review or being fixed: #115 (goldens rerun after a 34 px overflow), #119 (no code blockers; merges after its goldens commit and green CI), #120 (minutes row, radio groups, sleep-sheet golden case; goldens rerun), #121 (partial, CI green at `a30690f`: the recitation step joins only while a recitation is Ready (D-136 (3)), labels in `ink`, gen-l10n output identical, a11y suite on every step; the redirect stays off (D-201); re-review "ready to merge as a partial". Before the redirect is turned on: `readyRecitations` (`onboarding_routes.dart:34-37`) reads the list once, so a catalogue that loads after the setup opens skips the recitation step (D-136 (3)); the chosen recitation needs a settings key (D-105); two recitations by one reciter look the same), #124 (not ready: an ayah report lacks the source and version D-127 asks for; mail service in its own file; double-tap guard).
- Draft #127 (D-198 T5): the word map on real files: 6,236 ayat, 81,812 Tanzil tokens (77,433 words, 4,379 marks of which 4,077 joined, 302 unmatched), 77,430 KFGQPC words; stops in 4 ayat (D-201 (a)). D-201 (b) done at `f33eb55` (274–285 merged segments per edition). Still stopping per edition: Minshawi murattal `lone_mark` 28:27, `past_the_ayah` 10:1; Minshawi mujawwad `lone_mark` 8:1, 12:41, 13:1, 24:53; Abdul Basit mujawwad `lone_mark` 7:29, 11:50, 28:28, `past_the_ayah` 14:1; Abdul Basit murattal only the 4 ayat. Next: decide the shape of a word-boundary entry in the known-differences table (it cannot hold one: an equivalence has no empty KFGQPC side; 24:21 is not a single join), with `flutter-architect`. Draft #126 (T2) done at `4bbc04c`: KFGQPC text path with presentation spans (U+00A0 + number glyph; U+06DE + U+00A0; joined pause marks and the sajda sign cut at their offset), a proposed text format 3 with a `presentation` table, Tanzil as witness via `--tanzil-text`; a KFGQPC hafs build stops after the comparison until D-198 Q3. Open for T3: format 3 in `docs/CONTENT_PACKS.md` and the app; whether it carries `search_form`; where the manifest records the witness and table; pin the KFGQPC font by SHA-256 and family; divisions from KFGQPC per D-176 (2) (T2 still takes them from Tanzil).
- Follow-ups from #119's review: when a unit chooser ships, keep the user's range on the plan and build only the endless plan's segments on the unit; the page unit over a surah set with a gap can play a surah outside the set (`playback_plan_builder.dart:163`). From #125: `CategoryRepository` catches only `Exception`.
- Open from #123: should a used last note on the extraction's last page also stop unless the book's page count says it is the real last page?
- #124 the «أبلغ عن خطأ» mail action (D-127): CI failed (a guard on where links may be opened; a provider list), being fixed; needs review and a framework-guard pass.
- Drafts: #126 `agent/kfgqpc-text-path` (D-198 T2, stacked on #122) and #127 `agent/kfgqpc-timing-map` (D-198 T5). Task numbers: `docs/plans/D195_KFGQPC_BASE_TEXT.md`.
- Planned: several-ayat copy (SH-01) after #115 merges, from the `flutter-architect` proposal of 2026-11-20: a `Stepper` «إلى الآية» in the copy sheet (the `RangeSheet` pattern); while the run is longer than one ayah only the full form is offered and each ayah is copied on its own line as `copyFormatFull` joined by LF; the preview is bounded with a lazy list (a new named height needs a decision entry); new strings `copyToAyah` «إلى الآية», `copyRunConfirmed` «نُسخت الآيات». Tasks: T1 `ui-builder`, T2 `test-engineer` (`widget_text_integrity_test.dart`).
- The machine ran short of memory and processes with eleven agents (1.1 GB, then 0.7 GB free, fork errno 11): agents ran no Flutter locally; the Agent tool's cloud option fails like its worktree option (d: against D:), and GitHub Actions agents need a working API key; the harness allows 20 agents at once.

D-195's plan is settled in D-198 except Q3 (the KFGQPC permission terms) and Q1's deferral of RD-19 (scope), both the owner's. The honorific table is approved for fifteen codes (D-197) and lives on the owner's machine.

Before 2026-11-20: B0.7's code is merged (#104, #105, #108 to #111). Next: the honorific table once the owner has the site's font; rerun the linker and give the religious reviewer the review pages; the P5 counts file; then build the first real tafsir pack. Follow-ups from reviews: `tafsir_footnotes.py` should also stop when the page after a shipped last note opens with a note paragraph but has no footnote line (review of #111, finding 1; no real case); the README's P2 wording ("shares only the markup constants"); `test/perf/perf_scenarios_test.dart` flakes under full-suite load (a bookmark reload after teardown).

Work runs through agents in GitHub Actions; the lead only manages them (D-159; D-191's suspension ended by D-202). The
current queue, in order, with how to start a run, is `HANDOFF.md`, sections 2 and 3.
Decision numbers: take the number after the highest on `main` and every open pull request
(D-076); D-155 to D-159 are taken.

The gaps that have no task, to write up and send to agents: failed start stuck on the
splash, first-run setup (LV-01), the report sheet's send action (D-127), sleep timer and
stop-after (AU-07, AU-08), copy forms and several-ayat copy (SH-01), search modes (SR-02),
tafsir search (TF-07), unlimited repeat (AU-09), add to queue (AU-17). Check the possible
stall in `audio_engine_service.dart:397-400` (comment on #76).

The first real run on the owner's phone never goes through GitHub (`HANDOFF.md`, section 4).

From the owner's answers of 2026-11-04 (D-162), tasks to send to agents: the local test copy
by `docs/plans/TEST_COPY.md` (T3 pipeline and T2 marking first, then T1 flag, device bundle and
signature, then T4 guards and flow; D-163 to D-165; the pack is read from the phone's files,
never bundled, and no APK holds it); the stand-mode button «وضع الحامل» in `ReaderPlayerBar`
(SY-05); the 1:1 and 9:16 share cards (SH-02, SH-03); a proposal of candidate recitations with
their permission conditions (O-04, stream B). Item 5 of the queue became #80 (D-161).
Follow-up for B0.2 found by the plan: the bundled base pack's signature is not enforced in
release builds, though D-108 says it must be.

Recitations (D-167): the owner chose four, Minshawi and Abdul Basit, murattal and mujawwad,
all word-timed, replacing the PRD's suggested five; he fills `docs/content/RECITATION_RIGHTS_FORM.md`
from his papers (part of B0.1). Stream B then builds the recitation packs. Drift was measured on 72 ayat of each on 2026-11-09 (D-179, D-182, `RIGHTS_REGISTER.md`): Minshawi murattal and Abdul Basit mujawwad pass and are labelled «توقيت كلمات»; Minshawi mujawwad and Abdul Basit murattal play with ayah highlighting only until the owner's listening check.

Branch deletion (D-162 (11)), for the owner to run on his machine, since the cloud session's
proxy refuses it. It deletes only remote branches wholly contained in `main`:

```sh
git fetch --prune origin
git branch -r --merged origin/main | grep -v -e 'origin/main$' -e 'origin/HEAD' | sed 's#^ *origin/##' | xargs git push origin --delete
```

## Next actions — stream B (planning session and the owner)

1. Owner: finish extracting book 466 and upload the result.
2. Done 2026-11-20 (D-197): fifteen honorific codes approved; U+00BF waits for the
   religious reviewer's confirmation of «تمجّد الله».
3. Owner: choose the Phase 1 recitations (O-04), decide on the general tafsirs
   (O-06), name the proofreader of the Hafs text (O-16) and decide who keeps the
   pack-signing key (O-03). All four are needed inside Phase 0.
4. Owner with the planning session: fill the rights register from the permission
   papers (B0.1, `docs/content/RIGHTS_REGISTER.md`).
5. Owner: give the religious reviewer the linking pages of books 183, 514, 276,
   471, 473 and 440 (`sample.html`, `review.html` and `compare.html` of each, sent to
   the owner on 2026-10-07 and rebuilt by the commands in `tools/ziydia/README.md`).
   He marks the sample, and checks every passage of the other two pages against the
   printed copy. He also says whether he accepts the rule of D-082, and whether an
   index of the ayat that book 165 cites is wanted (D-090).
   Planning session: write the step that applies the reviewer's corrections; rerun
   `compare` against the base pack when B0.2 builds it.
6. Planning session with the owner: the base pack (B0.2), KFGQPC assets (B0.3), the
   word index (B0.4), waqf-mark meanings (B0.8), acceptance data (B0.10), the pipeline
   (B0.11).
7. Planning session: run the app's integrity suite on the base pack when B0.2
   builds it: `flutter test test/integrity
   --dart-define=HOLYQURAN_PACK_DIR=<pack-id>/<version>` (D-067).

## Waiting on the owner

Kickoff questions K1–K4 were answered on 2026-10-07 (D-041 to D-044): keep the
placeholder application id for now (O-01 stays open, below); keep all six platform
folders; defer iOS builds to near the end of Phase 1; enable CI.

Answered on 2026-10-28 (D-128): resuming locally, Git authority, the status file,
PHASE1.md questions 1, 2, 13, 14 and 19, the eight icons, O-12, O-14 and O-18.

Open decisions that come later (full list in `docs/DECISIONS.md`):

| ID | Question, as it should be put to him | Needed by |
| --- | --- | --- |
| D-198 Q3 | «هل يجيز إذن مجمع الملك فهد تضمين نص حفص وخطه في التطبيق، والعمل دون اتصال، ونسخ الآيات ومشاركتها، وتحويل الملف دون مساس بالنص؟ وما صيغة النسبة كما في الورقة؟» | Answered 2026-12-11 (D-203 (6)): the permission allows all of it; the credit wording comes from KFGQPC's read.me. |
| D-200 | «حين يكون التكرار «بلا نهاية»، لا ترسم الهوية للمشغّل إلا عدد التكرار. هل يُعرض في شارة التكرار وفي الشريحة بكلمة «بلا نهاية» بدل العدد (موصى به)، أم يُرسم له رمز؟» | Before AU-09 is marked done |
| D-198 Q1 | «تأجيل الرسم الثاني (رسم تنزيل بخط أميري قرآن، RD-19) إلى ما بعد الإصدار الأول، والاكتفاء برسم المجمع (موصى به)، أم يبقى الرسمان في المرحلة الأولى؟» | Before the PRD is amended |
| M0.4-1 | «هل ثبّتَّ نسخة التجارب السابقة (CI run 68) أو بدأت تجارب الجهاز للجزء الأول؟ قد تتطلب النسخة الجديدة حذف القديمة أولًا، وهذا يمسح بيانات تجربتي S1 وS5 على الهاتف.» | Closed by the device session of 2026-10-12 (D-096, D-097). |
| M0.4-2 | «ما طراز هاتفك، وإصدار أندرويد، والذاكرة، وواجهة الشاشة الرئيسية (سامسونج أو شاومي أو غيرها)، وحجم الشاشة؟» | Closed by the device session of 2026-10-12 (D-096, D-097); the model is still unrecorded. |
| M0.4-3 | «اختبار الإيماءات: كم مشاركًا (نقترح خمسة، بينهم شخص فوق الستين وآخر يستخدم الخط الكبير)، وعلى أي هواتف، وهل تدير الاختبار بالنص العربي الذي نجهزه؟» | Answered by the recommended option (D-097). |
| M0.4-4 | «في الوثيقة تفتح لمسة فاصلة الآية «أدوات الآية»، وتفتح اللمسة المطوّلة «شريط أدواتها». هل هما الشريط نفسه بأفعاله الخمسة (موصى به، وبه تعمل التجربة الآن)، أم تفتح الفاصلة شيئًا آخر مثل ورقة الآية المصغّرة؟» | Answered by the recommended option (D-097). |
| M0.4-5 | «يشترط AX-02 ألا يقل هدف اللمس عن 48، والكلمة في النص المتدفق لا يتجاوز هدفها عرضها ونصف الفراغين حولها. هل تُستثنى الكلمات وعلامات الوقف داخل النص كما يستثنيها معيار WCAG 2.2 للأهداف داخل النص (موصى به، والتجربة تقيس الأثر)، أم يتغير تصميم الإيماءات؟» | Answered by the recommended option (D-097). |
| M0.4-6 | «ودجة الآية الداكنة غير مرسومة في الهوية. هل نبنيها من ألوان سمة «ليل» بالأدوار نفسها التي في ودجة الورق المرسومة (الأرضية، والإطاران، ولون النص، ولون المرجع) كما بُنيت بطاقة المشاركة الليلية (موصى به)، أم تُرسم لها نسخة في الهوية؟» | Phase 2 (settled for the spike by the recommended option, D-093) |
| M0.4-7 | «الودجة صورة بمقاسات ثابتة كبطاقة المشاركة، فلا تكبر مع حجم الخط في النظام، والآية التي لا تتسع تُتخطى. هل تبقى كذلك (موصى به)، أم تكبر مع إعداد النظام فتقل الآيات التي تتسع لها؟» | Phase 2 (settled for the spike by the recommended option) |
| M0.4-8 | «لا يخرج نص الآية من Dart إلى كود الودجة الأصلي (D-094)، فلا يقرأ قارئ الشاشة الآية من الودجة نفسها. هل يكفي أن يقرأ «ودجة الآية، سورة كذا، الآية n» ثم تفتح اللمسة الآية في التطبيق (موصى به)، أم يجب أن يقرأ نص الآية؟» | Task D of M0.4 part 2 (settled for the spike by the recommended option) |
| M0.4-9 | «في ودجة الآية: ارتفاع سطر الآية ٢٫٢ كما في بطاقات المشاركة وتُوسَّط أسطرها (موصى به، وبه تعمل التجربة)، أم ٢٫٠ كما في اللوحة مع محاذاة الأسطر إلى اليمين، وهذا يحتاج صيغة خاصة بالودجة من نص المصحف في المرحلة الثانية؟» | Phase 2 (settled for the spike by the recommended option) |
| M0.4-10 | «ودجة الآية بمقاسين، صغير ٢×٢ ومتوسط ٤×٢. هل تكون ودجة واحدة في قائمة الودجات يغيّر المستخدم حجمها فتتبدل هيئتها (موصى به، وبها تعمل التجربة)، أم ودجتين منفصلتين في القائمة، لكل مقاس واحدة؟» | Phase 2 (settled for the spike by the recommended option) |
| M0.4-11 | «الآية التي لا تتسع تُتخطى، والمقاس الصغير يتسع لآيات أقل من المتوسط. هل يختار كل مقاس آيته مما يتسع له وحده، فقد تختلف آية الودجتين في اليوم نفسه (موصى به، وبه تعمل التجربة)، أم تُختار الآية مما يتسع للمقاسين معًا فتتطابقان دائمًا وتقل الآيات المتاحة؟» | Phase 2 (settled for the spike by the recommended option) |
| M0.4-12 | «نزّلنا نص تنزيل بخيار «بلا علامات الأحزاب» (rub=false) فجاء الملف مطابقًا بايتًا ببايت للملف الذي فيه العلامات، وفيه ١٩٩ علامة ۞. لا نحذفها نحن لأن النص لا يُعدَّل. هل يبحث فريق المحتوى (المسار ب) في B0.2 عن طريقة رسمية للحصول على الملف دون العلامة، كاستعمال نموذج التنزيل في الموقع نفسه أو مراسلة القائمين على موقع تنزيل (موصى به)، أم تبقى العلامة في الحزمة علامةً مستقلة ويقرر العرض كيف يتعامل معها؟» | Answered 2026-10-12: stream B looks for an official Tanzil file without U+06DE (recommended); if none exists, the question returns to the owner (D-119). |
| M0.4-13 | «حجم النص في وضع السورة: ثماني درجات (٨٠٪، ٩٠٪، ١٠٠٪، ١١٥٪، ١٣٠٪، ١٥٠٪، ١٧٥٪، ٢٠٠٪) يقفز القرص إلى أقربها (موصى به، وبها تعمل التجربة)، أم درجات متساوية كل ١٠٪ من ٨٠٪ إلى ٢٠٠٪؟» | Answered by the recommended option (D-097). |
| M0.4-14 | «مع تفعيل «تقليل الحركة» في النظام: تبقى الصفحة ثابتة أثناء السحب ثم تتلاشى إلى التالية عند رفع الإصبع (موصى به، وبه تعمل التجربة)، أم تتبع الصفحة الإصبع أثناء السحب ويقتصر التلاشي على إكمال القلب؟» | Answered by the recommended option (D-097). |
| M0.4-15 | «إذا قُلبت الصفحة وهي مكبّرة: تُفتح الصفحة التالية بحجمها الكامل (موصى به، وبه تعمل التجربة)، أم بالتكبير نفسه؟» | Answered by the recommended option (D-097). |
| M0.4-16 | «اسم الودجة «ودجة الآية» ووصفها في قائمة الودجات لا يوجدان في ملف النصوص، ولا طريق الآن لنقل نص عربي منه إلى موارد أندرويد. هل نؤجل الاسم والوصف إلى المرحلة الثانية (WG-01) فنضيفهما إلى ملف النصوص ونولّد منهما موارد أندرويد، وتبقى الودجة في التجربة باسم التطبيق (موصى به)، أم نضيفهما الآن يدويًا للتجربة وحدها؟» | WG-01, Phase 2 (settled for the spike by the recommended option) |
| M0.4-17 | «في اللوحات تُرسم علامة الآية المختارة بحلقة ورقم باللون الأساسي (#0E5A52)، وفي المكوّن المرجعي ليس للعلامة حالة «مختارة». بالألوان الحالية يقل تباين رقم العلامة على لون التحديد في سمة الورق عن الحد (4.30 من 4.5). هل نضيف للعلامة حالة «مختارة» باللون الأساسي كما في اللوحات (موصى به)، أم تبقى كما هي؟» | Answered 2026-10-28: a selected state in `primary` as the boards draw it, paper's 4.30 a declared exception (D-140 (5)). |
| O-01 | «معرّف التطبيق في المتجرين (مثل com.اسمك.quran) واسم الناشر الذي سيظهر للمستخدمين. المعرّف لا يمكن تغييره بعد النشر.» | Answered 2026-10-12: deferred to M1.11; com.example.holyquran stays until then (recommended) (D-119). |
| O-04 | «ما التلاوات التي تريدها في الإصدار الأول (خمس على الأقل، اثنتان منها بتوقيت كلمات)، ومن أين نأخذ ملفاتها، وهل يجيز إذن كل منها التنزيل دون اتصال والاستضافة على خادمك؟» | Answered 2026-10-12: the planning session proposes the recitations with their rights records and the owner approves the list (recommended) (D-119). |
| O-06 | «هل تبقى التفاسير السبعة العامة (الميسر، المختصر، السعدي، الجلالين، البغوي، ابن كثير، الطبري) بجانب كتب المكتبة الزيدية؟» | Answered 2026-10-12: the first release ships the Zaydi-library books only; the seven general tafsirs are deferred (D-119). |
| O-03 | «حزم المحتوى تُوقَّع بمفتاح خاص. من يحتفظ بالمفتاح، وأين يجري التوقيع؟» | Answered 2026-10-12 (D-119), amended 2026-10-28: the key is generated and kept on the owner's machine and packs are signed locally, when the first real pack exists (D-140 (8)). |
| O-16 | «من يدقّق نص حفص قبل اعتماده؟ الوثيقة تطلب حافظًا متقنًا. هل يتولاه القارئ المُجاز الذي ذكرتَه أم شخص آخر؟» | Answered 2026-10-12: the licensed reciter the owner named proofreads the Hafs text against the Madinah mushaf and signs it off (recommended) (D-119). Amended 2026-12-11 (D-203 (5)): the KFGQPC text is used as published, without a human proofread. |
| O-07 | «نحتاج من صاحب المكتبة الزيدية جدول رموز خط الموقع: ما العبارة التي يرسمها كل رمز من الرموز الستة عشر؟ وهي ÷ # ø @ ~ $ ª À ¥ ® & ¤ ¦ ^ ¿ والخط العمودي، وجدولها بأعدادها في ملف المكتبة الزيدية في المستودع.» | Answered 2026-10-28: the table will not be provided; the lead derives it from the site's font and context, and the owner or the religious reviewer approves it before any book is shown (D-140 (7)). |
| O-17 | «في الوثيقة توصيتان لم تعتمدهما بعد ونراهما لازمتين للإصدار الأول: «أبلغ عن خطأ» من أي آية أو مادة، وإعداد أولي من ثلاث خطوات (وضع العرض، المستوى، التلاوة). هل تعتمدهما؟» | Answered 2026-10-12: both adopted (recommended): a three-step first-run setup (display mode, level, recitation; the recitation step activates when recitations are Ready) and «أبلغ عن خطأ» from any ayah or entry (D-119). |
| O-08 | «أين تُستضاف حزم المحتوى للتجربة ثم للإطلاق؟ يكفي أي استضافة ملفات ثابتة عبر HTTPS.» | Answered 2026-10-12: GitHub Releases of this repository host the packs for testing (recommended); the launch host is chosen before the end of Phase 1 (D-119). |
| O-11 | «هل لديك حساب مطوّر في Google Play وفي App Store؟ ومن يحتفظ بمفتاح توقيع التطبيق؟» | M1.11 |
| O-09 | «أي خدمة خادم نعتمد للحسابات والمزامنة في المرحلة 2؟» | Phase 2 |
| P1-14-1 | «أين توضع علامات الربع والحزب والجزء و«سجدة» في وضع السورة، والهامش ٢٨ فقط؟» Options: «تُرسم فوق حافة الهامش دون تضييق النص (موصى به)» or «يُضيَّق عمود النص لإفساح الهامش». Not asked yet | Answered 2026-10-28: over the margin's edge, without narrowing the text (D-140 (1)); amended by D-181 (own row above the line) and D-183. |
| P1-27-1 | The mini player is black on black in the contrast theme and barely stands apart in night, from the identity's own tokens; ask whether a border or token may be added, or it stays as drawn. Not asked yet | Answered 2026-10-28: a 1px `line-strong` border in night and contrast (D-140 (2)). |

Permission conditions to confirm with him when each is first needed are listed in
`docs/SOURCES.md` and recorded in `docs/content/RIGHTS_REGISTER.md`.

## Pending human checks

| Milestone | Check | Who | How |
| --- | --- | --- | --- |
| M0.1 | The shell launches on Android: the app opens in Arabic, right to left, on الرئيسية, and the five tabs switch | Owner, on his Android phone | Install the spike APK (D-069, artefact `holyquran-spike-apk` of CI run 68) once; its launcher's "App" entry opens the shell. No session so far has had an Android SDK |
| M0.2 | Screen reader (TalkBack), keyboard focus ring, the system bold-text setting and 200% text on a real device, for the M0.2 widgets | Owner, on his phone | The spike APK's "Component gallery" entry |
| M0.3 | The integrity suite passes on the real base pack | Planning session, when B0.2 delivers it | The command in stream B's next actions |
| M0.3 | The bundled SQLite of `sqlite3` runs on Android | Owner | The spike APK's S1 "Prepare text" opens the pack through it (the build itself passed in CI runs 51 and 66) |
| M0.4 | S1, S3, S5 device protocols: shaping by eye, hit test, 200%, NF-01 cold start, NF-02 scroll, 60-minute locked playback and controls, downloads with Wi-Fi gating, resume, corrupt file, low space, rollback | Owner, on his phone (model, Android version and memory still to be told) | The three spike pages, "Device protocol"; run S1 before S5 |
| M0.5 | The gallery images of the five new sections, in the four themes, match the identity. Shadows show as hard bands in these images because the test renderer turns blur off; in the app they are soft | Owner | `test/ui/core/gallery/goldens/gallery_<section>_<theme>.png` on `main`, or the gallery of the next APK |
| M0.5 | TalkBack reading order and labels (the ayah first in `AyahRow` and `SearchResult`), keyboard focus with the chip and tab strips scrolling to the focused item, the bold-text setting and 200% text, for the M0.5 widgets | Owner, on his phone | The gallery of an APK built from `main` with the CI `apk` task; the spike APK of CI run 68 predates M0.5 |
| P1-12 | TalkBack and VoiceOver read the copy sheet's radio group and preview; the focus ring shows on its rows with a hardware keyboard; the bottom safe-area inset; the exported share PNG (transparent corners) looks right in other apps; the fit's speed on a slow phone | Owner, on his phone | An APK built from `main` with the CI `apk` task |
| P1-12 | The owner's look at three choices the lead made where the identity disagrees with itself or gives no token: the unselected radio ring on `line-strong` (the board draws `#8C9794`), the copy sheet docked with `.qk-sheet`'s top border (the board floats it), «مشاركة» on the share button. Where the identity is silent: a long ayah in the copy preview is shown whole and pushes «انسخ» below the fold (the sheet scrolls); the reference may wrap inside its brackets | Owner | The `copy_sheet_*` and `gallery_home_share_*` images on `main` |
| P1-15 | The four themes on screen for More, onboarding and the report sheet (only settings has goldens); TalkBack and VoiceOver (settings headings are read twice); the focus ring with a keyboard; 320 wide at 200% | Owner, on his phone | An APK built from `main` with the CI `apk` task |
| P1-15 | The owner sees the report sheet before «أبلغ عن خطأ» ships (D-127), including the Latin pack id on the « · » line; the More hub's outlined buttons until a navigation row is drawn | Owner | The report sheet in an APK, once something opens it |
| P1-15 | The APK's backup attributes on a device. It builds since 2026-11-02: the earlier local failure was the Pub cache and the project being on different drives (D-154 (7)) | Owner, on his phone | With the first APK |
| P1-28 | The owner's look where the identity draws nothing: queue rows straight on `surface` with a hairline (the word sheet sets its rows in a sunk card); the sheet title at `sectionTitle` 20/600 (the context sheet's title is 700); an empty queue showing only its title (no sentence yet) | Owner | The `test/ui/features/listen/controls/goldens/*` images on `main` |
| P1-28 | TalkBack and VoiceOver on the five sheets (the range title and its chip group both read «محدد النطاق»); keyboard focus order; the queue reorder with the system's reduce-motion setting on | Owner, on his phone | An APK built from `main`, once a screen opens the sheets |
| P1-27 | The 1px `line-strong` border of the mini player, the player panel and the reciter badge in night and contrast (D-140 (2)): the owner's look at the images | Owner | `test/ui/core/goldens/tab_shell_mini_player_{night,contrast}.png` and `test/ui/features/listen/goldens/player_screen_{night,contrast}.png` on `main` |
| P1-27 | TalkBack and VoiceOver on the player, the mini player and the picker (the track moves in 5-second steps); 200% text on a device | Owner, on his phone | An APK built from `main`, once a recitation can play (P1-33) |
| OF-04 | Downloads on `background_downloader` 9.6.5 (D-154 (6)): Wi-Fi-only on a metered hotspot, the network dropping and returning in mid-file, and the app killed while offline, then opened again | Owner, on his phone | With the first real recitation or pack download |
| B0.5 | Listening check of word timing for Minshawi mujawwad and Abdul Basit murattal (D-182); the measure could not tell them from chance | Owner, on his phone | A build with their recitation packs |
| D-181 | The margin-mark rows in the reader at 100 % and 200 % text, in the four themes, never touch real text (marks below letters on the line above are not in the synthetic tests; review of #100, finding 1) | Owner, on his phone | The next test copy built from `main` |
| D-180 | The missing-pack alert («نص المصحف غير موجود») on home, index, reader, search and the tafsir reader, with TalkBack, from the first start of a test copy without its pack | Owner, on his phone | A test copy built from `main` with its pack removed |

Pending human checks of P1-14 and later beyond this table are under each task in "In progress"; the first device session gathers them.

## Environment

| Where | State |
| --- | --- |
| Planning session (cloud) | No Flutter SDK. Network policy blocks `pub.dev`, `storage.googleapis.com`, `dl.google.com` and Maven, so Flutter cannot be installed or run there. Public GitHub repositories are readable with `git`. `gh` works through the REST API only. The artifact asset store is unreachable. Nothing in this repository was compiled or run by that session. |
| Implementing session, 2026-10-07 (cloud) | Ubuntu 24.04.5 LTS, x86_64, 4 cores, 15 GB. No Flutter preinstalled: Flutter **3.44.7** stable (framework `84fc5cbb22`, engine `69c8c61792`, Dart 3.12.2) installed from `storage.googleapis.com` into `~/sdk/flutter` and linked into `/usr/local/bin`; this is the pinned version (D-040). `pub.dev`, `storage.googleapis.com`, Maven Central and Google Maven are reachable; `dl.google.com` is blocked, so there is **no Android SDK**, no emulator and no device: the app cannot be built or launched for Android here, only analysed and tested (CI builds the APK). `flutter doctor`: Flutter OK; Android toolchain missing; Chrome missing; Linux toolchain lacks GTK. No macOS. Java 21 present. `git` 2.43 works; `gh` 2.89 is installed: `gh auth status` reports the token as invalid, but `gh api` calls work through the session proxy; the session's GitHub tools also work. The Dart MCP server failed to connect at session start (`dart` was not on the PATH); it is not waiting for approval. The SessionStart hook (D-048) puts `dart` on the PATH for later sessions. iOS could not be tried: no macOS, and iOS builds are deferred (D-042). |
| Local session, 2026-11-02 (owner's machine) | Windows 11 Pro, Git Bash and PowerShell. Flutter 3.47.9 (Dart 3.13.7) in `C:/SDK/flutter`, the pinned version (D-154). Android SDK in `C:/SDK/Android_SDK`, platform 36, build-tools 36.0.0, NDK 28.2.13676358; cmdline-tools copied into `cmdline-tools/latest`, where Flutter looks for them. JDK 21 from Android Studio. `kotlin.incremental=false` in `~/.gradle/gradle.properties` (D-154 (7)). `flutter doctor` keeps two warnings that do not affect builds: a second `adb` from scrcpy on the PATH, and the unaccepted licence of the microXR emulator image, which this project does not use. |
| Local session, 2026-10-28 (owner's machine) | Windows 11 Pro, Git Bash and PowerShell. Flutter 3.47.6 (Dart 3.13.5) in `C:/SDK/flutter`; the pinned 3.44.7 installed beside it in `C:/SDK/flutter-3.44.7` for checks (D-129). Android SDK in `C:/SDK/Android_SDK`. `gh` authenticated. `core.autocrlf=true`. The Dart MCP server timed out at session start. |

## Risks being watched

- Permission conditions have not been read clause by clause; every permission-based
  record in the rights register is open until the owner reads it from the paper.
- Word boundaries differ between sources; the unified word index and mapping tables
  (B0.4) must exist before search, sync, tajweed and linguistic features.
- Zaydi-library text needs an approved honorific table (sixteen codes) and reviewed
  ayah linking. The first run found 9 printed ayah numbers that appear to point at
  the wrong ayah; a reviewer must clear every flagged or unconfirmed link (D-082).
- In 24 passages of book 514 the quotation the commentary opens with is not found, as
  worded, in the text the book prints above it (`docs/content/ZIYDIA_LIBRARY.md`,
  results for book 514). The religious reviewer says why, and what the app shows when
  a commentary quotes an ayah otherwise than the Hafs text displayed above it.
- Rendering fidelity of the Quran fonts in Flutter is unproven until spikes S1 and S2.
- No pack can ship until a real signature verifier and key exist (D-065, O-03).
- iOS builds are deferred to near the end of Phase 1 (D-042), while Gate 0 asks for
  measurements on both systems. Closing Gate 0 on Android measurements alone needs
  the owner's explicit decision (`docs/IMPLEMENTATION_PLAN.md`, "Gate 0 and iOS").
- Left from the M0.1 review, for the milestone named:
  - The router sends an unknown location to the home tab through `onException`;
    in-app addresses (`NV-06`) stay to be handled where they reach it.
  - Branch-stack tests are weak until a branch has a child route. Strengthen them
    when the first child route arrives.
  - Flutter's version is written in three places, `ci.yml`, `agent.yml` and the setup
    hook; an upgrade changes all three (D-154).
- Left from the M0.2 reviews, for the milestone named:
  - The context sheet justifies compact Quran text at 23 px (`.qk-ctx
    .qk-quran-compact`); `QuranText` renders compact start-aligned everywhere
    (D-060), so `ContextSheet` needs its own variant (M1.3).
  - `AyahMarker` is the touch target for the ayah tools; at 26 px it needs a 48 hit
    area when it becomes tappable (M1.6).
  - `motionFast` and `motionSlow` have no caller yet; they are the identity's scale
    and are used by the first widgets that animate with them.
- Left from the M0.5 reviews, for the milestone named:
  - A Quran word wider than its line is broken by the text engine wherever
    `QuranText` wraps, which a long word at a large text size can be. `WordSheet`
    prevents it for its one word (D-091, 12); M1.2 must prevent it in flowing text,
    together with the S1 finding of a pause mark cut off at a line start.
  - `SearchResult` keeps its expanded state inside the widget, so in a lazily built
    list a card scrolled away and back collapses again; M1.8 makes it the caller's.
  - After a search result's link has had keyboard focus and the view widens and
    narrows again, the link's semantics may lose its focusable flag while Tab still
    reaches it; Flutter's own `ExcludeFocus` behaves the same. Check with TalkBack
    (M1.8).
  - `timesCount` has no caller since the repeat label became its own plural
    (D-091, 11); the memorisation widgets of Phase 2 use it.
  - The greeting of the home board has no strings yet; M1.1 adds them with the home
    screen, and the header padding and reader-bar margin go to the metrics files of
    M1.1 and M1.2 (D-091, 4).
- The identity's own values miss the 4.5:1 contrast of `AX-03` in a few places
  (O-12).
- Three registry rows that Phase 1 needs are not `Ready` yet: 6, 8 and 19.

## Ideas, not requirements

Nothing yet. Ideas raised during the build are listed here and go to the owner; they
are not built until he approves and the PRD is updated.

## Session log

Newest first. One line per session.

| Date | Session | What was done | Where |
| --- | --- | --- | --- |
| 2026-12-15 | Lead cycle 25 | Closed #248 (records carried here); no owner results for `apk-0.5.0`; no runs; the lead paused itself (`finish`) to keep the last ~$16 for the owner's fixes | this records branch |
| 2026-12-15 | Lead cycle 24 | Closed #247 (records carried here); #244 re-reviewed (49666731049 READY) and merged: B0.3's P-1 to P-6 all merged; no new runs, the last ~$16 kept for the owner's `apk-0.5.0` results | `main`, this records branch |
| 2026-12-14 | Lead cycle 15 | `apk-0.4.0` failed on a stale pin test; #217 fixed it; `apk-0.4.0` published, hash checked; check list in #130 | `main`, this records branch |
| 2026-12-11 | Cloud session | Three rounds of questions to the owner (D-203); wrote `lead.yml`, `lead.mjs`, `release.yml`, `tools/release/README.md`, fixed after an independent review; tracking issue #130; the owner added `PACK_SIGNING_KEY`. The first lead cycle starts once this branch is on `main` | This branch |
| 2026-12-11 | Cloud lead | The owner asked how to spend his $200 Console credit on the project. Advised the existing `agent.yml` route rather than Console's Managed Agents environments; he replaced the `ANTHROPIC_API_KEY` secret; a read-only test run passed ($0.06). D-202 | This branch |
| 2026-11-20 | Local lead | Fetched: `main` equal to GitHub, no open pull requests. Owner's answers: base text KFGQPC (D-195); the site font downloaded; up to many agents in parallel. P5 counts file committed; linker rerun and review pages (unchanged counts); honorific drawings; five code agents and one planning agent started (branches in "Next actions — stream A") | `claude/records-2026-11-20` |
| 2026-11-10–11 | Local lead, continued | Merged #103 to #111: the B0.7 plan and decisions D-184 to D-194, linker outcomes, the tafsir pack format with surah-level passages, `pack.py tafsir` (two reviews; the surah-level review gate D-193), the app reading and showing surah passages under «عن السورة» (owner's choice), footnotes; also #106 (second mark row, D-183) and #107 (tafsir reader alert, D-192). All agents ran locally (D-191) | `main` |
| 2026-11-10 | Local lead, continued | Merged #102 (records) and #101 (missing base pack, D-180). The Zaydi site now refuses the fetch tool (403); the owner is asking the site owner. Both API keys fail (D-191). Planned B0.7 (`docs/plans/B07_TAFSIR_PACK.md`); owner's answers D-184 to D-190 | `main`, this branch |
| 2026-11-09 | Local lead, continued | Merged #98 (records), #91 (P1-35, after its fix and goldens), #99 (recitation drift tool, B0.5) and #100 (margin-mark rows, D-181). Fetched quran-align and 72 ayat of each recitation outside Git and measured drift (two pass, two to a listening check). Owner's answers D-180 to D-182. Key 2 is out of credit | `main`, this branch |
| 2026-11-06–09 | Local lead (owner's machine) | Ran `tools/test_copy/README.md`: the build stopped on Tanzil's real files (no metadata notice; `rub=false` turns U+06DE on) → #93; installed on the phone; the app could not read the pushed pack (folder modes) → #94; fetched the KFGQPC Hafs text (checksums matched); built the comparison #95, #96 (54,797 differences in 93 patterns: encoding, spaces, 355 pause marks, ~30 letters; 56 page, 2 juz, 2 quarter differences) and the reciter's review page #97; recorded the recitation rights and the owner's answers (D-174, D-176). Pending human checks: the reciter's review; the 42 surah-opening quarter starts; the test copy on the phone (debug build) | `main` `06bb22f`; records branch `claude/quran-app-leadership-kcenv4` |
| 2026-11-04 | Cloud session, new account (managing lead, D-159) | Read the handover; confirmed `gh` can start workflows; reported to the owner. In Actions: final reviews of #77 and #71 and an identity audit of #71; fixes of #76's and #77's reviews; the audio stall reproduced and fixed (#80, D-161); re-reviews and the two #71 fix runs started. Put fourteen decisions to the owner (D-162); planned the local test copy (`docs/plans/TEST_COPY.md`). Could not delete branches (proxy) | `claude/quran-app-leadership-kcenv4` |
| 2026-11-04 | Local session, continued | Merged #75 after review and CI; recovered and advanced P1-33, P1-34, P1-36 and P1-37 to #71, #76, #78 and #77; reviewed #76. Agents and reviewers stopped on the account's usage limit. Tested both API keys, fixed how `agent.yml` reports read-only runs, and handed over for agents in Actions under a managing lead (D-159) | This branch |
| 2026-11-02 | Local session (owner's Windows machine) | Audited the real state from the code; on the owner's approval upgraded Flutter to 3.47.9 and every direct package, with Gradle, AGP, Kotlin and the iOS target (D-154); pushed the local-only branches; pruned the dead worktree records; found why the session of 2026-10-29 stopped | #75 |
| 2026-10-29 | Local session, continued (team lead with agents) | Merged P1-23, P1-26, P1-29 to P1-32, P1-40 and the composition root (#72) up to #74. Stopped at 08:57 on an authentication failure with P1-33 to P1-37 in flight; the status file was not updated | `main` 9fc6895 |
| 2026-10-28 | Local session, continued (team lead with agents) | Merged #56, #57 (P1-39), #58 (P1-38), #52 (P1-25), #59 (player sheets reachable, D-138). #53 (P1-27) fixed after two code reviews and an identity audit, its last should-fix items in progress. P1-14 (three of six plan steps pushed) and P1-22 started in worktrees. Stopped for the owner's account switch; `HANDOFF.md` and `docs/plans/handoff/P1-14-architect-plan.md` written | `docs/handoff-2026-10-28`, #53, `agent/p1-14-reader-surah-screen`, `agent/p1-22-reader-targets` |
| 2026-10-28 | Local session (owner's Windows machine) | Recovered the state from Git after the Actions runs stopped on 2026-10-12 for lack of API credit; corrected this file; ran analyze and the non-golden tests locally (48 Windows-only failures); took the owner's decisions (D-128) and settled resumption (D-129). | `docs/resume-2026-10-28` |
| 2026-10-11 | Implementing session (second account), continued | On the owner's instruction, set up implementation by agents in GitHub Actions on his two API accounts: `agent.yml` and `agent.mjs` (Claude Agent SDK 0.3.296, option names read from its type definitions), the `check` task in CI, D-092, the workflow section. Linted with actionlint and shellcheck; the script was smoke-tested locally with an invalid key. After the merge: M0.4 part 2 planned as agent waves (D-093 to D-095) and step 0 done; the trial runs and every other Actions run since 17:13 UTC end in `startup_failure`, a setting the owner must check (M0.4-6). | Pull request #13; `claude/great-hamilton-9n23mt` |
| 2026-10-11 | Implementing session (second account) | Found the first account's session still at work on the M0.5 branch; the owner chose this session to continue and the other handed over cleanly. Adopted its work (0a, A, B, D) and dropped a duplicate 0a; finished batch C; showed the five sections in the gallery (E); tested that the widgets draw a pack's bytes unchanged and kept the ramp allow-list current (F); code review and identity audit of every batch until both passed, findings applied; D-091; golden images by CI runs 103 and 110; merged; the owner confirmed D-089 and D-091. | Pull requests #10 and #12 |
| 2026-10-11 | Implementing session (continued) | M0.5: step 0a with code review applied; batches A, B and D (14 widgets, five gallery sections); batch C partial; stopped at the owner's request to continue from the other account. | Draft pull request #10 |
| 2026-10-07 | Planning session | Linked books 473 (surahs in the book's own order, ayah numbers inside quotations) and 440 (footnotes that name the surah and ayah); found that 737 and 165 cannot be linked to ayat from what they print; D-090; independent review applied; PRD at revision 151. Recorded from Git where the implementing session stopped (draft pull request #10). | Pull request #11 |
| 2026-10-07 | Planning session | Built and tested the ayah linker for books 183, 514, 276 and 471, with a check of every link against the text printed in book 514; recounted the honorific codes (sixteen); D-081, D-082; PRD re-exported at revision 147; two rounds of independent review applied. | Pull request #8 |
| 2026-10-07 | Planning session | Reviewed pack format v1 and answered P1–P7 and stream A's question about the Tanzil file; D-076 to D-080; a rule for two sessions working at once in `docs/WORKFLOW.md`. | Pull request #7 |
| 2026-10-07 | Planning session | Checked the owner's extraction of seven Zaydi-library books (471, 473, 514, 737, 165, 276, 440): all complete; multi-part navigation confirmed; three more honorific codes found; linking prospects noted per book. PRD §5.5 updated and re-exported at revision 145. | Pull request #5 |
| 2026-10-07 | First implementing session (continued) | Applied the planning session's pack format review: mark table, counts.marks, source options, integrity checks for marks (D-083). | Pull request #9 |
| 2026-10-07 | First implementing session (continued) | M0.4 part 1: plan; owner answers D-068 to D-071; S1 text path on the real Tanzil text in CI, surah-mode rendering and measurements; S5 downloads; S3 playback; spike APK; two code reviews applied; spike code removed before merge. | Pull request #6 |
| 2026-10-07 | First implementing session (continued) | M0.3: plan in `docs/plans/M0.3.md`; pack format v1; addresses, `PackText`, manifest verification, read-only SQLite reader, text repository, integrity suite and guards; D-061 to D-067; code review applied. | Pull request #4 |
| 2026-10-07 | First implementing session (continued) | M0.2: plan in `docs/plans/M0.2.md`; owner decided follow-system dark (D-050, D-053), the APK only by hand (D-049), the missing icons (D-051, D-052), tab label scaling (D-058); generator, themes, fonts, 13 widgets, gallery, 60 goldens via the CI `goldens` task, guards; code and identity reviews applied. | Pull request #3 |
| 2026-10-07 | First implementing session | Read the documents; installed Flutter 3.44.7; recorded the environment; owner answered K1–K4, O-15 (D-050) and the APK question (D-049); fetched the 13 logo files and verified the identity copy against the live artifacts; M0.1: strict lints, Arabic five-tab shell, single ARB, CI with Android build, setup hook, README; `code-reviewer` findings applied. | Pull request #2 |
| 2026-10-07 | Planning session | Updated the PRD to revision 129 (sources ready, decisions, Zaydi-library section, section order fixed, registry row 19, new open points). Added the project foundation: PRD export, architecture, plan, design-system mapping, sources, rights register, decisions, workflow, identity files with verified fonts and a preview script, agents, skills, MCP configuration, extraction tool. No application code. | Pull request #1 |
| 2026-10-06 | Owner's other account | `flutter create` skeleton committed. | `664e167` |
