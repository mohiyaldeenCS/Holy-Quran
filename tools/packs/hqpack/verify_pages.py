"""The independent verifier of a pages pack directory (docs/CONTENT_PACKS.md, "Format version 5",
"Verification by the builder"; D-261).

It decodes every page with its own reader (`hqpath_decode`), encodes it again, measures the
decoded drawing again, and checks the stored lines and marks against that measurement, against
hafsData and against the base text pack: 604 pages in order, each in one part, the parts cut at
the juz; on each page the marks match in number and order the ayat hafsData ends there, each on
its ayah's `line_end`; each ayah spans `line_start`..`line_end` with a `line` row for each; its
page is the base pack's; lines and boxes within bounds; every part's hash; the counts. Problems
name pages, addresses, numbers and field paths only.
"""

from __future__ import annotations

from concurrent.futures import ProcessPoolExecutor
from pathlib import Path

from . import pages_edition, pages_layout
from .digest import sha256_bytes
from .errors import PackError
from .kfgqpc import read_kfgqpc
from .pages_encode import boxes_of
from .pages_geometry import PageGeometry
from .pages_inputs import read_base_pack
from .pages_layout import AyahRow
from .verify import MANIFEST, Report, directory_problems, location_problems
from .verify_manifest import read_checked
from .verify_pages_manifest import manifest_problems, part_file
from .verify_pages_part import PartJob, check_part

_LICENCE = ("text", "permission_ref", "notice")


def verify_pages_pack(directory, text_pack, hafs_data, jobs=1) -> Report:
    directory = Path(directory)
    problems = []
    if not directory.is_dir():
        return Report(["the pack directory does not exist"], None, False)
    edition = pages_edition.EDITION
    names = [part_file(n) for n in range(1, edition.parts + 1)]
    signed = directory_problems(directory, names[0], problems, beside=names[1:])
    manifest = read_checked(directory / MANIFEST, problems, manifest_problems)
    if manifest is None:
        return Report(problems, None, signed)
    counts = manifest["counts"]
    location_problems(directory, manifest, problems)
    try:
        base = read_base_pack(text_pack)
        _binding_problems(manifest, base, problems)
        data = Path(hafs_data).read_bytes()
        rows = _hafs_rows(data, manifest, base, problems)
        by_page = pages_layout.check_rows(rows, pages_layout.base_pages(base.divisions, base.addresses))
        cuts = pages_layout.parts(rows)
    except (PackError, OSError) as error:
        problems.append("the inputs do not verify: %s" % error)
        return Report(problems, counts, signed)
    if [(p["first_page"], p["last_page"]) for p in manifest["parts"]] != cuts:
        problems.append("parts are not cut where hafsData's juz begin")
        return Report(problems, counts, signed)
    missing = [n for n in names if not (directory / n).is_file()]
    if missing:
        problems.append("%s is missing" % missing[0])
        return Report(problems, counts, signed)
    checks = _check_parts(directory, manifest, jobs)
    for check in checks:
        problems.extend(check.problems)
    if any(check.problems for check in checks):
        return Report(problems, counts, signed)
    _layout_problems(checks, by_page, rows, base, counts, problems)
    return Report(problems, counts, signed)


def _binding_problems(manifest, base, problems):
    binding = manifest["text_pack"]
    if binding["id"] != base.id or binding["surah_sha256"] != base.surah_sha256:
        problems.append("text_pack is not the id and surah_sha256 of the base pack")
    pages, lines = manifest["sources"]
    if {k: v for k, v in lines.items() if k != "role"} != {k: v for k, v in base.text_source.items() if k != "role"}:
        problems.append("sources[1] (page_lines) is not the base pack's text source")
    if pages["publisher"] != base.text_source["publisher"]:
        problems.append("sources[0].publisher is not the base pack's KFGQPC publisher")
    if any(pages["licence"][k] != base.text_source["licence"][k] for k in _LICENCE):
        problems.append("sources[0].licence is not the KFGQPC credit of the base pack's text source")


def _hafs_rows(data, manifest, base, problems):
    if sha256_bytes(data) != manifest["sources"][1]["file_sha256"]:
        raise PackError("hafsData is not the file sources[1] names")
    ayat = read_kfgqpc(data, base.ayat)
    if [(a.surah, a.number) for a in ayat] != base.addresses:
        raise PackError("hafsData's ayat are not the base pack's")
    return [AyahRow(a.id, a.surah, a.number, a.juz, a.page, a.line_start, a.line_end) for a in ayat]


