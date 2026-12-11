#!/usr/bin/env bash
# Builds catalogue.json from the four published, signed recitation packs (A2, D-109).
#
#   bash tools/release/catalogue.sh OUT
#
# Called by .github/workflows/release.yml from the repository root, without secrets, after
# the four recitation Releases exist (tags recitation-<id>-<version>, ids and versions in
# tools/release/recitations.json). OUT is missing or empty, outside the repository, and ends
# up holding exactly catalogue.json and to-sign.txt (which names it): the publish job
# writes catalogue.json.sig. Each Release's manifest signature is checked against the
# key in lib/config/signing_keys.dart before anything is catalogued. See tools/release/README.md.
#
# CATALOGUE_DRY_RUN_BASE=<url>, CATALOGUE_DRY_KEYS=<file> and CATALOGUE_DRY_COUNTS=<file>
# (all three) point the downloads at a local server that stands in for the Releases, the
# key check at a file of throwaway keys and the verifier at synthetic ayah counts, for the
# script's own test (tools/release/tests/test_catalogue_script.py): no unit tests.

set -euo pipefail
export PYTHONDONTWRITEBYTECODE=1

fail() {
  echo "catalogue: $*" >&2
  exit 1
}

step() {
  echo "catalogue: $*"
}

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd -P)"

[ "$#" -eq 1 ] || fail "usage: bash tools/release/catalogue.sh OUT"
# Resolved from the caller's folder, before any cd, and without creating anything.
OUT="$(realpath -m -- "$1")"
case "$OUT/" in "$ROOT"/*) fail "OUT must be outside the repository" ;; esac
cd "$ROOT"
mkdir -p -- "$OUT"
OUT="$(cd -- "$OUT" && pwd -P)"
case "$OUT/" in "$ROOT"/*) fail "OUT must be outside the repository" ;; esac
[ -z "$(ls -A -- "$OUT")" ] || fail "OUT is not empty: $OUT"

HELPER=(python3 -I tools/release/catalogue_release.py)
PACK=(python3 tools/packs/pack.py)
COUNTS=testing/reference/kfgqpc-hafs-counts.json
KEYS=lib/config/signing_keys.dart
FETCH_BASE=()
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
fi

WORK="$(mktemp -d "${TMPDIR:-/tmp}/catalogue.XXXXXX")"
case "$WORK/" in "$ROOT"/*) rm -rf -- "$WORK"; fail "the work folder would be inside the repository" ;; esac

finish() {
  status=$?
  rm -rf -- "$WORK"
  if [ "$status" -ne 0 ]; then
    # A half-written OUT must never be signed or published.
    find "$OUT" -mindepth 1 -delete 2>/dev/null || true
    echo "catalogue: stopped; nothing was left in OUT" >&2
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

step "2/6 downloading the four Releases and checking their signatures against $KEYS"
"${HELPER[@]}" fetch "$WORK" "$KEYS" ${FETCH_BASE[@]+"${FETCH_BASE[@]}"} \
  || fail "a Release is missing or is not the signed pack recitations.json describes"

step "3/6 verifying each pack"
for pack in "$WORK"/packs/*/*; do
  "${PACK[@]}" verify "$pack" --ayah-counts "$COUNTS" || fail "the verifier found a problem in $pack"
done

step "4/6 building the catalogue"
"${HELPER[@]}" describe "$WORK" "$DATE" || fail "cannot write the catalogue description"
"${PACK[@]}" catalogue --config "$WORK/catalogue-description.json" --out "$WORK/catalogue.json" \
  || fail "the catalogue build stopped"

step "5/6 verifying the catalogue against the packs"
"${PACK[@]}" verify-catalogue "$WORK/catalogue.json" --packs "$WORK/packs" \
  || fail "the catalogue verifier found a problem"

step "6/6 writing catalogue.json and to-sign.txt into OUT"
"${HELPER[@]}" collect "$WORK/catalogue.json" "$OUT" || fail "cannot collect the output"
"${HELPER[@]}" check-out "$OUT" || fail "OUT is not what a release may hold"

step "done: $(ls "$OUT" | tr '\n' ' ')"
