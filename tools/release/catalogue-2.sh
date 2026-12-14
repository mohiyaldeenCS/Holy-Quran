#!/usr/bin/env bash
# Builds catalogue.json of format 2, for the Release catalogue-2 (W1c, D-221 (3)).
#
#   bash tools/release/catalogue-2.sh OUT
#
# Called by .github/workflows/release.yml from the repository root, without secrets, after the
# four recitation Releases, the timing Releases of tools/release/timings.json and the tafsir Releases
# of tools/release/tafsirs.json exist (tags recitation-<id>-<version>, timing-<recitation id>-<version>
# and tafsir-ziydia-<book>-<version>). OUT is missing or empty, outside
# the repository, and ends up holding exactly catalogue.json and to-sign.txt: the publish job writes
# catalogue.json.sig. The Release `catalogue` of format 1 is built by catalogue.sh and is not touched.
# Each manifest signature is checked against the key in lib/config/signing_keys.dart before
# anything is catalogued, and a timing pack whose manifest is not bound to its recitation's pack is
# refused. The tafsir packs are listed only while tafsirs.json's in_catalogue is true; their titles and
# source summaries are read from the packs. See tools/release/README.md.
#
# CATALOGUE_DRY_RUN_BASE=<url>, CATALOGUE_DRY_KEYS=<file> and CATALOGUE_DRY_COUNTS=<file> (all
# three, as catalogue.sh) point the downloads at a local server that stands in for the Releases,
# the key check at a file of throwaway keys and the verifier at synthetic ayah counts, for the
# script's own test (tools/release/tests/test_catalogue2_script.py): no unit tests. With them,
# CATALOGUE_DRY_TAFSIRS=<file> may stand in for tools/release/tafsirs.json.

set -euo pipefail
export PYTHONDONTWRITEBYTECODE=1

fail() {
  echo "catalogue-2: $*" >&2
  exit 1
}

step() {
  echo "catalogue-2: $*"
}

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd -P)"

