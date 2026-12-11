"""An independent verifier of a timing pack directory (docs/CONTENT_PACKS.md,
"Format version 4"; W1b, D-221 (3)).

It shares no code with the writer (`timing_database`, `manifest`) beyond
`errors.py`: it holds its own copy of the format's DDL and recomputes every rule from
the stored rows. The text pack and the recitation pack the timing is bound to are
given as directories; their manifests and the two tables it needs (the text pack's
`ayah` and `word`, the recitation pack's `recitation` and `file`) are read here, after
their data files are checked against the hashes of their manifests. Problems name
addresses, numbers, field paths and file names only, never a text value.
"""

from __future__ import annotations

import hashlib
import json
import re
import sqlite3
from pathlib import Path

from .verify import (
    MANIFEST, Report, directory_problems, file_problems, header_problems,
    location_problems)
from .verify_manifest import (
    Fields, changelog_problems, files_problems, read_checked, review_problems,
    riwaya_problems, safe_name, sources_problems)

TIMING = "timing.sqlite"
FORMAT_VERSION = 4
RELEASE = "2016-11-24"

_MANIFEST_KEYS = (
    "format", "format_version", "id", "kind", "version", "changelog",
    "riwaya", "recitation_pack", "text_pack", "sources", "files", "counts",
    "reviews",
)
_PACK_ID = re.compile(r"[a-z0-9]+(-[a-z0-9]+)*")
_SURAH_KEY = re.compile(r"[1-9][0-9]*")
_COLUMNS = (
    ("surah", "INTEGER", 1, 1),
    ("ayah", "INTEGER", 1, 2),
    ("first_word", "INTEGER", 1, 3),
    ("last_word", "INTEGER", 1, 0),
    ("start_ms", "INTEGER", 1, 0),
    ("end_ms", "INTEGER", 1, 0),
)
_DDL = (
    "CREATE TABLE segment ( surah INTEGER NOT NULL, ayah INTEGER NOT NULL, "
    "first_word INTEGER NOT NULL, last_word INTEGER NOT NULL, start_ms "
    "INTEGER NOT NULL, end_ms INTEGER NOT NULL, PRIMARY KEY (surah, ayah, "
    "first_word) ) STRICT, WITHOUT ROWID")


def verify_timing_pack(directory, text_pack, recitation_pack, surahs) -> Report:
    """`text_pack` and `recitation_pack` are the directories of the packs the
    timing is bound to; the binding, every word and every file the rows name
    are checked against them. `surahs` is the number of surahs of the riwaya
    (114 for hafs): the text pack's digests are exactly that many."""
    directory = Path(directory)
    problems = []
    if not directory.is_dir():
        return Report(["the pack directory does not exist"], None, False)
    signed = directory_problems(directory, TIMING, problems)
    manifest = read_checked(directory / MANIFEST, problems, lambda found, issues: _manifest_problems(found, issues, surahs))
    if manifest is None:
        return Report(problems, None, signed)
    counts = manifest["counts"]
    location_problems(directory, manifest, problems)
    path = directory / TIMING
    if not path.is_file() or path.is_symlink():
        problems.append("timing.sqlite is missing")
        return Report(problems, counts, signed)
    file_problems(path, manifest["files"][0], problems)
    text = _text_pack(Path(text_pack), manifest, problems)
    recitation = _recitation_pack(Path(recitation_pack), manifest, problems)
    if header_problems(path, FORMAT_VERSION, problems):
        _database_problems(path, counts, text, recitation, problems)
    return Report(problems, counts, signed)


