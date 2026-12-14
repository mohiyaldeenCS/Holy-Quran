"""The parts of timing.sh that are not shell (W1c, D-221, D-222): timings.json read strictly, the
pinned quran-align member checked once more, the two published packs the timing is bound to
fetched and checked, the description `pack.py timing` reads, and the files the timing release
may hold.

Standard library, plus `openssl` to check Ed25519 signatures. Public download addresses only: no
token. Nothing downloaded is executed, and nothing here reads or writes Quran text.

    timing_release.py lookup FOLDER                      prints: recitation id, its version, the timing version
    timing_release.py check-source FOLDER SRC            the member under SRC/quran-align is the pin's
    timing_release.py describe FOLDER WORK DATE          writes WORK/timing.json and WORK/dropped.json
    timing_release.py fetch FOLDER WORK KEYS SRC [BASE]  the text pack to WORK/text-pack/<id>/<version>/,
                                                         the recitation pack to WORK/packs/<id>/<version>/
    timing_release.py collect BUILT OUT PACK_ID VERSION
    timing_release.py check-out OUT PACK_ID VERSION

Each command takes --timings, --sources, --recitations and --base-pack FILE to replace the committed
tools/release files (the script's own test does; the real script never does).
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

HERE = os.path.dirname(os.path.abspath(__file__))
TIMINGS = os.path.join(HERE, "timings.json")
SOURCES = os.path.join(HERE, "sources.json")
BASE_PACK = os.path.join(HERE, "base_pack.json")
SOURCE_ID = "quran-align"
PUBLISHER = "cpfair (quran-align)"
TIMING_KEYS = frozenset(("folder", "member", "version", "recitation_pack", "dropped"))
KINDS = ("lone_mark", "past_the_ayah", "no_word_before", "ambiguous_segment", "word_overlap", "out_of_order")
ADDRESS = re.compile(r"^hafs:[1-9][0-9]*:[1-9][0-9]*$")


def fail(message):
    raise rr.ReleaseError(message)


def tag_of(entry):
    return "timing-%s-%d" % (entry["recitation_pack"]["id"], entry["version"])


def pack_id_of(entry):
    return entry["recitation_pack"]["id"] + "-timing"


def release_names(pack_id, version):
    prefix = "%s-%d-" % (pack_id, version)
    return prefix + "manifest.json", prefix + "timing.sqlite", prefix + "timing-report.json"


def read_timings(path=TIMINGS, recitations=rr.CATALOGUE):
    """The entries of timings.json, each checked against recitations.json: the folder is a
    recitation's, and so are the pack id and version."""
    try:
        with open(path, "rb") as handle:
            document = json.loads(handle.read().decode("utf-8"))
    except (OSError, ValueError) as error:
        fail("timings.json cannot be read: %s" % type(error).__name__)
    if not isinstance(document, dict) or set(document) != {"format", "timings"} or document["format"] != 1:
        fail("timings.json is not the description of format 1")
    entries = document["timings"]
    if not isinstance(entries, list) or not entries:
        fail("timings.json lists no recitation")
    known = {entry["folder"]: entry for entry in rr.read_catalogue(recitations)}
    seen = {"folder": set(), "id": set()}
    for entry in entries:
        _check_entry(entry, known)
        for key, value in (("folder", entry["folder"]), ("id", entry["recitation_pack"]["id"])):
            if value in seen[key]:
                fail("timings.json repeats %s %s" % (key, value))
            seen[key].add(value)
    return entries


def _check_entry(entry, known):
    if not isinstance(entry, dict) or set(entry) != TIMING_KEYS:
        fail("a timing of timings.json does not have exactly its keys")
    folder = entry["folder"]
    if not isinstance(folder, str) or folder not in known:
        fail("timings.json names a folder that recitations.json does not")
    if entry["member"] != folder + ".json":
        fail("%s: member is not <folder>.json" % folder)
    if type(entry["version"]) is not int or entry["version"] < 1:
        fail("%s: version must be a positive integer" % folder)
    binding = entry["recitation_pack"]
    if not isinstance(binding, dict) or set(binding) != {"id", "version"}:
        fail("%s: recitation_pack is not {id, version}" % folder)
    if (binding["id"], binding["version"]) != (known[folder]["pack"], known[folder]["version"]):
        fail("%s: recitation_pack is not the pack and version of recitations.json" % folder)
    _check_dropped(folder, entry["dropped"])


