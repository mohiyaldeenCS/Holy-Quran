#!/usr/bin/env bash
# Builds catalogue.json of format 3, for the Release catalogue-3 (B0.3, D-264, D-269).
#
#   bash tools/release/catalogue-3.sh OUT
#
# Called by .github/workflows/release.yml from the repository root, without secrets, after the Release
# catalogue-2 and the Release pages-kfgqpc-1441-1 (pages-pack.sh) exist. OUT is missing or empty, outside the
# repository, and ends up holding exactly catalogue.json and to-sign.txt: the publish job writes
# catalogue.json.sig. The Releases catalogue and catalogue-2 are not touched.
# catalogue-2's own catalogue.json is downloaded and its signature checked against the key in
# lib/config/signing_keys.dart; every pack and recitation of it is carried over as it stands. The pages
# pack's entry is built from the signed manifest of the pages Release: both signatures, SHA256SUMS and each of
# the thirty parts' size and SHA-256 are checked first. See tools/release/README.md.
#
# CATALOGUE_DRY_RUN_BASE=<url> and CATALOGUE_DRY_KEYS=<file> (both) point the downloads at a local server
# that stands in for the Releases and the key check at a file of throwaway keys, for the script's own test
# (tools/release/tests/test_catalogue3_script.py): no unit tests. CATALOGUE_DATE=<YYYY-MM-DD> then sets the date.

set -euo pipefail
export PYTHONDONTWRITEBYTECODE=1

fail() {
  echo "catalogue-3: $*" >&2
  exit 1
}

step() {
  echo "catalogue-3: $*"
}

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd -P)"

[ "$#" -eq 1 ] || fail "usage: bash tools/release/catalogue-3.sh OUT"
# Resolved from the caller's folder, before any cd, and without creating anything.
OUT="$(realpath -m -- "$1")"
case "$OUT/" in "$ROOT"/*) fail "OUT must be outside the repository" ;; esac
cd "$ROOT"
mkdir -p -- "$OUT"
OUT="$(cd -- "$OUT" && pwd -P)"
case "$OUT/" in "$ROOT"/*) fail "OUT must be outside the repository" ;; esac
[ -z "$(ls -A -- "$OUT")" ] || fail "OUT is not empty: $OUT"

HELPER=(python3 -I tools/release/catalogue_release.py)
HELPER3=(python3 -I tools/release/catalogue3_release.py)
KEYS=lib/config/signing_keys.dart
FETCH_BASE=()
DATE="$(date -u +%F)"
DRY_RUN=0
if [ -n "${CATALOGUE_DRY_RUN_BASE:-}${CATALOGUE_DRY_KEYS:-}" ]; then
  [ -n "${CATALOGUE_DRY_RUN_BASE:-}" ] && [ -n "${CATALOGUE_DRY_KEYS:-}" ] \
    || fail "CATALOGUE_DRY_RUN_BASE and CATALOGUE_DRY_KEYS go together"
  DRY_RUN=1
  KEYS="$CATALOGUE_DRY_KEYS"
  FETCH_BASE=("$CATALOGUE_DRY_RUN_BASE")
  DATE="${CATALOGUE_DATE:-$DATE}"
fi

WORK="$(mktemp -d "${TMPDIR:-/tmp}/catalogue-3.XXXXXX")"
case "$WORK/" in "$ROOT"/*) rm -rf -- "$WORK"; fail "the work folder would be inside the repository" ;; esac

finish() {
  status=$?
  rm -rf -- "$WORK"
  if [ "$status" -ne 0 ]; then
    # A half-written OUT must never be signed or published.
    find "$OUT" -mindepth 1 -delete 2>/dev/null || true
    echo "catalogue-3: stopped; nothing was left in OUT" >&2
  fi
}
trap finish EXIT

if [ "$DRY_RUN" -eq 0 ]; then
  step "1/6 unit tests of tools/release and tools/packs"
  python3 -m unittest discover -s tools/release/tests -t tools/release || fail "tools/release tests failed"
  python3 -m unittest discover -s tools/packs/tests -t tools/packs || fail "tools/packs tests failed"
else
  step "1/6 unit tests skipped (dry run)"
fi

step "2/6 downloading catalogue-2 and the pages Release and checking their signatures against $KEYS"
"${HELPER3[@]}" fetch "$WORK" "$KEYS" ${FETCH_BASE[@]+"${FETCH_BASE[@]}"} \
  || fail "catalogue-2 or the pages Release is missing or is not the signed one"

step "3/6 building format 3 from catalogue-2 and the pages manifest"
"${HELPER3[@]}" build "$WORK" "$DATE" || fail "the format 3 build stopped"

step "4/6 verifying format 3 against the pages manifest"
"${HELPER3[@]}" verify "$WORK/catalogue.json" "$WORK" || fail "the format 3 verifier found a problem"

step "5/6 writing catalogue.json and to-sign.txt into OUT"
"${HELPER[@]}" collect "$WORK/catalogue.json" "$OUT" || fail "cannot collect the output"

step "6/6 checking OUT"
"${HELPER[@]}" check-out "$OUT" || fail "OUT is not what a release may hold"

step "done: $(ls "$OUT" | tr '\n' ' ')"
