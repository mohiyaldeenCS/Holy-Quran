"""The description of a catalogue (docs/PACK_CATALOGUE.md): which built packs it lists, where each
is published, and the few fields that no manifest holds.

Strict UTF-8 JSON without a BOM; every key is required and no other is allowed. A pack's id, kind,
version, hashes and sizes are never in it: they are read from its manifest and files.
"""

from __future__ import annotations

import os
import re
from dataclasses import dataclass
from pathlib import Path

from . import strict_json as sj
from .errors import PackError

_KEYS = ("date", "packs", "recitations")
_PACK_KEYS = ("dir", "manifest_url", "signature_url", "file_urls", "title", "source", "role")
_RECITATION_KEYS = ("id", "pack", "rights_complete", "word_timing")
ROLES = ("first-use-tafsir",)
ID = re.compile(r"[a-z0-9][a-z0-9-]*")


@dataclass(frozen=True)
class PackListing:
    directory: Path  # <id>/<version>
    manifest_url: str
    signature_url: str | None
    file_urls: dict
    title: str
    source: str
    role: str | None


@dataclass(frozen=True)
class RecitationListing:
    recitation_id: str
    pack: str
    rights_complete: bool
    word_timing: bool


@dataclass(frozen=True)
class CatalogueConfig:
    date: str
    packs: list
    recitations: list


def read_catalogue_config(path) -> CatalogueConfig:
    path = Path(os.path.abspath(path))
    try:
        data = path.read_bytes()
    except OSError:
        raise PackError("catalogue description: the file cannot be read") from None
    try:
        return _config(path, sj.load(data))
    except PackError as error:
        raise PackError("catalogue description: %s" % error) from None


def _config(path, document):
    sj.fields(document, _KEYS, "the description")
    return CatalogueConfig(
        date=sj.date(document["date"], "date"),
        packs=[_pack(item, "packs[%d]" % i, path.parent) for i, item in enumerate(_list(document["packs"], "packs"))],
        recitations=[
            _recitation(item, "recitations[%d]" % i)
            for i, item in enumerate(_list(document["recitations"], "recitations"))
        ],
    )


def _list(value, where):
    if not isinstance(value, list):
        raise PackError("%s must be a list" % where)
    return value


def _pack(item, where, base):
    sj.fields(item, _PACK_KEYS, where)
    signature = item["signature_url"]
    role = item["role"]
    if role is not None and role not in ROLES:
        raise PackError("%s.role must be null or %s" % (where, " or ".join(ROLES)))
    urls = item["file_urls"]
    if not isinstance(urls, dict) or not urls:
        raise PackError("%s.file_urls must be a non-empty object" % where)
    return PackListing(
        directory=Path(os.path.abspath(base / sj.string(item["dir"], where + ".dir"))),
        manifest_url=sj.string(item["manifest_url"], where + ".manifest_url"),
        signature_url=None if signature is None else sj.string(signature, where + ".signature_url"),
        file_urls={sj.string(name, where + ".file_urls name"): sj.string(url, where + ".file_urls") for name, url in urls.items()},
        title=sj.string(item["title"], where + ".title"),
        source=sj.string(item["source"], where + ".source"),
        role=role,
    )


def _recitation(item, where):
    sj.fields(item, _RECITATION_KEYS, where)
    for key in ("rights_complete", "word_timing"):
        if not isinstance(item[key], bool):
            raise PackError("%s.%s must be true or false" % (where, key))
    return RecitationListing(
        recitation_id=sj.string(item["id"], where + ".id"),
        pack=sj.string(item["pack"], where + ".pack"),
        rights_complete=item["rights_complete"],
        word_timing=item["word_timing"],
    )
