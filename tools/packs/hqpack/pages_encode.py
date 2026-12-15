"""One part of the pages pack: its pages read from the zip, flattened, measured, encoded and
decoded again (docs/CONTENT_PACKS.md, "The drawing", "Round trip").

A part is self-contained (its shared-subpath table is built from its own pages), so parts
run in separate processes; the result depends only on the part's inputs. Every record is
decoded by `hqpath_decode` and must give back the flattened list exactly.
"""

from __future__ import annotations

import hashlib
import zipfile
from array import array
from dataclasses import dataclass

from . import hqpath, hqpath_decode, pages_edition, pages_geometry, pages_layout
from .errors import PackError
from .pages_inputs import read_page_file
from .pdf_pages import read_page


@dataclass(frozen=True)
class PartJob:
    number: int
    first: int
    last: int
    zip_path: str
    members: list  # the pins of pages first..last
    edition: object
    zip: object


@dataclass(frozen=True)
class PageResult:
    number: int
    drawing: bytes
    drawing_sha256: str
    raw_bytes: int
    bands: list
    text_boxes: array  # x0, y0, x1, y1 of each box, flat
    ornament_paths: list


@dataclass(frozen=True)
class PartResult:
    number: int
    first: int
    last: int
    shared: bytes
    pages: list


def encode_part(job: PartJob) -> PartResult:
    pages_edition.EDITION, pages_edition.ZIP = job.edition, job.zip
    flattened = {}
    with zipfile.ZipFile(job.zip_path) as archive:
        for page, member in zip(range(job.first, job.last + 1), job.members):
            events = read_page(read_page_file(archive, member), "page %d" % page)
            records = hqpath.split(events)
            if hqpath.join(records) != events:
                raise PackError("page %d: the layer records do not join back to the page" % page)
            flattened[page] = (records, pages_geometry.measure(events))
    table = hqpath.shared_table([r for records, _ in flattened.values() for r in records])
    shared = hqpath.xz_container(hqpath.encode_table(table))
    if hqpath_decode.decode_table(hqpath_decode.unxz(shared)) != table:
        raise PackError("part %d: the shared-subpath table does not decode to itself" % job.number)
    index = {key: i for i, key in enumerate(table)}
    results = []
    for page, (records, geometry) in flattened.items():
        raws = [hqpath.encode_record(r, index) for r in records]
        blob = hqpath.page_blob([hqpath.xz_container(raw) for raw in raws])
        decoded = hqpath_decode.decode_page(blob, table)
        if decoded != records:
            raise PackError("page %d: a record does not decode to the flattened source" % page)
        pages_layout.check_ink(page, geometry)
        boxes = array("d", (v for box in geometry.text_boxes for v in box))
        results.append(PageResult(
            page, blob, hashlib.sha256(hqpath_decode.page_dump(decoded)).hexdigest(), sum(map(len, raws)),
            pages_layout.bands(geometry.text_boxes), boxes, geometry.ornament_paths,
        ))
    return PartResult(job.number, job.first, job.last, shared, results)


def boxes_of(flat: array) -> list:
    return [tuple(flat[i:i + 4]) for i in range(0, len(flat), 4)]
