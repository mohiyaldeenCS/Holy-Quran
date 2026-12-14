#!/usr/bin/env bash
# Prepares one Zaydi-library tafsir pack for signing (B0.7, D-225, D-226).
#
#   bash tools/release/tafsir.sh BOOK OUT
#
# BOOK is a book number of tools/release/tafsirs.json (183, 276, 440, 471, 473, 514); any other is
# refused, and so is a book whose two file pins are not filled in. The thin scripts
# tafsir-ziydia-<book>.sh call this one with their book. OUT is missing or empty, outside the
# repository, and ends up holding exactly:
#   tafsir-ziydia-<book>-<version>-manifest.json  tafsir-ziydia-<book>-<version>-tafsir.sqlite
#   SHA256SUMS  to-sign.txt
# to-sign.txt names the manifest; the publish job signs it and publishes the Release
# tafsir-ziydia-<book>-<version>. This script never sees the signing key.
#
# The pack was built on the owner's machine (D-224 (4)); this script builds nothing. It takes the
# book's manifest and tafsir.sqlite from the public Release named by tafsirs.json's source_release,
# refuses them unless size and SHA-256 are the pins', runs pack.py's verifier and the app's integrity
# suite bound to the base text pack of tools/release/base_pack.json. See tools/release/README.md.
#
# TAFSIR_DRY_RUN=<folder> and TAFSIR_DRY_BASE=<url> (both) run the same steps on synthetic inputs
# served from a local server, for the script's own test (tools/release/tests/test_tafsir_script.py):
# no unit tests, no network beyond that server, no integrity suite. The folder holds tafsirs.json,
# base_pack.json, signing_keys.dart, counts.json and src/.

set -euo pipefail
export PYTHONDONTWRITEBYTECODE=1

fail() {
  echo "tafsir: $*" >&2
  exit 1
}

step() {
  echo "tafsir: $*"
}

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd -P)"

[ "$#" -eq 2 ] || fail "usage: bash tools/release/tafsir.sh BOOK OUT"
BOOK="$1"
# Resolved from the caller's folder, before any cd, and without creating anything.
OUT="$(realpath -m -- "$2")"
case "$OUT/" in "$ROOT"/*) fail "OUT must be outside the repository" ;; esac
cd "$ROOT"

HELPER=(python3 -I tools/release/tafsir_release.py)
PACK=(python3 tools/packs/pack.py)
COUNTS=testing/reference/kfgqpc-hafs-counts.json
FONT=assets/fonts/IBMPlexSansArabic-Regular.ttf
KEYS=lib/config/signing_keys.dart
DRY_RUN=0
FETCH_BASE=()
if [ -n "${TAFSIR_DRY_RUN:-}${TAFSIR_DRY_BASE:-}" ]; then
  [ -n "${TAFSIR_DRY_RUN:-}" ] && [ -n "${TAFSIR_DRY_BASE:-}" ] \
    || fail "TAFSIR_DRY_RUN and TAFSIR_DRY_BASE go together"
  DRY="$(cd -- "$TAFSIR_DRY_RUN" && pwd -P)" || fail "TAFSIR_DRY_RUN is not a folder"
  DRY_RUN=1
  HELPER+=(--tafsirs "$DRY/tafsirs.json" --base-pack "$DRY/base_pack.json")
  COUNTS="$DRY/counts.json"
  KEYS="$DRY/signing_keys.dart"
  FETCH_BASE=("$TAFSIR_DRY_BASE")
fi

# The book is checked first: nothing is created for a book that is not listed or not pinned.
read -r PACK_ID VERSION < <("${HELPER[@]}" lookup "$BOOK") \
  || fail "$BOOK is not a book of tafsirs.json with both files pinned"

mkdir -p -- "$OUT"
OUT="$(cd -- "$OUT" && pwd -P)"
case "$OUT/" in "$ROOT"/*) fail "OUT must be outside the repository" ;; esac
[ -z "$(ls -A -- "$OUT")" ] || fail "OUT is not empty: $OUT"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/tafsir.XXXXXX")"
case "$WORK/" in "$ROOT"/*) rm -rf -- "$WORK"; fail "the work folder would be inside the repository" ;; esac

finish() {
  status=$?
  rm -rf -- "$WORK"
  if [ "$status" -ne 0 ]; then
    # A half-written OUT must never be signed or published.
    find "$OUT" -mindepth 1 -delete 2>/dev/null || true
    echo "tafsir: stopped; nothing was left in OUT" >&2
  fi
}
trap finish EXIT

if [ "$DRY_RUN" -eq 0 ]; then
  step "1/7 unit tests of tools/release and tools/packs"
  python3 -m unittest discover -s tools/release/tests -t tools/release || fail "tools/release tests failed"
  python3 -m unittest discover -s tools/packs/tests -t tools/packs || fail "tools/packs tests failed"
else
  step "1/7 unit tests skipped (dry run)"
fi

step "2/7 fetching $PACK_ID $VERSION from its Release and checking each file's size and SHA-256 against the pins"
"${HELPER[@]}" fetch "$BOOK" "$WORK" ${FETCH_BASE[@]+"${FETCH_BASE[@]}"} \
  || fail "a file of $PACK_ID is missing or is not the pinned one"
TAFSIR_PACK="$WORK/packs/$PACK_ID/$VERSION"

step "3/7 verifying the pack (ayah ranges against $COUNTS, code points against $FONT)"
"${PACK[@]}" verify "$TAFSIR_PACK" --ayah-counts "$COUNTS" --font "$FONT" \
  || fail "the pack verifier found a problem"

if [ "$DRY_RUN" -eq 0 ]; then
  step "4/7 fetching the KFGQPC source for the base text pack's font"
  "${HELPER[@]}" kfgqpc-sources "$WORK/kfgqpc-sources.json" || fail "cannot read the KFGQPC pin"
  python3 -I tools/release/fetch_sources.py "$WORK/src" --sources "$WORK/kfgqpc-sources.json" \
    || fail "a pinned source did not match; nothing was built"
else
  step "4/7 copying the synthetic sources into the work folder"
  cp -R -- "$DRY/src" "$WORK/src" || fail "cannot copy the synthetic sources"
fi

step "5/7 downloading the base text pack and checking its signatures against $KEYS"
"${HELPER[@]}" fetch-text "$WORK" "$KEYS" "$WORK/src" ${FETCH_BASE[@]+"${FETCH_BASE[@]}"} \
  || fail "the base text pack's Release is missing or is not the signed pack base_pack.json pins"
TEXT_PACK="$(echo "$WORK"/text-pack/*/*)"

if [ "$DRY_RUN" -eq 0 ]; then
  step "6/7 the app's tafsir integrity suite on the unsigned pack, bound to the base text pack"
  # No HOLYQURAN_REQUIRE_SIGNATURE: the manifest is signed after this script, by the publish job.
  flutter test test/integrity/installed_pack_integrity_test.dart --plain-name "HOLYQURAN_PACK_DIR" \
    --dart-define=HOLYQURAN_PACK_DIR="$TAFSIR_PACK" --dart-define=HOLYQURAN_TEXT_PACK_DIR="$TEXT_PACK" \
    || fail "the integrity suite failed on the pack"
else
  step "6/7 integrity suite skipped (dry run)"
fi

step "7/7 writing the four files into OUT and checking them"
"${HELPER[@]}" collect "$WORK/packs" "$OUT" "$PACK_ID" "$VERSION" || fail "cannot collect the output"
"${HELPER[@]}" check-out "$OUT" "$PACK_ID" "$VERSION" || fail "OUT is not what a release may hold"

step "done: $(ls "$OUT" | tr '\n' ' ')"
