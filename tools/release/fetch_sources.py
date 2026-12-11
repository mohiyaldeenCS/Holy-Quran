"""Fetches the pinned release sources and checks them against sources.json.

Standard library only. Run as:  python3 -I tools/release/fetch_sources.py OUT

Nothing downloaded is ever executed, imported or interpreted beyond reading the
zip directory. Output is written only inside OUT; on any failure OUT is emptied
again, so a folder without SOURCES-VERIFIED.json is never a good result.
"""

import hashlib
import http.client
import json
import os
import re
import shutil
import stat
import sys
import time
import urllib.error
import urllib.request
import zipfile

MARKER = "SOURCES-VERIFIED.json"
STAGING = ".staging"
CHUNK = 1024 * 1024
ATTEMPTS = 3
TIMEOUT_SECONDS = 120
USER_AGENT = "holy-quran-release-fetch/1"
HASH_LENGTHS = {"md5": 32, "sha1": 40, "sha256": 64}
HEX = re.compile(r"^[0-9a-f]+$")
ID = re.compile(r"^[a-z0-9][a-z0-9-]*$")


class SourceError(Exception):
    """A pin, a hash, a size or a zip member that is not what sources.json says."""


def fail(message):
    raise SourceError(message)


def check_hashes(label, pins, digests):
    for name, wanted in pins.items():
        got = digests[name]
        if got != wanted:
            fail(f"{label}: {name} is {got}, the pin says {wanted}")


def hash_file(path, algorithms, limit):
    """Digests of a file; refuses one that is longer than limit bytes."""
    hashers = {
        a: hashlib.new(a, usedforsecurity=False) if a != "sha256" else hashlib.sha256()
        for a in algorithms
    }
    total = 0
    with open(path, "rb") as handle:
        while chunk := handle.read(CHUNK):
            total += len(chunk)
            if total > limit:
                fail(f"{path}: longer than the pinned size of {limit} bytes")
            for h in hashers.values():
                h.update(chunk)
    return total, {a: h.hexdigest() for a, h in hashers.items()}


def safe_name(name, what):
    """Refuses a name that could leave the folder it is placed in."""
    if not isinstance(name, str) or not name:
        fail(f"{what}: empty or non-text name")
    if "\\" in name or "\x00" in name:
        fail(f"{what}: {name!r} has a backslash or a NUL")
    if name.startswith("/") or re.match(r"^[A-Za-z]:", name):
        fail(f"{what}: {name!r} is an absolute path")
    parts = name.split("/")
    if any(p in ("", ".", "..") for p in parts):
        fail(f"{what}: {name!r} has an empty, '.' or '..' component")
    return name


def pin_hash(entry, key, label):
    value = entry.get(key)
    if not isinstance(value, str) or len(value) != HASH_LENGTHS[key] or not HEX.match(value):
        fail(f"{label}: {key} must be {HASH_LENGTHS[key]} lowercase hex digits")
    return value


def pin_size(entry, label):
    size = entry.get("size")
    if isinstance(size, bool) or not isinstance(size, int) or size <= 0:
        fail(f"{label}: size must be a positive integer")
    return size


