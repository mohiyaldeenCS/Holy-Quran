"""`text.sqlite` of format v1 (docs/CONTENT_PACKS.md, "Text pack") and of
format 3, a text stored with its presentation (D-198 Q4, D-206): format 2's
seven tables, `search_form` holding the source's forms when it gives any
(SR-03), and `presentation`. And the file rules every data file of a pack
shares: `create_new`, `set_header`, `run`, `check_text` and `remove_partial`,
each naming its file.

Every text is bound as the Python str the strict reader produced; Python's
sqlite3 binds a str as its exact UTF-8 bytes. Nothing is stripped,
normalised or re-encoded. Errors name the step and an address only, never a
SQLite message, which can quote a bound value.
"""

from __future__ import annotations

import os
import pathlib
import sqlite3
from contextlib import closing
from dataclasses import dataclass

from .errors import PackError

APPLICATION_ID = 1213288523  # ASCII HQPK
FORMAT_VERSION = 1
PRESENTED_FORMAT_VERSION = 3
MIN_SQLITE = (3, 37, 0)

_FILE = "text.sqlite"

# The DDL of docs/CONTENT_PACKS.md without its comments, in its table order.
_SCHEMA = (
    """CREATE TABLE surah (
  number           INTEGER PRIMARY KEY,
  name             TEXT NOT NULL,
  ayah_count       INTEGER NOT NULL,
  revelation_place TEXT CHECK (revelation_place IN ('makki','madani')),
  revelation_order INTEGER,
  basmala          TEXT
) STRICT""",
    """CREATE TABLE ayah (
  surah  INTEGER NOT NULL REFERENCES surah(number),
  number INTEGER NOT NULL,
  text   TEXT NOT NULL,
  PRIMARY KEY (surah, number)
) STRICT, WITHOUT ROWID""",
    """CREATE TABLE word (
  surah        INTEGER NOT NULL,
  ayah         INTEGER NOT NULL,
  number       INTEGER NOT NULL,
  start_offset INTEGER NOT NULL,
  end_offset   INTEGER NOT NULL,
  PRIMARY KEY (surah, ayah, number),
  FOREIGN KEY (surah, ayah) REFERENCES ayah(surah, number)
) STRICT, WITHOUT ROWID""",
    """CREATE TABLE mark (
  surah        INTEGER NOT NULL,
  ayah         INTEGER NOT NULL,
  number       INTEGER NOT NULL,
  after_word   INTEGER NOT NULL,
  start_offset INTEGER NOT NULL,
  end_offset   INTEGER NOT NULL,
  PRIMARY KEY (surah, ayah, number),
  FOREIGN KEY (surah, ayah) REFERENCES ayah(surah, number)
) STRICT, WITHOUT ROWID""",
    """CREATE TABLE division (
  kind   TEXT NOT NULL CHECK (kind IN ('juz','hizb','rub','page')),
  number INTEGER NOT NULL,
  surah  INTEGER NOT NULL,
  ayah   INTEGER NOT NULL,
  PRIMARY KEY (kind, number),
  FOREIGN KEY (surah, ayah) REFERENCES ayah(surah, number)
) STRICT, WITHOUT ROWID""",
    """CREATE TABLE sajda (
  surah INTEGER NOT NULL,
  ayah  INTEGER NOT NULL,
  PRIMARY KEY (surah, ayah),
  FOREIGN KEY (surah, ayah) REFERENCES ayah(surah, number)
) STRICT, WITHOUT ROWID""",
)

# Format 2's search forms (docs/CONTENT_PACKS.md, SR-03), which format 3 keeps.
_SEARCH_FORM_SCHEMA = """CREATE TABLE search_form (
  surah INTEGER NOT NULL,
  ayah  INTEGER NOT NULL,
  word  INTEGER NOT NULL,
  kind  TEXT NOT NULL,
  form  TEXT NOT NULL,
  PRIMARY KEY (surah, ayah, word, kind),
  FOREIGN KEY (surah, ayah, word) REFERENCES word(surah, ayah, number)
) STRICT, WITHOUT ROWID"""