def _manifest_problems(manifest, problems, surahs):
    if not isinstance(manifest, dict):
        problems.append("manifest.json is not a JSON object")
        return
    if manifest.get("format") != "holyquran-pack":
        problems.append("manifest.format is not holyquran-pack")
    version = manifest.get("format_version")
    if type(version) is not int or version != FORMAT_VERSION:
        problems.append(
            "manifest.format_version is not %d, the format of a timing pack"
            % FORMAT_VERSION)
        return
    root = Fields(manifest, "manifest", problems)
    root.expect_keys(_MANIFEST_KEYS)
    kind = root.string("kind")
    if isinstance(kind, str) and kind != "timing":
        root.field_problem(
            "kind", "is not timing, the only kind of format %d" % FORMAT_VERSION)
    riwaya_problems(root, "timing")
    riwaya = root.value.get("riwaya")
    if isinstance(riwaya, str) and riwaya != "hafs":
        root.field_problem("riwaya", "is not hafs")
    root.string("id")
    root.positive("version")
    changelog_problems(root)
    _recitation_pack_problems(root.object("recitation_pack"), root)
    _text_pack_problems(root.object("text_pack"), surahs)
    sources_problems(root, "timing", ("timing",))
    _source_problems(root)
    files_problems(root, "timing", TIMING)
    counts = root.object("counts")
    if counts is not None:
        counts.expect_keys(("ayat", "segments"))
        counts.positive("ayat")
        counts.positive("segments")
    review_problems(root)


def _recitation_pack_problems(binding, root):
    if binding is None:
        return
    binding.expect_keys(("id", "version"))
    name = binding.string("id")
    if isinstance(name, str) and not _PACK_ID.fullmatch(name):
        binding.field_problem("id", "is not a pack id")
    elif isinstance(name, str) and root.value.get("id") != name + "-timing":
        root.field_problem("id", "is not recitation_pack.id and -timing")
    binding.positive("version")


def _text_pack_problems(binding, surahs):
    if binding is None:
        return
    binding.expect_keys(("id", "surah_sha256"))
    name = binding.string("id")
    if isinstance(name, str) and not _PACK_ID.fullmatch(name):
        binding.field_problem("id", "is not a pack id")
    digests = binding.object("surah_sha256")
    if digests is None:
        return
    numbers = set()
    for key in digests.value:
        if not _SURAH_KEY.fullmatch(key) or int(key) > surahs:
            digests.problem("has unknown field %s" % safe_name(key))
            continue
        digests.hash(key)
        numbers.add(int(key))
    if len(numbers) != surahs:
        digests.problem(
            "has %d of the keys 1 to %d" % (len(numbers), surahs))


def _source_problems(root):
    """The one source D-221 (3) allows: quran-align's release of 2016-11-24."""
    sources = root.value.get("sources")
    if not isinstance(sources, list) or not all(isinstance(s, dict) for s in sources):
        return
    if len(sources) != 1:
        root.field_problem("sources", "does not hold exactly one source")
    for index, source in enumerate(sources):
        where = Fields(source, "%s.sources[%d]" % (root.path, index), root.problems)
        for key, expected in (
                ("name", "quran-align"), ("registry_row", 6),
                ("version", RELEASE), ("trust_grade", "C")):
            if key in source and source[key] != expected:
                where.field_problem(key, "is not %s" % expected)
        if source.get("options") is not None:
            where.field_problem("options", "is not null")
        licence = source.get("licence")
        if isinstance(licence, dict):
            inner = Fields(licence, where.path + ".licence", root.problems)
            if licence.get("text") != "CC BY 4.0":
                inner.field_problem("text", "is not CC BY 4.0")
            notice = licence.get("notice")
            if not isinstance(notice, str) or not notice:
                inner.field_problem("notice", "is not the notice of the changes")
            if licence.get("allows_export") is not False:
                inner.field_problem("allows_export", "is not false")


def _sha256(path):
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1 << 20), b""):
            digest.update(block)
    return digest.hexdigest()


def _bound_manifest(directory, what, problems):
    """The other pack's manifest as a dict, with its data file's name and hash
    checked, or None."""
    try:
        manifest = json.loads((directory / MANIFEST).read_bytes().decode("utf-8"))
    except (OSError, ValueError):
        problems.append("the %s pack's manifest.json cannot be read" % what)
        return None
    files = manifest.get("files") if isinstance(manifest, dict) else None
    if not isinstance(files, list) or len(files) != 1 or not isinstance(
            files[0], dict):
        problems.append("the %s pack's manifest.json has no one data file" % what)
        return None
    return manifest


