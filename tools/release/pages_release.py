"""The parts of pages-pack.sh that are not shell (B0.3, D-260 to D-265): the description `pack.py pages`
reads, the base text pack fetched from its Release, and the files the pages release may hold.

Standard library, plus `openssl` to check the base pack's Ed25519 signature. Public download addresses
only: no token. Nothing downloaded is executed, and nothing here reads or writes Quran text or a drawing.

    pages_release.py describe WORK DATE            writes WORK/pages.json
    pages_release.py fetch WORK KEYS SRC [BASE]    the base text pack to WORK/text-pack/<id>/<version>/
    pages_release.py collect BUILT OUT             the pack's 32 files under their release names, SHA256SUMS, to-sign.txt
    pages_release.py check-out OUT                 OUT holds exactly those 34 plain files

Each command takes --base-pack FILE (in place of tools/release/base_pack.json) and --parts N (in place of
30); only the script's own test does.
"""

import json
import os
import shutil
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import apk_pack  # noqa: E402
import catalogue_release  # noqa: E402
import fetch_sources  # noqa: E402
import recitation_release as rr  # noqa: E402
import timing_release  # noqa: E402

PACK_ID = "pages-kfgqpc-1441"
VERSION = 1
TAG = "%s-%d" % (PACK_ID, VERSION)
PARTS = 30
FIRST_SUMMARY = "First version: KFGQPC's 1441H Madinah mushaf, 604 vector pages, with each ayah's lines and end mark"
# D-260 (1): KFGQPC's permission covers the page files (the owner's statement); docs/SOURCES.md row 3 is Ready.
RIGHTS_COMPLETE = True


def fail(message):
    raise rr.ReleaseError(message)


def part_names(parts=PARTS):
    return ["pages-%02d.sqlite" % n for n in range(1, parts + 1)]


def release_names(parts=PARTS):
    prefix = TAG + "-"
    return [prefix + "manifest.json"] + [prefix + name for name in part_names(parts)] + [prefix + "pages-report.json"]


def describe(work, date):
    if not rr.DATE.match(date):
        fail("the date is not YYYY-MM-DD")
    config = {
        "version": VERSION,
        "changelog": [{"version": VERSION, "date": date, "summary": FIRST_SUMMARY}],
        "fetched_on": date,
        "rights_complete": RIGHTS_COMPLETE,
        "reviews": [],
    }
    with open(os.path.join(work, "pages.json"), "x", encoding="ascii") as handle:
        json.dump(config, handle, indent=2)
        handle.write("\n")


def collect(built, out, parts=PARTS):
    """The pack's manifest and parts and the report beside it, under their release names."""
    folder = os.path.join(built, PACK_ID, str(VERSION))
    expected = sorted(["manifest.json"] + part_names(parts))
    if sorted(os.listdir(folder)) != expected:
        fail("the built pack does not hold exactly manifest.json and the %d part files" % parts)
    sources = [os.path.join(folder, n) for n in ["manifest.json"] + part_names(parts)]
    sources.append(os.path.join(built, PACK_ID, "%d.pages-report.json" % VERSION))
    names = release_names(parts)
    for source, name in zip(sources, names):
        rr._plain(source, name)
        shutil.copyfile(source, os.path.join(out, name))
    with open(os.path.join(out, "SHA256SUMS"), "x", encoding="ascii", newline="\n") as handle:
        for name in sorted(names):
            handle.write("%s  %s\n" % (rr._sha256(os.path.join(out, name)), name))
    with open(os.path.join(out, "to-sign.txt"), "x", encoding="ascii", newline="\n") as handle:
        handle.write("%s\n%s\n" % (names[0], names[-1]))


def check_out(out, parts=PARTS):
    """OUT holds exactly the manifest, the parts, the report, SHA256SUMS and to-sign.txt: no zip, no PDF."""
    names = release_names(parts)
    expected = sorted(names + ["SHA256SUMS", "to-sign.txt"])
    found = sorted(os.listdir(out))
    if found != expected:
        fail("OUT holds %d files that are not exactly the %d of the pages release" % (len(found), len(expected)))
    for name in found:
        rr._plain(os.path.join(out, name), name)
    with open(os.path.join(out, "to-sign.txt"), "rb") as handle:
        if handle.read() != ("%s\n%s\n" % (names[0], names[-1])).encode("ascii"):
            fail("to-sign.txt does not name exactly the manifest and the report")
    with open(os.path.join(out, "SHA256SUMS"), "rb") as handle:
        sums = handle.read().decode("ascii", errors="replace")
    expected_sums = "".join("%s  %s\n" % (rr._sha256(os.path.join(out, n)), n) for n in sorted(names))
    if sums != expected_sums:
        fail("SHA256SUMS does not match the files it lists")


def _options(argv):
    found = {"--base-pack": timing_release.BASE_PACK, "--parts": str(PARTS)}
    for name in list(found):
        if name in argv:
            index = argv.index(name)
            if index + 1 >= len(argv):
                fail("%s needs a value" % name)
            found[name] = argv[index + 1]
            del argv[index : index + 2]
    return found["--base-pack"], int(found["--parts"])


def main(argv):
    rest = list(argv[1:])
    try:
        base_pack, parts = _options(rest)
        command, args = (rest[0], rest[1:]) if rest else ("", [])
        if command == "describe" and len(args) == 2:
            describe(args[0], args[1])
        elif command == "fetch" and len(args) in (3, 4):
            keys = catalogue_release.read_keys(args[1])
            timing_release.fetch_text_pack(args[0], keys, args[2], *args[3:], base_pack=base_pack)
        elif command == "collect" and len(args) == 2:
            collect(args[0], args[1], parts)
        elif command == "check-out" and len(args) == 1:
            check_out(args[0], parts)
        else:
            sys.exit(__doc__)
    except (rr.ReleaseError, apk_pack.ApkError, fetch_sources.SourceError, OSError, ValueError) as error:
        print("pages_release: %s" % error, file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
