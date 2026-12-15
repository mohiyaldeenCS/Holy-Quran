"""`pages-NN.sqlite` of format 5 (docs/CONTENT_PACKS.md, "Part files"): one part of the
pages pack with its shared-subpath table, its pages' drawings and the lines and marks on
them. The file rules of every pack file (`database.py`): UTF-8, HQPK, user_version 5,
journal_mode DELETE, STRICT, VACUUM last.
"""

from __future__ import annotations

import sqlite3
from contextlib import closing

from .database import create_new, remove_partial, run, set_header
from .errors import PackError

FORMAT_VERSION = 5

# The DDL of docs/CONTENT_PACKS.md without its comments, in its table order.
SCHEMA = (
    """CREATE TABLE part (
  number     INTEGER PRIMARY KEY,
  first_page INTEGER NOT NULL,
  last_page  INTEGER NOT NULL,
  shared     BLOB NOT NULL
) STRICT""",
    """CREATE TABLE page (
  number         INTEGER PRIMARY KEY,
  drawing        BLOB NOT NULL,
  drawing_sha256 TEXT NOT NULL
) STRICT""",
    """CREATE TABLE line (
  page   INTEGER NOT NULL REFERENCES page(number),
  line   INTEGER NOT NULL,
  left   INTEGER NOT NULL,
  right  INTEGER NOT NULL,
  top    INTEGER NOT NULL,
  bottom INTEGER NOT NULL,
  PRIMARY KEY (page, line)
) STRICT, WITHOUT ROWID""",
    """CREATE TABLE ayah_line (
  surah      INTEGER NOT NULL,
  ayah       INTEGER NOT NULL,
  page       INTEGER NOT NULL REFERENCES page(number),
  line_start INTEGER NOT NULL,
  line_end   INTEGER NOT NULL,
  PRIMARY KEY (surah, ayah)
) STRICT, WITHOUT ROWID""",
    """CREATE TABLE ayah_mark (
  surah  INTEGER NOT NULL,
  ayah   INTEGER NOT NULL,
  page   INTEGER NOT NULL REFERENCES page(number),
  line   INTEGER NOT NULL,
  left   INTEGER NOT NULL,
  right  INTEGER NOT NULL,
  top    INTEGER NOT NULL,
  bottom INTEGER NOT NULL,
  PRIMARY KEY (surah, ayah),
  FOREIGN KEY (surah, ayah) REFERENCES ayah_line(surah, ayah)
) STRICT, WITHOUT ROWID""",
)


def write_part(path, part, pages, lines, ayah_lines, marks) -> None:
    """`part` is (number, first_page, last_page, shared), `pages` (number, drawing, sha256) rows,
    the others the rows of their tables, each in key order."""
    name = path.name
    target = create_new(path, name)
    try:
        with closing(sqlite3.connect(target, isolation_level=None)) as db:
            set_header(db, FORMAT_VERSION, name)
            for number, statement in enumerate(SCHEMA, 1):
                run(db, statement, "creating table %d of %d" % (number, len(SCHEMA)), file=name)
            run(db, "BEGIN", "beginning the transaction", file=name)
            run(db, "INSERT INTO part VALUES (?, ?, ?, ?)", "inserting the part", part, name)
            for table, rows in (("page", pages), ("line", lines), ("ayah_line", ayah_lines), ("ayah_mark", marks)):
                for row in rows:
                    places = ", ".join("?" * len(row))
                    run(db, "INSERT INTO %s VALUES (%s)" % (table, places), "inserting a row of %s" % table, row, name)
            run(db, "COMMIT", "committing", file=name)
            if run(db, "PRAGMA foreign_key_check", "checking foreign keys", file=name).fetchall():
                raise PackError("%s: a row refers to a missing row" % name)
            run(db, "VACUUM", "vacuum", file=name)
    except BaseException:
        remove_partial(target)
        raise
