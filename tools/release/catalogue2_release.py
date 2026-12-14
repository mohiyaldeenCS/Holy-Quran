"""The parts of catalogue-2.sh that are not shell: the catalogue of format 2 (W1c, D-221 (3)). It is
`catalogue` of format 1 plus the timing packs: `packs[].kind` may be `timing`, each recitation has
`timing_pack` (the id of a timing pack in `packs`, or null) and `word_timing`, which is true exactly
when `timing_pack` is not null. A timing pack is catalogued only if its manifest's `recitation_pack`
is the pack of the recitation it is listed for. `catalogue` of format 1 is built by catalogue.sh and
stays as it is.

The Zaydi tafsir packs of tafsirs.json (B0.7, D-225) are listed too: each Release's signature is checked
against the app's keys, and the packs go through `pack.py catalogue` with the recitation packs. A tafsir
pack's title is its book's title as the pack stores it, its source summary the name of the manifest's
`tafsir` source; neither is written here. They are listed only while tafsirs.json's `in_catalogue` is
true (then all of them, and a missing Release stops the build); while it is false no tafsir Release is
fetched. tafsirs.json's `first_use_tafsir` names the one pack with the role `first-use-tafsir`, or is
null (no role).

Standard library, plus `openssl`. Public download addresses only: no token.

    catalogue2_release.py fetch WORK KEYS [BASE]          the timing Releases, checked, under WORK/packs
    catalogue2_release.py fetch-tafsirs WORK KEYS [BASE]  the tafsir Releases, checked, under WORK/packs
    catalogue2_release.py describe WORK DATE              WORK/catalogue-description.json: the
                                                          recitation packs and the tafsir packs
    catalogue2_release.py build WORK DATE                 WORK/catalogue.json from WORK/catalogue-1.json
    catalogue2_release.py verify CATALOGUE PACKS          the format-2 rules, and each timing pack against PACKS

fetch-tafsirs and describe take --tafsirs FILE in place of the committed tafsirs.json (the script's own
test does; the real script never does).

WORK/catalogue-1.json is what `pack.py catalogue` makes from that description: format 1's rules, over the
recitation and tafsir packs (the Release `catalogue` itself is catalogue.sh's and lists recitations only).
The committed timings.json says which recitations have a timing pack. check-out and collect are
catalogue_release's.
"""

import hashlib
import json
import os
import shutil
import sqlite3
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import apk_pack  # noqa: E402
import catalogue_release as cr  # noqa: E402
import fetch_sources  # noqa: E402
import recitation_release as rr  # noqa: E402
import tafsir_release as tfr  # noqa: E402
import timing_release as tr  # noqa: E402

FORMAT = "holyquran-catalogue"
FORMAT_VERSION = 2
SOURCE_SUMMARY = "quran-align"
TIMING_MANIFEST_VERSION = 4
PACK_KEYS = ("id", "kind", "version", "title", "manifest", "signature", "files", "source", "changes", "role")
RECITATION_KEYS = (
    "id", "reciter", "riwaya", "style", "unit", "qualities", "pack", "timing_pack", "rights_complete", "word_timing",
)
TOP_KEYS = ("format", "format_version", "date", "packs", "recitations")
ROLE = "first-use-tafsir"


def fail(message):
    raise rr.ReleaseError(message)


def _json(path, what):
    try:
        with open(path, "rb") as handle:
            return json.loads(handle.read().decode("utf-8"))
    except (OSError, ValueError) as error:
        fail("%s cannot be read: %s" % (what, type(error).__name__))


def fetch(work, keys_path, base=apk_pack.DOWNLOAD_BASE, timings=tr.TIMINGS, recitations=rr.CATALOGUE):
    keys = cr.read_keys(keys_path)
    for entry in tr.read_timings(timings, recitations):
        fetch_one(entry, work, keys, base)


