"""Lines and end-of-ayah marks of each page, measured and checked against hafsData
(docs/CONTENT_PACKS.md, "Lines and marks"; S2a's `lines.py` and `probe.py`; D-261).

Bands of text-layer ink give the line grid; the grid gives each line's top and bottom; the
rosettes of the ornaments layer give the marks, matched in reading order to the ayat
hafsData ends on the page. A mismatch stops the build: nothing is fitted or moved.
"""

from __future__ import annotations

import math
import statistics
from dataclasses import dataclass

from . import pages_edition
from .errors import PackError

BIN = 0.25
BAND_SHARE = 0.4
MERGE_GAP = 3.0
ROSETTE_MIN = 10.0
ROSETTE_MAX = 25.0
TOLERANCE = 0.25


@dataclass(frozen=True)
class AyahRow:
    """One row of hafsData, its integer columns only."""
    id: int
    surah: int
    ayah: int
    juz: int
    page: int
    line_start: int
    line_end: int


def bands(boxes):
    """(bottom, top) of each band in points, from the top of the page down."""
    if not boxes:
        return []
    low = min(b[1] for b in boxes)
    high = max(b[3] for b in boxes)
    profile = [0.0] * (int((high - low) / BIN) + 2)
    for x0, y0, x1, y1 in boxes:
        width = x1 - x0
        for i in range(int((y0 - low) / BIN), int((y1 - low) / BIN) + 1):
            profile[i] += width
    limit = BAND_SHARE * max(profile)
    runs, start = [], None
    for i, value in enumerate(profile + [0.0]):
        if value >= limit and start is None:
            start = i
        elif value < limit and start is not None:
            runs.append([low + start * BIN, low + i * BIN])
            start = None
    merged = []
    for run in runs:
        if merged and run[0] - merged[-1][1] < MERGE_GAP:
            merged[-1][1] = run[1]
        else:
            merged.append(run)
    return [tuple(run) for run in reversed(merged)]


def _centre(band):
    return (band[0] + band[1]) / 2


def common_grid(page_bands):
    """The line centres of every page after the opening pages: per line, the median band
    centre over the pages with exactly as many bands as lines."""
    edition = pages_edition.EDITION
    full = [b for page, b in sorted(page_bands.items()) if page > edition.opening_pages and len(b) == edition.lines]
    if not full:
        raise PackError("no page after the opening pages has exactly %d bands; the line grid cannot be measured" % edition.lines)
    return [statistics.median(_centre(b[i]) for b in full) for i in range(edition.lines)]


def opening_grid(page, page_bands):
    """An opening page's own grid (S2a's `own_grid`): a top band more than two median gaps
    above the next is the surah name; the first band below it is line 2."""
    edition = pages_edition.EDITION
    centres = [_centre(b) for b in page_bands]
    if len(centres) < 3:
        raise PackError("page %d: fewer than three bands; its own line grid cannot be measured" % page)
    gaps = [a - b for a, b in zip(centres, centres[1:])]
    if gaps[0] > 2 * statistics.median(gaps):
        centres, gaps = centres[1:], gaps[1:]
    pitch = statistics.median(gaps)
    return [centres[0] + pitch] + [centres[0] - k * pitch for k in range(edition.opening_lines - 1)]


def line_bounds(centres):
    """[(top, bottom)] of each line in thousandths, rounded half to even: midpoints between
    centres, the outer lines extended by half the gap to their neighbour."""
    edges = [centres[0] + (centres[0] - centres[1]) / 2]
    edges += [(a + b) / 2 for a, b in zip(centres, centres[1:])]
    edges.append(centres[-1] - (centres[-2] - centres[-1]) / 2)
    edges = [round(e * 1000) for e in edges]
    return [(edges[k], edges[k + 1]) for k in range(len(centres))]