# Format 3: the presentation spans of an ayah, numbered in text order, each
# after the words before it, as marks are.
_PRESENTATION_SCHEMA = """CREATE TABLE presentation (
  surah        INTEGER NOT NULL,
  ayah         INTEGER NOT NULL,
  number       INTEGER NOT NULL,
  after_word   INTEGER NOT NULL,
  start_offset INTEGER NOT NULL,
  end_offset   INTEGER NOT NULL,
  PRIMARY KEY (surah, ayah, number),
  FOREIGN KEY (surah, ayah) REFERENCES ayah(surah, number)
) STRICT, WITHOUT ROWID"""

# Child table -> (child key columns, parent table, parent key columns).
_FOREIGN_KEYS = {
    "ayah": (("surah",), "surah", ("number",)),
    "word": (("surah", "ayah"), "ayah", ("surah", "number")),
    "mark": (("surah", "ayah"), "ayah", ("surah", "number")),
    "division": (("surah", "ayah"), "ayah", ("surah", "number")),
    "sajda": (("surah", "ayah"), "ayah", ("surah", "number")),
    "search_form": (("surah", "ayah", "word"), "word", ("surah", "ayah", "number")),
    "presentation": (("surah", "ayah"), "ayah", ("surah", "number")),
}

_SIDE_FILES = ("-journal", "-wal", "-shm")


@dataclass(frozen=True)
class AyahRow:
    number: int
    text: str
    words: list  # [(start, end)], UTF-16 half-open
    marks: list  # [(after_word, start, end)], UTF-16 half-open
    presentation: tuple = ()  # [(after_word, start, end)], UTF-16 half-open; format 3 only
    search_forms: tuple = ()  # [(kind, [form of each word])]; format 3 only


@dataclass(frozen=True)
class SurahRow:
    number: int
    name: str
    revelation_place: str | None
    revelation_order: int | None
    basmala: str | None
    ayat: list


@dataclass(frozen=True)
class StoredTexts:
    names: dict  # surah -> bytes
    basmalas: dict  # surah -> bytes or None
    ayat: dict  # (surah, ayah) -> bytes


def require_sqlite(file=_FILE) -> str:
    """The SQLite version; STRICT tables need 3.37 or later."""
    version = sqlite3.sqlite_version
    found = tuple(int(part) for part in version.split(".")[:3])
    if found < MIN_SQLITE:
        raise PackError(
            "SQLite %s found; %s needs %d.%d.%d or later"
            % ((version, file) + MIN_SQLITE)
        )
    return version


def create_new(path, file) -> str:
    """Creates the empty file at `path` and returns it; refuses an existing path."""
    require_sqlite(file)
    path = os.fspath(path)
    try:
        open(path, "xb").close()
    except FileExistsError:
        raise PackError("%s: the output path already exists" % file) from None
    except OSError as e:
        raise PackError("%s: creating the file failed (%s)" % (file, type(e).__name__)) from None
    return path


def write_text_database(path, surahs, divisions, sajdas, format_version=FORMAT_VERSION) -> None:
    """Writes a new `text.sqlite` of `format_version` (1, or 3 for a text
    stored with its presentation) at `path`; refuses an existing path."""
    if format_version not in (FORMAT_VERSION, PRESENTED_FORMAT_VERSION):
        raise PackError("%s: format version %s is not %d or %d" % (
            _FILE, format_version, FORMAT_VERSION, PRESENTED_FORMAT_VERSION))
    presented = format_version == PRESENTED_FORMAT_VERSION
    path = create_new(path, _FILE)
    try:
        with closing(sqlite3.connect(path, isolation_level=None)) as db:
            set_header(db, format_version)
            _create_tables(db, presented)
            _insert_all(db, surahs, divisions, sajdas, presented)
            _check_foreign_keys(db)
            run(db, "VACUUM", "vacuum")
    except BaseException:
        remove_partial(path)
        raise


def read_search_forms(path) -> dict:
    """Every stored search form as bytes, keyed (surah, ayah, word, kind)."""
    uri = pathlib.Path(path).absolute().as_uri() + "?mode=ro&immutable=1"
    try:
        with closing(sqlite3.connect(uri, uri=True)) as db:
            rows = db.execute("SELECT surah, ayah, word, kind, CAST(form AS BLOB) FROM search_form").fetchall()
    except sqlite3.Error as e:
        raise PackError("%s: reading the search forms failed (%s)" % (_FILE, type(e).__name__)) from None
    return {(s, a, w, k): bytes(form) for s, a, w, k, form in rows}


