"""An independent verifier of `catalogue.json` (docs/PACK_CATALOGUE.md, format 1).

It shares no code with the writer. It checks the bytes (UTF-8 without a BOM, JSON without a repeated
key), every field and rule of the format, and unknown fields at every level. With `directories`
({pack id: the pack's folder <id>/<version>}) it also checks every listed pack against the folder:
the manifest's and each file's size and SHA-256, the manifest's id, kind, version and files, and a
recitation's riwaya, reciter, style, unit and qualities against the pack's `recitation.sqlite`.
Problems name field paths, ids and numbers only.
"""

from __future__ import annotations

import datetime
import json
import os
import re
import sqlite3
from contextlib import closing
from pathlib import Path
from urllib.parse import urlsplit

from . import digest

_ID = re.compile(r"[a-z0-9][a-z0-9-]*")
_HASH = re.compile(r"[0-9a-f]{64}")
_DATE = re.compile(r"[0-9]{4}-[0-9]{2}-[0-9]{2}")
_RIWAYA = re.compile(r"[a-z][a-z0-9_]*")
_KINDS = ("text", "tafsir", "recitation")
_TOP = ("format", "format_version", "date", "packs", "recitations")
_PACK = ("id", "kind", "version", "title", "manifest", "signature", "files", "source", "changes", "role")
_LOCATED = ("url", "bytes", "sha256")
_FILE = ("name", "url", "bytes", "sha256")
_RECITATION = ("id", "reciter", "riwaya", "style", "unit", "qualities", "pack", "rights_complete", "word_timing")


class _Duplicate(ValueError):
    pass


def verify_catalogue(data, directories=None) -> list:
    """The problems of the catalogue `data` (bytes); an empty list when there are none."""
    problems = []
    if data.startswith(b"\xef\xbb\xbf"):
        return ["catalogue.json begins with a byte order mark"]
    try:
        catalogue = json.loads(
            data.decode("utf-8"), object_pairs_hook=_pairs, parse_constant=_refuse, parse_float=_refuse
        )
    except UnicodeDecodeError:
        return ["catalogue.json is not UTF-8"]
    except _Duplicate:
        return ["catalogue.json repeats a key in an object"]
    except ValueError:
        return ["catalogue.json is not JSON of integers, strings, booleans and null"]
    if not isinstance(catalogue, dict):
        return ["catalogue.json is not a JSON object"]
    _keys(catalogue, _TOP, "catalogue", problems)
    if catalogue.get("format") != "holyquran-catalogue":
        problems.append("catalogue.format is not holyquran-catalogue")
    version = catalogue.get("format_version")
    if type(version) is not int or version != 1:
        problems.append("catalogue.format_version is not 1")
        return problems
    if not _date(catalogue.get("date")):
        problems.append("catalogue.date is not a calendar date YYYY-MM-DD")
    packs = _list(catalogue, "packs", problems)
    recitations = _list(catalogue, "recitations", problems)
    by_id = _packs(packs, problems)
    _recitations(recitations, by_id, problems)
    if directories is not None:
        for entry in packs:
            if isinstance(entry, dict) and isinstance(entry.get("id"), str) and entry["id"] in directories:
                _disk_problems(entry, Path(directories[entry["id"]]), problems)
        for entry in recitations:
            name = entry.get("pack") if isinstance(entry, dict) else None
            pack = by_id.get(name) if isinstance(name, str) else None
            if pack is not None and pack.get("id") in directories:
                _recitation_disk_problems(entry, Path(directories[pack["id"]]), problems)
    return problems


def _pairs(pairs):
    result = {}
    for key, value in pairs:
        if key in result:
            raise _Duplicate()
        result[key] = value
    return result


def _refuse(_):
    raise ValueError()


def _keys(obj, keys, where, problems):
    for key in obj:
        if key not in keys:
            problems.append("%s has unknown field %s" % (where, key if _ID.fullmatch(str(key)) else "(not plain)"))
    for key in keys:
        if key not in obj:
            problems.append("%s lacks field %s" % (where, key))


def _list(obj, key, problems):
    value = obj.get(key)
    if not isinstance(value, list):
        problems.append("catalogue.%s is not a list" % key)
        return []
    return value