def _check_dropped(folder, dropped):
    if not isinstance(dropped, list):
        fail("%s: dropped is not a list" % folder)
    found = set()
    for item in dropped:
        if not isinstance(item, dict) or set(item) != {"address", "kind"}:
            fail("%s: a dropped ayah is not {address, kind}" % folder)
        key = (item["address"], item["kind"])
        if not isinstance(key[0], str) or not ADDRESS.match(key[0]) or key[1] not in KINDS:
            fail("%s: a dropped ayah has a bad address or kind" % folder)
        if key in found:
            fail("%s: a dropped ayah is listed twice" % folder)
        found.add(key)


def entry_of_folder(folder, path=TIMINGS, recitations=rr.CATALOGUE):
    for entry in read_timings(path, recitations):
        if entry["folder"] == folder:
            return entry
    fail("%s is not a recitation of timings.json; no timing is built for it" % folder)


def _pinned_member(entry, sources):
    """The zip source and the member pin that timings.json's member must be."""
    try:
        with open(sources, "rb") as handle:
            document = json.loads(handle.read().decode("utf-8"))
        source = next(s for s in document["sources"] if s["id"] == SOURCE_ID)
        member = next(m for m in source["members"] if m["path"] == entry["member"])
        return source, member
    except (OSError, ValueError, KeyError, StopIteration, TypeError):
        fail("%s is not a pinned member of %s in sources.json" % (entry["member"], SOURCE_ID))


def check_source(entry, src, sources=SOURCES):
    """The extracted member is the pin's, by size and SHA-256, whatever fetched it."""
    _, member = _pinned_member(entry, sources)
    path = os.path.join(src, SOURCE_ID, member["out"])
    rr._plain(path, member["out"])
    if os.path.getsize(path) != member["size"]:
        fail("%s: the size is not the pin's" % member["out"])
    if apk_pack.sha256_file(path) != member["sha256"]:
        fail("%s: the SHA-256 is not the pin's" % member["out"])


def describe(entry, work, date, sources=SOURCES, recitations=rr.CATALOGUE):
    """The input of `pack.py timing` and the dropped list, which is timings.json's and nothing else."""
    if not rr.DATE.match(date):
        fail("the date is not YYYY-MM-DD")
    source, _ = _pinned_member(entry, sources)
    recitation = rr.entry_of_folder(entry["folder"], recitations)
    config = {
        "version": entry["version"],
        "changelog": [{
            "version": entry["version"],
            "date": date,
            "summary": "First version: word timing of the recitation, from quran-align release 2016-11-24",
        }],
        "source": {"publisher": PUBLISHER, "url": source["url"], "fetched_on": date},
        "rights_complete": recitation["rights_complete"],
        "reviews": [],
    }
    for name, document in (("timing.json", config), ("dropped.json", {entry["folder"]: entry["dropped"]})):
        with open(os.path.join(work, name), "x", encoding="utf-8") as handle:
            json.dump(document, handle, ensure_ascii=False, indent=2)
            handle.write("\n")


def fetch(entry, work, keys_path, src, base=apk_pack.DOWNLOAD_BASE, base_pack=BASE_PACK, recitations=rr.CATALOGUE):
    """The two packs the timing is bound to, from their Releases. Each Release's public key must be
    one the app holds; the text pack's font is the one in the verified KFGQPC source."""
    keys = catalogue_release.read_keys(keys_path)
    fetch_text_pack(work, keys, src, base, base_pack)
    catalogue_release.fetch_one(rr.entry_of_folder(entry["folder"], recitations), work, keys, base)


def fetch_text_pack(work, keys, src, base=apk_pack.DOWNLOAD_BASE, base_pack=BASE_PACK):
    """The base text pack of base_pack.json from its Release (apk_pack's checks), its key one the app
    holds and its font the verified KFGQPC source's, assembled under WORK/text-pack/<id>/<version>/."""
    pin = apk_pack.read_pin(base_pack)
    release = os.path.join(work, "text-release")
    os.makedirs(release)
    apk_pack.download_release(pin, release, base)
    apk_pack.verify_release(pin, release)
    catalogue_release._release_key(os.path.join(release, apk_pack.KEY_FILE), keys, pin["tag"])
    pack = os.path.join(work, "text-pack", pin["id"], str(pin["version"]))
    os.makedirs(os.path.dirname(pack))
    apk_pack.assemble(pin, release, src, pack)
    return pack


