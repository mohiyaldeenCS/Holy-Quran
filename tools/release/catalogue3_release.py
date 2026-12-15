"""The parts of catalogue-3.sh that are not shell: the catalogue of format 3 (B0.3, D-264, D-269). It is
the published catalogue of format 2 (Release `catalogue-2`, whose signature is checked), every entry of it
carried over as it stands, plus the one pack of kind `pages`, `pages-kfgqpc-1441`, built from its Release.

The pages entry is read from the signed manifest, except `title` and `source`: `id`, `version` and `kind` are
the manifest's; `files` are its thirty `parts` (name, size and SHA-256), in its order, at the Release's asset
addresses; `manifest` is the size and SHA-256 of the manifest's exact bytes; `signature` is the address of its
signature; `changes` is the changelog entry of its version. `title` and `source` are D-272's two strings
(PAGES_TITLE, PAGES_SOURCE), since a pages manifest has no title and its source name is English; they are
written only once the manifest says what D-272 names (riwaya, edition, publisher and version of its one `pages`
source), and any difference stops the build. `role` is null.

Standard library, plus `openssl`. Public download addresses only: no token. Nothing downloaded is executed,
and nothing here reads or writes Quran text or a drawing.

    catalogue3_release.py fetch WORK KEYS [BASE]    catalogue-2 and the pages Release, checked, under WORK
    catalogue3_release.py build WORK DATE           WORK/catalogue.json from WORK/catalogue-2.json
    catalogue3_release.py verify CATALOGUE WORK     the format-3 rules, and the pages entry against WORK

WORK/catalogue-2.json is the signed catalogue-2 as published; WORK/pages/manifest.json the signed manifest of
the pages Release. check-out and collect are catalogue_release's.
"""

import hashlib
import json
import os
import re
import shutil
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import apk_pack  # noqa: E402
import catalogue2_release as c2  # noqa: E402
import catalogue_release as cr  # noqa: E402
import fetch_sources  # noqa: E402
import pages_release as pr  # noqa: E402
import recitation_release as rr  # noqa: E402

FORMAT = c2.FORMAT
FORMAT_VERSION = 3
SOURCE_CATALOGUE_TAG = "catalogue-2"
CATALOGUE_LIMIT = 4 * 1024 * 1024
PAGES_MANIFEST_VERSION = 5
PAGES = 604
# D-272: the pages entry's Arabic title and source, written only after the manifest's identity is checked.
PAGES_TITLE = "صفحات المصحف برواية حفص، طبعة ١٤٤١هـ"
PAGES_SOURCE = "مجمع الملك فهد"
D272_FACTS = (
    ("riwaya", "hafs"), ("edition.id", "kfgqpc-madinah-1441"),
    ("pages source publisher", "King Fahd Glorious Quran Printing Complex"), ("pages source version", "1441H"),
)
HEX = re.compile(r"^[0-9a-f]{64}$")
PART_KEYS = ("file", "first_page", "last_page", "bytes", "sha256")
FILE_KEYS = ("name", "url", "bytes", "sha256")


def fail(message):
    raise rr.ReleaseError(message)


def _json(path, what):
    return c2._json(path, what)


def _is_int(value):
    return type(value) is int


def fetch(work, keys_path, base=apk_pack.DOWNLOAD_BASE, parts=pr.PARTS):
    keys = cr.read_keys(keys_path)
    fetch_catalogue(work, keys, base)
    fetch_pages(work, keys, base, parts)


