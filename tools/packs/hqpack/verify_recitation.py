"""An independent verifier of a recitation pack directory (docs/CONTENT_PACKS.md,
"Recitation pack"; AU-13).

It shares no code with the writer (`recitation_database`, `manifest`) beyond
`errors.py`: it holds its own copy of the format's DDL and recomputes every rule
from the stored rows. The audio is not in the pack and is never read here: a row's
size and hash are checked for their shape, and a file hosted at `base_url` + `path`
is checked against them by whoever fetches it. Every address is checked against the
P5 ayah counts (`ayah_counts.read_ayah_counts`). Problems name file paths, numbers,
field paths and file names only.
"""

from __future__ import annotations

import re
import sqlite3
from pathlib import Path
from urllib.parse import urlsplit

from .verify import (
    MANIFEST, Report, directory_problems, file_problems, header_problems,
    location_problems)
from .verify_manifest import (
    Fields, changelog_problems, files_problems, read_checked, review_problems,
    riwaya_problems, safe_name, sources_problems)

RECITATION = "recitation.sqlite"
FORMAT_VERSION = 2

_MANIFEST_KEYS = (
    "format", "format_version", "id", "kind", "version", "changelog",
    "riwaya", "sources", "files", "counts", "reviews",
)
_HASH = re.compile(r"[0-9a-f]{64}")
_PATH = re.compile(r"[A-Za-z0-9._-]+(?:/[A-Za-z0-9._-]+)*")
_PARTS = ("surah", "ayah", "basmala", "istiadha")
_FILE_ROWS = "quality_kbps, part, surah, ayah, path, bytes, sha256, duration_ms"

_TABLES = (
    ("recitation", (
        ("reciter", "TEXT", 1, 0),
        ("style", "TEXT", 1, 0),
        ("unit", "TEXT", 1, 0),
        ("base_url", "TEXT", 1, 0),
    ), 0, "CREATE TABLE recitation ( reciter TEXT NOT NULL, style TEXT NOT "
         "NULL, unit TEXT NOT NULL CHECK (unit IN ('ayah','surah')), base_url "
         "TEXT NOT NULL ) STRICT"),
    ("file", (
        ("quality_kbps", "INTEGER", 1, 0),
        ("part", "TEXT", 1, 0),
        ("surah", "INTEGER", 0, 0),
        ("ayah", "INTEGER", 0, 0),
        ("path", "TEXT", 1, 1),
        ("bytes", "INTEGER", 1, 0),
        ("sha256", "TEXT", 1, 0),
        ("duration_ms", "INTEGER", 0, 0),
    ), 1, "CREATE TABLE file ( quality_kbps INTEGER NOT NULL CHECK "
          "(quality_kbps > 0), part TEXT NOT NULL CHECK (part IN "
          "('surah','ayah','basmala','istiadha')), surah INTEGER, ayah "
          "INTEGER, path TEXT NOT NULL, bytes INTEGER NOT NULL, sha256 TEXT "
          "NOT NULL, duration_ms INTEGER, PRIMARY KEY (path), UNIQUE "
          "(quality_kbps, part, surah, ayah) ) STRICT, WITHOUT ROWID"),
)


def verify_recitation_pack(directory, ayah_counts) -> Report:
    """`ayah_counts` is {surah: ayah count} for surahs 1 to n. A pack of unit
    `ayah` must give every ayah of the counts a file at each of its qualities."""
    directory = Path(directory)
    problems = []
    if not directory.is_dir():
        return Report(["the pack directory does not exist"], None, False)
    signed = directory_problems(directory, RECITATION, problems)
    manifest = read_checked(directory / MANIFEST, problems, _manifest_problems)
    if manifest is None:
        return Report(problems, None, signed)
    counts = manifest["counts"]
    location_problems(directory, manifest, problems)
    path = directory / RECITATION
    if not path.is_file() or path.is_symlink():
        problems.append("recitation.sqlite is missing")
        return Report(problems, counts, signed)
    file_problems(path, manifest["files"][0], problems)
    if header_problems(path, FORMAT_VERSION, problems):
        _database_problems(path, counts["files"], ayah_counts, problems)
    return Report(problems, counts, signed)