def fetch_one(entry, work, keys, base=apk_pack.DOWNLOAD_BASE):
    """One timing pack's Release: signatures against the app's keys, SHA256SUMS, and the manifest's own
    identity and file. Whether it belongs to its recitation is decided when the catalogue is built."""
    tag, pack_id = tr.tag_of(entry), tr.pack_id_of(entry)
    manifest_name, database_name, report_name = tr.release_names(pack_id, entry["version"])
    release = os.path.join(work, "releases", tag)
    os.makedirs(release)
    names = {
        manifest_name: cr.SMALL_LIMIT, manifest_name + ".sig": cr.SMALL_LIMIT, database_name: cr.DATABASE_LIMIT,
        report_name: cr.SMALL_LIMIT, report_name + ".sig": cr.SMALL_LIMIT,
        apk_pack.SUMS_FILE: cr.SMALL_LIMIT, cr.KEY_FILE: cr.SMALL_LIMIT,
    }
    for name, limit in names.items():
        cr._fetch(base, tag, name, os.path.join(release, name), limit)
    key = cr._release_key(os.path.join(release, cr.KEY_FILE), keys, tag)
    for name in (manifest_name, report_name):
        signature = os.path.join(release, name + ".sig")
        if os.path.getsize(signature) != 64:
            fail("%s: the signature of %s is not 64 bytes" % (tag, name))
        if not apk_pack.verify_signature(key, os.path.join(release, name), signature):
            fail("%s: %s does not verify against the app's key; nothing was catalogued" % (tag, name))
    sums = apk_pack._sums(os.path.join(release, apk_pack.SUMS_FILE))
    for name in (manifest_name, database_name, report_name):
        if sums.get(name) != apk_pack.sha256_file(os.path.join(release, name)):
            fail("%s: SHA256SUMS does not match %s" % (tag, name))
    manifest = _json(os.path.join(release, manifest_name), "%s: the manifest" % tag)
    _check_identity(manifest, entry, os.path.join(release, database_name), tag)
    pack = os.path.join(work, "packs", pack_id, str(entry["version"]))
    os.makedirs(pack)
    for source, name in ((manifest_name, "manifest.json"), (manifest_name + ".sig", "manifest.json.sig"),
                         (database_name, "timing.sqlite")):
        shutil.copyfile(os.path.join(release, source), os.path.join(pack, name))


def fetch_tafsirs(work, keys_path, base=apk_pack.DOWNLOAD_BASE, tafsirs=tfr.TAFSIRS):
    listed = tfr.read_tafsirs(tafsirs)
    if not listed["in_catalogue"]:
        print("catalogue2_release: tafsirs.json's in_catalogue is false; no tafsir pack is listed")
        return
    keys = cr.read_keys(keys_path)
    for entry in listed["tafsirs"]:
        fetch_tafsir(entry, work, keys, base)


def fetch_tafsir(entry, work, keys, base=apk_pack.DOWNLOAD_BASE):
    """One tafsir pack's Release: its key one the app holds, the manifest's signature, SHA256SUMS, and the
    manifest's identity and file. Laid out under WORK/packs/<id>/<version>/."""
    tag = tfr.tag_of(entry)
    manifest_name, database_name = tfr.release_names(entry["id"], entry["version"])
    release = os.path.join(work, "releases", tag)
    os.makedirs(release)
    names = {
        manifest_name: cr.SMALL_LIMIT, manifest_name + ".sig": cr.SMALL_LIMIT, database_name: apk_pack.DATABASE_LIMIT,
        apk_pack.SUMS_FILE: cr.SMALL_LIMIT, cr.KEY_FILE: cr.SMALL_LIMIT,
    }
    for name, limit in names.items():
        cr._fetch(base, tag, name, os.path.join(release, name), limit)
    key = cr._release_key(os.path.join(release, cr.KEY_FILE), keys, tag)
    signature = os.path.join(release, manifest_name + ".sig")
    if os.path.getsize(signature) != 64:
        fail("%s: the signature of %s is not 64 bytes" % (tag, manifest_name))
    if not apk_pack.verify_signature(key, os.path.join(release, manifest_name), signature):
        fail("%s: %s does not verify against the app's key; nothing was catalogued" % (tag, manifest_name))
    sums = apk_pack._sums(os.path.join(release, apk_pack.SUMS_FILE))
    for name in (manifest_name, database_name):
        if sums.get(name) != apk_pack.sha256_file(os.path.join(release, name)):
            fail("%s: SHA256SUMS does not match %s" % (tag, name))
    manifest = _json(os.path.join(release, manifest_name), "%s: the manifest" % tag)
    if not isinstance(manifest, dict):
        fail("%s: the manifest is not an object" % tag)
    tfr.check_identity(manifest, entry["id"], entry["version"], os.path.join(release, database_name), tag)
    pack = os.path.join(work, "packs", entry["id"], str(entry["version"]))
    os.makedirs(pack)
    for source, name in ((manifest_name, "manifest.json"), (manifest_name + ".sig", "manifest.json.sig"),
                         (database_name, tfr.DATABASE)):
        shutil.copyfile(os.path.join(release, source), os.path.join(pack, name))


