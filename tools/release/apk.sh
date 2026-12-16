#!/usr/bin/env bash
# Builds the first APK, with the signed KFGQPC base text pack bundled (R2, D-206).
#
#   bash tools/release/apk.sh OUT
#
# Called by .github/workflows/release.yml from the repository root, without
# secrets. OUT is missing or empty and ends up holding exactly
# holyquran-<version>.apk, holyquran-<version>.apk.sha256 and
# holyquran-<version>.size.json, the version being apk_version in
# tools/release/base_pack.json. The size file holds the APK's size and the base
# download's (NF-06); the script prints both and reports against the targets of
# tools/release/size_targets.json. The APK is signed with the
# debug key (android/app/build.gradle.kts): store signing keys are the owner's.
# The pack and the KFGQPC font are never written to OUT. See tools/release/README.md.
#
# APK_DRY_RUN=<folder> runs the same steps with the network, the integrity suite
# and the Flutter build replaced by files in the folder, for the script's own test
# (tools/release/tests/test_apk_script.py): base_pack.json, release/ (the
# Release's files), src/ (as fetch_sources.py writes it), app/pubspec.yaml,
# app.apk, catalogue.json (as the signed catalogue of format 2) and
# size_targets.json. The dry run touches app/, never the repository's pubspec.yaml or assets.

set -euo pipefail
export PYTHONDONTWRITEBYTECODE=1

fail() {
  echo "apk: $*" >&2
  exit 1
}

step() {
  echo "apk: $*"
}

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd -P)"