def load_sources(path):
    """Reads sources.json strictly and returns the list of validated sources."""
    try:
        with open(path, "rb") as handle:
            data = json.loads(handle.read().decode("utf-8"))
    except (OSError, ValueError) as error:
        fail(f"cannot read {path}: {error}")
    if not isinstance(data, dict) or data.get("format") != 1:
        fail("sources.json: format must be 1")
    sources = data.get("sources")
    if not isinstance(sources, list) or not sources:
        fail("sources.json: sources must be a non-empty list")
    seen = set()
    for source in sources:
        if not isinstance(source, dict):
            fail("sources.json: every source must be an object")
        sid = source.get("id")
        if not isinstance(sid, str) or not ID.match(sid) or sid in seen:
            fail(f"sources.json: bad or repeated id {sid!r}")
        seen.add(sid)
        label = sid
        url = source.get("url")
        if not isinstance(url, str) or not url.startswith("https://"):
            fail(f"{label}: url must be https")
        pin_size(source, label)
        pin_hash(source, "sha256", label)
        for extra in ("md5", "sha1"):
            if extra in source:
                pin_hash(source, extra, label)
        kind = source.get("kind")
        if kind == "file":
            safe_name(source.get("file"), label)
            if "/" in source["file"]:
                fail(f"{label}: file must be a plain name")
        elif kind == "zip":
            members = source.get("members")
            if not isinstance(members, list) or not members:
                fail(f"{label}: members must be a non-empty list")
            names = set()
            outs = set()
            for member in members:
                mlabel = f"{label} member {member.get('path')!r}"
                safe_name(member.get("path"), mlabel)
                if member["path"].endswith("/") or member["path"] in names:
                    fail(f"{mlabel}: a directory or a repeated pin")
                names.add(member["path"])
                safe_name(member.get("out"), mlabel + " out")
                if member["out"].endswith("/") or member["out"] in outs:
                    fail(f"{mlabel}: out must be a new file name")
                outs.add(member["out"])
                pin_size(member, mlabel)
                pin_hash(member, "sha256", mlabel)
        else:
            fail(f"{label}: kind must be 'file' or 'zip'")
    return sources


