# Performance harness (P1-36, M1.11)

> **WARNING.** A run on a phone uses the app's real id, `com.example.holyquran`, and
> its data. It overwrites the saved reading position, the UI level and the "open at
> last position" setting, and leaves synthetic packs in the app's storage.
> `flutter drive` also **uninstalls an installed build signed with another key, which
> erases everything that build holds**. Use a phone with no build of the app that holds
> anything to keep, and finish with the clean-up step below, which erases all the app's
> data. That includes the owner's unapproved test copy: if it was built with the same
> debug key, `flutter drive` installs over it and keeps its data, and `pm clear` then
> erases the pushed test pack too.

Measures the budgets of PRD §11 that a text-only build can reach: `NF-01` cold start
to the last reading position (2 s), `NF-02` scroll and page turning (60 fps, 99% of
frames under 32 ms), `NF-03` offline search (300 ms) and `NF-05` the word and ayah sheets (200 ms).
`NF-04` (audio start) and `NF-09` (60 minutes of playback with the screen locked) play
a synthetic tone through the real engine and are protocol "Audio" below. `NF-06` and
`NF-07` are not timings; the harness does not measure them. `NF-02` also names page turning
(«التقليب»): the page reader is turned over a synthetic pages pack (below), whose
drawings are far lighter than a real page's, so the figures on the real pages pack stay
a pending human check of M1.11.

It runs the app's own start-up (`buildDependencies`, `AppStart`, the real screens)
over a synthetic pack of the real pack's shape (114 surahs, the long surah of 286
ayat, 604 pages), never Quran text. Every scenario prints its numbers as
`PERF_RESULT {json}` lines and hands the same objects to the host driver.

## What a number means

* A figure counts only from a **profile or release** build on a **phone**. A debug
  build, a run on a computer (`flutter test`, or `flutter drive -d linux|windows|macos`)
  and frames that are the cost of each pump of a widget test are informative: the
  summary says so.
* The first launch of an install builds the pack (`prepared: true`); the summary
  leaves that run out, whichever target it was. Runs after it find the pack as an
  earlier launch left it.
* `cold_start` is a stand-in for NF-01. It runs from the first frame the app is asked
  to draw (the splash) to the first frame in which the saved ayah's rectangle overlaps
  the reader's viewport (some of it inside). Not in the figure: the engine's start-up
  before Dart's entry point, and the audio, download, catalogue and tafsir areas of the
  real start-up. The whole-process figure of the product (`adb shell am start -W`, its
  Total time) needs the bundled base pack (B0.2) and stays a pending human check of
  M1.11. Every target leaves the saved position as the cold start needs it, so the
  targets can run in any order.
* `scroll` records the engine's frame timings (vsync to raster end) while the
  longest surah scrolls at 1500 px/s for 10 s, three scrolls in one process. The
  budget's "99% of frames under 32 ms" is judged as the share of frames over 32 ms
  being at most 1%. If the list stops early, `travelledShare` falls below 0.95 and the
  check is missed.
* `page_turn` opens the page reader on its own screen over the synthetic pages pack of
  the page-reader tests (the app's start-up does not provide a pages pack), at page 100,
  and turns 20 pages forward and 20 back by swipe in a right-to-left reader's order
  (a swipe from left to right shows the next page), each given half a second to end.
  It records the engine's frame timings, three runs in one process. The rate is counted
  over the frames drawn while a page turned, the idle half-second between two turns left
  out, and the same two limits as the scroll hold (59 fps, at most 1% of frames over
  32 ms). `turnedShare` is the share of swipes after which the reader showed the page
  the swipe asked for; every run must reach 1. **The drawings of that pack are four
  made-up shapes in turn, with far fewer paths than a real page**: the figure covers the
  deck, the picture cache and the decoding, not the cost of the real pages, which stays
  a pending human check on the two reference devices once the real pages pack is
  installed.
* `search` is the first query of a screen (the index is built when the screen opens;
  that time is `screenReadyMs`); `search_warm` is the second.
* `word_sheet` and `ayah_sheet` are the median of ten openings, from the tap to the
  first frame in which the sheet's text is on the screen (some of it inside the
  viewport, so hit-testable; the widget existing while it is still off screen does not
  count). The worst is kept beside it, and the time to the end of the slide-in is
  reported as `sheetSettledMs`, informative.
* `NF-03` budgets the query; building the index when the screen opens is reported as
  `screenReadyMs` and is not budgeted.
* The verdict of a check is on the median of its runs, with the worst run beside it,
  except `travelledShare`, where every run must hold: one stopped scroll is a bad
  run. It is `MET` only from the protocol's counts: ten cold starts, five searches,
  three scrolls, three runs of page turning and ten openings of each sheet, not counting the run that built the
  pack. With fewer the verdict is `INCOMPLETE` (a figure over the limit is still
  `MISSED`).