def _data_file(directory, manifest, what, problems):
    name = manifest["files"][0].get("name")
    path = directory / name if isinstance(name, str) and "/" not in name else None
    if path is None or not path.is_file() or path.is_symlink():
        problems.append("the %s pack's data file is missing" % what)
        return None
    if _sha256(path) != manifest["files"][0].get("sha256"):
        problems.append(
            "the %s pack's data file differs from the hash of its manifest" % what)
        return None
    return path


def _text_pack(directory, manifest, problems):
    """({(surah, ayah): set of word numbers}, ...) of the bound text pack, or None."""
    other = _bound_manifest(directory, "text", problems)
    if other is None:
        return None
    binding = manifest["text_pack"]
    if other.get("kind") != "text":
        problems.append("the text pack's manifest.kind is not text")
        return None
    if other.get("format_version") != 3:
        problems.append("the text pack's manifest.format_version is not 3")
    if other.get("id") != binding["id"]:
        problems.append("text_pack.id is not the id of the text pack")
    if other.get("surah_sha256") != binding["surah_sha256"]:
        problems.append("text_pack.surah_sha256 is not the text pack's surah_sha256")
    if other.get("riwaya") != manifest["riwaya"]:
        problems.append("the riwaya is not the text pack's")
    path = _data_file(directory, other, "text", problems)
    if path is None:
        return None
    try:
        connection = sqlite3.connect(
            path.resolve().as_uri() + "?mode=ro&immutable=1", uri=True)
        try:
            words = {}
            for surah, ayah in connection.execute(
                    "SELECT surah, number FROM ayah"):
                words[(surah, ayah)] = set()
            for surah, ayah, number in connection.execute(
                    "SELECT surah, ayah, number FROM word"):
                words[(surah, ayah)].add(number)
        finally:
            connection.close()
    except (sqlite3.Error, KeyError) as e:
        problems.append("the text pack's ayah and word tables cannot be read (%s)" % type(e).__name__)
        return None
    return words


def _recitation_pack(directory, manifest, problems):
    """The set of (surah, ayah) the bound recitation pack has a file for, or None."""
    other = _bound_manifest(directory, "recitation", problems)
    if other is None:
        return None
    binding = manifest["recitation_pack"]
    if other.get("kind") != "recitation":
        problems.append("the recitation pack's manifest.kind is not recitation")
        return None
    if other.get("id") != binding["id"]:
        problems.append("recitation_pack.id is not the id of the recitation pack")
    if other.get("version") != binding["version"]:
        problems.append("recitation_pack.version is not the version of the recitation pack")
    if other.get("riwaya") != manifest["riwaya"]:
        problems.append("the riwaya is not the recitation pack's")
    path = _data_file(directory, other, "recitation", problems)
    if path is None:
        return None
    try:
        connection = sqlite3.connect(
            path.resolve().as_uri() + "?mode=ro&immutable=1", uri=True)
        try:
            units = [row[0] for row in connection.execute(
                "SELECT unit FROM recitation")]
            files = {(s, a) for s, a in connection.execute(
                "SELECT surah, ayah FROM file WHERE part = 'ayah'")}
        finally:
            connection.close()
    except sqlite3.Error as e:
        problems.append("the recitation pack's tables cannot be read (%s)" % type(e).__name__)
        return None
    if units != ["ayah"]:
        problems.append("the recitation pack is not of unit ayah")
        return None
    return files


def _database_problems(path, counts, text, recitation, problems):
    try:
        connection = sqlite3.connect(
            path.resolve().as_uri() + "?mode=ro&immutable=1", uri=True)
    except sqlite3.Error as e:
        problems.append("timing.sqlite does not open (%s)" % type(e).__name__)
        return
    try:
        if _schema_problems(connection, problems):
            rows = connection.execute(
                "SELECT surah, ayah, first_word, last_word, start_ms, end_ms "
                "FROM segment ORDER BY surah, ayah, first_word").fetchall()
            _row_problems(rows, counts, text, recitation, problems)
    except sqlite3.Error as e:
        problems.append("timing.sqlite cannot be read (%s)" % type(e).__name__)
    finally:
        connection.close()


