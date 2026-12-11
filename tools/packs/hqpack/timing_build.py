"""A quran-align timing file to a verified, unsigned timing pack (W1b, D-221 (3)).

Order: the description, the base pack, the recitation pack and the inputs are read
and checked first; the Tanzil words are mapped to the base pack's KFGQPC words and the
timing is re-indexed onto them (`word_map`, whose every problem stops the build unless
`word_boundaries.json` or the dropped list approves it in advance); then every timed
ayah is checked against the base pack's `word` table and the recitation pack's files; the
rows are written in a temporary folder and read back; the manifest is written; the
independent verifier runs; and only then is the pack moved to `<out>/<id>/<version>/`
with its report beside it. Any failure leaves nothing behind. Nothing is guessed: a
timing that does not fit stops. The base pack's ayah text serves as the KFGQPC witness
of the map because format 3 stores it as KFGQPC publishes it.
"""

from __future__ import annotations

import json
import os
import shutil
import sqlite3
import tempfile
from collections import OrderedDict
from contextlib import closing
from dataclasses import dataclass
from pathlib import Path

from . import digest, word_map
from .database import require_sqlite
from .errors import PackError
from .kfgqpc import KfgqpcAya
from .known_differences import presentation, read_table
from .manifest import build_timing_manifest, encode_manifest, source_entry
from .profiles import PROFILES
from .quran_align import END_BEFORE_START, OVERLAP, ZERO_LENGTH, read_timing
from .recitation_database import read_stored_recitation
from .source_checks import check_structure
from .tanzil_metadata import read_tanzil_metadata
from .tanzil_text import read_tanzil_text
from .timing_config import read_timing_config
from .timing_database import read_stored_segments, write_timing_database
from .verify import verify_pack
from .verify_recitation import verify_recitation_pack
from .verify_timing import verify_timing_pack
from .word_boundaries import Boundaries, read_boundaries, read_dropped

TIMING_FILE = "timing.sqlite"
MANIFEST_FILE = "manifest.json"
REPORT_SUFFIX = ".timing-report.json"
REPORT_FORMAT = "holyquran-timing-report"
REPORT_VERSION = 1
SOURCE_NAME = "quran-align"
QURAN_ALIGN_ROW = 6  # docs/SOURCES.md, "Ayah and word timing"
QURAN_ALIGN_RELEASE = "2016-11-24"
RIWAYA = "hafs"
LICENCE_TEXT = "CC BY 4.0"
LICENCE_NOTICE = (
    "Changed from the original: the word numbers of quran-align, which counts the words of Tanzil's text, "
    "are re-indexed onto the words of the KFGQPC text of the text pack; the ayat listed as dropped and the "
    "segments with defective times are left out."
)


@dataclass(frozen=True)
class TimingBuildResult:
    directory: Path
    report: Path
    sqlite_version: str
    ayat: int
    segments: int
    timing_sha256: str
    manifest_sha256: str
    report_sha256: str
    lines: tuple  # the counts and problems of the map and the re-indexing, ASCII


@dataclass(frozen=True)
class _TextPack:
    id: str
    surah_sha256: dict
    ayat: list  # (surah, ayah, text) in order
    ayah_counts: dict
    words: dict  # (surah, ayah) -> number of rows of `word`
    manifest_sha256: str