def fetch_catalogue(work, keys, base=apk_pack.DOWNLOAD_BASE):
    """WORK/catalogue-2.json, as published and checked: its signature must verify under the Release's key,
    and that key must be one the app holds."""
    release = os.path.join(work, "releases", SOURCE_CATALOGUE_TAG)
    os.makedirs(release)
    names = {
        "catalogue.json": CATALOGUE_LIMIT, "catalogue.json.sig": cr.SMALL_LIMIT, cr.KEY_FILE: cr.SMALL_LIMIT,
    }
    for name, limit in names.items():
        cr._fetch(base, SOURCE_CATALOGUE_TAG, name, os.path.join(release, name), limit)
    key = cr._release_key(os.path.join(release, cr.KEY_FILE), keys, SOURCE_CATALOGUE_TAG)
    signature = os.path.join(release, "catalogue.json.sig")
    if os.path.getsize(signature) != 64:
        fail("%s: catalogue.json.sig is not 64 bytes" % SOURCE_CATALOGUE_TAG)
    if not apk_pack.verify_signature(key, os.path.join(release, "catalogue.json"), signature):
        fail("%s: catalogue.json does not verify against the app's key; nothing was catalogued" % SOURCE_CATALOGUE_TAG)
    shutil.copyfile(os.path.join(release, "catalogue.json"), os.path.join(work, "catalogue-2.json"))


def fetch_pages(work, keys, base=apk_pack.DOWNLOAD_BASE, parts=pr.PARTS):
    """The pages Release: both signatures against the app's keys, SHA256SUMS, and the manifest's identity and
    parts, each part's size and hash as downloaded. Laid out under WORK/pages/: the manifest, its signature and
    the parts under their pack names (the parts are checked here and not copied to OUT)."""
    tag = pr.TAG
    names = pr.release_names(parts)
    manifest_name, report_name = names[0], names[-1]
    release = os.path.join(work, "releases", tag)
    os.makedirs(release)
    limits = {name: cr.DATABASE_LIMIT for name in names[1:-1]}
    limits.update({
        manifest_name: cr.SMALL_LIMIT, manifest_name + ".sig": cr.SMALL_LIMIT,
        report_name: cr.SMALL_LIMIT, report_name + ".sig": cr.SMALL_LIMIT,
        apk_pack.SUMS_FILE: cr.SMALL_LIMIT, cr.KEY_FILE: cr.SMALL_LIMIT,
    })
    for name, limit in limits.items():
        cr._fetch(base, tag, name, os.path.join(release, name), limit)
    key = cr._release_key(os.path.join(release, cr.KEY_FILE), keys, tag)
    for name in (manifest_name, report_name):
        signature = os.path.join(release, name + ".sig")
        if os.path.getsize(signature) != 64:
            fail("%s: the signature of %s is not 64 bytes" % (tag, name))
        if not apk_pack.verify_signature(key, os.path.join(release, name), signature):
            fail("%s: %s does not verify against the app's key; nothing was catalogued" % (tag, name))
    sums = apk_pack._sums(os.path.join(release, apk_pack.SUMS_FILE))
    for name in names:
        if sums.get(name) != apk_pack.sha256_file(os.path.join(release, name)):
            fail("%s: SHA256SUMS does not match %s" % (tag, name))
    manifest = _json(os.path.join(release, manifest_name), "%s: the manifest" % tag)
    check_manifest(manifest, tag, parts)
    for part in manifest["parts"]:
        path = os.path.join(release, "%s-%s" % (tag, part["file"]))
        if part["bytes"] != os.path.getsize(path) or part["sha256"] != apk_pack.sha256_file(path):
            fail("%s: %s is not what the manifest records" % (tag, part["file"]))
    pack = os.path.join(work, "pages")
    os.makedirs(pack)
    shutil.copyfile(os.path.join(release, manifest_name), os.path.join(pack, "manifest.json"))
    shutil.copyfile(os.path.join(release, manifest_name + ".sig"), os.path.join(pack, "manifest.json.sig"))