[ "$#" -eq 1 ] || fail "usage: bash tools/release/apk.sh OUT"
# Resolved from the caller's folder, before any cd, and without creating anything.
OUT="$(realpath -m -- "$1")"
case "$OUT/" in "$ROOT"/*) fail "OUT must be outside the repository" ;; esac
cd "$ROOT"
mkdir -p -- "$OUT"
OUT="$(cd -- "$OUT" && pwd -P)"
case "$OUT/" in "$ROOT"/*) fail "OUT must be outside the repository" ;; esac
[ -z "$(ls -A -- "$OUT")" ] || fail "OUT is not empty: $OUT"

DRY_RUN="${APK_DRY_RUN:-}"
PIN=tools/release/base_pack.json
PUBSPEC="$ROOT/pubspec.yaml"
PACKS_ASSETS="$ROOT/assets/packs"
HELPER=(python3 -I tools/release/apk_pack.py)
if [ -n "$DRY_RUN" ]; then
  DRY_RUN="$(cd -- "$DRY_RUN" && pwd -P)" || fail "APK_DRY_RUN is not a folder"
  PIN="$DRY_RUN/base_pack.json"
  PUBSPEC="$DRY_RUN/app/pubspec.yaml"
  PACKS_ASSETS="$DRY_RUN/app/assets/packs"
fi

WORK="$(mktemp -d "${TMPDIR:-/tmp}/apk.XXXXXX")"
case "$WORK/" in "$ROOT"/*) rm -rf -- "$WORK"; fail "the work folder would be inside the repository" ;; esac

PUBSPEC_SAVED=""
PACKS_ROOT_MADE=0
PACK_FOLDER=""

# Puts the checkout back as it was: pubspec.yaml byte for byte, the bundled pack
# gone. Safe to run twice; it never removes anything it did not make.
restore() {
  if [ -n "$PUBSPEC_SAVED" ] && [ -f "$PUBSPEC_SAVED" ]; then
    cp -p -- "$PUBSPEC_SAVED" "$PUBSPEC"
  fi
  if [ -n "$PACK_FOLDER" ]; then
    rm -rf -- "${PACKS_ASSETS:?}/${PACK_FOLDER:?}"
    rmdir -- "$PACKS_ASSETS/${PACK_FOLDER%%/*}" 2>/dev/null || true
    PACK_FOLDER=""
  fi
  if [ "$PACKS_ROOT_MADE" -eq 1 ]; then
    rmdir -- "$PACKS_ASSETS" 2>/dev/null || true
    PACKS_ROOT_MADE=0
  fi
}

finish() {
  status=$?
  restore
  rm -rf -- "$WORK"
  if [ "$status" -ne 0 ]; then
    # A half-written OUT must never be published.
    find "$OUT" -mindepth 1 -delete 2>/dev/null || true
    echo "apk: stopped; nothing was left in OUT" >&2
  fi
}
trap finish EXIT
trap 'exit 143' TERM
trap 'exit 130' INT

if [ -z "$DRY_RUN" ]; then
  step "1/11 unit tests of tools/release"
  python3 -m unittest discover -s tools/release/tests -t tools/release || fail "tools/release tests failed"
else
  step "1/11 unit tests skipped (dry run)"
fi

step "2/11 reading the pin of the signed base pack"
PIN_TEXT="$("${HELPER[@]}" pin "$PIN")" || fail "the pin file is not usable: $PIN"
{
  read -r PIN_TAG
  read -r PIN_ID
  read -r PIN_VERSION
  read -r _
  read -r APK_VERSION
  read -r APK_BUILD_NUMBER
} <<<"$PIN_TEXT"
PACK_FOLDER_NAME="$PIN_ID/$PIN_VERSION"
[ ! -e "$PACKS_ASSETS/$PIN_ID" ] || fail "$PACKS_ASSETS/$PIN_ID already exists; nothing of it would be removed safely"

mkdir -p -- "$WORK/release"
if [ -z "$DRY_RUN" ]; then
  step "3/11 downloading release $PIN_TAG and checking it against the pin"
  "${HELPER[@]}" download "$PIN" "$WORK/release" || fail "the release files could not be downloaded"
else
  step "3/11 copying the synthetic release (dry run)"
  cp -R -- "$DRY_RUN/release/." "$WORK/release/" || fail "cannot copy the synthetic release"
fi
"${HELPER[@]}" verify "$PIN" "$WORK/release" || fail "the downloaded release is not the pinned, signed pack"

if [ -z "$DRY_RUN" ]; then
  step "4/11 fetching the KFGQPC zip for the font"
  # Only the KFGQPC pin: a change at Tanzil must not stop the APK build.
  python3 -I -c 'import json,sys; d=json.load(open(sys.argv[1], encoding="utf-8")); d["sources"]=[x for x in d["sources"] if x["id"]=="kfgqpc-hafs"]; assert len(d["sources"])==1; json.dump(d, open(sys.argv[2], "w", encoding="utf-8"), indent=2)' \
    tools/release/sources.json "$WORK/kfgqpc-sources.json" || fail "cannot read the KFGQPC pin"
  python3 -I tools/release/fetch_sources.py "$WORK/src" --sources "$WORK/kfgqpc-sources.json" || fail "a pinned source did not match; nothing was built"
else
  step "4/11 copying the synthetic font source (dry run)"
  cp -R -- "$DRY_RUN/src" "$WORK/src" || fail "cannot copy the synthetic sources"
fi

step "5/11 assembling the pack folder: manifest, signature, text, font"
"${HELPER[@]}" assemble "$PIN" "$WORK/release" "$WORK/src" "$WORK/pack" \
  || fail "the pack could not be assembled"

step "6/11 placing it under assets/packs and listing it in pubspec.yaml (this checkout only)"
[ -f "$PUBSPEC" ] || fail "no pubspec.yaml at $PUBSPEC"
PUBSPEC_SAVED="$WORK/pubspec.saved"
cp -p -- "$PUBSPEC" "$PUBSPEC_SAVED"
"${HELPER[@]}" pubspec-add "$PIN" "$PUBSPEC" || fail "pubspec.yaml was not changed"
[ -d "$PACKS_ASSETS" ] || PACKS_ROOT_MADE=1
PACK_FOLDER="$PACK_FOLDER_NAME"
mkdir -p -- "$PACKS_ASSETS/$PIN_ID"
cp -R -- "$WORK/pack" "$PACKS_ASSETS/$PACK_FOLDER_NAME" || fail "cannot place the pack"
"${HELPER[@]}" check-bundled "$PIN" "$PUBSPEC" "$PACKS_ASSETS/$PACK_FOLDER_NAME" \
  || fail "the bundle is not in place"

if [ -z "$DRY_RUN" ]; then
  step "7/11 the app's integrity suite on the bundled pack, signature required"
  # One run: only the HOLYQURAN_PACK_DIR suite; the installed-pack one repeats it.
  flutter test test/integrity --plain-name "HOLYQURAN_PACK_DIR" \
    --dart-define=HOLYQURAN_PACK_DIR="$PACKS_ASSETS/$PACK_FOLDER_NAME" \
    --dart-define=HOLYQURAN_REQUIRE_SIGNATURE=true \
    || fail "the integrity suite failed on the signed pack; is the Release's public key in manifestPublicKeys (K1)?"

  step "8/11 flutter build apk --release"
  APK_BUILT="$ROOT/build/app/outputs/flutter-apk/app-release.apk"
  rm -f -- "$APK_BUILT"
  # The release build is signed with the debug key (android/app/build.gradle.kts).
  flutter build apk --release --dart-define=HOLYQURAN_BASE_PACK="$PACK_FOLDER_NAME" \
    --build-name="$APK_VERSION" --build-number="$APK_BUILD_NUMBER" \
    --dart-define=HOLYQURAN_APP_VERSION="$APK_VERSION" \
    --dart-define=HOLYQURAN_APP_BUILD="$APK_BUILD_NUMBER" \
    || fail "the Flutter build failed"
else
  step "7/11 integrity suite skipped (dry run)"
  step "8/11 flutter build skipped (dry run)"
  APK_BUILT="$DRY_RUN/app.apk"
fi

step "9/11 checking that the APK holds the verified pack, then putting the checkout back"
"${HELPER[@]}" check-apk "$PIN" "$APK_BUILT" "$PACKS_ASSETS/$PACK_FOLDER_NAME" \
  || fail "the APK does not hold exactly the verified pack"
restore
cmp -s -- "$PUBSPEC_SAVED" "$PUBSPEC" || fail "pubspec.yaml was not restored"
[ ! -e "$PACKS_ASSETS/$PIN_ID" ] || fail "the bundled pack was not removed"
if [ -n "$(git diff --cached --name-only -- pubspec.yaml assets/packs)" ]; then
  fail "a file this script touched is staged; nothing of it may be committed"
fi

step "10/11 NF-06: the APK's size and the base download, against the target"
if [ -z "$DRY_RUN" ]; then
  TARGETS=tools/release/size_targets.json
  # Size is advisory (D-247): a catalogue that cannot be fetched or verified costs the base-download
  # figure, never the release.
  if CATALOGUE_ERROR="$(python3 -I tools/release/apk_size.py fetch-catalogue "$WORK" lib/config/signing_keys.dart 2>&1)"; then
    CATALOGUE="$WORK/catalogue.json"
  else
    CATALOGUE=""
    echo "WARNING: the signed catalogue could not be fetched or verified (NF-06): $CATALOGUE_ERROR" >&2
  fi
else
  CATALOGUE="$DRY_RUN/catalogue.json"
  TARGETS="$DRY_RUN/size_targets.json"
fi
if [ -n "$CATALOGUE" ]; then
  python3 -I tools/release/apk_size.py measure "$APK_BUILT" "$CATALOGUE" "$TARGETS" "$APK_VERSION" "$WORK/size.json" \
    || fail "the size check of NF-06 could not be run; nothing is published"
else
  python3 -I tools/release/apk_size.py measure-apk-only "$APK_BUILT" "$TARGETS" "$APK_VERSION" "$WORK/size.json" "$CATALOGUE_ERROR" \
    || fail "the size check of NF-06 could not be run; nothing is published"
fi

step "11/11 writing the APK, its checksum and its size file into OUT"
"${HELPER[@]}" collect "$PIN" "$APK_BUILT" "$WORK/size.json" "$OUT" || fail "cannot collect the output"

step "done: $(ls "$OUT" | tr '\n' ' ')"
