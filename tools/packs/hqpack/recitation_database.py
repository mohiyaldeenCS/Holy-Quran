"""`recitation.sqlite` of format v2 (docs/CONTENT_PACKS.md, "Recitation pack").

One recitation row and the index of its audio files. Audio is not in the pack.
Errors name the step and a path only.
"""

from __future__ import annotations

import pathlib
import sqlite3
from contextlib import closing
from dataclasses import dataclass

from .database import check_text, create_new, remove_partial, run, set_header
from .errors import PackError

FORMAT_VERSION = 2
UNIT = "ayah"

_FILE = "recitation.sqlite"

# The DDL of docs/CONTENT_PACKS.md without its comments, in its table order.
_SCHEMA = (
    """CREATE TABLE recitation (
  reciter  TEXT NOT NULL,
  style    TEXT NOT NULL,
  unit     TEXT NOT NULL CHECK (unit IN ('ayah','surah')),
  base_url TEXT NOT NULL
) STRICT""",
    """CREATE TABLE file (
  quality_kbps INTEGER NOT NULL CHECK (quality_kbps > 0),
  part         TEXT NOT NULL CHECK (part IN ('surah','ayah','basmala','istiadha')),
  surah        INTEGER,
  ayah         INTEGER,
  path         TEXT NOT NULL,
  bytes        INTEGER NOT NULL,
  sha256       TEXT NOT NULL,
  duration_ms  INTEGER,
  PRIMARY KEY (path),
  UNIQUE (quality_kbps, part, surah, ayah)
) STRICT, WITHOUT ROWID""",
)


@dataclass(frozen=True)
class StoredRecitation:
    reciter: bytes
    style: bytes
    unit: str
    base_url: bytes
    files: list  # (quality_kbps, part, surah, ayah, path, bytes, sha256, duration_ms) by path


def write_recitation_database(path, reciter, style, base_url, quality_kbps, files) -> None:
    """Writes a new `recitation.sqlite` of unit `ayah` at `path`; refuses an existing path.
    `files` are `recitation_audio.AudioFile`s."""
    files = list(files)
    if not files:
        raise PackError("%s: there is no file" % _FILE)
    for where, value in (("reciter", reciter), ("style", style), ("base_url", base_url)):
        check_text(value, "recitation." + where, _FILE)
    path = create_new(path, _FILE)
    try:
        with closing(sqlite3.connect(path, isolation_level=None)) as db:
            set_header(db, FORMAT_VERSION, _FILE)
            for number, statement in enumerate(_SCHEMA, 1):
                run(db, statement, "creating table %d of %d" % (number, len(_SCHEMA)), file=_FILE)
            run(db, "BEGIN", "beginning the transaction", file=_FILE)
            run(
                db,
                "INSERT INTO recitation VALUES (?, ?, ?, ?)",
                "inserting the recitation",
                (reciter, style, UNIT, base_url),
                _FILE,
            )
            for f in files:
                run(
                    db,
                    "INSERT INTO file VALUES (?, 'ayah', ?, ?, ?, ?, ?, NULL)",
                    "inserting file %s" % f.path,
                    (quality_kbps, f.surah, f.ayah, f.path, f.bytes, f.sha256),
                    _FILE,
                )
            run(db, "COMMIT", "committing", file=_FILE)
            run(db, "VACUUM", "vacuum", file=_FILE)
    except BaseException:
        remove_partial(path)
        raise


def read_stored_recitation(path) -> StoredRecitation:
    """The recitation row's text as the bytes stored, and every file row."""
    uri = pathlib.Path(path).absolute().as_uri() + "?mode=ro&immutable=1"
    try:
        with closing(sqlite3.connect(uri, uri=True)) as db:
            rows = db.execute(
                "SELECT CAST(reciter AS BLOB), CAST(style AS BLOB), unit, CAST(base_url AS BLOB) FROM recitation"
            ).fetchall()
            files = db.execute(
                "SELECT quality_kbps, part, surah, ayah, path, bytes, sha256, duration_ms FROM file ORDER BY path"
            ).fetchall()
    except sqlite3.Error as e:
        raise PackError("%s: reading the stored rows failed (%s)" % (_FILE, type(e).__name__)) from None
    if len(rows) != 1:
        raise PackError("%s: recitation has %d rows, not 1" % (_FILE, len(rows)))
    reciter, style, unit, base_url = rows[0]
    return StoredRecitation(bytes(reciter), bytes(style), unit, bytes(base_url), [tuple(f) for f in files])
