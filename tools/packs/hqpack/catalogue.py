"""`catalogue.json` of format 1 from built packs and their published URLs (docs/PACK_CATALOGUE.md).

Every value that a pack holds is read from the pack: its id, kind and version from `manifest.json`,
the manifest's and each file's size and SHA-256 from the files themselves, `changes` from the
manifest's changelog entry for its version, and a recitation's reciter, style, unit and qualities
from its `recitation.sqlite`. The description adds the date, the URLs, the title and source shown,
the role, and each recitation's rights and word-timing flags. The result is checked by
`verify_catalogue` before anything is written; the output has the format's key order, entries
sorted by id, and a final line break. Signing `catalogue.json` is a separate step (O-03).
"""

from __future__ import annotations

import json
import os
import sqlite3
from contextlib import closing
from dataclasses import dataclass
from pathlib import Path

from . import digest
from .catalogue_config import read_catalogue_config
from .errors import PackError
from .verify_catalogue import verify_catalogue

CATALOGUE_FILE = "catalogue.json"
SIGNATURE_FILE = "manifest.json.sig"
FORMAT_VERSION = 1


@dataclass(frozen=True)
class CatalogueResult:
    path: Path
    sha256: str
    packs: int
    recitations: int


def build_catalogue(config_path, out_path):
    config = read_catalogue_config(config_path)
    out_path = Path(out_path)
    if out_path.exists():
        raise PackError("%s exists; a catalogue is never overwritten" % out_path)
    if not out_path.parent.is_dir():
        raise PackError("the folder of the output %s does not exist" % out_path.parent)
    packs, directories, by_id = [], {}, {}
    for listing in config.packs:
        entry = _pack_entry(listing)
        packs.append(entry)
        directories[entry["id"]] = listing.directory
        by_id[entry["id"]] = listing
    packs.sort(key=lambda entry: entry["id"])
    recitations = sorted((_recitation_entry(r, by_id) for r in config.recitations), key=lambda r: r["id"])
    catalogue = {
        "format": "holyquran-catalogue",
        "format_version": FORMAT_VERSION,
        "date": config.date,
        "packs": packs,
        "recitations": recitations,
    }
    try:
        data = (json.dumps(catalogue, ensure_ascii=False, indent=2, allow_nan=False) + "\n").encode("utf-8", "strict")
    except (TypeError, ValueError) as e:
        raise PackError("catalogue: encoding failed (%s)" % type(e).__name__) from None
    problems = verify_catalogue(data, directories)
    if problems:
        raise PackError("the catalogue fails verification: " + "; ".join(problems[:20]))
    try:
        with open(out_path, "xb") as handle:
            handle.write(data)
    except OSError as e:
        raise PackError("writing %s failed (%s)" % (out_path, type(e).__name__)) from None
    return CatalogueResult(out_path, digest.sha256_bytes(data), len(packs), len(recitations))


def _pack_entry(listing):
    directory = listing.directory
    manifest_bytes = _read(directory / "manifest.json", "manifest.json of %s" % directory)
    manifest = _manifest(manifest_bytes)
    sig = directory / SIGNATURE_FILE
    if (listing.signature_url is None) == sig.is_file():
        raise PackError(
            "pack %s: signature_url and %s must go together" % (manifest["id"], SIGNATURE_FILE)
        )
    if sorted(listing.file_urls) != sorted(f["name"] for f in manifest["files"]):
        raise PackError("pack %s: file_urls does not name exactly the manifest's files" % manifest["id"])
    changes = [c["summary"] for c in manifest["changelog"] if c["version"] == manifest["version"]]
    if len(changes) != 1:
        raise PackError("pack %s: the changelog has %d entries for version %d" % (manifest["id"], len(changes), manifest["version"]))
    return {
        "id": manifest["id"],
        "kind": manifest["kind"],
        "version": manifest["version"],
        "title": listing.title,
        "manifest": {
            "url": listing.manifest_url,
            "bytes": len(manifest_bytes),
            "sha256": digest.sha256_bytes(manifest_bytes),
        },
        "signature": listing.signature_url,
        "files": [
            {"name": f["name"], "url": listing.file_urls[f["name"]], "bytes": f["bytes"], "sha256": f["sha256"]}
            for f in manifest["files"]
        ],
        "source": listing.source,
        "changes": changes[0],
        "role": listing.role,
    }


def _recitation_entry(listing, by_id):
    pack = by_id.get(listing.pack)
    if pack is None:
        raise PackError("recitation %s: its pack is not among the packs" % listing.recitation_id)
    manifest = _manifest(_read(pack.directory / "manifest.json", "manifest.json"))
    if manifest["kind"] != "recitation":
        raise PackError("recitation %s: pack %s is not a recitation pack" % (listing.recitation_id, listing.pack))
    reciter, style, unit, qualities = _stored(pack.directory / "recitation.sqlite")
    return {
        "id": listing.recitation_id,
        "reciter": reciter,
        "riwaya": manifest["riwaya"],
        "style": style,
        "unit": unit,
        "qualities": qualities,
        "pack": listing.pack,
        "rights_complete": listing.rights_complete,
        "word_timing": listing.word_timing,
    }


def _manifest(data):
    try:
        manifest = json.loads(data.decode("utf-8"))
        for key in ("id", "kind", "version", "riwaya", "changelog", "files"):
            manifest[key]
    except (ValueError, KeyError, TypeError):
        raise PackError("a manifest is not a JSON object with the fields the catalogue reads") from None
    return manifest


def _stored(path):
    uri = Path(os.path.abspath(path)).as_uri() + "?mode=ro&immutable=1"
    try:
        with closing(sqlite3.connect(uri, uri=True)) as db:
            rows = db.execute("SELECT reciter, style, unit FROM recitation").fetchall()
            qualities = [r[0] for r in db.execute("SELECT DISTINCT quality_kbps FROM file ORDER BY quality_kbps")]
    except sqlite3.Error as e:
        raise PackError("recitation.sqlite cannot be read (%s)" % type(e).__name__) from None
    if len(rows) != 1:
        raise PackError("recitation.sqlite: recitation has %d rows, not 1" % len(rows))
    return rows[0] + (qualities,)


def _read(path, what):
    try:
        return Path(path).read_bytes()
    except OSError:
        raise PackError("%s cannot be read" % what) from None
