#!/usr/bin/env bash
# Builds one word-timing pack, for signing (W1c, SY-02, D-221, D-222).
#
#   bash tools/release/timing.sh FOLDER OUT
#
# FOLDER is an everyayah.com folder named in tools/release/timings.json (only the two
# of D-182); any other is refused. The thin scripts timing-<id>.sh call this one with
# their folder. OUT is missing or empty, outside the repository, and ends up holding
# exactly:
#   <pack>-<version>-manifest.json  <pack>-<version>-timing.sqlite
#   <pack>-<version>-timing-report.json  SHA256SUMS  to-sign.txt
# to-sign.txt names the manifest and the report; the publish job signs those two and
# publishes them as Release timing-<recitation id>-<version>. This script never sees
# the signing key (it is the publish job's, so `pack.py sign` is not run here).
#
# The inputs are the pinned sources (tools/release/sources.json: Tanzil, KFGQPC and the
# quran-align release 2016-11-24), the Releases of the base text pack
# (tools/release/base_pack.json) and of the recitation pack, all checked before the build.
# See tools/release/README.md.
#
# TIMING_DRY_RUN=<folder> and TIMING_DRY_BASE=<url> (both) run the same steps on
# synthetic inputs served from a local server, for the script's own test
# (tools/release/tests/test_timing_script.py): no unit tests, no network beyond that
# server. The folder holds sources.json, timings.json, recitations.json, base_pack.json,
# known_differences.json, word_boundaries.json, signing_keys.dart and src/.

set -euo pipefail
export PYTHONDONTWRITEBYTECODE=1

fail() {
  echo "timing: $*" >&2
  exit 1
}

step() {
  echo "timing: $*"
}

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd -P)"

[ "$#" -eq 2 ] || fail "usage: bash tools/release/timing.sh FOLDER OUT"
FOLDER="$1"
# Resolved from the caller's folder, before any cd, and without creating anything.
OUT="$(realpath -m -- "$2")"
case "$OUT/" in "$ROOT"/*) fail "OUT must be outside the repository" ;; esac
cd "$ROOT"

HELPER=(python3 -I tools/release/timing_release.py)
PACK=(python3 tools/packs/pack.py)
TABLE=tools/packs/known_differences.json
BOUNDARIES=tools/packs/word_boundaries.json
KEYS=lib/config/signing_keys.dart
DATE="$(date -u +%F)"
DRY_RUN=0
FETCH_BASE=()
if [ -n "${TIMING_DRY_RUN:-}${TIMING_DRY_BASE:-}" ]; then
  [ -n "${TIMING_DRY_RUN:-}" ] && [ -n "${TIMING_DRY_BASE:-}" ] \
    || fail "TIMING_DRY_RUN and TIMING_DRY_BASE go together"
  DRY="$(cd -- "$TIMING_DRY_RUN" && pwd -P)" || fail "TIMING_DRY_RUN is not a folder"
  DRY_RUN=1
  PACK=(python3 tools/release/tests/dry_run_support.py pack)
  HELPER+=(--timings "$DRY/timings.json" --sources "$DRY/sources.json" --recitations "$DRY/recitations.json"
    --base-pack "$DRY/base_pack.json")
  TABLE="$DRY/known_differences.json"
  BOUNDARIES="$DRY/word_boundaries.json"
  KEYS="$DRY/signing_keys.dart"
  FETCH_BASE=("$TIMING_DRY_BASE")
  DATE="${TIMING_DATE:-$DATE}"
fi

# The folder is checked first: nothing is created for a recitation that is not listed.
read -r RECITATION_ID RECITATION_VERSION VERSION < <("${HELPER[@]}" lookup "$FOLDER") \
  || fail "$FOLDER is not a recitation of timings.json"
PACK_ID="$RECITATION_ID-timing"

mkdir -p -- "$OUT"
OUT="$(cd -- "$OUT" && pwd -P)"
case "$OUT/" in "$ROOT"/*) fail "OUT must be outside the repository" ;; esac
[ -z "$(ls -A -- "$OUT")" ] || fail "OUT is not empty: $OUT"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/timing.XXXXXX")"
case "$WORK/" in "$ROOT"/*) rm -rf -- "$WORK"; fail "the work folder would be inside the repository" ;; esac

finish() {
  status=$?
  rm -rf -- "$WORK"
  if [ "$status" -ne 0 ]; then
    # A half-written OUT must never be signed or published.
    find "$OUT" -mindepth 1 -delete 2>/dev/null || true
    echo "timing: stopped; nothing was left in OUT" >&2
  fi
}
trap finish EXIT

if [ "$DRY_RUN" -eq 0 ]; then
  step "1/8 unit tests of tools/release and tools/packs"
  python3 -m unittest discover -s tools/release/tests -t tools/release || fail "tools/release tests failed"
  python3 -m unittest discover -s tools/packs/tests -t tools/packs || fail "tools/packs tests failed"

  step "2/8 fetching the pinned sources into the work folder"
  python3 -I tools/release/fetch_sources.py "$WORK/src" || fail "a pinned source did not match; nothing was built"
else
  step "1/8 unit tests skipped (dry run)"
  step "2/8 copying the synthetic sources into the work folder"
  cp -R -- "$DRY/src" "$WORK/src" || fail "cannot copy the synthetic sources"
fi

step "3/8 checking the quran-align member of $FOLDER against its pin"
"${HELPER[@]}" check-source "$FOLDER" "$WORK/src" || fail "the timing file is not the pinned one"

step "4/8 downloading the base text pack and the recitation pack, checking their signatures against $KEYS"
"${HELPER[@]}" fetch "$FOLDER" "$WORK" "$KEYS" "$WORK/src" ${FETCH_BASE[@]+"${FETCH_BASE[@]}"} \
  || fail "a Release is missing or is not the signed pack it must be"
TEXT_PACK="$(echo "$WORK"/text-pack/*/*)"
RECITATION_PACK="$WORK/packs/$RECITATION_ID/$RECITATION_VERSION"

step "5/8 writing the description and the dropped list from timings.json"
"${HELPER[@]}" describe "$FOLDER" "$WORK" "$DATE" || fail "cannot write the timing description"

step "6/8 building the timing pack (the dropped list must match what the map finds)"
"${PACK[@]}" timing --config "$WORK/timing.json" --timing "$WORK/src/quran-align/$FOLDER.json" \
  --text "$WORK/src/tanzil-text/quran-uthmani.xml" --metadata "$WORK/src/tanzil-metadata/quran-data.xml" \
  --text-pack "$TEXT_PACK" --table "$TABLE" --boundaries "$BOUNDARIES" --dropped "$WORK/dropped.json" \
  --recitation-pack "$RECITATION_PACK" --out "$WORK/built" \
  || fail "the timing build stopped"

step "7/8 verifying the pack"
"${PACK[@]}" verify "$WORK/built/$PACK_ID/$VERSION" --text-pack "$TEXT_PACK" --recitation-pack "$RECITATION_PACK" \
  || fail "the pack verifier found a problem"

step "8/8 writing the five files into OUT and checking them"
"${HELPER[@]}" collect "$WORK/built" "$OUT" "$PACK_ID" "$VERSION" || fail "cannot collect the output"
"${HELPER[@]}" check-out "$OUT" "$PACK_ID" "$VERSION" || fail "OUT is not what a release may hold"

step "done: $(ls "$OUT" | tr '\n' ' ')"