def _book_title(database, where):
    """The title the pack stores for its book (the pack's verifier has read it before)."""
    try:
        with sqlite3.connect("file:%s?mode=ro" % database, uri=True) as db:
            rows = db.execute("SELECT title FROM book").fetchall()
    except sqlite3.Error as error:
        fail("%s: the book cannot be read (%s)" % (where, type(error).__name__))
    if len(rows) != 1 or not isinstance(rows[0][0], str) or not rows[0][0]:
        fail("%s: the pack does not store one book with a title" % where)
    return rows[0][0]


def _source_name(manifest, where):
    sources = manifest.get("sources") if isinstance(manifest, dict) else None
    if not isinstance(sources, list) or len(sources) != 1 or not isinstance(sources[0], dict) \
            or sources[0].get("role") != "tafsir" or not isinstance(sources[0].get("name"), str) \
            or not sources[0]["name"]:
        fail("%s: the manifest does not have one tafsir source with a name" % where)
    return sources[0]["name"]


def description(work, date, public_base=apk_pack.DOWNLOAD_BASE, tafsirs=tfr.TAFSIRS):
    """catalogue_release's description of the recitation packs, plus the tafsir packs laid out under
    WORK/packs, each with its book's title and its source's name as the packs give them."""
    document = cr.description(date, public_base)
    listed = tfr.read_tafsirs(tafsirs)
    for entry in listed["tafsirs"] if listed["in_catalogue"] else []:
        folder = os.path.join(work, "packs", entry["id"], str(entry["version"]))
        manifest = _json(os.path.join(folder, "manifest.json"), "%s: the manifest" % entry["id"])
        manifest_name, database_name = tfr.release_names(entry["id"], entry["version"])
        url = "%s/%s/" % (public_base, tfr.tag_of(entry))
        document["packs"].append({
            "dir": "packs/%s/%d" % (entry["id"], entry["version"]),
            "manifest_url": url + manifest_name,
            "signature_url": url + manifest_name + ".sig",
            "file_urls": {tfr.DATABASE: url + database_name},
            "title": _book_title(os.path.join(folder, tfr.DATABASE), entry["id"]),
            "source": _source_name(manifest, entry["id"]),
            "role": ROLE if entry["id"] == listed["first_use_tafsir"] else None,
        })
    return document


def write_description(work, date, tafsirs=tfr.TAFSIRS):
    with open(os.path.join(work, "catalogue-description.json"), "x", encoding="utf-8") as handle:
        json.dump(description(work, date, tafsirs=tafsirs), handle, ensure_ascii=False, indent=2)
        handle.write("\n")


def _check_identity(manifest, entry, database, tag):
    if not isinstance(manifest, dict):
        fail("%s: the manifest is not an object" % tag)
    identity = (manifest.get("id"), manifest.get("version"), manifest.get("kind"), manifest.get("format_version"))
    if identity != (tr.pack_id_of(entry), entry["version"], "timing", TIMING_MANIFEST_VERSION):
        fail("%s: the manifest is not the format 4 timing pack %s %d" % (tag, tr.pack_id_of(entry), entry["version"]))
    files = manifest.get("files")
    if not isinstance(files, list) or len(files) != 1 or not isinstance(files[0], dict) \
            or files[0].get("name") != "timing.sqlite":
        fail("%s: the manifest's files are not exactly timing.sqlite" % tag)
    if files[0].get("bytes") != os.path.getsize(database) or files[0].get("sha256") != apk_pack.sha256_file(database):
        fail("%s: timing.sqlite is not what the manifest records" % tag)


def bind(manifest, recitation, recitation_version, where):
    """A timing pack is listed for a recitation only if its manifest names that recitation's pack, and its
    version (D-221 (3)); anything else is refused."""
    binding = manifest.get("recitation_pack") if isinstance(manifest, dict) else None
    if not isinstance(binding, dict) or binding.get("id") != recitation["pack"]:
        fail("%s: the timing pack's recitation_pack is not %s" % (where, recitation["pack"]))
    if binding.get("version") != recitation_version:
        fail("%s: the timing pack is bound to another version of %s" % (where, recitation["pack"]))


