"""The parts of text-pack.sh that are not shell: the build description, the
output allow-list and SHA256SUMS.

Standard library only; imports nothing from the repository, so the script can run
it with `python3 -I`. Nothing here reads, writes or prints Quran text: the build
description is made from the pins of sources.json and from constants below, and
the output check looks at file names and bytes only.

    text_pack.py describe PINS WORK MARKS --date YYYY-MM-DD [--tanzil-text-version V]
    text_pack.py collect WORK/packs OUT
    text_pack.py check-out OUT
"""

import hashlib
import json
import os
import re
import shutil
import sys

PACK_ID = "hafs-kfgqpc"
PACK_VERSION = 2
# D-198 Q2: the font is the one KFGQPC publishes with the text. It never goes to
# OUT: its licence forbids a loose copy (D-206 (2)).
KFGQPC_PAGE = "https://qurancomplex.gov.sa/techquran/dev"

# What the published files say about themselves. The build checks each against the
# file, so a wrong value here stops it; none is guessed from the file.
# Version 1 stays as published (D-216); its entry is copied, never rewritten.
FIRST_RELEASE_DATE = "2026-12-11"
FIRST_RELEASE_SUMMARY = "First release: KFGQPC Hafs 2.0 (update 13.0) as published, with its own font, built and checked automatically; no human proofreading before release (D-203 (5))"
SEARCH_FORMS_SUMMARY = "أُضيفت صيغ البحث بالرسم الإملائي من ملف المجمع نفسه"
KFGQPC_VERSION = "2.0 (update 13.0)"
TANZIL_TEXT_VERSION = "1.1"
TANZIL_METADATA_VERSION = "1.0"

SOURCES_DIR = "src"
MARKS_FILE = "marks.json"
BUILD_FILE = "build.json"

MANIFEST_NAME = "%s-%d-manifest.json" % (PACK_ID, PACK_VERSION)
DATABASE_NAME = "%s-%d-text.sqlite" % (PACK_ID, PACK_VERSION)
COMPARISON_NAME = "%s-%d-comparison.json" % (PACK_ID, PACK_VERSION)
SUMS_NAME = "SHA256SUMS"
TO_SIGN_NAME = "to-sign.txt"
SUMMED = (MANIFEST_NAME, DATABASE_NAME, COMPARISON_NAME)
SIGNED = (MANIFEST_NAME, COMPARISON_NAME)
OUTPUT_NAMES = frozenset(SUMMED + (SUMS_NAME, TO_SIGN_NAME))

CHUNK = 1024 * 1024
DATE = re.compile(r"^[0-9]{4}-[0-9]{2}-[0-9]{2}$")

_TANZIL_LICENCE = {
    "text": "CC BY 3.0 with Tanzil's own terms: verbatim only, credit Tanzil with a link to tanzil.net, keep the copyright notice",
    "permission_ref": "docs/content/RIGHTS_REGISTER.md: Tanzil Uthmani text 1.1 and metadata",
    "allows_export": True,
}
_KFGQPC_LICENCE = {
    "text": "Written permission of KFGQPC: embedding the text and its font, offline use, copying and sharing ayat",
    "permission_ref": "docs/content/RIGHTS_REGISTER.md: Hafs text, riwayat texts, fonts, page fonts; D-203 (6)",
    "allows_export": True,
}


class TextPackError(Exception):
    """A reason the release stops; its message names files and counts, never text."""


def sha256_file(path):
    digest = hashlib.sha256()
    with open(path, "rb") as handle:
        while chunk := handle.read(CHUNK):
            digest.update(chunk)
    return digest.hexdigest()


def _source(pins, source_id):
    found = [s for s in pins.get("sources", []) if s.get("id") == source_id]
    if len(found) != 1:
        raise TextPackError("sources.json has %d sources with id %s, not one" % (len(found), source_id))
    return found[0]