def _date(value):
    if not isinstance(value, str) or not _DATE.fullmatch(value):
        return False
    try:
        datetime.date.fromisoformat(value)
    except ValueError:
        return False
    return True


def _text(obj, key, where, problems):
    value = obj.get(key)
    if not isinstance(value, str) or not value:
        problems.append("%s.%s is not a non-empty string" % (where, key))


def _positive(value):
    return type(value) is int and value >= 1


def _url(value):
    if not isinstance(value, str) or not value.isascii() or not value.isprintable() or " " in value:
        return False
    try:
        url = urlsplit(value)
        url.port
    except ValueError:
        return False
    return url.scheme == "https" and bool(url.hostname) and "@" not in url.netloc and not url.fragment and "#" not in value


def _located(obj, keys, where, problems):
    if not isinstance(obj, dict):
        problems.append("%s is not an object" % where)
        return
    _keys(obj, keys, where, problems)
    if not _url(obj.get("url")):
        problems.append("%s.url is not an absolute https URL with a host, without a user or fragment" % where)
    if not _positive(obj.get("bytes")):
        problems.append("%s.bytes is not a positive integer" % where)
    if not isinstance(obj.get("sha256"), str) or not _HASH.fullmatch(obj["sha256"]):
        problems.append("%s.sha256 is not lowercase hex SHA-256" % where)


def _packs(packs, problems):
    by_id = {}
    roles = []
    for index, pack in enumerate(packs):
        where = "catalogue.packs[%d]" % index
        if not isinstance(pack, dict):
            problems.append("%s is not an object" % where)
            continue
        _keys(pack, _PACK, where, problems)
        pack_id = pack.get("id")
        if not isinstance(pack_id, str) or not _ID.fullmatch(pack_id):
            problems.append("%s.id is not ^[a-z0-9][a-z0-9-]*$" % where)
        elif pack_id in by_id:
            problems.append("%s.id repeats a pack id" % where)
        else:
            by_id[pack_id] = pack
        if pack.get("kind") not in _KINDS:
            problems.append("%s.kind is not text, tafsir or recitation" % where)
        if not _positive(pack.get("version")):
            problems.append("%s.version is not a positive integer" % where)
        for key in ("title", "source", "changes"):
            _text(pack, key, where, problems)
        _located(pack.get("manifest"), _LOCATED, where + ".manifest", problems)
        signature = pack.get("signature")
        if signature is not None and not _url(signature):
            problems.append("%s.signature is neither null nor an absolute https URL" % where)
        _files(pack.get("files"), where, problems)
        role = pack.get("role")
        if role is not None:
            if role != "first-use-tafsir":
                problems.append("%s.role is neither null nor first-use-tafsir" % where)
            elif pack.get("kind") != "tafsir":
                problems.append("%s.role is on a pack that is not a tafsir pack" % where)
            roles.append(where)
    if len(roles) > 1:
        problems.append("more than one pack has a role")
    return by_id


def _files(files, where, problems):
    if not isinstance(files, list) or not files:
        problems.append("%s.files is not a non-empty list" % where)
        return
    names = set()
    for index, file in enumerate(files):
        label = "%s.files[%d]" % (where, index)
        _located(file, _FILE, label, problems)
        name = file.get("name") if isinstance(file, dict) else None
        if not isinstance(name, str) or name in ("", ".") or "/" in name or "\\" in name or ".." in name:
            problems.append("%s.name is not a bare file name" % label)
        elif name in names:
            problems.append("%s.name repeats a file name" % label)
        else:
            names.add(name)