def read_stored_texts(path) -> StoredTexts:
    """Every name, basmala and ayah as the bytes stored in the file."""
    uri = pathlib.Path(path).absolute().as_uri() + "?mode=ro&immutable=1"
    try:
        with closing(sqlite3.connect(uri, uri=True)) as db:
            surahs = db.execute(
                "SELECT number, CAST(name AS BLOB), CAST(basmala AS BLOB) "
                "FROM surah ORDER BY number"
            ).fetchall()
            ayat = db.execute(
                "SELECT surah, number, CAST(text AS BLOB) FROM ayah "
                "ORDER BY surah, number"
            ).fetchall()
    except sqlite3.Error as e:
        raise PackError(
            "%s: reading the stored texts failed (%s)" % (_FILE, type(e).__name__)
        ) from None
    return StoredTexts(
        names={n: bytes(name) for n, name, _ in surahs},
        basmalas={n: None if b is None else bytes(b) for n, _, b in surahs},
        ayat={(s, a): bytes(text) for s, a, text in ayat},
    )


def set_header(db, user_version, file=_FILE) -> None:
    """UTF-8 before any table, HQPK, `user_version` (the pack's format
    version), journal_mode DELETE and foreign keys on."""
    run(db, "PRAGMA encoding = 'UTF-8'", "setting the encoding", file=file)
    run(db, "PRAGMA application_id = %d" % APPLICATION_ID, "setting application_id", file=file)
    run(db, "PRAGMA user_version = %d" % user_version, "setting user_version", file=file)
    mode = run(db, "PRAGMA journal_mode = DELETE", "setting journal_mode", file=file).fetchone()
    if mode is None or mode[0] != "delete":
        raise PackError("%s: journal_mode is not delete" % file)
    run(db, "PRAGMA foreign_keys = ON", "enabling foreign keys", file=file)
    encoding = run(db, "PRAGMA encoding", "reading the encoding", file=file).fetchone()
    if encoding is None or encoding[0] != "UTF-8":
        raise PackError("%s: the encoding is not UTF-8" % file)


def _create_tables(db, presented) -> None:
    schema = _SCHEMA + ((_SEARCH_FORM_SCHEMA, _PRESENTATION_SCHEMA) if presented else ())
    for number, statement in enumerate(schema, 1):
        run(db, statement, "creating table %d of %d" % (number, len(schema)))


def _insert_all(db, surahs, divisions, sajdas, presented) -> None:
    run(db, "BEGIN", "beginning the transaction")
    for surah in surahs:
        _insert_surah(db, surah, presented)
    for kind, number, surah, ayah in divisions:
        run(
            db,
            "INSERT INTO division VALUES (?, ?, ?, ?)",
            "inserting division %s %s (surah %s, ayah %s)"
            % (_kind_name(kind), number, surah, ayah),
            (kind, number, surah, ayah),
        )
    for surah, ayah in sajdas:
        run(
            db,
            "INSERT INTO sajda VALUES (?, ?)",
            "inserting sajda %s:%s" % (surah, ayah),
            (surah, ayah),
        )
    run(db, "COMMIT", "committing")


def _insert_surah(db, surah: SurahRow, presented) -> None:
    where = "surah %s" % surah.number
    check_text(surah.name, where + " name")
    if surah.basmala is not None:
        check_text(surah.basmala, where + " basmala")
    run(
        db,
        "INSERT INTO surah VALUES (?, ?, ?, ?, ?, ?)",
        "inserting " + where,
        (
            surah.number,
            surah.name,
            len(surah.ayat),
            surah.revelation_place,
            surah.revelation_order,
            surah.basmala,
        ),
    )
    for ayah in surah.ayat:
        _insert_ayah(db, surah.number, ayah, presented)


