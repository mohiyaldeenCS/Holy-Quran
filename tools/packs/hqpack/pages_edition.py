"""The one drawing edition a pages pack holds and the zip it comes from (docs/CONTENT_PACKS.md,
"Format version 5"; D-260).

Fixed here, never taken from a description, so that nothing can relax them. The tests
replace `EDITION` and `ZIP` with synthetic ones of the same rules; every module reads them at
call time.
"""

from __future__ import annotations

from dataclasses import dataclass


@dataclass(frozen=True)
class Edition:
    id: str
    pages: int
    lines: int  # lines of a page after the opening pages
    opening_pages: int  # pages 1..opening_pages have opening_lines lines
    opening_lines: int
    parts: int  # one per juz
    width: int  # the MediaBox in thousandths of a point
    height: int

    def lines_of(self, page):
        return self.opening_lines if page <= self.opening_pages else self.lines


EDITION = Edition(
    id="kfgqpc-madinah-1441",
    pages=604,
    lines=15,
    opening_pages=2,
    opening_lines=8,
    parts=30,
    width=382677,
    height=547086,
)



@dataclass(frozen=True)
class Zip:
    """KFGQPC's zip of the page files as D-260 gives it."""
    url: str
    size: int
    sha256: str
    folder: str

    def member(self, page):
        return "%s%03d___Hafs39__DM.ai" % (self.folder, page)


ZIP = Zip(
    url="https://qurancomplex.gov.sa/files/downloads/1441-mushaf-hafs-ai.zip",
    size=443825492,
    sha256="c2fa8d93a7c4f689b58eb32756e1ae56cd1b7ce4826f63e09723be8b092224fb",
    folder="1441-mushaf-hafs-ai/",
)

PACK_ID = "pages-kfgqpc-1441"
PAGES_SOURCE_ID = "kfgqpc-pages-1441"
HAFS_SOURCE_ID = "kfgqpc-hafs"
HAFS_MEMBER_OUT = "data/hafsData_v2-0.json"