* A run that ends in an error publishes a failed result, which is a miss of every
  check of its scenario (`MISSED`, with the number of failed runs). It is not left
  out.
* Results are held apart by the device label (`PERF_DEVICE`, below), so two phones are
  never pooled, even of one platform and OS version, and the summary prints each
  device's lines. A run without a label is informative.

## On a reference device (owner)

The reference devices are a mid-range Android phone with 4 GB of memory and the oldest
iPhone that runs the minimum iOS (PRD §11). Android needs the Flutter SDK of D-154
and USB debugging; the iPhone needs a Mac with Xcode and a signing team, and the
same commands.

Record first, for each phone: a name for it, given to every command as
`PERF_DEVICE` (below); model; Android or iOS version; memory; refresh-rate
setting; system font size; battery level (above 50%) and whether battery saver or
low-power mode is on; whether the phone was warm from other use; the commit
(`git rev-parse --short HEAD`).

1. Connect the phone, `flutter devices` shows its id. Make sure no build of the app
   that holds anything to keep is installed (see the warning at the top).
2. Prepare: run the cold-start target once (step 4, first run). It builds the pack;
   its result is marked `prepared` and is not counted.
3. Close other apps, leave the screen on, and do not touch the phone during a run.
4. Run each target, from the repository root:

   ```
   flutter drive --profile -d <id> --dart-define=PERF_DEVICE="<name>" --driver=test_driver/perf_driver.dart --target=integration_test/perf/cold_start_test.dart
   flutter drive --profile -d <id> --dart-define=PERF_DEVICE="<name>" --driver=test_driver/perf_driver.dart --target=integration_test/perf/scroll_test.dart
   flutter drive --profile -d <id> --dart-define=PERF_DEVICE="<name>" --driver=test_driver/perf_driver.dart --target=integration_test/perf/page_turn_test.dart
   flutter drive --profile -d <id> --dart-define=PERF_DEVICE="<name>" --driver=test_driver/perf_driver.dart --target=integration_test/perf/search_test.dart
   flutter drive --profile -d <id> --dart-define=PERF_DEVICE="<name>" --driver=test_driver/perf_driver.dart --target=integration_test/perf/sheets_test.dart
   ```

   `<name>` is the same for every command on one phone and different for each phone
   (for example `Pixel 6a` or `iPhone 8 A`). Without it the run is informative.

   * Cold start: run the first command **eleven times** (one preparing run and ten
     counted: ten cold starts). Each run is a new process: `flutter drive` stops the
     app at its end. Force stop it from the phone's app settings if it is still
     listed as running.
   * Search: run its command **five times** (five searches), each in a new process,
     because the first query of a process builds the index.
   * Scroll, page turning and sheets: once each (three scrolls, three runs of page
     turning and ten openings of each sheet in the process).
   * Do not uninstall the app or clear its data between runs: the pack lives in its
     storage, and a run after a clean-up builds it again and is left out.
5. Each run writes `build/perf/<scenario>-<time>.log`. Use a clean `build/perf/` for
   each phone (a stale log of an older commit would be counted) or pass only that
   phone's files. Summarise:

   ```
   dart run test_driver/perf_summary.dart --out build/perf/report.json build/perf/*.log
   ```

   The output has one line per check, with the median, the worst run and the limit.
   A line begins with `MET`, `MISSED`, `INCOMPLETE`, `INFORMATIVE` or `NOTMEASURED`.
   A run found twice (the driver's log and `adb logcat`) counts once, by its `runId`.
   Runs of a device that cannot be compared (a debug build) are, when the device also
   has comparable runs, summarised apart, as `<name> (informative)`, and never change the verdict of the device's other runs.

6. Clean up. The app on the phone now holds the harness's data and its id is the real
   app's. Clear it: `adb shell pm clear com.example.holyquran` (Android; on an iPhone
   delete the app). **This erases everything the app holds on that phone**: use it
   only on a phone that holds nothing to keep.

Send: `build/perf/report.json`, the `build/perf/*.log` files, the lines the summary
printed, and the phone details above. Note any run that was disturbed (a call, a
notification, the phone getting hot) instead of dropping it.

`NF-01`'s cold start is also to be seen once by hand on the real app when the base
pack is bundled: force stop, open from the icon, time to the saved ayah with a
stopwatch video or `adb shell am start -W`.

## On a computer (informative only)

