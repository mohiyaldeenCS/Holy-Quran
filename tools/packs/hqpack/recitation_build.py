"""A folder of per-ayah MP3 files to a verified, unsigned recitation pack (AU-13).

Order: the description, the P5 counts and the output are checked first; then the
folder is read (every ayah of the counts has one file, a whole MP3, and nothing
else is there); the index is written in a temporary folder and read back; the
manifest is written; the independent verifier runs; and only then is the pack
moved to `<out>/<id>/<version>/`. Any failure leaves nothing behind. The audio is
neither copied nor changed: the pack holds its names, sizes and hashes. Signing is
a separate step.
"""

from __future__ import annotations

import os
import shutil
import tempfile
from dataclasses import dataclass
from pathlib import Path

from . import digest
from .ayah_counts import read_ayah_counts
from .database import require_sqlite
from .errors import PackError
from .manifest import build_recitation_manifest, encode_manifest, source_entry
from .recitation_audio import listing_sha256, read_audio_folder
from .recitation_config import read_recitation_config
from .recitation_database import read_stored_recitation, write_recitation_database
from .verify_recitation import verify_recitation_pack

RECITATION_FILE = "recitation.sqlite"
MANIFEST_FILE = "manifest.json"
AUDIO_REGISTRY_ROW = 7  # docs/SOURCES.md, "Audio recordings"


@dataclass(frozen=True)
class RecitationBuildResult:
    directory: Path
    sqlite_version: str
    files: int
    audio_bytes: int
    quality_kbps: int
    rate_counts: tuple  # ((whole kbit/s, number of files), ...), lowest first
    variable_files: tuple  # ((name, mean kbit/s), ...) of the files whose frame rates differ
    irregular_files: tuple  # ((name, lead-in bytes, mid-file TAG offset or None, truncated tail bytes), ...), D-217, D-218
    recitation_sha256: str
    manifest_sha256: str
    listing_sha256: str


def build_recitation_pack(config_path, ayah_counts_path, out_root):
    sqlite_version = require_sqlite(RECITATION_FILE)
    config = read_recitation_config(config_path)
    ayah_counts = read_ayah_counts(_read(ayah_counts_path, "the ayah counts"))
    out_root = Path(out_root)
    destination = out_root / config.pack_id / str(config.version)
    if destination.exists():
        raise PackError("%s exists; a pack version is never rebuilt in place" % destination)
    folder = read_audio_folder(config.audio, ayah_counts, config.quality_kbps)
    files = folder.files
    listing = listing_sha256(files)

    created_root = not out_root.exists()
    out_root.mkdir(parents=True, exist_ok=True)
    work = Path(tempfile.mkdtemp(prefix=".build-", dir=str(out_root)))
    moved = False
    try:
        directory = work / config.pack_id / str(config.version)
        directory.mkdir(parents=True)
        path = directory / RECITATION_FILE
        write_recitation_database(path, config.reciter, config.style, config.base_url, config.quality_kbps, files)
        _read_back(path, config, files)
        recitation_sha256 = digest.sha256_file(path)
        manifest_bytes = encode_manifest(
            build_recitation_manifest(
                pack_id=config.pack_id,
                version=config.version,
                changelog=config.changelog,
                riwaya=config.riwaya,
                sources=[_source(config, listing)],
                recitation_sha256=recitation_sha256,
                recitation_bytes=path.stat().st_size,
                files=len(files),
                reviews=config.reviews,
            )
        )
        (directory / MANIFEST_FILE).write_bytes(manifest_bytes)
        report = verify_recitation_pack(directory, ayah_counts)
        if report.problems:
            raise PackError("the built pack fails verification: " + "; ".join(report.problems[:20]))
        destination.parent.mkdir(parents=True, exist_ok=True)
        os.rename(str(directory), str(destination))
        moved = True
    finally:
        shutil.rmtree(str(work), ignore_errors=True)
        if not moved:
            _remove_empty_parents(destination, out_root, created_root)
    return RecitationBuildResult(
        directory=destination,
        sqlite_version=sqlite_version,
        files=len(files),
        audio_bytes=sum(f.bytes for f in files),
        quality_kbps=config.quality_kbps,
        rate_counts=folder.rate_counts(),
        variable_files=tuple((f.path, f.kbps) for f in folder.variable_files()),
        irregular_files=tuple(
            (f.path, f.lead_in_bytes, f.inner_tag_offset, f.truncated_tail_bytes) for f in folder.irregular_files()
        ),
        recitation_sha256=recitation_sha256,
        manifest_sha256=digest.sha256_bytes(manifest_bytes),
        listing_sha256=listing,
    )


def _read(path, what):
    try:
        return Path(path).read_bytes()
    except OSError:
        raise PackError("%s cannot be read (%s)" % (what, path)) from None


def _read_back(path, config, files):
    """Every stored text is the bytes of the text that was written, and every row the file it indexes."""
    stored = read_stored_recitation(path)
    if (stored.reciter, stored.style, stored.base_url) != tuple(
        value.encode("utf-8") for value in (config.reciter, config.style, config.base_url)
    ):
        raise PackError("recitation.sqlite: the stored recitation differs from the description")
    expected = [
        (config.quality_kbps, "ayah", f.surah, f.ayah, f.path, f.bytes, f.sha256, None)
        for f in sorted(files, key=lambda f: f.path)
    ]
    if stored.files != expected:
        raise PackError("recitation.sqlite: the stored files differ from the folder's files")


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


def _source(config, listing):
    source = config.source
    return source_entry(
        role="recitation",
        registry_row=AUDIO_REGISTRY_ROW,
        name=source["name"],
        publisher=source["publisher"],
        url=source["url"],
        version=source["version"],
        fetched_on=source["fetched_on"],
        file_sha256=listing,
        trust_grade=source["trust_grade"],
        options=None,
        licence={
            "text": source["licence"]["text"],
            "permission_ref": source["licence"]["permission_ref"],
            "notice": None,
            "allows_export": source["licence"]["allows_export"],
        },
    )