[ "$#" -eq 1 ] || fail "usage: bash tools/release/catalogue-2.sh OUT"
# Resolved from the caller's folder, before any cd, and without creating anything.
OUT="$(realpath -m -- "$1")"
case "$OUT/" in "$ROOT"/*) fail "OUT must be outside the repository" ;; esac
cd "$ROOT"
mkdir -p -- "$OUT"
OUT="$(cd -- "$OUT" && pwd -P)"
case "$OUT/" in "$ROOT"/*) fail "OUT must be outside the repository" ;; esac
[ -z "$(ls -A -- "$OUT")" ] || fail "OUT is not empty: $OUT"

HELPER=(python3 -I tools/release/catalogue_release.py)
HELPER2=(python3 -I tools/release/catalogue2_release.py)
PACK=(python3 tools/packs/pack.py)
COUNTS=testing/reference/kfgqpc-hafs-counts.json
FONT=assets/fonts/IBMPlexSansArabic-Regular.ttf
KEYS=lib/config/signing_keys.dart
FETCH_BASE=()
TAFSIRS=()
DATE="$(date -u +%F)"
DRY_RUN=0
if [ -n "${CATALOGUE_DRY_RUN_BASE:-}${CATALOGUE_DRY_KEYS:-}${CATALOGUE_DRY_COUNTS:-}" ]; then
  [ -n "${CATALOGUE_DRY_RUN_BASE:-}" ] && [ -n "${CATALOGUE_DRY_KEYS:-}" ] && [ -n "${CATALOGUE_DRY_COUNTS:-}" ] \
    || fail "CATALOGUE_DRY_RUN_BASE, CATALOGUE_DRY_KEYS and CATALOGUE_DRY_COUNTS go together"
  DRY_RUN=1
  COUNTS="$CATALOGUE_DRY_COUNTS"
  KEYS="$CATALOGUE_DRY_KEYS"
  FETCH_BASE=("$CATALOGUE_DRY_RUN_BASE")
  DATE="${CATALOGUE_DATE:-$DATE}"
  [ -z "${CATALOGUE_DRY_TAFSIRS:-}" ] || TAFSIRS=(--tafsirs "$CATALOGUE_DRY_TAFSIRS")
elif [ -n "${CATALOGUE_DRY_TAFSIRS:-}" ]; then
  fail "CATALOGUE_DRY_TAFSIRS is for the dry run only"
fi

WORK="$(mktemp -d "${TMPDIR:-/tmp}/catalogue-2.XXXXXX")"
case "$WORK/" in "$ROOT"/*) rm -rf -- "$WORK"; fail "the work folder would be inside the repository" ;; esac

finish() {
  status=$?
  rm -rf -- "$WORK"
  if [ "$status" -ne 0 ]; then
    # A half-written OUT must never be signed or published.
    find "$OUT" -mindepth 1 -delete 2>/dev/null || true
    echo "catalogue-2: stopped; nothing was left in OUT" >&2
  fi
}
trap finish EXIT

if [ "$DRY_RUN" -eq 0 ]; then
  step "1/9 unit tests of tools/release and tools/packs"
  python3 -m unittest discover -s tools/release/tests -t tools/release || fail "tools/release tests failed"
  python3 -m unittest discover -s tools/packs/tests -t tools/packs || fail "tools/packs tests failed"
else
  step "1/9 unit tests skipped (dry run)"
fi

step "2/9 downloading the four recitation Releases and checking their signatures against $KEYS"
"${HELPER[@]}" fetch "$WORK" "$KEYS" ${FETCH_BASE[@]+"${FETCH_BASE[@]}"} \
  || fail "a recitation Release is missing or is not the signed pack recitations.json describes"

step "3/9 downloading the timing Releases of timings.json and checking their signatures"
"${HELPER2[@]}" fetch "$WORK" "$KEYS" ${FETCH_BASE[@]+"${FETCH_BASE[@]}"} \
  || fail "a timing Release is missing or is not the signed pack timings.json describes"

step "4/9 downloading the tafsir Releases of tafsirs.json (none while its in_catalogue is false) and checking their signatures"
"${HELPER2[@]}" fetch-tafsirs "$WORK" "$KEYS" ${FETCH_BASE[@]+"${FETCH_BASE[@]}"} ${TAFSIRS[@]+"${TAFSIRS[@]}"} \
  || fail "a tafsir Release is missing or is not the signed pack tafsirs.json describes"

step "5/9 verifying each recitation and tafsir pack"
for pack in "$WORK"/packs/*/*; do
  case "$pack" in
    "$WORK"/packs/*-timing/*) continue ;;
    "$WORK"/packs/tafsir-*/*) FONT_ARGS=(--font "$FONT") ;;
    *) FONT_ARGS=() ;;
  esac
  "${PACK[@]}" verify "$pack" --ayah-counts "$COUNTS" ${FONT_ARGS[@]+"${FONT_ARGS[@]}"} \
    || fail "the verifier found a problem in $pack"
done

step "6/9 building the catalogue of format 1's rules from the recitation and tafsir packs, then format 2"
"${HELPER2[@]}" describe "$WORK" "$DATE" ${TAFSIRS[@]+"${TAFSIRS[@]}"} || fail "cannot write the catalogue description"
"${PACK[@]}" catalogue --config "$WORK/catalogue-description.json" --out "$WORK/catalogue-1.json" \
  || fail "the catalogue build stopped"
"${HELPER2[@]}" build "$WORK" "$DATE" || fail "the format 2 build stopped"

step "7/9 verifying the format-1 part against the recitation and tafsir packs"
"${PACK[@]}" verify-catalogue "$WORK/catalogue-1.json" --packs "$WORK/packs" \
  || fail "the catalogue verifier found a problem"

step "8/9 verifying format 2 against all the packs"
"${HELPER2[@]}" verify "$WORK/catalogue.json" "$WORK/packs" || fail "the format 2 verifier found a problem"

step "9/9 writing catalogue.json and to-sign.txt into OUT"
"${HELPER[@]}" collect "$WORK/catalogue.json" "$OUT" || fail "cannot collect the output"
"${HELPER[@]}" check-out "$OUT" || fail "OUT is not what a release may hold"

step "done: $(ls "$OUT" | tr '\n' ' ')"