def build_timing_pack(
    config_path, timing_path, text_path, metadata_path, text_pack, table_path, boundaries_path, dropped_path,
    recitation_pack, out_root,
):
    sqlite_version = require_sqlite(TIMING_FILE)
    config = read_timing_config(config_path)
    table_bytes = _read(table_path, "the table of known differences")
    table = read_table(table_bytes)
    base = _read_text_pack(Path(text_pack), presentation(table))
    recitation_id, recitation_version, recitation_manifest = _read_recitation_pack(
        Path(recitation_pack), base.ayah_counts
    )
    pack_id = recitation_id + "-timing"
    out_root = Path(out_root)
    destination = out_root / pack_id / str(config.version)
    report_path = destination.parent / (destination.name + REPORT_SUFFIX)
    for path in (destination, report_path):
        if os.path.lexists(str(path)):
            raise PackError("%s exists; a pack version is never rebuilt in place" % path)

    profile = PROFILES[RIWAYA]
    text_bytes = _read(text_path, "the Tanzil text")
    metadata_bytes = _read(metadata_path, "the Tanzil metadata")
    timing_bytes = _read(timing_path, "the timing file")
    boundaries_bytes = _read(boundaries_path, "word_boundaries.json")
    dropped_bytes = _read(dropped_path, "the dropped list")
    text = read_tanzil_text(text_bytes)
    metadata = read_tanzil_metadata(metadata_bytes)
    check_structure(profile, text, metadata)
    boundaries = read_boundaries(boundaries_bytes)
    folder = Path(timing_path).stem
    dropped = read_dropped(dropped_bytes).get(folder, frozenset())
    timings = read_timing(timing_bytes, profile, metadata)

    witness = [KfgqpcAya(i, s, a, 0, 0, t, "") for i, (s, a, t) in enumerate(base.ayat, 1)]
    maps, map_problems, map_counts = word_map.map_words(text, witness, table, boundaries)
    unmapped = frozenset(entry.address for entry in boundaries.unmapped)
    timed, timing_problems, timing_counts = word_map.reindex(timings, maps, unmapped, dropped)
    problems = map_problems + timing_problems
    if problems:
        raise PackError(
            "the timing cannot be put on the base pack's words: " + "; ".join(word_map.problem_lines(problems))
        )
    rows = _rows(timed, maps, base)

    created_root = not out_root.exists()
    out_root.mkdir(parents=True, exist_ok=True)
    work = Path(tempfile.mkdtemp(prefix=".build-", dir=str(out_root)))
    moved = False
    try:
        directory = work / pack_id / str(config.version)
        directory.mkdir(parents=True)
        path = directory / TIMING_FILE
        write_timing_database(path, rows)
        if read_stored_segments(path) != sorted(rows):
            raise PackError("timing.sqlite: the stored segments differ from the re-indexed timing")
        timing_sha256 = digest.sha256_file(path)
        ayat = len({row[:2] for row in rows})
        manifest_bytes = encode_manifest(
            build_timing_manifest(
                pack_id=pack_id,
                version=config.version,
                changelog=config.changelog,
                riwaya=RIWAYA,
                recitation_pack={"id": recitation_id, "version": recitation_version},
                text_pack={"id": base.id, "surah_sha256": base.surah_sha256},
                sources=[_source(config, digest.sha256_bytes(timing_bytes))],
                timing_sha256=timing_sha256,
                timing_bytes=path.stat().st_size,
                ayat=ayat,
                segments=len(rows),
                surahs=profile.surahs,
                reviews=config.reviews,
            )
        )
        (directory / MANIFEST_FILE).write_bytes(manifest_bytes)
        verified = verify_timing_pack(directory, Path(text_pack), Path(recitation_pack), profile.surahs)
        if verified.problems:
            raise PackError("the built pack fails verification: " + "; ".join(verified.problems[:20]))
        report_bytes = _encode_report(
            _report(
                pack_id, config.version, ayat, len(rows), boundaries, dropped, timings, timed, map_counts, timing_counts,
                OrderedDict(
                    [
                        ("timing_sha256", digest.sha256_bytes(timing_bytes)),
                        ("tanzil_text_sha256", digest.sha256_bytes(text_bytes)),
                        ("tanzil_metadata_sha256", digest.sha256_bytes(metadata_bytes)),
                        ("table_sha256", digest.sha256_bytes(table_bytes)),
                        ("boundaries_sha256", boundaries.sha256),
                        ("dropped_sha256", digest.sha256_bytes(dropped_bytes)),
                        ("text_pack_manifest_sha256", base.manifest_sha256),
                        ("recitation_pack_manifest_sha256", recitation_manifest),
                    ]
                ),
            )
        )
        destination.parent.mkdir(parents=True, exist_ok=True)
        _move_into_place(work, directory, destination, report_bytes, report_path)
        moved = True
    finally:
        shutil.rmtree(str(work), ignore_errors=True)
        if not moved:
            _remove_empty_parents(destination, out_root, created_root)
    return TimingBuildResult(
        directory=destination,
        report=report_path,
        sqlite_version=sqlite_version,
        ayat=ayat,
        segments=len(rows),
        timing_sha256=timing_sha256,
        manifest_sha256=digest.sha256_bytes(manifest_bytes),
        report_sha256=digest.sha256_bytes(report_bytes),
        lines=tuple(_lines(map_counts, timing_counts)),
    )


def _read(path, what):
    try:
        return Path(path).read_bytes()
    except OSError:
        raise PackError("%s cannot be read (%s)" % (what, path)) from None


def _read_text_pack(directory, rules):
    """The base pack's inputs to the map, once the pack verifies."""
    report = verify_pack(directory, presentation=rules)
    if report.problems:
        raise PackError("the text pack %s fails verification: %s" % (directory, "; ".join(report.problems[:20])))
    manifest_bytes = _read(directory / MANIFEST_FILE, "the text pack's manifest")
    manifest = json.loads(manifest_bytes)
    if manifest["kind"] != "text" or manifest["format_version"] != 3:
        raise PackError("the text pack is not a format 3 text pack")
    if manifest["riwaya"] != RIWAYA:
        raise PackError("the text pack is not of the %s riwaya" % RIWAYA)
    uri = (directory / "text.sqlite").resolve().as_uri() + "?mode=ro&immutable=1"
    try:
        with closing(sqlite3.connect(uri, uri=True)) as db:
            ayat = [
                (s, a, bytes(t).decode("utf-8"))
                for s, a, t in db.execute("SELECT surah, number, CAST(text AS BLOB) FROM ayah ORDER BY surah, number")
            ]
            ayah_counts = dict(db.execute("SELECT number, ayah_count FROM surah ORDER BY number"))
            words = {(s, a): n for s, a, n in db.execute("SELECT surah, ayah, count(*) FROM word GROUP BY surah, ayah")}
    except (sqlite3.Error, UnicodeDecodeError) as e:
        raise PackError("text.sqlite: reading the base pack failed (%s)" % type(e).__name__) from None
    return _TextPack(
        manifest["id"], manifest["surah_sha256"], ayat, ayah_counts, words, digest.sha256_bytes(manifest_bytes)
    )


