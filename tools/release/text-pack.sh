#!/usr/bin/env bash
# Builds the KFGQPC Hafs base text pack, hafs-kfgqpc 2, for signing (R1b, D-206).
#
#   bash tools/release/text-pack.sh OUT
#
# Called by .github/workflows/release.yml from the repository root, without
# secrets. OUT is missing or empty and ends up holding exactly:
#   hafs-kfgqpc-2-manifest.json  hafs-kfgqpc-2-text.sqlite
#   hafs-kfgqpc-2-comparison.json  SHA256SUMS  to-sign.txt
# to-sign.txt names the manifest and the comparison report; the publish job signs
# them. The KFGQPC font is never written to OUT (D-206 (2)): the APK script takes
# it from the zip. See tools/release/README.md.
#
# TEXT_PACK_DRY_RUN=<folder> runs the same steps on synthetic sources, for the
# script's own test (tools/release/tests/test_text_pack_script.py): no unit tests
# (the test is one of them), no network, no integrity suite.

set -euo pipefail
export PYTHONDONTWRITEBYTECODE=1

fail() {
  echo "text-pack: $*" >&2
  exit 1
}

step() {
  echo "text-pack: $*"
}

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd -P)"

[ "$#" -eq 1 ] || fail "usage: bash tools/release/text-pack.sh OUT"
# Resolved from the caller's folder, before any cd, and without creating anything.
OUT="$(realpath -m -- "$1")"
case "$OUT/" in "$ROOT"/*) fail "OUT must be outside the repository" ;; esac
cd "$ROOT"
mkdir -p -- "$OUT"
OUT="$(cd -- "$OUT" && pwd -P)"
case "$OUT/" in "$ROOT"/*) fail "OUT must be outside the repository" ;; esac
[ -z "$(ls -A -- "$OUT")" ] || fail "OUT is not empty: $OUT"

DRY_RUN="${TEXT_PACK_DRY_RUN:-}"
PACK=(python3 tools/packs/pack.py)
PINS=tools/release/sources.json
TABLE=tools/packs/known_differences.json
DESCRIBE_EXTRA=()
if [ -n "$DRY_RUN" ]; then
  DRY_RUN="$(cd -- "$DRY_RUN" && pwd -P)" || fail "TEXT_PACK_DRY_RUN is not a folder"
  PACK=(python3 tools/release/tests/dry_run_support.py pack)
  PINS="$DRY_RUN/sources.json"
  # The shipped table minus its rules for addresses the synthetic text lacks.
  TABLE="$DRY_RUN/known_differences.json"
  # The synthetic Tanzil text's own notice names this version (not Tanzil's 1.1).
  DESCRIBE_EXTRA=(--tanzil-text-version 1)
fi

WORK="$(mktemp -d "${TMPDIR:-/tmp}/text-pack.XXXXXX")"
case "$WORK/" in "$ROOT"/*) rm -rf -- "$WORK"; fail "the work folder would be inside the repository" ;; esac

finish() {
  status=$?
  rm -rf -- "$WORK"
  if [ "$status" -ne 0 ]; then
    # A half-written OUT must never be signed or published.
    find "$OUT" -mindepth 1 -delete 2>/dev/null || true
    echo "text-pack: stopped; nothing was left in OUT" >&2
  fi
}
trap finish EXIT

if [ -z "$DRY_RUN" ]; then
  step "1/6 unit tests of tools/release and tools/packs"
  python3 -m unittest discover -s tools/release/tests -t tools/release || fail "tools/release tests failed"
  python3 -m unittest discover -s tools/packs/tests -t tools/packs || fail "tools/packs tests failed"

  step "2/6 fetching the pinned sources into the work folder"
  python3 -I tools/release/fetch_sources.py "$WORK/src" || fail "a pinned source did not match; nothing was built"
else
  step "1/6 unit tests skipped (dry run)"
  step "2/6 copying the synthetic sources into the work folder"
  cp -R -- "$DRY_RUN/src" "$WORK/src" || fail "cannot copy the synthetic sources"
fi

step "3/6 writing build.json from the pins, then building and verifying the pack"
python3 -I tools/release/text_pack.py describe "$PINS" "$WORK" tools/packs/base_marks.json \
  --date "$(date -u +%F)" ${DESCRIBE_EXTRA[@]+"${DESCRIBE_EXTRA[@]}"} \
  || fail "cannot write build.json"
"${PACK[@]}" build --config "$WORK/build.json" \
  --font "$WORK/src/kfgqpc-hafs/font/uthmanic_hafs_v20.ttf" \
  --out "$WORK/packs" --table "$TABLE" \
  || fail "the pack build stopped"
"${PACK[@]}" verify "$WORK/packs/hafs-kfgqpc/2" \
  --table "$TABLE" --mark-table tools/packs/base_marks.json \
  || fail "the pack verifier found a problem"

if [ -z "$DRY_RUN" ]; then
  step "4/6 the app's integrity suite on the unsigned pack"
  # No HOLYQURAN_REQUIRE_SIGNATURE here: the pack is unsigned. The signed check
  # (--dart-define=HOLYQURAN_REQUIRE_SIGNATURE=true) is done by the APK script (R2)
  # on the downloaded signed pack before bundling, and nowhere else.
  flutter test test/integrity --dart-define=HOLYQURAN_PACK_DIR="$WORK/packs/hafs-kfgqpc/2" \
    || fail "the integrity suite failed on the pack"
else
  step "4/6 integrity suite skipped (dry run)"
fi

step "5/6 writing the five files into OUT"
python3 -I tools/release/text_pack.py collect "$WORK/packs" "$OUT" || fail "cannot collect the output"

step "6/6 final check of OUT: exactly the five files, no font, no zip"
python3 -I tools/release/text_pack.py check-out "$OUT" || fail "OUT is not what a release may hold"

step "done: $(ls "$OUT" | tr '\n' ' ')"