def _check_parts(directory, manifest, jobs):
    edition = pages_edition.EDITION
    work = [
        PartJob(str(directory / p["file"]), n, p["first_page"], p["last_page"], p["bytes"], p["sha256"], edition)
        for n, p in enumerate(manifest["parts"], 1)
    ]
    if jobs <= 1:
        return [check_part(job) for job in work]
    with ProcessPoolExecutor(max_workers=jobs) as pool:
        return list(pool.map(check_part, work))


def _layout_problems(checks, by_page, rows, base, counts, problems):
    edition = pages_edition.EDITION
    pages = {n: page for check in checks for n, page in check.pages.items()}
    lines = [tuple(r) for check in checks for r in check.lines]
    ayah_lines = [tuple(r) for check in checks for r in check.ayah_lines]
    marks = [tuple(r) for check in checks for r in check.marks]
    expected = sorted((r.surah, r.ayah, r.page, r.line_start, r.line_end) for r in rows)
    if sorted(ayah_lines) != expected:
        problems.append("ayah_line is not hafsData's page, line_start and line_end of every ayah, each once")
    try:
        common = pages_layout.common_grid({n: p[0] for n, p in pages.items()})
        measured_lines, measured_marks = [], []
        for number in range(1, edition.pages + 1):
            bands, flat, ornaments = pages[number]
            centres = pages_layout.opening_grid(number, bands) if number <= edition.opening_pages else common
            found = pages_layout.measure_page(number, centres, PageGeometry(boxes_of(flat), ornaments, None), by_page[number])
            measured_lines += found[0]
            measured_marks += found[1]
    except PackError as error:
        problems.append("measuring the decoded pages again: %s" % error)
        return
    if sorted(lines) != sorted(measured_lines):
        problems.append("the line rows are not what the decoded pages measure")
    if sorted(marks) != sorted(measured_marks):
        problems.append("the ayah_mark rows are not what the decoded pages measure")
    _row_problems(lines, ayah_lines, marks, rows, problems)
    for key, value in (("ayat", len(ayah_lines)), ("lines", len(lines)), ("marks", len(marks))):
        if counts[key] != value:
            problems.append("counts.%s is %d; the parts hold %d" % (key, counts[key], value))
    if counts["ayat"] != base.ayat or counts["marks"] != base.ayat:
        problems.append("counts.ayat and counts.marks are not the base pack's counts.ayat")


def _row_problems(lines, ayah_lines, marks, rows, problems):
    edition = pages_edition.EDITION
    by_line = {(r[0], r[1]): r for r in lines}
    mark_of = {(m[0], m[1]): m for m in marks}
    for page, line, left, right, top, bottom in lines:
        if not 1 <= line <= edition.lines_of(page) or not (right > left and top > bottom) or not _inside(left, right, top, bottom):
            problems.append("page %d line %d: the line is out of range, empty or outside the page" % (page, line))
        below = by_line.get((page, line + 1))
        if below is not None and below[4] > bottom:
            problems.append("page %d: line %d is not below line %d" % (page, line + 1, line))
    for surah, ayah, page, line, left, right, top, bottom in marks:
        if not (right > left and top > bottom) or not _inside(left, right, top, bottom):
            problems.append("%d:%d: the mark's box is empty or outside the page" % (surah, ayah))
    previous = None
    for row in rows:
        mark = mark_of.get((row.surah, row.ayah))
        if mark is None or mark[3] != row.line_end or mark[2] != row.page:
            problems.append("%d:%d: no one mark on its page and line_end" % (row.surah, row.ayah))
            previous = None
            continue
        for k in range(row.line_start, row.line_end + 1):
            band = by_line.get((row.page, k))
            if band is None:
                problems.append("%d:%d: line %d of its span has no line row" % (row.surah, row.ayah, k))
                continue
            right = previous[4] if k == row.line_start and previous and previous[2] == row.page and previous[3] == k else band[3]
            left = mark[4] if k == row.line_end else band[2]
            if not right > left:
                problems.append("%d:%d: the span's rectangle on line %d is empty" % (row.surah, row.ayah, k))
        previous = mark


def _inside(left, right, top, bottom):
    edition = pages_edition.EDITION
    return 0 <= left and right <= edition.width and 0 <= bottom and top <= edition.height
