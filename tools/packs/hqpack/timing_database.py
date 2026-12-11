"""`timing.sqlite` of format v4 (docs/CONTENT_PACKS.md, "Format version 4"; D-221 (3)).

One table, `segment`: the KFGQPC words each stretch of a recitation's ayah file speaks.
Errors name the step and a path only.
"""

from __future__ import annotations

import pathlib
import sqlite3
from contextlib import closing

from .database import create_new, remove_partial, run, set_header
from .errors import PackError

FORMAT_VERSION = 4

_FILE = "timing.sqlite"

# The DDL of docs/CONTENT_PACKS.md without its comments.
_SCHEMA = """CREATE TABLE segment (
  surah      INTEGER NOT NULL,
  ayah       INTEGER NOT NULL,
  first_word INTEGER NOT NULL,
  last_word  INTEGER NOT NULL,
  start_ms   INTEGER NOT NULL,
  end_ms     INTEGER NOT NULL,
  PRIMARY KEY (surah, ayah, first_word)
) STRICT, WITHOUT ROWID"""


def write_timing_database(path, segments) -> None:
    """Writes a new `timing.sqlite` at `path`; refuses an existing path. `segments` are
    (surah, ayah, first_word, last_word, start_ms, end_ms) rows."""
    segments = list(segments)
    if not segments:
        raise PackError("%s: there is no segment" % _FILE)
    path = create_new(path, _FILE)
    try:
        with closing(sqlite3.connect(path, isolation_level=None)) as db:
            set_header(db, FORMAT_VERSION, _FILE)
            run(db, _SCHEMA, "creating the table", file=_FILE)
            run(db, "BEGIN", "beginning the transaction", file=_FILE)
            for row in segments:
                run(
                    db,
                    "INSERT INTO segment VALUES (?, ?, ?, ?, ?, ?)",
                    "inserting the segment of %d:%d" % row[:2],
                    row,
                    _FILE,
                )
            run(db, "COMMIT", "committing", file=_FILE)
            run(db, "VACUUM", "vacuum", file=_FILE)
    except BaseException:
        remove_partial(path)
        raise


def read_stored_segments(path) -> list:
    """Every row of `segment` as stored, by its key."""
    uri = pathlib.Path(path).absolute().as_uri() + "?mode=ro&immutable=1"
    try:
        with closing(sqlite3.connect(uri, uri=True)) as db:
            rows = db.execute(
                "SELECT surah, ayah, first_word, last_word, start_ms, end_ms FROM segment "
                "ORDER BY surah, ayah, first_word"
            ).fetchall()
    except sqlite3.Error as e:
        raise PackError("%s: reading the stored rows failed (%s)" % (_FILE, type(e).__name__)) from None
    return [tuple(row) for row in rows]
