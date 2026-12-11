"""The description of a recitation pack built from one folder of per-ayah MP3 files
(docs/CONTENT_PACKS.md, "Recitation pack"; AU-13).

Strict UTF-8 JSON without a BOM; every key is required and no other is allowed.
The source's registry row is not in it: it is row 7 of docs/SOURCES.md. Messages
name JSON paths only.
"""

from __future__ import annotations

import os
import re
from dataclasses import dataclass
from pathlib import Path
from urllib.parse import urlsplit

from . import strict_json as sj
from .config import _changelog, _licence, _reviews
from .errors import PackError

_PACK_ID = re.compile(r"[a-z0-9]+(-[a-z0-9]+)*")
_RIWAYA = re.compile(r"[a-z][a-z0-9_]*")
_KEYS = (
    "id", "version", "changelog", "riwaya", "reciter", "style", "quality_kbps", "base_url",
    "audio", "source", "rights_complete", "reviews",
)
_SOURCE_KEYS = ("name", "publisher", "url", "version", "fetched_on", "trust_grade", "licence")
_TRUST_GRADES = ("A", "B", "C")


@dataclass(frozen=True)
class RecitationConfig:
    path: Path
    pack_id: str
    version: int
    changelog: list
    riwaya: str
    reciter: str
    style: str
    quality_kbps: int
    base_url: str
    audio: Path  # the folder of SSSAAA.mp3 files
    source: dict
    reviews: list


def read_recitation_config(path) -> RecitationConfig:
    path = Path(os.path.abspath(path))
    try:
        data = path.read_bytes()
    except OSError:
        raise PackError("recitation description: the file cannot be read") from None
    try:
        return _config(path, sj.load(data))
    except PackError as error:
        raise PackError("recitation description: %s" % error) from None


def base_url_problem(value) -> str | None:
    """Why `value` is not a base URL of docs/CONTENT_PACKS.md, or None: absolute https with a
    host, ending with '/', with no user, query or fragment."""
    if not isinstance(value, str) or not value.isascii() or not value.isprintable() or " " in value:
        return "is not a plain ASCII URL"
    try:
        parts = urlsplit(value)
        host, _ = parts.hostname, parts.port
    except ValueError:
        return "is not a URL"
    if parts.scheme != "https" or not host:
        return "is not an https URL with a host"
    if parts.username is not None or parts.password is not None or "@" in parts.netloc:
        return "has a user"
    if parts.query or parts.fragment or "?" in value or "#" in value:
        return "has a query or fragment"
    if not parts.path.endswith("/"):
        return "does not end with /"
    return None


def _config(path, document):
    sj.fields(document, _KEYS, "the description")
    pack_id = document["id"]
    if not isinstance(pack_id, str) or not _PACK_ID.fullmatch(pack_id):
        raise PackError("id must match %s" % _PACK_ID.pattern)
    riwaya = document["riwaya"]
    if not isinstance(riwaya, str) or not _RIWAYA.fullmatch(riwaya):
        raise PackError("riwaya must match %s" % _RIWAYA.pattern)
    if document["rights_complete"] is not True:
        raise PackError(
            "rights_complete must be true: a pack is built only for an item whose rights record is "
            "complete (docs/content/RIGHTS_REGISTER.md)"
        )
    problem = base_url_problem(document["base_url"])
    if problem:
        raise PackError("base_url %s" % problem)
    version = sj.positive_int(document["version"], "version")
    return RecitationConfig(
        path=path,
        pack_id=pack_id,
        version=version,
        changelog=_changelog(document["changelog"], version),
        riwaya=riwaya,
        reciter=sj.string(document["reciter"], "reciter"),
        style=sj.string(document["style"], "style"),
        quality_kbps=sj.positive_int(document["quality_kbps"], "quality_kbps"),
        base_url=document["base_url"],
        audio=Path(os.path.abspath(path.parent / sj.string(document["audio"], "audio"))),
        source=_source(document["source"]),
        reviews=_reviews(document["reviews"]),
    )


def _source(value):
    sj.fields(value, _SOURCE_KEYS, "source")
    if value["trust_grade"] not in _TRUST_GRADES:
        raise PackError("source.trust_grade must be A, B or C")
    return {
        "name": sj.string(value["name"], "source.name"),
        "publisher": sj.string(value["publisher"], "source.publisher"),
        "url": sj.string(value["url"], "source.url"),
        "version": sj.string(value["version"], "source.version"),
        "fetched_on": sj.date(value["fetched_on"], "source.fetched_on"),
        "trust_grade": value["trust_grade"],
        "licence": _licence(value["licence"], "source.licence"),
    }