def check_manifest(manifest, where, parts=pr.PARTS):
    """The pages manifest as the catalogue needs it (docs/CONTENT_PACKS.md, "Format version 5"): identity, a
    `parts` list of exactly the thirty files in order that covers pages 1 to 604, one pages source, the facts
    D-272 names (`_check_d272`), one changelog entry of its version. The pack's full verification was pages-pack.sh's."""
    if not isinstance(manifest, dict):
        fail("%s: the manifest is not an object" % where)
    identity = (manifest.get("id"), manifest.get("version"), manifest.get("kind"), manifest.get("format_version"))
    if identity != (pr.PACK_ID, pr.VERSION, "pages", PAGES_MANIFEST_VERSION) or manifest.get("format") != "holyquran-pack":
        fail("%s: the manifest is not the format 5 pages pack %s %d" % (where, pr.PACK_ID, pr.VERSION))
    if "files" in manifest:
        fail("%s: a pages manifest lists its data in parts, not files" % where)
    listed = manifest.get("parts")
    if not isinstance(listed, list) or len(listed) != parts:
        fail("%s: the manifest does not list exactly %d parts" % (where, parts))
    next_page = 1
    for name, part in zip(pr.part_names(parts), listed):
        if not isinstance(part, dict) or tuple(part) != PART_KEYS or part["file"] != name:
            fail("%s: the parts are not exactly %s to %s, in order" % (where, name, pr.part_names(parts)[-1]))
        first, last = part["first_page"], part["last_page"]
        if not (_is_int(first) and _is_int(last) and first == next_page and last >= first):
            fail("%s: %s does not follow the page before it" % (where, name))
        next_page = last + 1
        if not (_is_int(part["bytes"]) and part["bytes"] >= 1 and isinstance(part["sha256"], str)
                and HEX.match(part["sha256"])):
            fail("%s: %s has no size or no SHA-256" % (where, name))
    if next_page != PAGES + 1:
        fail("%s: the parts do not end on page %d" % (where, PAGES))
    changes = [c.get("summary") for c in manifest.get("changelog", []) if isinstance(c, dict)
               and c.get("version") == manifest["version"]] if isinstance(manifest.get("changelog"), list) else []
    if len(changes) != 1 or not isinstance(changes[0], str) or not changes[0]:
        fail("%s: the changelog does not have exactly one entry of version %d" % (where, manifest["version"]))
    _check_d272(manifest, where)


def _check_d272(manifest, where):
    """The facts D-272 rests on: the Arabic title and source are only true of this edition and publisher."""
    sources = manifest.get("sources")
    pages = [s for s in sources if isinstance(s, dict) and s.get("role") == "pages"] if isinstance(sources, list) else []
    if len(pages) != 1:
        fail("%s: D-272 needs exactly one pages source in the manifest, and it has %d" % (where, len(pages)))
    edition = manifest.get("edition")
    found = (manifest.get("riwaya"), edition.get("id") if isinstance(edition, dict) else None,
             pages[0].get("publisher"), pages[0].get("version"))
    for (what, wanted), got in zip(D272_FACTS, found):
        if got != wanted:
            fail("%s: D-272 names %s %r and the manifest says %r; the pages title and source are not written"
                 % (where, what, wanted, got))


def _changes(manifest):
    return [c["summary"] for c in manifest["changelog"] if c["version"] == manifest["version"]][0]


def pages_entry(manifest_bytes, manifest, public_base=apk_pack.DOWNLOAD_BASE):
    """The catalogue entry of the pages pack: the manifest's and the Release's addresses, and D-272's title and
    source."""
    check_manifest(manifest, pr.PACK_ID)
    url = "%s/%s/" % (public_base, pr.TAG)
    manifest_name = pr.release_names()[0]
    return {
        "id": manifest["id"], "kind": "pages", "version": manifest["version"], "title": PAGES_TITLE,
        "manifest": {"url": url + manifest_name, "bytes": len(manifest_bytes),
                     "sha256": hashlib.sha256(manifest_bytes).hexdigest()},
        "signature": url + manifest_name + ".sig",
        "files": [{"name": p["file"], "url": url + "%s-%s" % (pr.TAG, p["file"]), "bytes": p["bytes"],
                   "sha256": p["sha256"]} for p in manifest["parts"]],
        "source": PAGES_SOURCE, "changes": _changes(manifest), "role": None,
    }


def _serialise(catalogue):
    return (json.dumps(catalogue, ensure_ascii=False, indent=2, allow_nan=False) + "\n").encode("utf-8")


