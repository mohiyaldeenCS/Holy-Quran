"""One part file of a pages pack, checked on its own (docs/CONTENT_PACKS.md, "Part files",
"Verification by the builder"): size and hash, header, the exact schema, one `part` row, its
pages contiguous, every drawing decoded by `hqpath_decode`, its dump hashed, and the records
and the shared table encoded again to the same bytes. The decoded drawing is measured for
the checks that need the whole pack (`verify_pages`).
"""

from __future__ import annotations

import hashlib
import re
import sqlite3
from array import array
from dataclasses import dataclass, field
from pathlib import Path

from . import hqpath, hqpath_decode, pages_edition, pages_geometry, pages_layout
from .errors import PackError
from .verify import header_problems

_DDL = (
    "CREATE TABLE part ( number INTEGER PRIMARY KEY, first_page INTEGER NOT NULL, last_page INTEGER NOT NULL, "
    "shared BLOB NOT NULL ) STRICT",
    "CREATE TABLE page ( number INTEGER PRIMARY KEY, drawing BLOB NOT NULL, drawing_sha256 TEXT NOT NULL ) STRICT",
    "CREATE TABLE line ( page INTEGER NOT NULL REFERENCES page(number), line INTEGER NOT NULL, left INTEGER NOT "
    "NULL, right INTEGER NOT NULL, top INTEGER NOT NULL, bottom INTEGER NOT NULL, PRIMARY KEY (page, line) ) "
    "STRICT, WITHOUT ROWID",
    "CREATE TABLE ayah_line ( surah INTEGER NOT NULL, ayah INTEGER NOT NULL, page INTEGER NOT NULL REFERENCES "
    "page(number), line_start INTEGER NOT NULL, line_end INTEGER NOT NULL, PRIMARY KEY (surah, ayah) ) STRICT, "
    "WITHOUT ROWID",
    "CREATE TABLE ayah_mark ( surah INTEGER NOT NULL, ayah INTEGER NOT NULL, page INTEGER NOT NULL REFERENCES "
    "page(number), line INTEGER NOT NULL, left INTEGER NOT NULL, right INTEGER NOT NULL, top INTEGER NOT NULL, "
    "bottom INTEGER NOT NULL, PRIMARY KEY (surah, ayah), FOREIGN KEY (surah, ayah) REFERENCES "
    "ayah_line(surah, ayah) ) STRICT, WITHOUT ROWID",
)
_TABLES = ("part", "page", "line", "ayah_line", "ayah_mark")
_HEX = re.compile(r"[0-9a-f]{64}")


@dataclass(frozen=True)
class PartJob:
    path: str
    number: int
    first: int
    last: int
    bytes: int
    sha256: str
    edition: object


@dataclass
class PartCheck:
    problems: list = field(default_factory=list)
    pages: dict = field(default_factory=dict)  # page -> (bands, text boxes flat, ornament paths)
    lines: list = field(default_factory=list)
    ayah_lines: list = field(default_factory=list)
    marks: list = field(default_factory=list)


def check_part(job: PartJob) -> PartCheck:
    pages_edition.EDITION = job.edition
    result = PartCheck()
    path = Path(job.path)
    name = path.name
    data = path.read_bytes()
    if len(data) != job.bytes:
        result.problems.append("%s has %d bytes; its parts entry says %d" % (name, len(data), job.bytes))
    if hashlib.sha256(data).hexdigest() != job.sha256:
        result.problems.append("%s: SHA-256 differs from its parts entry" % name)
        return result
    if not header_problems(path, 5, result.problems):
        return result
    try:
        db = sqlite3.connect(path.resolve().as_uri() + "?mode=ro&immutable=1", uri=True)
    except sqlite3.Error as error:
        result.problems.append("%s does not open (%s)" % (name, type(error).__name__))
        return result
    try:
        if _schema_problems(db, name, result.problems):
            _rows(db, job, name, result)
    except sqlite3.Error as error:
        result.problems.append("%s cannot be read (%s)" % (name, type(error).__name__))
    finally:
        db.close()
    return result


def _schema_problems(db, name, problems):
    tables = db.execute(
        "SELECT name, sql FROM sqlite_schema WHERE type = 'table' ORDER BY rowid").fetchall()
    if [t for t, _ in tables] != list(_TABLES):
        problems.append("%s: the tables are not those of format 5" % name)
        return False
    if [" ".join(sql.split()) for _, sql in tables] != list(_DDL):
        problems.append("%s: a table is not created as format 5 gives it" % name)
        return False
    for kind, item, sql in db.execute("SELECT type, name, sql FROM sqlite_schema WHERE type != 'table'"):
        if not (kind == "index" and sql is None and item.startswith("sqlite_autoindex_")):
            problems.append("%s: the schema holds an object format 5 has not" % name)
    if [r[0] for r in db.execute("PRAGMA integrity_check")] != ["ok"]:
        problems.append("%s: PRAGMA integrity_check fails" % name)
    if db.execute("PRAGMA foreign_key_check").fetchall():
        problems.append("%s: a row refers to a missing row" % name)
    return True


def _rows(db, job, name, result):
    problems = result.problems
    parts = db.execute("SELECT number, first_page, last_page, shared FROM part").fetchall()
    if len(parts) != 1 or tuple(parts[0][:3]) != (job.number, job.first, job.last):
        problems.append("%s: the part table is not one row equal to its parts entry" % name)
        return
    pages = db.execute("SELECT number, drawing, drawing_sha256 FROM page ORDER BY number").fetchall()
    if [p[0] for p in pages] != list(range(job.first, job.last + 1)):
        problems.append("%s: the pages are not %d to %d" % (name, job.first, job.last))
        return
    result.lines = db.execute("SELECT * FROM line ORDER BY page, line").fetchall()
    result.ayah_lines = db.execute("SELECT * FROM ayah_line ORDER BY surah, ayah").fetchall()
    result.marks = db.execute("SELECT * FROM ayah_mark ORDER BY surah, ayah").fetchall()
    try:
        _drawings(parts[0][3], pages, result)
    except PackError as error:
        problems.append("%s: %s" % (name, error))


def _drawings(shared, pages, result):
    table_raw = hqpath_decode.unxz(shared)
    table = hqpath_decode.decode_table(table_raw)
    decoded = {}
    for number, blob, sha in pages:
        if not isinstance(sha, str) or not _HEX.fullmatch(sha):
            raise PackError("page %d: drawing_sha256 is not 64 lowercase hex digits" % number)
        raws = [hqpath_decode.unxz(c) for c in hqpath_decode.split_blob(blob)]
        records = [hqpath_decode.decode_record(raw, table) for raw in raws]
        hqpath_decode.check_layers(records)
        if hashlib.sha256(hqpath_decode.page_dump(records)).hexdigest() != sha:
            raise PackError("page %d: drawing_sha256 is not the hash of the decoded dump" % number)
        decoded[number] = (raws, records)
    if hqpath.shared_table([r for _, records in decoded.values() for r in records]) != table \
            or hqpath.encode_table(table) != table_raw:
        raise PackError("the shared-subpath table is not the one its pages give")
    index = {key: i for i, key in enumerate(table)}
    for number, (raws, records) in decoded.items():
        if [hqpath.encode_record(r, index) for r in records] != raws:
            raise PackError("page %d: a record does not encode again to its stored bytes" % number)
        geometry = pages_geometry.measure(hqpath_decode.joined(records))
        pages_layout.check_ink(number, geometry)
        result.pages[number] = (
            pages_layout.bands(geometry.text_boxes),
            array("d", (v for box in geometry.text_boxes for v in box)),
            geometry.ornament_paths,
        )
