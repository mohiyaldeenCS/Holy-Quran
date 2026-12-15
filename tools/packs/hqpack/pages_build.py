"""KFGQPC's 1441H vector pages to a verified, unsigned pages pack (docs/CONTENT_PACKS.md,
"Format version 5"; D-260 to D-265).

Order: the description, the base pack (verified with the table of known differences), the pins,
hafsData and the zip are checked first; each part's pages are read from the zip in place,
flattened, encoded and decoded again (`pages_encode`, one process per part when `jobs` > 1); the
line grid and the marks are measured and checked against hafsData (D-261); the thirty part files
and the manifest are written in a temporary folder; the independent verifier runs; only then is
the pack moved to `<out>/<id>/<version>/` with its report beside it. Any failure leaves nothing.
The pages carry no text; nothing here reads or stores a character of the Quran text.
"""

from __future__ import annotations

import json
import os
import shutil
import tempfile
from collections import OrderedDict
from concurrent.futures import ProcessPoolExecutor
from dataclasses import dataclass
from pathlib import Path

from . import digest, pages_edition, pages_layout
from .database import require_sqlite
from .errors import PackError
from .known_differences import presentation, read_table
from .manifest import build_pages_manifest, encode_manifest, source_entry
from .pages_config import read_pages_config
from .pages_database import write_part
from .pages_encode import PartJob, boxes_of, encode_part
from .pages_geometry import PageGeometry
from .pages_inputs import check_zip, read_base_pack, read_hafs_rows, read_pins
from .profiles import PROFILES
from .timing_build import _move_into_place, _remove_empty_parents
from .verify import verify_pack
from .verify_pages import verify_pages_pack
from .verify_pages_manifest import DRAWING, part_file

MANIFEST_FILE = "manifest.json"
REPORT_SUFFIX = ".pages-report.json"
REPORT_FORMAT = "holyquran-pages-report"
PAGES_NAME = "KFGQPC Madinah mushaf, 1441H, vector pages"
PAGES_VERSION = "1441H"
PAGES_ROW = 3  # docs/SOURCES.md, "Mushaf pages"


@dataclass(frozen=True)
class PagesBuildResult:
    directory: Path
    report: Path
    sqlite_version: str
    counts: dict
    parts: list  # the manifest's parts entries
    manifest_sha256: str
    report_sha256: str


def build_pages_pack(config_path, zip_path, pins_path, hafs_path, text_pack, table_path, out_root, jobs=1):
    sqlite_version = require_sqlite(part_file(1))
    edition = pages_edition.EDITION
    config = read_pages_config(config_path)
    try:
        rules = presentation(read_table(Path(table_path).read_bytes()))
    except OSError:
        raise PackError("the table of known differences cannot be read") from None
    verified = verify_pack(Path(text_pack), presentation=rules)
    if verified.problems:
        raise PackError("the text pack fails verification: %s" % "; ".join(verified.problems[:20]))
    base = read_base_pack(text_pack)
    licence = base.text_source["licence"]
    if not all(isinstance(licence.get(k), str) and licence[k] for k in ("text", "permission_ref", "notice")):
        raise PackError("the KFGQPC credit lacks its text, permission_ref or notice; the rights record is not complete")
    pins = read_pins(pins_path)
    rows, hafs_sha256 = read_hafs_rows(hafs_path, pins, base)
    by_page = pages_layout.check_rows(rows, pages_layout.base_pages(base.divisions, base.addresses))
    cuts = pages_layout.parts(rows)
    check_zip(zip_path, pins)

    out_root = Path(out_root)
    destination = out_root / pages_edition.PACK_ID / str(config.version)
    report_path = destination.parent / (destination.name + REPORT_SUFFIX)
    for path in (destination, report_path):
        if os.path.lexists(str(path)):
            raise PackError("%s exists; a pack version is never rebuilt in place" % path)

    encoded = _encode(zip_path, pins, cuts, jobs)
    measured = _measure(encoded, by_page)

    created_root = not out_root.exists()
    out_root.mkdir(parents=True, exist_ok=True)
    work = Path(tempfile.mkdtemp(prefix=".build-", dir=str(out_root)))
    moved = False
    try:
        directory = work / pages_edition.PACK_ID / str(config.version)
        directory.mkdir(parents=True)
        entries, counts = _write_parts(directory, encoded, measured, rows)
        manifest_bytes = encode_manifest(build_pages_manifest(
            pack_id=pages_edition.PACK_ID,
            version=config.version,
            changelog=config.changelog,
            text_pack={"id": base.id, "surah_sha256": base.surah_sha256},
            edition={"id": edition.id, "pages": edition.pages, "lines": edition.lines},
            page_size={"width": edition.width, "height": edition.height},
            drawing=dict(DRAWING),
            sources=[_pages_source(config, base), dict(base.text_source, role="page_lines")],
            parts=entries,
            counts=counts,
            surahs=PROFILES["hafs"].surahs,
            reviews=config.reviews,
        ))
        if counts["ayat"] != base.ayat or counts["marks"] != base.ayat:
            raise PackError("the parts place %d ayat and %d marks, not the base pack's %d" % (counts["ayat"], counts["marks"], base.ayat))
        (directory / MANIFEST_FILE).write_bytes(manifest_bytes)
        report = verify_pages_pack(directory, text_pack, hafs_path, jobs)
        if report.problems:
            raise PackError("the built pack fails verification: " + "; ".join(report.problems[:20]))
        report_bytes = _report(config.version, counts, entries, encoded, OrderedDict([
            ("zip_sha256", pages_edition.ZIP.sha256),
            ("hafs_data_sha256", hafs_sha256),
            ("text_pack_manifest_sha256", base.manifest_sha256),
        ]))
        destination.parent.mkdir(parents=True, exist_ok=True)
        _move_into_place(work, directory, destination, report_bytes, report_path)
        moved = True
    finally:
        shutil.rmtree(str(work), ignore_errors=True)
        if not moved:
            _remove_empty_parents(destination, out_root, created_root)
    return PagesBuildResult(
        destination, report_path, sqlite_version, counts, entries,
        digest.sha256_bytes(manifest_bytes), digest.sha256_bytes(report_bytes),
    )