def _read_recitation_pack(directory, ayah_counts):
    """(id, version, the manifest's SHA-256) of a recitation pack of unit ayah that verifies, so that
    it holds a file for every ayah of the base pack."""
    report = verify_recitation_pack(directory, ayah_counts)
    if report.problems:
        raise PackError("the recitation pack %s fails verification: %s" % (directory, "; ".join(report.problems[:20])))
    manifest_bytes = _read(directory / MANIFEST_FILE, "the recitation pack's manifest")
    manifest = json.loads(manifest_bytes)
    if manifest["riwaya"] != RIWAYA:
        raise PackError("the recitation pack is not of the %s riwaya" % RIWAYA)
    stored = read_stored_recitation(directory / "recitation.sqlite")
    if stored.unit != "ayah":
        raise PackError("the recitation pack is of unit %s; a timing pack needs one file per ayah" % stored.unit)
    return manifest["id"], manifest["version"], digest.sha256_bytes(manifest_bytes)


def _rows(timed, maps, base):
    """The segment rows; stops where a timed ayah's words differ from the base pack's."""
    rows = []
    for address in sorted(timed):
        segments = timed[address].segments
        if not segments:
            continue
        if maps[address].words != base.words.get(address):
            raise PackError(
                "hafs:%d:%d: the map has %d KFGQPC words, the base pack's word table %s"
                % (address + (maps[address].words, base.words.get(address)))
            )
        rows.extend((*address, s.first_word, s.last_word, s.start_ms, s.end_ms) for s in segments)
    if not rows:
        raise PackError("no ayah has word timing; there is nothing to pack")
    return rows


def _source(config, file_sha256):
    source = config.source
    return source_entry(
        role="timing",
        registry_row=QURAN_ALIGN_ROW,
        name=SOURCE_NAME,
        publisher=source["publisher"],
        url=source["url"],
        version=QURAN_ALIGN_RELEASE,
        fetched_on=source["fetched_on"],
        file_sha256=file_sha256,
        trust_grade="C",
        options=None,
        licence={"text": LICENCE_TEXT, "permission_ref": None, "notice": LICENCE_NOTICE, "allows_export": False},
    )


def _report(pack_id, version, ayat, segments, boundaries, dropped, timings, timed, map_counts, timing_counts, inputs):
    left_out = OrderedDict((kind, 0) for kind in (END_BEFORE_START, OVERLAP, ZERO_LENGTH))
    for address in timed:
        for segment in timings[address].segments:
            for kind in segment.defects:
                left_out[kind] += 1
    dropped_ayat = {}
    for address, kind in sorted(dropped):
        dropped_ayat.setdefault(kind, []).append("hafs:%d:%d" % address)
    return OrderedDict(
        [
            ("format", REPORT_FORMAT),
            ("version", REPORT_VERSION),
            ("pack", OrderedDict([("id", pack_id), ("version", version), ("ayat", ayat), ("segments", segments)])),
            ("inputs", inputs),
            ("map_counts", map_counts),
            ("timing_counts", timing_counts),
            (
                "joins_applied",
                [
                    OrderedDict([("id", j.id), ("address", "hafs:%d:%d" % j.address), ("kfgqpc_word", j.word)])
                    for j in boundaries.joins
                ],
            ),
            ("dropped_ayat", OrderedDict(sorted(dropped_ayat.items()))),
            ("left_out_segments", left_out),
        ]
    )


def _encode_report(report):
    data = (json.dumps(report, indent=2) + "\n").encode("ascii")
    return data


def _lines(map_counts, timing_counts):
    return [
        "word map: " + ", ".join("%s %d" % (k.replace("_", " "), v) for k, v in map_counts.items()),
        "timing: " + ", ".join("%s %d" % (k.replace("_", " "), v) for k, v in timing_counts.items()),
    ]


def _move_into_place(work, directory, destination, report_bytes, report_path):
    """Links the report into place, then moves the pack, so that no pack is ever without its report."""
    staged = work / report_path.name
    staged.write_bytes(report_bytes)
    try:
        os.link(str(staged), str(report_path))
    except FileExistsError:
        raise PackError("%s exists; a pack version is never rebuilt in place" % report_path) from None
    try:
        os.rename(str(directory), str(destination))
    except BaseException:
        report_path.unlink()
        raise


def _remove_empty_parents(destination, out_root, created_root):
    """What a failed build leaves is nothing: the id folder if it holds nothing, and the output root if this build made it."""
    for folder in (destination.parent, out_root if created_root else None):
        if folder is None:
            return
        try:
            folder.rmdir()
        except FileNotFoundError:
            continue
        except OSError:
            return