def _insert_ayah(db, surah: int, ayah: AyahRow, presented) -> None:
    address = "%s:%s" % (surah, ayah.number)
    check_text(ayah.text, "ayah " + address)
    run(
        db,
        "INSERT INTO ayah VALUES (?, ?, ?)",
        "inserting ayah " + address,
        (surah, ayah.number, ayah.text),
    )
    for number, (start, end) in enumerate(ayah.words, 1):
        run(
            db,
            "INSERT INTO word VALUES (?, ?, ?, ?, ?)",
            "inserting word %s:%d" % (address, number),
            (surah, ayah.number, number, start, end),
        )
    for number, (after_word, start, end) in enumerate(ayah.marks, 1):
        run(
            db,
            "INSERT INTO mark VALUES (?, ?, ?, ?, ?, ?)",
            "inserting mark %s:%d" % (address, number),
            (surah, ayah.number, number, after_word, start, end),
        )
    if ayah.presentation and not presented:
        raise PackError(
            "%s: ayah %s has presentation spans, which format %d cannot store"
            % (_FILE, address, FORMAT_VERSION)
        )
    for number, (after_word, start, end) in enumerate(ayah.presentation, 1):
        run(
            db,
            "INSERT INTO presentation VALUES (?, ?, ?, ?, ?, ?)",
            "inserting presentation span %s:%d" % (address, number),
            (surah, ayah.number, number, after_word, start, end),
        )
    _insert_search_forms(db, surah, ayah, address, presented)


def _insert_search_forms(db, surah, ayah, address, presented) -> None:
    if ayah.search_forms and not presented:
        raise PackError(
            "%s: ayah %s has search forms, which format %d cannot store" % (_FILE, address, FORMAT_VERSION)
        )
    for kind, forms in ayah.search_forms:
        if len(forms) != len(ayah.words):
            raise PackError(
                "%s: ayah %s has %d search forms of a kind for %d words" % (_FILE, address, len(forms), len(ayah.words))
            )
        for number, form in enumerate(forms, 1):
            where = "search form of word %s:%d" % (address, number)
            check_text(form, where)
            if not form:
                raise PackError("%s: %s is empty" % (_FILE, where))
            run(
                db,
                "INSERT INTO search_form VALUES (?, ?, ?, ?, ?)",
                "inserting " + where,
                (surah, ayah.number, number, kind, form),
            )


def check_text(value, where: str, file=_FILE) -> None:
    if not isinstance(value, str):
        raise PackError("%s: %s is not a string" % (file, where))
    if value.startswith("\ufeff"):
        raise PackError("%s: %s begins with U+FEFF" % (file, where))
    try:
        value.encode("utf-8", "strict")
    except UnicodeEncodeError as e:
        raise PackError(
            "%s: %s holds a lone surrogate at index %d" % (file, where, e.start)
        ) from None


def _check_foreign_keys(db) -> None:
    violations = run(db, "PRAGMA foreign_key_check", "checking foreign keys")
    tables = sorted({row[0] for row in violations.fetchall()})
    if not tables:
        return
    table = tables[0]
    address = _first_orphan(db, table)
    raise PackError(
        "%s: a row of %s at %s refers to a missing row" % (_FILE, table, address)
    )


def _first_orphan(db, table: str) -> str:
    if table not in _FOREIGN_KEYS:
        return "an unknown address"
    child, parent, key = _FOREIGN_KEYS[table]
    match = " AND ".join("p.%s = c.%s" % (k, c) for k, c in zip(key, child))
    row = run(
        db,
        "SELECT %s FROM %s AS c WHERE NOT EXISTS (SELECT 1 FROM %s AS p WHERE %s) "
        "ORDER BY %s LIMIT 1"
        % (", ".join("c." + c for c in child), table, parent, match, ", ".join(child)),
        "locating a foreign key violation in " + table,
    ).fetchone()
    return "an unknown address" if row is None else ":".join(str(n) for n in row)


def _kind_name(kind) -> str:
    return kind if kind in ("juz", "hizb", "rub", "page") else "(unknown kind)"


def run(db, sql: str, step: str, parameters=(), file=_FILE):
    try:
        return db.execute(sql, parameters)
    except (sqlite3.Error, ValueError, OverflowError) as e:
        raise PackError(
            "%s: %s failed (%s)" % (file, step, type(e).__name__)
        ) from None


def remove_partial(path: str) -> None:
    for name in (path,) + tuple(path + side for side in _SIDE_FILES):
        try:
            os.remove(name)
        except FileNotFoundError:
            pass
