"""The description of a pages pack (docs/CONTENT_PACKS.md, "Format version 5").

Strict UTF-8 JSON without a BOM; every key is required and no other is allowed. What D-260
fixes (the zip's URL and hash, the edition, the pack id) and what the base pack gives (the
licence of the KFGQPC credit, the page_lines source) are not in it.
"""

from __future__ import annotations

import os
from dataclasses import dataclass
from pathlib import Path

from . import strict_json as sj
from .config import _changelog, _reviews
from .errors import PackError

_KEYS = ("version", "changelog", "fetched_on", "rights_complete", "reviews")


@dataclass(frozen=True)
class PagesConfig:
    version: int
    changelog: list
    fetched_on: str
    reviews: list


def read_pages_config(path) -> PagesConfig:
    try:
        data = Path(os.path.abspath(path)).read_bytes()
    except OSError:
        raise PackError("pages description: the file cannot be read") from None
    try:
        document = sj.fields(sj.load(data), _KEYS, "the description")
        if document["rights_complete"] is not True:
            raise PackError(
                "rights_complete must be true: a pack is built only for an item whose rights record is "
                "complete (docs/content/RIGHTS_REGISTER.md)"
            )
        version = sj.positive_int(document["version"], "version")
        return PagesConfig(
            version=version,
            changelog=_changelog(document["changelog"], version),
            fetched_on=sj.date(document["fetched_on"], "fetched_on"),
            reviews=_reviews(document["reviews"]),
        )
    except PackError as error:
        raise PackError("pages description: %s" % error) from None
