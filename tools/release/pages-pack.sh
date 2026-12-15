#!/usr/bin/env bash
# Builds the pages pack pages-kfgqpc-1441 1, for signing (B0.3, D-260 to D-265).
#
#   bash tools/release/pages-pack.sh OUT
#
# OUT is missing or empty, outside the repository, and ends up holding exactly:
#   pages-kfgqpc-1441-1-manifest.json  pages-kfgqpc-1441-1-pages-01.sqlite .. -pages-30.sqlite
#   pages-kfgqpc-1441-1-pages-report.json  SHA256SUMS  to-sign.txt
# to-sign.txt names the manifest and the report; the publish job signs those two and
# publishes them as Release pages-kfgqpc-1441-1. This script never sees the signing key.
#
# The inputs are KFGQPC's zip of the 604 page files and hafsData, fetched by URL and checked
# against tools/release/sources.json (the zip, its 604 members, hafsData), and the base text
# pack's Release (tools/release/base_pack.json), whose signature is checked. The zip is read in
# place in the work folder; no page file, drawing or zip ever reaches OUT or the repository.
#
# PAGES_DRY_RUN=<folder> and PAGES_DRY_BASE=<url> (both) run the same steps on synthetic inputs
# served from a local server, for the script's own test (tools/release/tests/test_pages_script.py):
# no unit tests, no integrity suite, no network beyond that server. The folder holds
# sources.json, base_pack.json, known_differences.json, signing_keys.dart and src/.

set -euo pipefail
export PYTHONDONTWRITEBYTECODE=1

fail() {
  echo "pages-pack: $*" >&2
  exit 1
}

step() {
  echo "pages-pack: $*"
}

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd -P)"

[ "$#" -eq 1 ] || fail "usage: bash tools/release/pages-pack.sh OUT"
# Resolved from the caller's folder, before any cd, and without creating anything.
OUT="$(realpath -m -- "$1")"
case "$OUT/" in "$ROOT"/*) fail "OUT must be outside the repository" ;; esac
cd "$ROOT"

PACK_ID=pages-kfgqpc-1441
VERSION=1
HELPER=(python3 -I tools/release/pages_release.py)
PACK=(python3 tools/packs/pack.py)
PINS=tools/release/sources.json
TABLE=tools/packs/known_differences.json
KEYS=lib/config/signing_keys.dart
SUITE=test/integrity/pages_pack_integrity_suite.dart
DATE="$(date -u +%F)"
JOBS="$(nproc 2>/dev/null || echo 2)"
DRY_RUN=0
FETCH_BASE=()
if [ -n "${PAGES_DRY_RUN:-}${PAGES_DRY_BASE:-}" ]; then
  [ -n "${PAGES_DRY_RUN:-}" ] && [ -n "${PAGES_DRY_BASE:-}" ] || fail "PAGES_DRY_RUN and PAGES_DRY_BASE go together"
  DRY="$(cd -- "$PAGES_DRY_RUN" && pwd -P)" || fail "PAGES_DRY_RUN is not a folder"
  DRY_RUN=1
  PACK=(python3 tools/release/tests/pages_dry_support.py pack)
  HELPER+=(--base-pack "$DRY/base_pack.json" --parts 2)
  PINS="$DRY/sources.json"
  TABLE="$DRY/known_differences.json"
  KEYS="$DRY/signing_keys.dart"
  FETCH_BASE=("$PAGES_DRY_BASE")
  DATE="${PAGES_DATE:-$DATE}"
  JOBS=1
fi

mkdir -p -- "$OUT"
OUT="$(cd -- "$OUT" && pwd -P)"
case "$OUT/" in "$ROOT"/*) fail "OUT must be outside the repository" ;; esac
[ -z "$(ls -A -- "$OUT")" ] || fail "OUT is not empty: $OUT"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/pages-pack.XXXXXX")"
case "$WORK/" in "$ROOT"/*) rm -rf -- "$WORK"; fail "the work folder would be inside the repository" ;; esac

finish() {
  status=$?
  rm -rf -- "$WORK"
  if [ "$status" -ne 0 ]; then
    # A half-written OUT must never be signed or published.
    find "$OUT" -mindepth 1 -delete 2>/dev/null || true
    echo "pages-pack: stopped; nothing was left in OUT" >&2
  fi
}
trap finish EXIT

if [ "$DRY_RUN" -eq 0 ]; then
  step "1/8 unit tests of tools/release and tools/packs"
  python3 -m unittest discover -s tools/release/tests -t tools/release || fail "tools/release tests failed"
  python3 -m unittest discover -s tools/packs/tests -t tools/packs || fail "tools/packs tests failed"
  [ -f "$SUITE" ] || fail "the app's pages integrity suite ($SUITE, task P-6) is missing; the pack is not released without it"

  step "2/8 fetching hafsData and the page zip (444 MB, kept whole) and checking every pin"
  python3 -I tools/release/fetch_sources.py "$WORK/src" --only kfgqpc-hafs --only kfgqpc-pages-1441 \
    || fail "a pinned source did not match; nothing was built"
else
  step "1/8 unit tests skipped (dry run)"
  step "2/8 copying the synthetic sources into the work folder"
  cp -R -- "$DRY/src" "$WORK/src" || fail "cannot copy the synthetic sources"
fi

step "3/8 downloading the base text pack and checking its signature against $KEYS"
"${HELPER[@]}" fetch "$WORK" "$KEYS" "$WORK/src" ${FETCH_BASE[@]+"${FETCH_BASE[@]}"} \
  || fail "the base text pack's Release is missing or is not the signed pack it must be"
TEXT_PACK="$(echo "$WORK"/text-pack/*/*)"

step "4/8 writing the description"
"${HELPER[@]}" describe "$WORK" "$DATE" || fail "cannot write the pages description"

step "5/8 building the pages pack ($JOBS processes; any mismatch with hafsData stops it)"
"${PACK[@]}" pages --config "$WORK/pages.json" --zip "$WORK/src/kfgqpc-pages-1441/1441-mushaf-hafs-ai.zip" \
  --pins "$PINS" --hafs-data "$WORK/src/kfgqpc-hafs/data/hafsData_v2-0.json" --text-pack "$TEXT_PACK" \
  --table "$TABLE" --out "$WORK/built" --jobs "$JOBS" \
  || fail "the pages build stopped"

step "6/8 verifying the pack"
"${PACK[@]}" verify "$WORK/built/$PACK_ID/$VERSION" --text-pack "$TEXT_PACK" \
  --hafs-data "$WORK/src/kfgqpc-hafs/data/hafsData_v2-0.json" --jobs "$JOBS" \
  || fail "the pack verifier found a problem"

if [ "$DRY_RUN" -eq 0 ]; then
  step "7/8 the app's integrity suite on the unsigned pack"
  flutter test "$SUITE" --dart-define=HOLYQURAN_PAGES_PACK_DIR="$WORK/built/$PACK_ID/$VERSION" \
    --dart-define=HOLYQURAN_PACK_DIR="$TEXT_PACK" || fail "the integrity suite failed on the pack"
else
  step "7/8 integrity suite skipped (dry run)"
fi

step "8/8 writing the release files into OUT and checking them"
"${HELPER[@]}" collect "$WORK/built" "$OUT" || fail "cannot collect the output"
"${HELPER[@]}" check-out "$OUT" || fail "OUT is not what a release may hold"

step "done: $(ls "$OUT" | wc -l) files"
