"""The parts of tafsir.sh that are not shell (B0.7, D-225, D-226): tafsirs.json read strictly, one
book's two files fetched from the public Release that holds the unsigned packs and checked against
their pins, the base text pack fetched for the integrity suite, and the files a tafsir release may hold.

Standard library, plus `openssl` to check Ed25519 signatures. Public download addresses only: no
token. Nothing downloaded is executed, and nothing here reads or writes a passage or Quran text.

    tafsir_release.py lookup BOOK                   prints: pack id, version
    tafsir_release.py kfgqpc-sources DEST           writes DEST: sources.json with only the KFGQPC pin
    tafsir_release.py fetch BOOK WORK [BASE]        the pack to WORK/packs/<id>/<version>/
    tafsir_release.py fetch-text WORK KEYS SRC [BASE]
                                                    the base text pack to WORK/text-pack/<id>/<version>/
    tafsir_release.py collect PACKS OUT PACK_ID VERSION
    tafsir_release.py check-out OUT PACK_ID VERSION

Each command takes --tafsirs, --sources and --base-pack FILE to replace the committed tools/release
files (the script's own test does; the real script never does).
"""

import json
import os
import re
import shutil
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import apk_pack  # noqa: E402
import catalogue_release  # noqa: E402
import fetch_sources  # noqa: E402
import recitation_release as rr  # noqa: E402
import timing_release as tr  # noqa: E402

HERE = os.path.dirname(os.path.abspath(__file__))
TAFSIRS = os.path.join(HERE, "tafsirs.json")
SOURCES = os.path.join(HERE, "sources.json")
KFGQPC_SOURCE = "kfgqpc-hafs"
TOP_KEYS = frozenset(("format", "source_release", "in_catalogue", "first_use_tafsir", "tafsirs"))
ENTRY_KEYS = frozenset(("book", "id", "version", "manifest", "database"))
PIN_KEYS = frozenset(("name", "bytes", "sha256"))
HEX64 = re.compile(r"^[0-9a-f]{64}$")
NAME = re.compile(r"^(?!\.+$)[A-Za-z0-9._-]+$")
DATABASE = "tafsir.sqlite"
MANIFEST_FORMAT = 2


def fail(message):
    raise rr.ReleaseError(message)


def tag_of(entry):
    return "%s-%d" % (entry["id"], entry["version"])


def release_names(pack_id, version):
    prefix = "%s-%d-" % (pack_id, version)
    return prefix + "manifest.json", prefix + DATABASE


def read_tafsirs(path=TAFSIRS):
    """The whole of tafsirs.json, checked. A pin is either filled in completely or all null (not yet
    copied from the Release); only `pinned` refuses the latter."""
    try:
        with open(path, "rb") as handle:
            document = json.loads(handle.read().decode("utf-8"))
    except (OSError, ValueError) as error:
        fail("tafsirs.json cannot be read: %s" % type(error).__name__)
    if not isinstance(document, dict) or set(document) != TOP_KEYS or document["format"] != 1:
        fail("tafsirs.json is not the description of format 1")
    if not isinstance(document["source_release"], str) or not apk_pack.TAG.match(document["source_release"]):
        fail("tafsirs.json: source_release is not a tag")
    entries = document["tafsirs"]
    if not isinstance(entries, list) or not entries:
        fail("tafsirs.json lists no book")
    seen = set()
    for entry in entries:
        _check_entry(entry)
        if entry["book"] in seen:
            fail("tafsirs.json repeats book %d" % entry["book"])
        seen.add(entry["book"])
    if type(document["in_catalogue"]) is not bool:
        fail("tafsirs.json: in_catalogue is not true or false")
    first = document["first_use_tafsir"]
    if first is not None and first not in [entry["id"] for entry in entries]:
        fail("tafsirs.json: first_use_tafsir is neither null nor the id of a listed book")
    if first is not None and not document["in_catalogue"]:
        fail("tafsirs.json: first_use_tafsir is set while in_catalogue is false")
    return document


