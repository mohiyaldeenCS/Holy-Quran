"""The parts of catalogue.sh that are not shell: the four published recitation packs fetched
from their Releases and checked against the app's signing key, the description `pack.py
catalogue` reads, and the files the catalogue release may hold.

Standard library, plus `openssl` to check Ed25519 signatures. Public download addresses
only: no token. Nothing downloaded is executed.

    catalogue_release.py fetch WORK KEYS [BASE]       downloads and checks every release
    catalogue_release.py describe WORK DATE           writes WORK/catalogue-description.json
    catalogue_release.py check-out OUT                exactly catalogue.json and to-sign.txt
    catalogue_release.py collect CATALOGUE OUT

WORK/packs/<id>/<version>/ then holds manifest.json, manifest.json.sig and recitation.sqlite.
KEYS is lib/config/signing_keys.dart. BASE defaults to the repository's Releases.
"""

import base64
import json
import os
import re
import shutil
import sqlite3
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import apk_pack  # noqa: E402
import fetch_sources  # noqa: E402
import recitation_release as rr  # noqa: E402

KEY_FILE = apk_pack.KEY_FILE
DATABASE_LIMIT = 64 * 1024 * 1024
SMALL_LIMIT = 8 * 1024 * 1024
SOURCE_SUMMARY = "everyayah.com"
KEY_LIST = re.compile(r"\[\s*(\d{1,3}(?:\s*,\s*\d{1,3})*)\s*,?\s*\]")


def fail(message):
    raise rr.ReleaseError(message)


def read_keys(path):
    """The raw 32-byte keys of manifestPublicKeys. A Dart list of integer lists, nothing else."""
    try:
        with open(path, encoding="utf-8") as handle:
            text = handle.read()
    except OSError as error:
        fail("the app's signing keys cannot be read: %s" % type(error).__name__)
    keys = []
    for match in KEY_LIST.finditer(text):
        values = [int(value) for value in match.group(1).split(",")]
        if len(values) != 32 or max(values) > 255:
            fail("a key of the signing keys file is not 32 bytes")
        keys.append(bytes(values))
    if not keys:
        fail("the app holds no signing key")
    return keys


def _fetch(base, tag, name, destination, limit):
    try:
        fetch_sources.download("%s/%s/%s" % (base, tag, name), destination, limit)
    except fetch_sources.SourceError as error:
        fail(str(error))


def _release_key(path, keys, tag):
    try:
        with open(path, "rb") as handle:
            raw = base64.b64decode(handle.read().strip(), validate=True)
    except (OSError, ValueError):
        fail("%s: %s is not base64" % (tag, KEY_FILE))
    if raw not in keys:
        fail("%s: the Release's public key is not one the app holds (lib/config/signing_keys.dart)" % tag)
    return raw


def _check_index(entry, database, tag):
    try:
        with sqlite3.connect("file:%s?mode=ro" % database, uri=True) as db:
            rows = db.execute("SELECT reciter, style, unit, base_url FROM recitation").fetchall()
            rates = [row[0] for row in db.execute("SELECT DISTINCT quality_kbps FROM file")]
    except sqlite3.Error as error:
        fail("%s: the index cannot be read (%s)" % (tag, type(error).__name__))
    expected = [(entry["reciter"], entry["style"], "ayah", rr.base_url_of(entry))]
    if rows != expected:
        fail("%s: the index's reciter, style, unit or address is not recitations.json's" % tag)
    if rates != [entry["quality_kbps"]]:
        fail("%s: the index's quality is %s, recitations.json says %d" % (tag, rates, entry["quality_kbps"]))


def fetch(work, keys_path, base=apk_pack.DOWNLOAD_BASE):
    """Downloads the manifest, its signature, the index, SHA256SUMS and the key of each
    recitation's Release, and checks them. Stops at the first difference; nothing is repaired."""
    keys = read_keys(keys_path)
    for entry in rr.read_catalogue():
        fetch_one(entry, work, keys, base)