def build(work, date):
    """Format 3 from the signed catalogue-2: every pack and recitation as it stands, plus the pages pack, the
    packs in order of id as format 2 has them."""
    if not rr.DATE.match(date):
        fail("the date is not YYYY-MM-DD")
    path = os.path.join(work, "catalogue-2.json")
    with open(path, "rb") as handle:
        source_bytes = handle.read()
    problems = c2.verify(source_bytes)
    if problems:
        fail("catalogue-2 does not hold format 2's rules: " + "; ".join(problems[:20]))
    source = json.loads(source_bytes.decode("utf-8"))
    if any(p["id"] == pr.PACK_ID or p["kind"] == "pages" for p in source["packs"]):
        fail("catalogue-2 already lists a pages pack")
    manifest_path = os.path.join(work, "pages", "manifest.json")
    with open(manifest_path, "rb") as handle:
        manifest_bytes = handle.read()
    try:
        manifest = json.loads(manifest_bytes.decode("utf-8"))
    except ValueError:
        fail("the pages manifest cannot be read")
    packs = list(source["packs"]) + [pages_entry(manifest_bytes, manifest)]
    packs.sort(key=lambda pack: pack["id"])
    catalogue = {"format": FORMAT, "format_version": FORMAT_VERSION, "date": date, "packs": packs,
                 "recitations": source["recitations"]}
    data = _serialise(catalogue)
    problems = verify(data, work)
    if problems:
        fail("the catalogue fails verification: " + "; ".join(problems[:20]))
    with open(os.path.join(work, "catalogue.json"), "xb") as handle:
        handle.write(data)


def verify(data, work=None):
    """Format 3's rules: format 2's on everything but the pages pack, and exactly one pages pack, whose
    fields are the manifest's (WORK/pages/manifest.json) when WORK is given: the manifest's size and hash, the
    part list in the manifest's order with each size and hash, the addresses of the Release; `title` and
    `source` are D-272's."""
    try:
        catalogue = json.loads(data.decode("utf-8"))
        assert isinstance(catalogue, dict) and isinstance(catalogue.get("packs"), list)
    except (ValueError, AssertionError):
        return ["the catalogue is not a JSON object"]
    if catalogue.get("format_version") != FORMAT_VERSION:
        return ["the catalogue is not %s format 3" % FORMAT]
    pages = [p for p in catalogue["packs"] if isinstance(p, dict) and p.get("kind") == "pages"]
    rest = dict(catalogue, format_version=2, packs=[p for p in catalogue["packs"] if p not in pages])
    problems = c2.verify(_serialise(rest))
    if len(pages) != 1:
        return problems + ["the catalogue does not list exactly one pages pack"]
    if work is not None:
        problems += _pages_problems(pages[0], work)
    return problems


def _pages_problems(pack, work):
    try:
        with open(os.path.join(work, "pages", "manifest.json"), "rb") as handle:
            manifest_bytes = handle.read()
        manifest = json.loads(manifest_bytes.decode("utf-8"))
        check_manifest(manifest, pr.PACK_ID)
    except (OSError, ValueError, rr.ReleaseError) as error:
        return ["the pages manifest cannot be used: %s" % error]
    wanted = pages_entry(manifest_bytes, manifest)
    problems = []
    if list(pack) != list(c2.PACK_KEYS):
        return ["the pages pack does not have exactly its keys"]
    for key in c2.PACK_KEYS:
        if key == "files":
            if pack[key] != wanted[key]:
                problems.append("the pages pack's files are not the manifest's parts, in its order")
        elif pack[key] != wanted[key]:
            problems.append("the pages pack's %s is not %s" % (key, "D-272's" if key in ("title", "source") else "the manifest's"))
    return problems


def main(argv):
    args = list(argv[2:])
    command = argv[1] if len(argv) > 1 else ""
    try:
        if command == "fetch" and len(args) in (2, 3):
            fetch(args[0], args[1], *args[2:])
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
        print("catalogue3_release: %s" % error, file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