def _check_entry(entry):
    if not isinstance(entry, dict) or set(entry) != ENTRY_KEYS:
        fail("a book of tafsirs.json does not have exactly its keys")
    book = entry["book"]
    if type(book) is not int or book < 1:
        fail("tafsirs.json: book must be a positive integer")
    if entry["id"] != "tafsir-ziydia-%d" % book:
        fail("book %d: id is not tafsir-ziydia-%d" % (book, book))
    if type(entry["version"]) is not int or entry["version"] < 1:
        fail("book %d: version must be a positive integer" % book)
    for key in ("manifest", "database"):
        pin = entry[key]
        if not isinstance(pin, dict) or set(pin) != PIN_KEYS:
            fail("book %d: %s is not {name, bytes, sha256}" % (book, key))
        if all(pin[k] is None for k in PIN_KEYS):
            continue
        if not isinstance(pin["name"], str) or not NAME.match(pin["name"]):
            fail("book %d: %s.name is not a bare file name" % (book, key))
        if type(pin["bytes"]) is not int or pin["bytes"] < 1:
            fail("book %d: %s.bytes is not a positive integer" % (book, key))
        if not isinstance(pin["sha256"], str) or not HEX64.match(pin["sha256"]):
            fail("book %d: %s.sha256 is not 64 lower-case hex digits" % (book, key))
    if entry["manifest"]["name"] is not None and entry["manifest"]["name"] == entry["database"]["name"]:
        fail("book %d: the manifest and the database have one name" % book)


def entry_of_book(book, path=TAFSIRS):
    for entry in read_tafsirs(path)["tafsirs"]:
        if str(entry["book"]) == book:
            return entry
    fail("%s is not a book of tafsirs.json; no tafsir is built for it" % book)


def pinned(entry):
    """The entry, refused unless both of its files are pinned."""
    for key in ("manifest", "database"):
        if entry[key]["name"] is None:
            fail("book %d: the %s pin is not filled in; copy its name, size and SHA-256 from the Release "
                 "(tools/release/README.md)" % (entry["book"], key))
    return entry


def kfgqpc_sources(dest, sources=SOURCES):
    """sources.json with only the KFGQPC pin: the text pack needs its font and nothing else, so a change
    at Tanzil or quran-align cannot stop the build."""
    try:
        with open(sources, "rb") as handle:
            document = json.loads(handle.read().decode("utf-8"))
        document["sources"] = [s for s in document["sources"] if s["id"] == KFGQPC_SOURCE]
    except (OSError, ValueError, KeyError, TypeError):
        fail("sources.json cannot be read")
    if len(document["sources"]) != 1:
        fail("sources.json does not pin %s once" % KFGQPC_SOURCE)
    with open(dest, "x", encoding="utf-8") as handle:
        json.dump(document, handle, ensure_ascii=False, indent=2)
        handle.write("\n")


def fetch(entry, work, base=apk_pack.DOWNLOAD_BASE, path=TAFSIRS):
    """The book's two files from the source Release, each refused unless its size and SHA-256 are the
    pin's, laid out as the pack folder WORK/packs/<id>/<version>/. Nothing is repaired."""
    entry = pinned(entry)
    tag = read_tafsirs(path)["source_release"]
    release = os.path.join(work, "source")
    os.makedirs(release)
    for key in ("manifest", "database"):
        pin = entry[key]
        target = os.path.join(release, pin["name"])
        catalogue_release._fetch(base, tag, pin["name"], target, pin["bytes"])
        rr._plain(target, pin["name"])
        if os.path.getsize(target) != pin["bytes"]:
            fail("%s: the size is %d, the pin says %d" % (pin["name"], os.path.getsize(target), pin["bytes"]))
        if apk_pack.sha256_file(target) != pin["sha256"]:
            fail("%s: the SHA-256 is not the pin's" % pin["name"])
    manifest_path = os.path.join(release, entry["manifest"]["name"])
    database_path = os.path.join(release, entry["database"]["name"])
    check_identity(apk_pack._json(manifest_path, "the manifest"), entry["id"], entry["version"], database_path, tag)
    pack = os.path.join(work, "packs", entry["id"], str(entry["version"]))
    os.makedirs(pack)
    shutil.copyfile(manifest_path, os.path.join(pack, "manifest.json"))
    shutil.copyfile(database_path, os.path.join(pack, DATABASE))