def collect(built, out, pack_id, version):
    """The pack's manifest and index and the report beside it, under their release names, with
    SHA256SUMS and to-sign.txt (the manifest and the report)."""
    folder = os.path.join(built, pack_id, str(version))
    if sorted(os.listdir(folder)) != ["manifest.json", "timing.sqlite"]:
        fail("the built pack holds %s, not exactly manifest.json and timing.sqlite" % sorted(os.listdir(folder)))
    manifest, database, report = release_names(pack_id, version)
    for source, name in (
        (os.path.join(folder, "manifest.json"), manifest),
        (os.path.join(folder, "timing.sqlite"), database),
        (os.path.join(built, pack_id, "%d.timing-report.json" % version), report),
    ):
        rr._plain(source, name)
        shutil.copyfile(source, os.path.join(out, name))
    with open(os.path.join(out, "SHA256SUMS"), "x", encoding="ascii", newline="\n") as handle:
        for name in sorted((manifest, database, report)):
            handle.write("%s  %s\n" % (rr._sha256(os.path.join(out, name)), name))
    with open(os.path.join(out, "to-sign.txt"), "x", encoding="ascii", newline="\n") as handle:
        handle.write("%s\n%s\n" % (manifest, report))


def check_out(out, pack_id, version):
    manifest, database, report = release_names(pack_id, version)
    expected = sorted((manifest, database, report, "SHA256SUMS", "to-sign.txt"))
    found = sorted(os.listdir(out))
    if found != expected:
        fail("OUT holds %s, not exactly %s" % (found, expected))
    for name in found:
        rr._plain(os.path.join(out, name), name)
    with open(os.path.join(out, "to-sign.txt"), "rb") as handle:
        if handle.read() != ("%s\n%s\n" % (manifest, report)).encode("ascii"):
            fail("to-sign.txt does not name exactly the manifest and the report")
    with open(os.path.join(out, "SHA256SUMS"), "rb") as handle:
        sums = handle.read().decode("ascii", errors="replace")
    for name in (manifest, database, report):
        if "%s  %s\n" % (rr._sha256(os.path.join(out, name)), name) not in sums:
            fail("SHA256SUMS does not match %s" % name)


def _options(argv):
    """Removes --timings, --sources, --recitations and --base-pack FILE from the arguments, wherever they are."""
    found = {"--timings": TIMINGS, "--sources": SOURCES, "--recitations": rr.CATALOGUE, "--base-pack": BASE_PACK}
    for name in list(found):
        if name in argv:
            index = argv.index(name)
            if index + 1 >= len(argv):
                fail("%s needs a file" % name)
            found[name] = argv[index + 1]
            del argv[index : index + 2]
    return found["--timings"], found["--sources"], found["--recitations"], found["--base-pack"]


def main(argv):
    rest = list(argv[1:])
    try:
        timings, sources, recitations, base_pack = _options(rest)
        command, args = (rest[0], rest[1:]) if rest else ("", [])

        def entry():
            return entry_of_folder(args[0], timings, recitations)

        if command == "lookup" and len(args) == 1:
            found = entry()
            print(found["recitation_pack"]["id"], found["recitation_pack"]["version"], found["version"])
        elif command == "check-source" and len(args) == 2:
            check_source(entry(), args[1], sources)
        elif command == "describe" and len(args) == 3:
            describe(entry(), args[1], args[2], sources, recitations)
        elif command == "fetch" and len(args) in (4, 5):
            fetch(entry(), args[1], args[2], args[3], *args[4:], base_pack=base_pack, recitations=recitations)
        elif command == "collect" and len(args) == 4:
            collect(args[0], args[1], args[2], int(args[3]))
        elif command == "check-out" and len(args) == 3:
            check_out(args[0], args[1], int(args[2]))
        else:
            sys.exit(__doc__)
    except (rr.ReleaseError, apk_pack.ApkError, fetch_sources.SourceError, OSError, ValueError) as error:
        print("timing_release: %s" % error, file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
