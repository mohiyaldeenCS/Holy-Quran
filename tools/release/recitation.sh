#!/usr/bin/env bash
# Builds one recitation pack, for signing (A2, AU-13, D-167, D-203 (9), D-211, D-213).
#
#   bash tools/release/recitation.sh FOLDER QUALITY_KBPS OUT
#
# FOLDER is an everyayah.com folder named in tools/release/recitations.json; the thin
# scripts recitation-<id>.sh call this one with their folder and its quality. OUT is
# missing or empty, outside the repository, and ends up holding exactly:
#   <id>-<version>-manifest.json  <id>-<version>-recitation.sqlite  SHA256SUMS  to-sign.txt
# to-sign.txt names the manifest; the publish job signs it. The audio is downloaded
# into a work folder outside the repository, indexed, and deleted on exit: it never
# reaches OUT. Needs up to about 5 GiB of free disk (the largest folder, 4.9 GB).
# See tools/release/README.md.
#
# The pack build's list of irregular MP3 files (D-217, D-218, D-220) must be exactly the
# list of the folder in recitations.json; any difference stops the build before OUT is written.
#
# RECITATION_DRY_BASE=<url> and RECITATION_DRY_COUNTS=<file> (both) point the download
# at a local server and the pack at a synthetic ayah-count file, for the script's own
# test (tools/release/tests/test_recitation_script.py): no unit tests, no disk check.
# RECITATION_DRY_IRREGULAR=<file> then replaces the committed irregular-file list (none
# when unset), since the synthetic folder is not the real one.

set -euo pipefail
export PYTHONDONTWRITEBYTECODE=1

fail() {
  echo "recitation: $*" >&2
  exit 1
}

step() {
  echo "recitation: $*"
}

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd -P)"

[ "$#" -eq 3 ] || fail "usage: bash tools/release/recitation.sh FOLDER QUALITY_KBPS OUT"
FOLDER="$1"
QUALITY="$2"
# Resolved from the caller's folder, before any cd, and without creating anything.
OUT="$(realpath -m -- "$3")"
case "$QUALITY" in '' | *[!0-9]*) fail "QUALITY_KBPS is not a whole number" ;; esac
case "$OUT/" in "$ROOT"/*) fail "OUT must be outside the repository" ;; esac
cd "$ROOT"
mkdir -p -- "$OUT"
OUT="$(cd -- "$OUT" && pwd -P)"
case "$OUT/" in "$ROOT"/*) fail "OUT must be outside the repository" ;; esac
[ -z "$(ls -A -- "$OUT")" ] || fail "OUT is not empty: $OUT"

HELPER=(python3 -I tools/release/recitation_release.py)
PACK=(python3 tools/packs/pack.py)
COUNTS=testing/reference/kfgqpc-hafs-counts.json
DOWNLOAD_ARGS=(--full-edition --need-bytes 5368709120)
IRREGULAR_ARGS=()
DATE="$(date -u +%F)"
DRY_RUN=0
if [ -n "${RECITATION_DRY_BASE:-}${RECITATION_DRY_COUNTS:-}" ]; then
  [ -n "${RECITATION_DRY_BASE:-}" ] && [ -n "${RECITATION_DRY_COUNTS:-}" ] \
    || fail "RECITATION_DRY_BASE and RECITATION_DRY_COUNTS go together"
  DRY_RUN=1
  COUNTS="$RECITATION_DRY_COUNTS"
  DOWNLOAD_ARGS=()
  DATE="${RECITATION_DATE:-$DATE}"
fi

WORK="$(mktemp -d "${TMPDIR:-/tmp}/recitation.XXXXXX")"
case "$WORK/" in "$ROOT"/*) rm -rf -- "$WORK"; fail "the work folder would be inside the repository" ;; esac

finish() {
  status=$?
  rm -rf -- "$WORK"
  if [ "$status" -ne 0 ]; then
    # A half-written OUT must never be signed or published.
    find "$OUT" -mindepth 1 -delete 2>/dev/null || true
    echo "recitation: stopped; nothing was left in OUT" >&2
  fi
}
trap finish EXIT

if [ "$DRY_RUN" -eq 1 ]; then
  [ -n "${RECITATION_DRY_IRREGULAR:-}" ] || printf '[]\n' > "$WORK/no-irregular-files.json"
  IRREGULAR_ARGS=(--list "${RECITATION_DRY_IRREGULAR:-$WORK/no-irregular-files.json}")
fi

if [ "$DRY_RUN" -eq 0 ]; then
  step "1/7 unit tests of tools/release and tools/packs"
  python3 -m unittest discover -s tools/release/tests -t tools/release || fail "tools/release tests failed"
  python3 -m unittest discover -s tools/packs/tests -t tools/packs || fail "tools/packs tests failed"
else
  step "1/7 unit tests skipped (dry run)"
fi

step "2/7 reading the description of $FOLDER from recitations.json"
read -r PACK_ID VERSION < <("${HELPER[@]}" lookup "$FOLDER" "$QUALITY") \
  || fail "$FOLDER at $QUALITY kbps is not a recitation of recitations.json"
"${HELPER[@]}" describe "$FOLDER" "$QUALITY" "$WORK" "$DATE" || fail "cannot write the pack description"

BASE="https://everyayah.com/data/$FOLDER/"
[ "$DRY_RUN" -eq 0 ] || BASE="$RECITATION_DRY_BASE"
step "3/7 downloading the files of $FOLDER into the work folder"
mkdir -- "$WORK/audio"
"${HELPER[@]}" download "$BASE" "$COUNTS" "$WORK/audio" ${DOWNLOAD_ARGS[@]+"${DOWNLOAD_ARGS[@]}"} \
  || fail "the download stopped; nothing was built"

step "4/7 indexing the folder, checking its irregular files and verifying the pack"
"${PACK[@]}" recitation --config "$WORK/recitation.json" --ayah-counts "$COUNTS" --out "$WORK/packs" \
  | tee "$WORK/build.txt" || fail "the pack build stopped"
"${HELPER[@]}" check-irregular "$FOLDER" "$WORK/build.txt" ${IRREGULAR_ARGS[@]+"${IRREGULAR_ARGS[@]}"} \
  || fail "the folder's irregular MP3 files are not the committed list; nothing was written to OUT"
"${PACK[@]}" verify "$WORK/packs/$PACK_ID/$VERSION" --ayah-counts "$COUNTS" \
  || fail "the pack verifier found a problem"

step "5/7 deleting the downloaded audio"
rm -rf -- "$WORK/audio"

step "6/7 writing the four files into OUT"
"${HELPER[@]}" collect "$WORK/packs" "$OUT" "$PACK_ID" "$VERSION" || fail "cannot collect the output"

step "7/7 final check of OUT: the manifest and the index only, no audio"
"${HELPER[@]}" check-out "$OUT" "$PACK_ID" "$VERSION" || fail "OUT is not what a release may hold"

step "done: $(ls "$OUT" | tr '\n' ' ')"