def _manifest_problems(manifest, problems):
    if not isinstance(manifest, dict):
        problems.append("manifest.json is not a JSON object")
        return
    if manifest.get("format") != "holyquran-pack":
        problems.append("manifest.format is not holyquran-pack")
    version = manifest.get("format_version")
    if type(version) is not int or version != FORMAT_VERSION:
        problems.append(
            "manifest.format_version is not %d, the format of a recitation pack"
            % FORMAT_VERSION)
        return
    root = Fields(manifest, "manifest", problems)
    root.expect_keys(_MANIFEST_KEYS)
    kind = root.string("kind")
    if isinstance(kind, str) and kind != "recitation":
        root.field_problem("kind", "is not recitation")
    riwaya_problems(root, "recitation")
    root.string("id")
    root.positive("version")
    changelog_problems(root)
    sources_problems(root, "recitation", ("recitation",))
    files_problems(root, "recitation", RECITATION)
    counts = root.object("counts")
    if counts is not None:
        counts.expect_keys(("files",))
        counts.positive("files")
    review_problems(root)


def _database_problems(path, listed, ayah_counts, problems):
    uri = path.resolve().as_uri() + "?mode=ro&immutable=1"
    try:
        connection = sqlite3.connect(uri, uri=True)
    except sqlite3.Error as e:
        problems.append("recitation.sqlite does not open (%s)" % type(e).__name__)
        return
    try:
        if _schema_problems(connection, problems):
            unit = _recitation_problems(connection.execute(
                "SELECT CAST(reciter AS BLOB), CAST(style AS BLOB), unit, "
                "CAST(base_url AS BLOB) FROM recitation").fetchall(), problems)
            rows = connection.execute(
                "SELECT %s FROM file ORDER BY path" % _FILE_ROWS).fetchall()
            _file_problems(rows, listed, unit, ayah_counts, problems)
    except sqlite3.Error as e:
        problems.append("recitation.sqlite cannot be read (%s)" % type(e).__name__)
    finally:
        connection.close()


def _schema_problems(connection, problems):
    """False when the tables or columns differ, so that no row can be trusted
    to hold the types the format gives it."""
    if connection.execute("PRAGMA encoding").fetchone()[0] != "UTF-8":
        problems.append("recitation.sqlite: PRAGMA encoding is not UTF-8")
    expected = [table[0] for table in _TABLES]
    created = connection.execute(
        "SELECT name, sql FROM sqlite_schema WHERE type = 'table' "
        "AND substr(name, 1, 7) != 'sqlite_' ORDER BY rowid").fetchall()
    listed = {row[0]: row[1:] for row in connection.execute(
        "SELECT name, type, strict, wr FROM pragma_table_list "
        "WHERE schema = 'main' AND substr(name, 1, 7) != 'sqlite_'")}
    names = [name for name, _ in created]
    if names != expected or sorted(listed) != sorted(expected):
        problems.append(
            "recitation.sqlite: the tables are %s, not %s"
            % (", ".join(safe_name(name) for name in names),
               ", ".join(expected)))
        return False
    sound = True
    for (name, columns, without_rowid, ddl), (_, sql) in zip(_TABLES, created):
        kind, strict, wr = listed[name]
        if kind != "table" or strict != 1:
            problems.append("recitation.sqlite: table %s is not STRICT" % name)
            sound = False
        if wr != without_rowid:
            problems.append(
                "recitation.sqlite: table %s is %sWITHOUT ROWID"
                % (name, "not " if without_rowid else ""))
            sound = False
        if not _column_problems(connection, name, columns, problems):
            sound = False
        elif " ".join(sql.split()) != ddl:
            problems.append(
                "recitation.sqlite: table %s is not created as format 2 gives "
                "it (its keys or CHECK differ)" % name)
    for kind, name, sql in connection.execute(
            "SELECT type, name, sql FROM sqlite_schema "
            "WHERE type != 'table' ORDER BY rowid"):
        if not (kind == "index" and sql is None
                and name.startswith("sqlite_autoindex_")):
            problems.append(
                "recitation.sqlite: sqlite_schema holds the %s %s, which "
                "format 2 has not" % (safe_name(kind), safe_name(name)))
    report = [row[0] for row in connection.execute("PRAGMA integrity_check")]
    if report != ["ok"]:
        problems.append(
            "recitation.sqlite: PRAGMA integrity_check reports %d problems"
            % len(report))
    return sound


def _column_problems(connection, table, columns, problems):
    found = [tuple(row) for row in connection.execute(
        'SELECT name, type, "notnull", pk, hidden FROM pragma_table_xinfo(?) '
        "ORDER BY cid", (table,))]
    if len(found) != len(columns):
        problems.append(
            "recitation.sqlite: table %s has %d columns, not %d"
            % (table, len(found), len(columns)))
        return False
    sound = True
    for index, (row, column) in enumerate(zip(found, columns)):
        if row != column + (0,):
            problems.append(
                "recitation.sqlite: table %s column %d is %s %s notnull %d pk "
                "%d hidden %d, not %s %s notnull %d pk %d hidden 0"
                % ((table, index + 1, safe_name(row[0]),
                    safe_name(row[1] or "-")) + row[2:] + column))
            sound = False
    return sound