def check_identity(manifest, pack_id, version, database, where):
    """The manifest is the format 2 tafsir pack of that id and version, and records exactly this database."""
    identity = (manifest.get("id"), manifest.get("version"), manifest.get("kind"), manifest.get("format_version"))
    if identity != (pack_id, version, "tafsir", MANIFEST_FORMAT):
        fail("%s: the manifest is not the format 2 tafsir pack %s %d" % (where, pack_id, version))
    files = manifest.get("files")
    if not isinstance(files, list) or len(files) != 1 or not isinstance(files[0], dict) \
            or files[0].get("name") != DATABASE:
        fail("%s: the manifest's files are not exactly %s" % (where, DATABASE))
    if files[0].get("bytes") != os.path.getsize(database) or files[0].get("sha256") != apk_pack.sha256_file(database):
        fail("%s: %s is not what the manifest records" % (where, DATABASE))


def collect(packs, out, pack_id, version):
    """The pack's manifest and database under their release names, with SHA256SUMS and to-sign.txt
    (the manifest: the publish job writes its .sig)."""
    folder = os.path.join(packs, pack_id, str(version))
    if sorted(os.listdir(folder)) != sorted(("manifest.json", DATABASE)):
        fail("the pack holds %s, not exactly manifest.json and %s" % (sorted(os.listdir(folder)), DATABASE))
    manifest, database = release_names(pack_id, version)
    for source, name in (("manifest.json", manifest), (DATABASE, database)):
        rr._plain(os.path.join(folder, source), name)
        shutil.copyfile(os.path.join(folder, source), os.path.join(out, name))
    with open(os.path.join(out, "SHA256SUMS"), "x", encoding="ascii", newline="\n") as handle:
        for name in sorted((manifest, database)):
            handle.write("%s  %s\n" % (rr._sha256(os.path.join(out, name)), name))
    with open(os.path.join(out, "to-sign.txt"), "x", encoding="ascii", newline="\n") as handle:
        handle.write("%s\n" % manifest)


def check_out(out, pack_id, version):
    manifest, database = release_names(pack_id, version)
    expected = sorted((manifest, database, "SHA256SUMS", "to-sign.txt"))
    found = sorted(os.listdir(out))
    if found != expected:
        fail("OUT holds %s, not exactly %s" % (found, expected))
    for name in found:
        rr._plain(os.path.join(out, name), name)
    with open(os.path.join(out, "to-sign.txt"), "rb") as handle:
        if handle.read() != ("%s\n" % manifest).encode("ascii"):
            fail("to-sign.txt does not name exactly the manifest")
    with open(os.path.join(out, "SHA256SUMS"), "rb") as handle:
        sums = handle.read().decode("ascii", errors="replace")
    for name in (manifest, database):
        if "%s  %s\n" % (rr._sha256(os.path.join(out, name)), name) not in sums:
            fail("SHA256SUMS does not match %s" % name)


def _options(argv):
    """Removes --tafsirs, --sources and --base-pack FILE from the arguments, wherever they are."""
    found = {"--tafsirs": TAFSIRS, "--sources": SOURCES, "--base-pack": tr.BASE_PACK}
    for name in list(found):
        if name in argv:
            index = argv.index(name)
            if index + 1 >= len(argv):
                fail("%s needs a file" % name)
            found[name] = argv[index + 1]
            del argv[index : index + 2]
    return found["--tafsirs"], found["--sources"], found["--base-pack"]


def main(argv):
    rest = list(argv[1:])
    try:
        tafsirs, sources, base_pack = _options(rest)
        command, args = (rest[0], rest[1:]) if rest else ("", [])
        if command == "lookup" and len(args) == 1:
            found = pinned(entry_of_book(args[0], tafsirs))
            print(found["id"], found["version"])
        elif command == "kfgqpc-sources" and len(args) == 1:
            kfgqpc_sources(args[0], sources)
        elif command == "fetch" and len(args) in (2, 3):
            fetch(entry_of_book(args[0], tafsirs), args[1], *args[2:], path=tafsirs)
        elif command == "fetch-text" and len(args) in (3, 4):
            keys = catalogue_release.read_keys(args[1])
            tr.fetch_text_pack(args[0], keys, args[2], *args[3:], base_pack=base_pack)
        elif command == "collect" and len(args) == 4:
            collect(args[0], args[1], args[2], int(args[3]))
        elif command == "check-out" and len(args) == 3:
            check_out(args[0], args[1], int(args[2]))
        else:
            sys.exit(__doc__)
    except (rr.ReleaseError, apk_pack.ApkError, fetch_sources.SourceError, OSError, ValueError) as error:
        print("tafsir_release: %s" % error, file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