def fetch_one(entry, work, keys, base=apk_pack.DOWNLOAD_BASE):
    """One recitation's Release, checked and laid out under WORK/packs/<pack>/<version>/."""
    tag = rr.tag_of(entry)
    manifest_name, database_name = rr.release_names(entry["pack"], entry["version"])
    release = os.path.join(work, "releases", tag)
    os.makedirs(release)
    names = {
        manifest_name: SMALL_LIMIT, manifest_name + ".sig": SMALL_LIMIT, database_name: DATABASE_LIMIT,
        apk_pack.SUMS_FILE: SMALL_LIMIT, KEY_FILE: SMALL_LIMIT,
    }
    for name, limit in names.items():
        _fetch(base, tag, name, os.path.join(release, name), limit)
    key = _release_key(os.path.join(release, KEY_FILE), keys, tag)
    signature = os.path.join(release, manifest_name + ".sig")
    if os.path.getsize(signature) != 64:
        fail("%s: the signature is not 64 bytes" % tag)
    if not apk_pack.verify_signature(key, os.path.join(release, manifest_name), signature):
        fail("%s: the signature does not verify against the app's key; nothing was catalogued" % tag)
    sums = apk_pack._sums(os.path.join(release, apk_pack.SUMS_FILE))
    for name in (manifest_name, database_name):
        if sums.get(name) != apk_pack.sha256_file(os.path.join(release, name)):
            fail("%s: SHA256SUMS does not match %s" % (tag, name))
    _check_index(entry, os.path.join(release, database_name), tag)
    _lay_out(entry, release, os.path.join(work, "packs", entry["pack"], str(entry["version"])))


def _lay_out(entry, release, pack):
    manifest_name, database_name = rr.release_names(entry["pack"], entry["version"])
    os.makedirs(pack)
    shutil.copyfile(os.path.join(release, manifest_name), os.path.join(pack, "manifest.json"))
    shutil.copyfile(os.path.join(release, manifest_name + ".sig"), os.path.join(pack, "manifest.json.sig"))
    shutil.copyfile(os.path.join(release, database_name), os.path.join(pack, "recitation.sqlite"))


def description(date, public_base=apk_pack.DOWNLOAD_BASE):
    """The input of `pack.py catalogue`: where each pack is published; everything else is
    read from the packs. Titles are the register's credit lines."""
    if not rr.DATE.match(date):
        fail("the date is not YYYY-MM-DD")
    packs, recitations = [], []
    for entry in rr.read_catalogue():
        manifest, database = rr.release_names(entry["pack"], entry["version"])
        url = "%s/%s/" % (public_base, rr.tag_of(entry))
        packs.append({
            "dir": "packs/%s/%d" % (entry["pack"], entry["version"]),
            "manifest_url": url + manifest,
            "signature_url": url + manifest + ".sig",
            "file_urls": {"recitation.sqlite": url + database},
            "title": entry["credit"],
            "source": SOURCE_SUMMARY,
            "role": None,
        })
        recitations.append({
            "id": entry["id"], "pack": entry["pack"],
            "rights_complete": entry["rights_complete"], "word_timing": entry["word_timing"],
        })
    return {"date": date, "packs": packs, "recitations": recitations}


def write_description(work, date):
    with open(os.path.join(work, "catalogue-description.json"), "x", encoding="utf-8") as handle:
        json.dump(description(date), handle, ensure_ascii=False, indent=2)
        handle.write("\n")


def collect(catalogue, out):
    shutil.copyfile(catalogue, os.path.join(out, "catalogue.json"))
    with open(os.path.join(out, "to-sign.txt"), "x", encoding="ascii", newline="\n") as handle:
        handle.write("catalogue.json\n")


def check_out(out):
    if sorted(os.listdir(out)) != ["catalogue.json", "to-sign.txt"]:
        fail("OUT holds %s, not exactly catalogue.json and to-sign.txt" % sorted(os.listdir(out)))
    for name in ("catalogue.json", "to-sign.txt"):
        rr._plain(os.path.join(out, name), name)
    with open(os.path.join(out, "to-sign.txt"), "rb") as handle:
        if handle.read() != b"catalogue.json\n":
            fail("to-sign.txt does not name exactly catalogue.json")


def main(argv):
    command = argv[1] if len(argv) > 1 else ""
    args = argv[2:]
    try:
        if command == "fetch" and len(args) in (2, 3):
            fetch(args[0], args[1], *args[2:])
        elif command == "describe" and len(args) == 2:
            write_description(args[0], args[1])
        elif command == "collect" and len(args) == 2:
            collect(args[0], args[1])
        elif command == "check-out" and len(args) == 1:
            check_out(args[0])
        else:
            sys.exit(__doc__)
    except (rr.ReleaseError, apk_pack.ApkError, fetch_sources.SourceError, OSError, ValueError) as error:
        print("catalogue_release: %s" % error, file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