def _schema_problems(connection, problems):
    """False when the table or its columns differ, so that no row can be
    trusted to hold the types the format gives it."""
    if connection.execute("PRAGMA encoding").fetchone()[0] != "UTF-8":
        problems.append("timing.sqlite: PRAGMA encoding is not UTF-8")
    created = connection.execute(
        "SELECT name, sql FROM sqlite_schema WHERE type = 'table' "
        "AND substr(name, 1, 7) != 'sqlite_' ORDER BY rowid").fetchall()
    names = [name for name, _ in created]
    if names != ["segment"]:
        problems.append(
            "timing.sqlite: the tables are %s, not segment"
            % (", ".join(safe_name(name) for name in names) or "none"))
        return False
    sound = True
    kind, strict, without_rowid = connection.execute(
        "SELECT type, strict, wr FROM pragma_table_list "
        "WHERE schema = 'main' AND name = 'segment'").fetchone()
    if kind != "table" or strict != 1:
        problems.append("timing.sqlite: table segment is not STRICT")
        sound = False
    if without_rowid != 1:
        problems.append("timing.sqlite: table segment is not WITHOUT ROWID")
        sound = False
    found = [tuple(row) for row in connection.execute(
        'SELECT name, type, "notnull", pk, hidden FROM pragma_table_xinfo('
        "'segment') ORDER BY cid")]
    if found != [column + (0,) for column in _COLUMNS]:
        problems.append(
            "timing.sqlite: the columns of segment are not those of format 4")
        sound = False
    elif " ".join(created[0][1].split()) != _DDL:
        problems.append(
            "timing.sqlite: table segment is not created as format 4 gives it")
    for kind, name, sql in connection.execute(
            "SELECT type, name, sql FROM sqlite_schema "
            "WHERE type != 'table' ORDER BY rowid"):
        if not (kind == "index" and sql is None
                and name.startswith("sqlite_autoindex_")):
            problems.append(
                "timing.sqlite: sqlite_schema holds the %s %s, which format 4 "
                "has not" % (safe_name(kind), safe_name(name)))
    report = [row[0] for row in connection.execute("PRAGMA integrity_check")]
    if report != ["ok"]:
        problems.append(
            "timing.sqlite: PRAGMA integrity_check reports %d problems"
            % len(report))
    return sound


def _row_problems(rows, counts, text, recitation, problems):
    if counts["segments"] != len(rows):
        problems.append(
            "counts.segments is %d; the segment table holds %d"
            % (counts["segments"], len(rows)))
    ayat = {(row[0], row[1]) for row in rows}
    if counts["ayat"] != len(ayat):
        problems.append(
            "counts.ayat is %d; the segment table holds %d ayat"
            % (counts["ayat"], len(ayat)))
    previous = None
    for surah, ayah, first, last, start, end in rows:
        where = "segment %d:%d word %d" % (surah, ayah, first)
        address = (surah, ayah)
        if first < 1:
            problems.append("%s: first_word is not positive" % where)
        if last < first:
            problems.append("%s: last_word %d is before first_word" % (where, last))
        if start < 0:
            problems.append("%s: start_ms %d is negative" % (where, start))
        if end <= start:
            problems.append(
                "%s: end_ms %d is not after start_ms %d" % (where, end, start))
        if previous is not None and previous[0] == address:
            _order_problems(where, previous, (first, last, start, end), problems)
        previous = (address, first, last, start, end)
        if text is not None:
            if address not in text:
                problems.append("%s: the text pack has no such ayah" % where)
            elif first >= 1 and last >= first and not all(
                    word in text[address] for word in range(first, last + 1)):
                problems.append(
                    "%s: words %d to %d are not all words of the text pack"
                    % (where, first, last))
        if recitation is not None and address not in recitation:
            problems.append(
                "%s: the recitation pack has no file for the ayah" % where)


def _order_problems(where, previous, current, problems):
    _, _, previous_last, _, previous_end = previous
    first, _, start, _ = current
    if first <= previous_last:
        problems.append(
            "%s: starts at word %d, not after the previous segment's last "
            "word %d" % (where, first, previous_last))
    if start < previous_end:
        problems.append(
            "%s: start_ms %d is before the previous segment's end_ms %d"
            % (where, start, previous_end))