def _member(source, out):
    found = [m for m in source.get("members", []) if m.get("out") == out]
    if len(found) != 1:
        raise TextPackError("source %s has %d members written as %s, not one" % (source["id"], len(found), out))
    return found[0]


def _entry(source_id, relative, sha256, row, name, publisher, url, version, fetched_on, licence):
    return {
        "file": "%s/%s/%s" % (SOURCES_DIR, source_id, relative),
        "file_sha256": sha256,
        "registry_row": row,
        "name": name,
        "publisher": publisher,
        "url": url,
        "version": version,
        "fetched_on": fetched_on,
        "trust_grade": "A",
        "licence": dict(licence),
    }


def build_description(
    pins, fetched_on, tanzil_text_version=TANZIL_TEXT_VERSION, metadata_version=TANZIL_METADATA_VERSION
):
    """The build description of hafs-kfgqpc 2 from the pins of sources.json.

    Every hash is a pin's, so the build checks each fetched file against what the
    pins say; no hash is taken from a file."""
    if not DATE.match(fetched_on):
        raise TextPackError("the date %r is not YYYY-MM-DD" % fetched_on)
    kfgqpc = _source(pins, "kfgqpc-hafs")
    text = _source(pins, "tanzil-text")
    metadata = _source(pins, "tanzil-metadata")
    hafs = _member(kfgqpc, "data/hafsData_v2-0.json")
    return {
        "id": PACK_ID,
        "version": PACK_VERSION,
        "changelog": [
            {
                "version": 1,
                "date": FIRST_RELEASE_DATE,
                "summary": FIRST_RELEASE_SUMMARY,
            },
            {
                "version": PACK_VERSION,
                "date": fetched_on,
                "summary": SEARCH_FORMS_SUMMARY,
            },
        ],
        "riwaya": "hafs",
        "edition": "kfgqpc-madinah-1421",
        "sources": {
            "text": _entry(
                "kfgqpc-hafs", hafs["out"], hafs["sha256"], 2, "KFGQPC developer platform",
                "King Fahd Glorious Quran Printing Complex", KFGQPC_PAGE, KFGQPC_VERSION,
                fetched_on, _KFGQPC_LICENCE,
            ),
            "edition_map": _entry(
                "tanzil-metadata", metadata["file"], metadata["sha256"], 4, "Tanzil Quran metadata",
                "Tanzil Project", metadata["url"], metadata_version, fetched_on, _TANZIL_LICENCE,
            ),
            "witness": _entry(
                "tanzil-text", text["file"], text["sha256"], 1, "Tanzil Quran text (Uthmani)",
                "Tanzil Project", text["url"], tanzil_text_version, fetched_on, _TANZIL_LICENCE,
            ),
        },
        "mark_table": MARKS_FILE,
        "reviews": [],
    }


def write_description(pins_path, work, fetched_on, marks_source, **versions):
    """Writes WORK/build.json and WORK/marks.json (a copy of the committed mark table)."""
    try:
        with open(pins_path, "rb") as handle:
            pins = json.loads(handle.read().decode("utf-8"))
    except (OSError, ValueError) as error:
        raise TextPackError("sources.json cannot be read: %s" % type(error).__name__) from None
    description = build_description(pins, fetched_on, **versions)
    path = os.path.join(work, BUILD_FILE)
    with open(path, "xb") as handle:
        handle.write((json.dumps(description, indent=2, ensure_ascii=True) + "\n").encode("ascii"))
    shutil.copyfile(marks_source, os.path.join(work, MARKS_FILE))
    return path


def sums_text(directory, names=SUMMED):
    """The lines of SHA256SUMS: `<hex>  <name>`, in the order of `names`."""
    return "".join("%s  %s\n" % (sha256_file(os.path.join(directory, n)), n) for n in names)


def to_sign_text():
    return "".join(n + "\n" for n in SIGNED)