def _pack_entry(entry, manifest_bytes, manifest, credit):
    changes = [c["summary"] for c in manifest["changelog"] if c["version"] == manifest["version"]]
    if len(changes) != 1:
        fail("%s: the changelog has %d entries for version %d" % (manifest["id"], len(changes), manifest["version"]))
    manifest_name, database_name, _ = tr.release_names(manifest["id"], manifest["version"])
    url = "%s/%s/" % (apk_pack.DOWNLOAD_BASE, tr.tag_of(entry))
    file = manifest["files"][0]
    return {
        "id": manifest["id"], "kind": "timing", "version": manifest["version"], "title": credit,
        "manifest": {"url": url + manifest_name, "bytes": len(manifest_bytes), "sha256": hashlib.sha256(manifest_bytes).hexdigest()},
        "signature": url + manifest_name + ".sig",
        "files": [{"name": file["name"], "url": url + database_name, "bytes": file["bytes"], "sha256": file["sha256"]}],
        "source": SOURCE_SUMMARY, "changes": changes[0], "role": None,
    }


def build(work, date, timings=tr.TIMINGS, recitations=rr.CATALOGUE):
    """Format 2 from format 1: the four recitation packs as `pack.py catalogue` listed them, plus the
    timing packs of timings.json, each bound to its recitation."""
    if not rr.DATE.match(date):
        fail("the date is not YYYY-MM-DD")
    base = _json(os.path.join(work, "catalogue-1.json"), "catalogue-1.json")
    if not isinstance(base, dict) or base.get("format_version") != 1:
        fail("catalogue-1.json is not the catalogue of format 1")
    packs = list(base["packs"])
    versions = {pack["id"]: pack["version"] for pack in packs}
    timing_of = {}
    for entry in tr.read_timings(timings, recitations):
        recitation = next((r for r in base["recitations"] if r["pack"] == entry["recitation_pack"]["id"]), None)
        if recitation is None:
            fail("%s: no recitation of the catalogue has the pack %s" % (entry["folder"], entry["recitation_pack"]["id"]))
        pack_id = tr.pack_id_of(entry)
        path = os.path.join(work, "packs", pack_id, str(entry["version"]), "manifest.json")
        try:
            with open(path, "rb") as handle:
                manifest_bytes = handle.read()
            manifest = json.loads(manifest_bytes.decode("utf-8"))
        except (OSError, ValueError):
            fail("%s: the manifest of the timing pack cannot be read" % pack_id)
        bind(manifest, recitation, versions[recitation["pack"]], pack_id)
        credit = rr.entry_of_folder(entry["folder"], recitations)["credit"]
        packs.append(_pack_entry(entry, manifest_bytes, manifest, credit))
        timing_of[recitation["id"]] = pack_id
    packs.sort(key=lambda pack: pack["id"])
    items = []
    for recitation in base["recitations"]:
        timing = timing_of.get(recitation["id"])
        item = {}
        for key in RECITATION_KEYS:
            if key == "timing_pack":
                item[key] = timing
            elif key == "word_timing":
                item[key] = timing is not None
            else:
                item[key] = recitation[key]
        items.append(item)
    items.sort(key=lambda item: item["id"])
    catalogue = {"format": FORMAT, "format_version": FORMAT_VERSION, "date": date, "packs": packs, "recitations": items}
    data = (json.dumps(catalogue, ensure_ascii=False, indent=2, allow_nan=False) + "\n").encode("utf-8")
    problems = verify(data, os.path.join(work, "packs"))
    if problems:
        fail("the catalogue fails verification: " + "; ".join(problems[:20]))
    with open(os.path.join(work, "catalogue.json"), "xb") as handle:
        handle.write(data)


