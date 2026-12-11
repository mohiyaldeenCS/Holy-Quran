"""The description of a timing pack (docs/CONTENT_PACKS.md, "Format version 4"; D-221 (3)).

Strict UTF-8 JSON without a BOM; every key is required and no other is allowed. What
the decision fixes is not in it: the source's name, registry row (6), release, trust
grade and licence, and the pack id, which is the recitation pack's id and `-timing`.
Messages name JSON paths only.
"""

from __future__ import annotations

import os
from dataclasses import dataclass
from pathlib import Path

from . import strict_json as sj
from .config import _changelog, _reviews
from .errors import PackError

_KEYS = ("version", "changelog", "source", "rights_complete", "reviews")
_SOURCE_KEYS = ("publisher", "url", "fetched_on")


@dataclass(frozen=True)
class TimingConfig:
    version: int
    changelog: list
    source: dict  # publisher, url, fetched_on
    reviews: list


def read_timing_config(path) -> TimingConfig:
    try:
        data = Path(os.path.abspath(path)).read_bytes()
    except OSError:
        raise PackError("timing description: the file cannot be read") from None
    try:
        return _config(sj.load(data))
    except PackError as error:
        raise PackError("timing description: %s" % error) from None


def _config(document):
    sj.fields(document, _KEYS, "the description")
    if document["rights_complete"] is not True:
        raise PackError(
            "rights_complete must be true: a pack is built only for an item whose rights record is "
            "complete (docs/content/RIGHTS_REGISTER.md)"
        )
    version = sj.positive_int(document["version"], "version")
    source = sj.fields(document["source"], _SOURCE_KEYS, "source")
    return TimingConfig(
        version=version,
        changelog=_changelog(document["changelog"], version),
        source={
            "publisher": sj.string(source["publisher"], "source.publisher"),
            "url": sj.string(source["url"], "source.url"),
            "fetched_on": sj.date(source["fetched_on"], "source.fetched_on"),
        },
        reviews=_reviews(document["reviews"]),
    )