def _recitations(recitations, by_id, problems):
    ids, used = set(), set()
    for index, item in enumerate(recitations):
        where = "catalogue.recitations[%d]" % index
        if not isinstance(item, dict):
            problems.append("%s is not an object" % where)
            continue
        _keys(item, _RECITATION, where, problems)
        item_id = item.get("id")
        if not isinstance(item_id, str) or not _ID.fullmatch(item_id):
            problems.append("%s.id is not ^[a-z0-9][a-z0-9-]*$" % where)
        elif item_id in ids:
            problems.append("%s.id repeats a recitation id" % where)
        else:
            ids.add(item_id)
        for key in ("reciter", "style"):
            _text(item, key, where, problems)
        riwaya = item.get("riwaya")
        if not isinstance(riwaya, str) or not _RIWAYA.fullmatch(riwaya):
            problems.append("%s.riwaya is not ^[a-z][a-z0-9_]*$" % where)
        if item.get("unit") not in ("ayah", "surah"):
            problems.append("%s.unit is not ayah or surah" % where)
        qualities = item.get("qualities")
        if (
            not isinstance(qualities, list)
            or not qualities
            or not all(_positive(q) for q in qualities)
            or any(a >= b for a, b in zip(qualities, qualities[1:]))
        ):
            problems.append("%s.qualities is not a non-empty rising list of positive integers" % where)
        pack = item.get("pack")
        if not isinstance(pack, str) or pack not in by_id:
            problems.append("%s.pack is not the id of a pack" % where)
        elif by_id[pack].get("kind") != "recitation":
            problems.append("%s.pack is not a recitation pack" % where)
        elif pack in used:
            problems.append("%s.pack is shared with another recitation" % where)
        else:
            used.add(pack)
        for key in ("rights_complete", "word_timing"):
            if type(item.get(key)) is not bool:
                problems.append("%s.%s is not a boolean" % (where, key))


def _disk_problems(entry, directory, problems):
    where = "pack %s" % entry["id"]
    manifest_path = directory / "manifest.json"
    manifest = _read_hashed(manifest_path)
    if manifest is None:
        problems.append("%s: manifest.json cannot be read" % where)
        return
    data, size, sha256 = manifest
    listed = entry.get("manifest")
    if isinstance(listed, dict) and (listed.get("bytes"), listed.get("sha256")) != (size, sha256):
        problems.append("%s: the listed manifest size or SHA-256 is not the manifest's" % where)
    try:
        parsed = json.loads(data.decode("utf-8"))
        identity = (parsed["id"], parsed["kind"], parsed["version"])
        files = {f["name"]: (f["bytes"], f["sha256"]) for f in parsed["files"]}
    except (ValueError, KeyError, TypeError):
        problems.append("%s: manifest.json is not a manifest" % where)
        return
    if identity != (entry["id"], entry.get("kind"), entry.get("version")):
        problems.append("%s: the listed id, kind or version is not the manifest's" % where)
    listed_files = {
        f.get("name"): (f.get("bytes"), f.get("sha256")) for f in entry.get("files") or [] if isinstance(f, dict)
    }
    if listed_files != files:
        problems.append("%s: the listed files are not the manifest's files" % where)
    for name, (bytes_, sha) in files.items():
        found = _read_hashed(directory / name) if "/" not in str(name) and "\\" not in str(name) else None
        if found is None or (found[1], found[2]) != (bytes_, sha):
            problems.append("%s: file %s on disk is not the size and SHA-256 the manifest lists" % (where, name))
    has_signature = (directory / "manifest.json.sig").is_file()
    if (entry.get("signature") is not None) != has_signature:
        problems.append("%s: signature and manifest.json.sig do not go together" % where)


def _recitation_disk_problems(entry, directory, problems):
    where = "recitation %s" % entry.get("id")
    try:
        manifest = json.loads((directory / "manifest.json").read_bytes().decode("utf-8"))
        uri = (directory / "recitation.sqlite").absolute().as_uri() + "?mode=ro&immutable=1"
        with closing(sqlite3.connect(uri, uri=True)) as db:
            rows = db.execute("SELECT reciter, style, unit FROM recitation").fetchall()
            qualities = [r[0] for r in db.execute("SELECT DISTINCT quality_kbps FROM file ORDER BY quality_kbps")]
        stored = (manifest["riwaya"], *rows[0], qualities) if len(rows) == 1 else None
    except (OSError, ValueError, KeyError, sqlite3.Error):
        problems.append("%s: its pack cannot be read" % where)
        return
    listed = (entry.get("riwaya"), entry.get("reciter"), entry.get("style"), entry.get("unit"), entry.get("qualities"))
    if stored != listed:
        problems.append("%s: riwaya, reciter, style, unit or qualities differ from its pack's" % where)


def _read_hashed(path):
    try:
        if os.path.islink(path) or not os.path.isfile(path):
            return None
        data = Path(path).read_bytes()
    except OSError:
        return None
    return data, len(data), digest.sha256_bytes(data)
