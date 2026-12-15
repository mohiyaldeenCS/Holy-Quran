"""Synthetic inputs for the pages pack tests: a four-page edition of two parts, the synthetic KFGQPC
base pack built from a hafsData whose lines are set here, four synthetic page files in a zip laid
out as KFGQPC's, the pins of both, and a description. No Quran text and no real page.

The synthetic hafsData places 1:1-1:3 on page 1, 1:4-2:1 on page 2, 2:2-2:3 on page 3 and 3:1 on
page 4; juz 2 begins with 2:1, so the parts are pages 1-1 and 2-4.
"""

from __future__ import annotations

import dataclasses
import hashlib
import io
import json
import zipfile
from unittest import mock

import synthetic_source as synthetic
from hqpack import pages_edition
from hqpack.pages_build import build_pages_pack
from tests import pdf_factory as f
from tests.build_support import hafs_shaped_profiles
from tests.test_build_kfgqpc import KfgqpcBuildCase

EDITION = dataclasses.replace(pages_edition.EDITION, pages=4, parts=2)
TEXT_PACK_ID = "base-hafs-kfgqpc"
# (surah, ayah): (line_start, line_end, the mark's horizontal centre)
LINES = {
    (1, 1): (2, 3, 300), (1, 2): (3, 3, 150), (1, 3): (4, 8, 200),
    (1, 4): (2, 4, 200), (2, 1): (6, 8, 200),
    (2, 2): (1, 7, 200), (2, 3): (7, 15, 120),
    (3, 1): (2, 15, 200),
}
BANDS = {1: range(2, 9), 2: range(2, 9), 3: range(1, 16), 4: range(1, 16)}
DESCRIPTION = {
    "version": 1,
    "changelog": [{"version": 1, "date": "2026-12-15", "summary": "Synthetic pages pack"}],
    "fetched_on": "2026-12-15",
    "rights_complete": True,
    "reviews": [],
}


def hafs_entries():
    entries = synthetic.synthetic_kfgqpc_entries()
    for entry in entries:
        start, end, _ = LINES[(entry["sura_no"], entry["aya_no"])]
        entry["line_start"], entry["line_end"] = start, end
    return entries


def marks_of(page, entries=None):
    """(line, x) of the rosette of each ayah on `page`."""
    entries = entries or hafs_entries()
    return [(e["line_end"], LINES[(e["sura_no"], e["aya_no"])][2]) for e in entries if e["page"] == page]


def page_file(page, marks=None, text=None, stream=None):
    lines = EDITION.lines_of(page)
    marks = marks_of(page) if marks is None else marks
    return f.page_pdf(text or f.text_form(BANDS[page], lines), stream or f.page_stream(marks, lines))


def zip_bytes(files, folder="1441-mushaf-hafs-ai/", names=None):
    buffer = io.BytesIO()
    with zipfile.ZipFile(buffer, "w", zipfile.ZIP_DEFLATED) as archive:
        archive.writestr(zipfile.ZipInfo(folder), b"")
        for name, data in zip(names or [_member(n) for n in range(1, len(files) + 1)], files):
            info = zipfile.ZipInfo(name)
            info.compress_type = zipfile.ZIP_DEFLATED
            archive.writestr(info, data)
    return buffer.getvalue()


def _member(page):
    return "1441-mushaf-hafs-ai/%03d___Hafs39__DM.ai" % page


def _sha(data):
    return hashlib.sha256(data).hexdigest()


class PagesCase(KfgqpcBuildCase):
    """The base pack is built once per test; the pages pack by `build`."""

    def setUp(self):
        super().setUp()
        for patch in (hafs_shaped_profiles(), mock.patch.object(pages_edition, "EDITION", EDITION)):
            patch.start()
            self.addCleanup(patch.stop)
        config = self.write_kfgqpc_source(hafs_entries(), riwaya="hafs", id=TEXT_PACK_ID, witness=True)
        self.edit_config(config, lambda c: c["sources"]["text"]["licence"].update(text="Synthetic licence"))
        self.text_pack = super().build(config).directory
        self.hafs = self.source / synthetic.KFGQPC_FILE
        self.inputs = self.work / "pages inputs"
        self.inputs.mkdir()
        self.pages_out = self.work / "pages out"
        self.config = self.inputs / "pages.json"
        self.config.write_text(json.dumps(DESCRIPTION), encoding="ascii")
        self.files = [page_file(n) for n in range(1, EDITION.pages + 1)]
        self.write_zip()

    def write_zip(self, files=None, names=None, pinned=None):
        """The zip of `files`, the ZIP it is, and pins of `pinned` (default: the same files)."""
        data = zip_bytes(self.files if files is None else files, names=names)
        self.zip = self.inputs / "pages.zip"
        self.zip.write_bytes(data)
        source = pages_edition.Zip("https://example.invalid/1441-mushaf-hafs-ai.zip", len(data), _sha(data), "1441-mushaf-hafs-ai/")
        patch = mock.patch.object(pages_edition, "ZIP", source)
        patch.start()
        self.addCleanup(patch.stop)
        pinned = self.files if pinned is None else pinned
        hafs = self.hafs.read_bytes()
        self.pins = self.inputs / "sources.json"
        self.pins.write_text(json.dumps({"format": 1, "sources": [
            {"id": "kfgqpc-hafs", "kind": "zip", "url": "https://example.invalid/k.zip", "size": 1, "sha256": "0" * 64,
             "members": [{"path": "d/hafsData_v2-0.json", "out": "data/hafsData_v2-0.json", "size": len(hafs), "sha256": _sha(hafs)}]},
            {"id": "kfgqpc-pages-1441", "kind": "archive", "file": "1441-mushaf-hafs-ai.zip", "url": source.url,
             "size": source.size, "sha256": source.sha256,
             "members": [{"path": _member(n), "size": len(d), "sha256": _sha(d)} for n, d in enumerate(pinned, 1)]},
        ]}), encoding="ascii")

    def build(self, out=None, **replace):
        paths = dict(config=self.config, zip=self.zip, pins=self.pins, hafs=self.hafs, text_pack=self.text_pack,
                     table=self.table, out=out or self.pages_out)
        paths.update(replace)
        return build_pages_pack(paths["config"], paths["zip"], paths["pins"], paths["hafs"], paths["text_pack"],
                                paths["table"], paths["out"])

    def cli_args(self):
        return ["pages", "--config", self.config, "--zip", self.zip, "--pins", self.pins, "--hafs-data", self.hafs,
                "--text-pack", self.text_pack, "--table", self.table, "--out", self.pages_out]

    def assert_nothing_built(self):
        left = sorted(p.name for p in self.pages_out.iterdir()) if self.pages_out.exists() else []
        self.assertEqual(left, [], "the failed build left %s behind" % left)
