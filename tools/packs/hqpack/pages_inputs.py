"""The inputs of a pages pack, each checked before anything is built (docs/CONTENT_PACKS.md,
"Verification by the builder"): KFGQPC's zip against D-260 and the pins of
`tools/release/sources.json` (the zip and its members), hafsData against its pin, and the base
text pack (format 3, hafs) with its page divisions. Nothing is extracted from the zip; each
page is read in place and checked by size and SHA-256 when it is read.
"""

from __future__ import annotations

import hashlib
import json
import sqlite3
import zipfile
from contextlib import closing
from dataclasses import dataclass
from pathlib import Path

from . import digest, pages_edition
from .errors import PackError
from .kfgqpc import read_kfgqpc
from .pages_layout import AyahRow

_CHUNK = 1 << 20


@dataclass(frozen=True)
class Pins:
    members: list  # [{"path", "size", "sha256"}] of pages 1..n, in order
    hafs_sha256: str


@dataclass(frozen=True)
class BasePack:
    directory: Path
    id: str
    surah_sha256: dict
    ayat: int
    text_source: dict  # the manifest's source of registry row 2
    divisions: list  # (number, surah, ayah) of kind page
    addresses: list  # (surah, ayah) in order
    manifest_sha256: str


def read_pins(path) -> Pins:
    try:
        document = json.loads(Path(path).read_bytes().decode("utf-8"))
        sources = {s["id"]: s for s in document["sources"]}
        pages = sources[pages_edition.PAGES_SOURCE_ID]
        hafs = [m for m in sources[pages_edition.HAFS_SOURCE_ID]["members"] if m["out"] == pages_edition.HAFS_MEMBER_OUT]
    except (OSError, ValueError, KeyError, TypeError):
        raise PackError("the pins file cannot be read or lacks the pages zip or hafsData") from None
    source = pages_edition.ZIP
    if (pages.get("kind"), pages.get("url"), pages.get("size"), pages.get("sha256")) != (
            "archive", source.url, source.size, source.sha256):
        raise PackError("the pin of the pages zip is not D-260's archive URL, size and SHA-256")
    members = pages.get("members")
    names = [source.member(n) for n in range(1, pages_edition.EDITION.pages + 1)]
    if not isinstance(members, list) or [m.get("path") for m in members] != names:
        raise PackError("the pins do not list the page files 1 to %d in order" % pages_edition.EDITION.pages)
    if len(hafs) != 1:
        raise PackError("the pins hold no one hafsData member")
    return Pins(members, hafs[0]["sha256"])


def check_zip(path, pins: Pins) -> None:
    """The zip's size and SHA-256 are D-260's; its files are exactly the pinned pages in order."""
    source = pages_edition.ZIP
    path = Path(path)
    if path.stat().st_size != source.size or _sha256_file(path) != source.sha256:
        raise PackError("the zip's size or SHA-256 differs from D-260")
    try:
        with zipfile.ZipFile(path) as archive:
            infos = archive.infolist()
    except zipfile.BadZipFile:
        raise PackError("the zip cannot be read") from None
    files = [i for i in infos if not i.is_dir()]
    folders = [i.filename for i in infos if i.is_dir()]
    if [i.filename for i in files] != [m["path"] for m in pins.members] or folders not in ([], [source.folder]):
        raise PackError("the zip does not hold exactly the pinned page files in order")
    for info, member in zip(files, pins.members):
        if info.file_size != member["size"] or info.flag_bits & 0x1:
            raise PackError("%s: the zip's size is not the pin's, or it is encrypted" % _short(member["path"]))


def read_page_file(archive, member) -> bytes:
    try:
        data = archive.read(member["path"])
    except (KeyError, zipfile.BadZipFile):
        raise PackError("%s cannot be read from the zip" % _short(member["path"])) from None
    if len(data) != member["size"] or hashlib.sha256(data).hexdigest() != member["sha256"]:
        raise PackError("%s: the size or SHA-256 is not the pin's" % _short(member["path"]))
    return data


def read_hafs_rows(path, pins: Pins, base: BasePack):
    """(rows, the file's SHA-256): the integer columns of hafsData, the file pinned and the one
    the base pack was built from."""
    try:
        data = Path(path).read_bytes()
    except OSError:
        raise PackError("hafsData cannot be read") from None
    sha = digest.sha256_bytes(data)
    if sha != pins.hafs_sha256:
        raise PackError("hafsData's SHA-256 is not its pin")
    if sha != base.text_source["file_sha256"]:
        raise PackError("hafsData is not the file the base pack's text source names")
    ayat = read_kfgqpc(data, base.ayat)
    if [(a.surah, a.number) for a in ayat] != base.addresses:
        raise PackError("hafsData's ayat are not the base pack's")
    return [AyahRow(a.id, a.surah, a.number, a.juz, a.page, a.line_start, a.line_end) for a in ayat], sha


def read_base_pack(directory) -> BasePack:
    """The base pack's manifest and page divisions; its text.sqlite matches its manifest."""
    directory = Path(directory)
    try:
        manifest_bytes = (directory / "manifest.json").read_bytes()
        manifest = json.loads(manifest_bytes.decode("utf-8"))
        files = manifest["files"]
        sources = [s for s in manifest["sources"] if s.get("registry_row") == 2 and s.get("role") == "text"]
        kind, version, riwaya = manifest["kind"], manifest["format_version"], manifest["riwaya"]
    except (OSError, ValueError, KeyError, TypeError, AttributeError):
        raise PackError("the base pack's manifest cannot be read") from None
    if (kind, version, riwaya) != ("text", 3, "hafs"):
        raise PackError("the base pack is not a hafs text pack of format 3")
    if len(sources) != 1:
        raise PackError("the base pack has no one text source of registry row 2")
    if len(files) != 1 or files[0].get("name") != "text.sqlite":
        raise PackError("the base pack does not list text.sqlite alone")
    path = directory / "text.sqlite"
    if not path.is_file() or path.is_symlink() or _sha256_file(path) != files[0].get("sha256"):
        raise PackError("the base pack's text.sqlite does not match its manifest")
    try:
        with closing(sqlite3.connect(path.resolve().as_uri() + "?mode=ro&immutable=1", uri=True)) as db:
            divisions = db.execute("SELECT number, surah, ayah FROM division WHERE kind = 'page' ORDER BY number").fetchall()
            addresses = db.execute("SELECT surah, number FROM ayah ORDER BY surah, number").fetchall()
    except sqlite3.Error as error:
        raise PackError("the base pack's tables cannot be read (%s)" % type(error).__name__) from None
    return BasePack(
        directory=directory,
        id=manifest["id"],
        surah_sha256=manifest["surah_sha256"],
        ayat=manifest["counts"]["ayat"],
        text_source=sources[0],
        divisions=[tuple(d) for d in divisions],
        addresses=[tuple(a) for a in addresses],
        manifest_sha256=digest.sha256_bytes(manifest_bytes),
    )


def _sha256_file(path):
    h = hashlib.sha256()
    with open(path, "rb") as stream:
        while chunk := stream.read(_CHUNK):
            h.update(chunk)
    return h.hexdigest()


def _short(name):
    return name.rsplit("/", 1)[-1] if name.isascii() else "a page file"