def verify(data, packs=None):
    """The rules of format 2 that format 1 does not have, and the timing packs against PACKS
    (<id>/<version>/manifest.json). The rest of the catalogue is `pack.py verify-catalogue`'s on format 1."""
    problems = []
    try:
        catalogue = json.loads(data.decode("utf-8"))
        assert isinstance(catalogue, dict)
    except (ValueError, AssertionError):
        return ["the catalogue is not a JSON object"]
    if list(catalogue) != list(TOP_KEYS):
        problems.append("the catalogue's keys are not %s" % ", ".join(TOP_KEYS))
        return problems
    if catalogue["format"] != FORMAT or catalogue["format_version"] != FORMAT_VERSION:
        problems.append("the catalogue is not %s format 2" % FORMAT)
    by_id = {}
    for pack in catalogue["packs"]:
        if not isinstance(pack, dict) or list(pack) != list(PACK_KEYS):
            problems.append("a pack does not have exactly its keys")
            continue
        if pack["kind"] not in ("text", "tafsir", "recitation", "timing"):
            problems.append("%s: kind is not text, tafsir, recitation or timing" % pack["id"])
        if pack["role"] is not None and (pack["role"] != ROLE or pack["kind"] != "tafsir"):
            problems.append("%s: role is neither null nor %s on a tafsir pack" % (pack["id"], ROLE))
        by_id[pack["id"]] = pack
    if sum(1 for pack in by_id.values() if pack["role"] is not None) > 1:
        problems.append("more than one pack has a role")
    used = set()
    for item in catalogue["recitations"]:
        where = "recitation %s" % (item.get("id") if isinstance(item, dict) else "?")
        if not isinstance(item, dict) or list(item) != list(RECITATION_KEYS):
            problems.append("%s: not exactly its keys" % where)
            continue
        timing = item["timing_pack"]
        if type(item["word_timing"]) is not bool or item["word_timing"] != (timing is not None):
            problems.append("%s: word_timing is not true exactly when timing_pack is set" % where)
        if timing is None:
            continue
        pack = by_id.get(timing)
        if pack is None or pack["kind"] != "timing":
            problems.append("%s: timing_pack is not the id of a timing pack" % where)
            continue
        if timing in used:
            problems.append("%s: timing_pack is shared with another recitation" % where)
        used.add(timing)
        recitation_pack = by_id.get(item["pack"])
        if recitation_pack is None or recitation_pack["kind"] != "recitation":
            problems.append("%s: pack is not a recitation pack" % where)
            continue
        if packs is not None:
            problems += _disk_problems(pack, item, recitation_pack["version"], packs, where)
    for pack_id, pack in by_id.items():
        if pack["kind"] == "timing" and pack_id not in used:
            problems.append("timing pack %s belongs to no recitation" % pack_id)
    return problems


def _disk_problems(pack, item, recitation_version, packs, where):
    directory = os.path.join(packs, pack["id"], str(pack["version"]))
    try:
        with open(os.path.join(directory, "manifest.json"), "rb") as handle:
            manifest_bytes = handle.read()
        manifest = json.loads(manifest_bytes.decode("utf-8"))
    except (OSError, ValueError):
        return ["%s: the manifest of %s cannot be read" % (where, pack["id"])]
    problems = []
    if (pack["manifest"]["bytes"], pack["manifest"]["sha256"]) != (len(manifest_bytes), hashlib.sha256(manifest_bytes).hexdigest()):
        problems.append("%s: the listed manifest is not the one on disk" % where)
    try:
        bind(manifest, item, recitation_version, where)
    except rr.ReleaseError as error:
        problems.append(str(error))
    files = manifest.get("files") if isinstance(manifest, dict) else None
    listed = [(f["name"], f["bytes"], f["sha256"]) for f in pack["files"]]
    if not isinstance(files, list) or listed != [(f.get("name"), f.get("bytes"), f.get("sha256")) for f in files]:
        problems.append("%s: the listed files are not the manifest's" % where)
    return problems


def main(argv):
    args = list(argv[2:])
    command = argv[1] if len(argv) > 1 else ""
    tafsirs = tfr.TAFSIRS
    if "--tafsirs" in args and args.index("--tafsirs") + 1 < len(args):
        index = args.index("--tafsirs")
        tafsirs = args[index + 1]
        del args[index : index + 2]
    try:
        if command == "fetch" and len(args) in (2, 3):
            fetch(args[0], args[1], *args[2:])
        elif command == "fetch-tafsirs" and len(args) in (2, 3):
            fetch_tafsirs(args[0], args[1], *args[2:], tafsirs=tafsirs)
        elif command == "describe" and len(args) == 2:
            write_description(args[0], args[1], tafsirs)
        elif command == "build" and len(args) == 2:
            build(args[0], args[1])
        elif command == "verify" and len(args) == 2:
            with open(args[0], "rb") as handle:
                problems = verify(handle.read(), args[1])
            for problem in problems:
                print("problem: %s" % problem)
            return 1 if problems else 0
        else:
            sys.exit(__doc__)
    except (rr.ReleaseError, apk_pack.ApkError, fetch_sources.SourceError, OSError, ValueError) as error:
        print("catalogue2_release: %s" % error, file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