def _empty_folder(path, what):
    if os.path.islink(path) or not os.path.isdir(path):
        raise TextPackError("%s %s is not a folder" % (what, path))
    if os.listdir(path):
        raise TextPackError("%s %s is not empty" % (what, path))


def check_out(out):
    """Refuses an OUT that does not hold exactly the five files, as plain files."""
    if os.path.islink(out) or not os.path.isdir(out):
        raise TextPackError("OUT %s is not a folder" % out)
    names = set(os.listdir(out))
    for name in sorted(names):
        if name.lower().endswith((".ttf", ".zip")):
            raise TextPackError(
                "OUT holds %s: the KFGQPC font and zip are never published loose (D-206 (2))" % name
            )
    for name in sorted(names - OUTPUT_NAMES):
        raise TextPackError("OUT holds %s, which is not one of the five files" % name)
    for name in sorted(OUTPUT_NAMES - names):
        raise TextPackError("OUT lacks %s" % name)
    for name in sorted(names):
        path = os.path.join(out, name)
        if os.path.islink(path) or not os.path.isfile(path):
            raise TextPackError("%s in OUT is not a plain file" % name)
    with open(os.path.join(out, SUMS_NAME), "rb") as handle:
        if handle.read() != sums_text(out).encode("ascii"):
            raise TextPackError("SHA256SUMS does not match the files it lists")
    with open(os.path.join(out, TO_SIGN_NAME), "rb") as handle:
        if handle.read() != to_sign_text().encode("ascii"):
            raise TextPackError("to-sign.txt is not the manifest and the comparison report")


def collect(packs, out):
    """Copies the built pack's manifest, database and comparison report into OUT
    under their published names, writes SHA256SUMS and to-sign.txt, and checks OUT.

    font.ttf in the pack folder is left where it is."""
    _empty_folder(out, "OUT")
    pack = os.path.join(packs, PACK_ID, str(PACK_VERSION))
    sources = (
        (os.path.join(pack, "manifest.json"), MANIFEST_NAME),
        (os.path.join(pack, "text.sqlite"), DATABASE_NAME),
        (os.path.join(packs, PACK_ID, "%d.comparison.json" % PACK_VERSION), COMPARISON_NAME),
    )
    for source, _ in sources:
        if not os.path.isfile(source) or os.path.islink(source):
            raise TextPackError("the build did not make %s" % os.path.relpath(source, packs))
    for source, name in sources:
        shutil.copyfile(source, os.path.join(out, name))
    with open(os.path.join(out, SUMS_NAME), "xb") as handle:
        handle.write(sums_text(out).encode("ascii"))
    with open(os.path.join(out, TO_SIGN_NAME), "xb") as handle:
        handle.write(to_sign_text().encode("ascii"))
    check_out(out)


def _option(argv, name, default):
    if name in argv:
        index = argv.index(name)
        if index + 1 >= len(argv):
            raise TextPackError("%s needs a value; usage: describe PINS WORK MARKS --date YYYY-MM-DD" % name)
        value = argv[index + 1]
        del argv[index : index + 2]
        return value
    return default


def main(argv):
    argv = list(argv)
    try:
        if len(argv) >= 2 and argv[0] == "describe":
            date = _option(argv, "--date", None)
            versions = {}
            text_version = _option(argv, "--tanzil-text-version", None)
            if text_version is not None:
                versions["tanzil_text_version"] = text_version
            if date is None or len(argv) != 4:
                raise TextPackError("usage: describe PINS WORK MARKS --date YYYY-MM-DD")
            _, pins, work, marks = argv
            print(write_description(pins, work, date, marks, **versions))
        elif argv[:1] == ["collect"] and len(argv) == 3:
            collect(argv[1], argv[2])
        elif argv[:1] == ["check-out"] and len(argv) == 2:
            check_out(argv[1])
        else:
            raise TextPackError("usage: describe | collect | check-out, see the module's docstring")
    except TextPackError as error:
        print("text-pack: %s" % error, file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