`flutter test test/perf` runs every scenario on a small pack, so that they keep
working; `--dart-define=PERF_SIZE=full` uses the full-size pack. The numbers come
from a debug build whose frames are never drawn and say nothing about a phone.
`flutter drive -d windows --profile ...` takes the same commands as a phone and
shows how the harness behaves, but its figures stay informative. On a computer the
pack is rebuilt in a new temporary folder on every run, so each cold start there is
a run that built the pack and the summary shows `NOTMEASURED`. The pinned font is read
from `assets/fonts/AmiriQuran-Regular.ttf`, a path relative to the working
directory, so run the commands from the repository root (a phone reads it from the
app's bundle instead, and only when it has to build the pack).

## Audio: NF-04 and NF-09 (owner, on a phone)

Two more targets measure what the player does, over the real engine (`just_audio`
behind `audio_service`, the media session the app uses) and a **synthetic tone**, not a
recitation: the tone is written to the app's temporary folder, so no recitation pack and
no network are needed for the downloaded figures. They are device-only: they sit in
`integration_test/perf/`, outside `test/`, so `flutter test test` never runs them (the
logic they use is tested in `test/perf/perf_audio_test.dart`). The same warning as at
the top applies. Record the phone's details first, as above, and add for NF-09 whether
the phone was on its charger or on USB only, and whether the app is exempt from battery
optimisation (Android settings, app battery use).

Android 13 and later asks for the notification permission the first time the engine
activates. Run the NF-04 command once and allow it; a run that waited for the dialog is
not counted (discard its log). Opening the app once by hand is not needed.

### NF-04: audio start (1 s downloaded, 3 s streamed)

Limit: **1 s** from a file on the phone, **3 s** streaming on mobile data. The time runs
from the play request to the first position the player reports past the start of the
track (the first audible moment), with the media session already active, from a stopped
player. Five starts in a process, median judged, worst beside it; the first start of
the session, which includes the activation, is `firstStartMs`, informative.

```
flutter drive --profile -d <id> --dart-define=PERF_DEVICE="<name>" --driver=test_driver/perf_driver.dart --target=integration_test/perf/audio_start_test.dart
```

Streamed: turn Wi-Fi off so that the phone is on mobile data, host any audio file over
HTTPS (30 s or more, of about the size of a recitation file; not a recitation from a
source that has not been cleared), and add
`--dart-define=PERF_NETWORK=mobile --dart-define=PERF_STREAM_URL=<url>` to the
command. Without `PERF_NETWORK=mobile` the streamed figure is published as
`audio_start_streamed_other_network` and is not held to the 3 s limit. One run with the
URL measures both the downloaded and the streamed start.

Summarise with `dart run test_driver/perf_summary.dart build/perf/audio_start-*.log`.
Read `NF-04 audio_start.startMs` (limit 1000 ms) and `NF-04
audio_start_streamed.startMs` (limit 3000 ms): `MET` passes, `MISSED` fails,
`INCOMPLETE` means fewer than the five starts the protocol asks for, `NOTMEASURED` for
the streamed line means no mobile-data run was made. Record the median, the worst,
`firstStartMs`, the signal strength and the carrier.

### NF-09: 60 minutes of playback with the screen locked

Limit: **60 minutes** of audio played, back to back, **with no interruption**. The tone
plays in tracks of five minutes, the next queued as each ends, as the player queues a
range. Every minute the target prints one line (`NF-09 <n> min: played <s> s, memory
<MB>`) and records the played time and the process's resident memory.

```
flutter drive --profile -d <id> --dart-define=PERF_DEVICE="<name>" --driver=test_driver/perf_long_driver.dart --target=integration_test/perf/background_playback_test.dart
```

`perf_long_driver.dart` waits up to 130 minutes for the target instead of the default 20.
A rehearsal of a few minutes is `--dart-define=PERF_BACKGROUND_MINUTES=3` without
`PERF_DEVICE`; it is informative and, being short of 60, is not a result.

1. Close other apps, turn off battery saver (low-power mode), set the volume low but
   audible, and keep the phone away from calls, alarms and other media (any of them
   takes the audio focus and is an interruption: note it and run again).
2. Start the command. When the log prints `NF-09 playing 1:00:00.000000: lock the screen
   now`, press the power button once, within two minutes. On an iPhone use the side
   button. Do not unlock the phone or touch it until the command ends.
3. Check by ear that the tone is still playing at the start, in the middle and near the
   end; they are the person's checks, written beside the result. The lock screen should
   show the app's media notification with its controls (a pending human check: the
   harness cannot see the lock screen).
4. After about 62 minutes the command prints `Performance results written to
   build/perf/background_playback-<time>.log`. Only then unlock the phone.
5. Summarise: `dart run test_driver/perf_summary.dart build/perf/background_playback-*.log`.

Pass: both lines are `MET`: `NF-09 background_playback.playedMinutes` at least 60 and
`NF-09 background_playback.interruptions` at most 0. An interruption is an engine
failure, a pause or stop that came from outside, a track that could not be queued, or
more than 5 s without a position report. Fail: either line is `MISSED`, which includes
a run that ended in an error and a run whose playback fell more than a tenth behind.
Record, beside the verdict: `longestGapMs`; the memory at the start, at the end and the
peak, and `rssGrowthMb` (the PRD sets no memory limit, so these are recorded and not
judged: a steady climb over the minute-by-minute samples in the log is reported to the
owner as a finding); the battery level before and after; and anything that disturbed the
run. After the run, clean up as in step 6 above.