def measure_page(page, centres, geometry, rows):
    """(line rows, mark rows) of the page: `line(page, line, left, right, top, bottom)` for every
    line an ayah covers, `ayah_mark(surah, ayah, page, line, left, right, top, bottom)` per row."""
    edition = pages_edition.EDITION
    count = edition.lines_of(page)
    if len(centres) != count:
        raise PackError("page %d: the grid has %d lines, not %d" % (page, len(centres), count))
    bounds = line_bounds(centres)
    pitch = statistics.median(a - b for a, b in zip(centres, centres[1:]))
    rosettes = [b for b in geometry.ornament_paths
                if ROSETTE_MIN <= b[2] - b[0] < ROSETTE_MAX and ROSETTE_MIN <= b[3] - b[1] < ROSETTE_MAX]
    placed = []
    for box in rosettes:
        middle = (box[1] + box[3]) / 2
        line = _line_of(middle, bounds)
        if line is None or abs(middle - centres[line - 1]) > TOLERANCE * pitch:
            raise PackError("page %d: a rosette lies on no line of the grid" % page)
        placed.append((line, -(box[0] + box[2]) / 2, box))
    placed.sort(key=lambda item: (item[0], item[1]))
    if len(placed) != len(rows):
        raise PackError("page %d: %d rosettes, but hafsData ends %d ayat on the page" % (page, len(placed), len(rows)))
    marks = []
    for (line, _, box), row in zip(placed, rows):
        if line != row.line_end:
            raise PackError("page %d: the mark of %d:%d is on line %d, hafsData's line_end is %d"
                            % (page, row.surah, row.ayah, line, row.line_end))
        marks.append((row.surah, row.ayah, page, line) + _stored_box(box))
    covered = sorted({k for row in rows for k in range(row.line_start, row.line_end + 1)})
    lines = []
    for k in covered:
        top, bottom = bounds[k - 1]
        xs = [(b[0], b[2]) for b in list(geometry.text_boxes) + [r for _, _, r in placed]
              if bottom <= (b[1] + b[3]) / 2 * 1000 < top]
        if not xs:
            raise PackError("page %d: line %d, which an ayah covers, has no ink" % (page, k))
        left = math.floor(min(x[0] for x in xs) * 1000)
        right = math.ceil(max(x[1] for x in xs) * 1000)
        lines.append((page, k, left, right, top, bottom))
    return lines, marks


def _line_of(middle, bounds):
    value = middle * 1000
    for k, (top, bottom) in enumerate(bounds, 1):
        if bottom <= value < top:
            return k
    return None


def _stored_box(box):
    return (math.floor(box[0] * 1000), math.ceil(box[2] * 1000), math.ceil(box[3] * 1000), math.floor(box[1] * 1000))


def check_rows(rows, base_pages):
    """hafsData's rows checked as the format needs them, by page: `{page: [rows]}`.
    `base_pages` is {(surah, ayah): page} from the base pack's page divisions."""
    edition = pages_edition.EDITION
    by_page = {}
    for row in rows:
        if not 1 <= row.page <= edition.pages:
            raise PackError("hafsData id %d: page %d is outside 1 to %d" % (row.id, row.page, edition.pages))
        count = edition.lines_of(row.page)
        if not 1 <= row.line_start <= row.line_end <= count:
            raise PackError("hafsData id %d: lines %d to %d are not within 1 to %d" % (row.id, row.line_start, row.line_end, count))
        if base_pages.get((row.surah, row.ayah)) != row.page:
            raise PackError("hafsData id %d: page %d is not the base pack's page of %d:%d"
                            % (row.id, row.page, row.surah, row.ayah))
        by_page.setdefault(row.page, []).append(row)
    pages = sorted(by_page)
    if pages != list(range(1, edition.pages + 1)):
        raise PackError("hafsData does not place ayat on every page 1 to %d" % edition.pages)
    previous = 0
    for page in pages:
        if by_page[page][0].id < previous:
            raise PackError("hafsData's pages do not follow mushaf order")
        previous = by_page[page][-1].id
    return by_page


def parts(rows):
    """[(first_page, last_page)] of each part: part n begins on the first page of juz n."""
    edition = pages_edition.EDITION
    starts = {}
    for row in rows:
        starts[row.juz] = min(starts.get(row.juz, row.page), row.page)
    if sorted(starts) != list(range(1, edition.parts + 1)):
        raise PackError("hafsData does not give juz 1 to %d" % edition.parts)
    firsts = [starts[j] for j in range(1, edition.parts + 1)]
    if firsts[0] != 1 or any(a >= b for a, b in zip(firsts, firsts[1:])):
        raise PackError("the juz of hafsData do not begin on increasing pages from page 1")
    return [(a, b - 1) for a, b in zip(firsts, firsts[1:] + [edition.pages + 1])]


def base_pages(divisions, ayat):
    """{(surah, ayah): page}: the last page division whose first ayah is at or before it."""
    starts = sorted((s, a, n) for n, s, a in divisions)
    out, k = {}, -1
    for address in ayat:
        while k + 1 < len(starts) and starts[k + 1][:2] <= address:
            k += 1
        if k >= 0:
            out[address] = starts[k][2]
    return out


def check_ink(page, geometry):
    """Everything the page paints lies within the MediaBox."""
    edition = pages_edition.EDITION
    ink = geometry.ink
    if ink is None:
        raise PackError("page %d paints nothing" % page)
    if ink[0] < 0 or ink[1] < 0 or ink[2] > edition.width / 1000 or ink[3] > edition.height / 1000:
        raise PackError("page %d paints outside its MediaBox" % page)