def _recitation_problems(rows, problems):
    """The recitation's unit, or None when it is not readable."""
    if len(rows) != 1:
        problems.append("the recitation table holds %d rows, not 1" % len(rows))
        return None
    reciter, style, unit, base_url = rows[0]
    for column, data in (("reciter", reciter), ("style", style),
                         ("base_url", base_url)):
        text = _decoded(bytes(data), "recitation." + column, problems)
        if column == "base_url" and text is not None:
            reason = _base_url_problem(text)
            if reason:
                problems.append("recitation.base_url %s" % reason)
    return unit if unit in ("ayah", "surah") else None


def _decoded(data, where, problems):
    try:
        text = data.decode("utf-8")
    except UnicodeDecodeError as e:
        problems.append("%s is not UTF-8 (byte %d)" % (where, e.start))
        return None
    if not text:
        problems.append("%s is empty" % where)
    if "\ufeff" in text:
        problems.append("%s holds U+FEFF" % where)
    return text


def _base_url_problem(text):
    if not text.isascii() or not text.isprintable() or " " in text:
        return "is not a plain ASCII URL"
    try:
        url = urlsplit(text)
        host = url.hostname
        url.port
    except ValueError:
        return "is not a URL"
    if url.scheme != "https" or not host:
        return "is not an https URL with a host"
    if "@" in url.netloc:
        return "has a user"
    if url.query or url.fragment or "?" in text or "#" in text:
        return "has a query or fragment"
    if not url.path.endswith("/"):
        return "does not end with /"
    return None


def _file_problems(rows, listed, unit, ayah_counts, problems):
    if listed != len(rows):
        problems.append(
            "counts.files is %d; the file table holds %d" % (listed, len(rows)))
    seen = set()
    covered = {}
    qualities = set()
    for quality, part, surah, ayah, path, size, sha256, duration in rows:
        where = "file %s" % (safe_name(path) if _PATH.fullmatch(path)
                             else "with a path that is not valid")
        if not _PATH.fullmatch(path) or any(
                segment in (".", "..") for segment in path.split("/")):
            problems.append(
                "%s: the path is not segments of A-Z a-z 0-9 . _ - joined by "
                "/ without . or .. segments" % where)
        if size < 1:
            problems.append("%s: bytes %d is not positive" % (where, size))
        if not _HASH.fullmatch(sha256):
            problems.append("%s: sha256 is not lowercase hex SHA-256" % where)
        if duration is not None and duration < 1:
            problems.append(
                "%s: duration_ms %d is not positive" % (where, duration))
        qualities.add(quality)
        if part in ("basmala", "istiadha"):
            if surah is not None or ayah is not None:
                problems.append("%s: the %s file has a surah or ayah" % (where, part))
            if (quality, part) in seen:
                problems.append(
                    "%s: a second %s file at quality %d" % (where, part, quality))
            seen.add((quality, part))
            continue
        if unit is not None and part != unit:
            problems.append(
                "%s: a file of part %s in a recitation of unit %s" % (where, part, unit))
        _address_problems(where, part, surah, ayah, ayah_counts, problems)
        if part == "ayah" and surah is not None and ayah is not None:
            covered.setdefault(quality, set()).add((surah, ayah))
    if unit == "ayah":
        _coverage_problems(covered, qualities, ayah_counts, problems)


def _address_problems(where, part, surah, ayah, ayah_counts, problems):
    if surah is None or surah not in ayah_counts:
        problems.append(
            "%s: surah is not a surah of the ayah counts (1 to %d)"
            % (where, len(ayah_counts)))
        return
    if part == "surah":
        if ayah is not None:
            problems.append("%s: a surah file has an ayah" % where)
    elif part == "ayah":
        if ayah is None or not 1 <= ayah <= ayah_counts[surah]:
            problems.append(
                "%s: ayah is not an ayah of surah %d (1 to %d)"
                % (where, surah, ayah_counts[surah]))


def _coverage_problems(covered, qualities, ayah_counts, problems):
    every = {(s, a) for s, count in ayah_counts.items()
             for a in range(1, count + 1)}
    for quality in sorted(qualities):
        missing = every - covered.get(quality, set())
        if missing:
            first = min(missing)
            problems.append(
                "quality %d lacks %d of the %d ayat, the first being %d:%d"
                % (quality, len(missing), len(every), first[0], first[1]))