def _encode(zip_path, pins, cuts, jobs):
    jobs_list = [
        PartJob(n, first, last, str(zip_path), pins.members[first - 1:last], pages_edition.EDITION, pages_edition.ZIP)
        for n, (first, last) in enumerate(cuts, 1)
    ]
    if jobs <= 1:
        return [encode_part(job) for job in jobs_list]
    with ProcessPoolExecutor(max_workers=jobs) as pool:
        return list(pool.map(encode_part, jobs_list))


def _measure(encoded, by_page):
    """{page: (line rows, mark rows)}, from the grid of all pages."""
    edition = pages_edition.EDITION
    pages = {p.number: p for part in encoded for p in part.pages}
    common = pages_layout.common_grid({n: p.bands for n, p in pages.items()})
    out = {}
    for number, page in sorted(pages.items()):
        centres = pages_layout.opening_grid(number, page.bands) if number <= edition.opening_pages else common
        geometry = PageGeometry(boxes_of(page.text_boxes), page.ornament_paths, None)
        out[number] = pages_layout.measure_page(number, centres, geometry, by_page[number])
    return out


def _write_parts(directory, encoded, measured, rows):
    entries, totals = [], {"lines": 0, "ayat": 0, "marks": 0}
    for part in encoded:
        numbers = range(part.first, part.last + 1)
        lines = [r for n in numbers for r in measured[n][0]]
        marks = sorted(r for n in numbers for r in measured[n][1])
        ayah_lines = sorted((r.surah, r.ayah, r.page, r.line_start, r.line_end) for r in rows if part.first <= r.page <= part.last)
        path = directory / part_file(part.number)
        write_part(
            path, (part.number, part.first, part.last, part.shared),
            [(p.number, p.drawing, p.drawing_sha256) for p in part.pages], lines, ayah_lines, marks,
        )
        entries.append(OrderedDict([
            ("file", path.name), ("first_page", part.first), ("last_page", part.last),
            ("bytes", path.stat().st_size), ("sha256", digest.sha256_file(path)),
        ]))
        totals["lines"] += len(lines)
        totals["ayat"] += len(ayah_lines)
        totals["marks"] += len(marks)
    counts = OrderedDict([("pages", pages_edition.EDITION.pages), ("ayat", totals["ayat"]),
                          ("lines", totals["lines"]), ("marks", totals["marks"])])
    return entries, counts


def _pages_source(config, base):
    licence = base.text_source["licence"]
    return source_entry(
        role="pages",
        registry_row=PAGES_ROW,
        name=PAGES_NAME,
        publisher=base.text_source["publisher"],
        url=pages_edition.ZIP.url,
        version=PAGES_VERSION,
        fetched_on=config.fetched_on,
        file_sha256=pages_edition.ZIP.sha256,
        trust_grade="A",
        options=None,
        licence={"text": licence["text"], "permission_ref": licence["permission_ref"], "notice": licence["notice"],
                 "allows_export": False},
    )


def _report(version, counts, entries, encoded, inputs):
    edition = pages_edition.EDITION
    bands = [
        OrderedDict([("page", p.number), ("bands", len(p.bands)), ("lines", edition.lines_of(p.number))])
        for part in encoded for p in part.pages if len(p.bands) != edition.lines_of(p.number)
    ]
    report = OrderedDict([
        ("format", REPORT_FORMAT),
        ("version", 1),
        ("pack", OrderedDict([("id", pages_edition.PACK_ID), ("version", version)])),
        ("inputs", inputs),
        ("counts", counts),
        ("parts", [
            OrderedDict([("file", e["file"]), ("first_page", e["first_page"]), ("last_page", e["last_page"]),
                         ("bytes", e["bytes"]), ("shared_bytes", len(part.shared)),
                         ("drawing_bytes", sum(len(p.drawing) for p in part.pages)),
                         ("raw_record_bytes", sum(p.raw_bytes for p in part.pages))])
            for e, part in zip(entries, encoded)
        ]),
        ("pages_whose_bands_differ_from_their_lines", bands),
    ])
    return (json.dumps(report, indent=2) + "\n").encode("ascii")