class _HttpsOnly(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        if not newurl.startswith("https://"):
            raise urllib.error.URLError(f"redirect to a non-https address {newurl!r}")
        return super().redirect_request(req, fp, code, msg, headers, newurl)


def download(url, dest, limit):
    """Streams url to dest; refuses a body longer than limit bytes."""
    opener = urllib.request.build_opener(_HttpsOnly)
    last = None
    for attempt in range(ATTEMPTS):
        if attempt:
            time.sleep(5 * attempt)
        total = 0
        try:
            request = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
            with opener.open(request, timeout=TIMEOUT_SECONDS) as response, open(dest, "wb") as out:
                while chunk := response.read(CHUNK):
                    total += len(chunk)
                    if total > limit:
                        fail(f"{url}: longer than the pinned size of {limit} bytes")
                    out.write(chunk)
            return
        except urllib.error.HTTPError as error:
            if error.code == 404:
                fail(f"{url}: not found (HTTP 404)")
            last = error
        except (urllib.error.URLError, TimeoutError, ConnectionError, http.client.HTTPException) as error:
            last = error
    fail(f"{url}: download failed after {ATTEMPTS} attempts: {last}")


def verify_download(source, path):
    label = source["id"]
    pins = {k: source[k] for k in ("md5", "sha1", "sha256") if k in source}
    size, digests = hash_file(path, list(pins), source["size"])
    if size != source["size"]:
        fail(f"{label}: size is {size}, the pin says {source['size']}")
    check_hashes(label, pins, digests)


def audit_zip(archive, label):
    """Refuses unsafe names, duplicates, symlinks and encryption anywhere in the zip."""
    names = set()
    for info in archive.infolist():
        name = info.filename
        safe_name(name.rstrip("/") if name.endswith("/") else name, f"{label}: zip member")
        if name in names:
            fail(f"{label}: duplicate zip member {name!r}")
        names.add(name)
        mode = info.external_attr >> 16
        if stat.S_ISLNK(mode):
            fail(f"{label}: zip member {name!r} is a symbolic link")
        if info.flag_bits & 0x1:
            fail(f"{label}: zip member {name!r} is encrypted")


def extract_members(source, archive_path, target, log):
    label = source["id"]
    try:
        archive = zipfile.ZipFile(archive_path)
    except zipfile.BadZipFile as error:
        fail(f"{label}: not a readable zip: {error}")
    with archive:
        audit_zip(archive, label)
        infos = {i.filename: i for i in archive.infolist()}
        listing = sorted(infos)
        log(f"{label}: zip members: {', '.join(listing)}")
        pinned = {m["path"] for m in source["members"]}
        skipped = [n for n in listing if n not in pinned and not n.endswith("/")]
        log(f"{label}: not extracted, not pinned: {len(skipped)} members")
        for member in source["members"]:
            path = member["path"]
            mlabel = f"{label}: {path}"
            info = infos.get(path)
            if info is None:
                fail(f"{mlabel}: missing from the zip")
            if info.file_size != member["size"]:
                fail(f"{mlabel}: the zip says {info.file_size} bytes, the pin says {member['size']}")
            dest = os.path.join(target, *member["out"].split("/"))
            os.makedirs(os.path.dirname(dest), exist_ok=True)
            digest = hashlib.sha256()
            total = 0
            try:
                with archive.open(info) as src, open(dest, "xb") as out:
                    while chunk := src.read(CHUNK):
                        total += len(chunk)
                        if total > member["size"]:
                            fail(f"{mlabel}: longer than the pinned {member['size']} bytes")
                        digest.update(chunk)
                        out.write(chunk)
            except zipfile.BadZipFile as error:
                fail(f"{mlabel}: damaged: {error}")
            if total != member["size"]:
                fail(f"{mlabel}: {total} bytes, the pin says {member['size']}")
            if digest.hexdigest() != member["sha256"]:
                fail(f"{mlabel}: sha256 is {digest.hexdigest()}, the pin says {member['sha256']}")


def prepare_out(out):
    if os.path.islink(out):
        fail(f"{out}: is a symbolic link")
    if os.path.exists(out):
        if not os.path.isdir(out) or os.listdir(out):
            fail(f"{out}: must be a new empty folder")
    else:
        os.mkdir(out)


def empty(out):
    for name in os.listdir(out):
        full = os.path.join(out, name)
        if os.path.isdir(full) and not os.path.islink(full):
            shutil.rmtree(full)
        else:
            os.unlink(full)


def run(sources, out, fetch=download, log=print):
    """Fetches and verifies every source into out. Raises SourceError, leaving out empty."""
    prepare_out(out)
    try:
        staging = os.path.join(out, STAGING)
        os.mkdir(staging)
        record = []
        for source in sources:
            sid = source["id"]
            target = os.path.join(staging, sid)
            os.mkdir(target)
            raw = os.path.join(staging, f"{sid}.download")
            log(f"{sid}: downloading")
            fetch(source["url"], raw, source["size"])
            verify_download(source, raw)
            if source["kind"] == "zip":
                extract_members(source, raw, target, log)
                files = [m["out"] for m in source["members"]]
            else:
                os.rename(raw, os.path.join(target, source["file"]))
                files = [source["file"]]
            if os.path.exists(raw):
                os.unlink(raw)
            record.append({"id": sid, "sha256": source["sha256"], "files": files})
            log(f"{sid}: every pinned size and hash matched")
        for source in sources:
            os.rename(os.path.join(staging, source["id"]), os.path.join(out, source["id"]))
        os.rmdir(staging)
        marker = os.path.join(out, MARKER)
        with open(marker + ".tmp", "w", encoding="utf-8") as handle:
            json.dump({"format": 1, "sources": record}, handle, indent=2)
            handle.write("\n")
        os.rename(marker + ".tmp", marker)
    except BaseException:
        empty(out)
        raise


USAGE = "usage: fetch_sources.py OUT [--sources FILE]"


def main(argv):
    if argv in (["--help"], ["-h"]):
        print(USAGE)
        return 0
    if len(argv) not in (1, 3) or (len(argv) == 3 and argv[1] != "--sources"):
        print(USAGE, file=sys.stderr)
        return 2
    here = os.path.dirname(os.path.abspath(__file__))
    pins = argv[2] if len(argv) == 3 else os.path.join(here, "sources.json")
    try:
        run(load_sources(pins), argv[0])
    except SourceError as error:
        print(f"fetch_sources: STOP: {error}", file=sys.stderr)
        return 1
    except (OSError, http.client.HTTPException) as error:
        print(f"fetch_sources: STOP: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
