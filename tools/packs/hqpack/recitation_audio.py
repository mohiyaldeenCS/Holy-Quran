"""One folder of per-ayah MP3 files, as everyayah.com publishes a recitation, read into index rows.

A file is `SSSAAA.mp3`: three digits of surah, three of ayah. The folder must hold
exactly one file for every ayah of the reference counts (P5) and nothing else; each file
must be a whole MP3 (`mp3.check_frames`), not empty. Nothing is decoded, renamed,
re-encoded or skipped, and a gap is never filled: the first problems are reported and
the build stops. Messages name file names and numbers only.
"""

from __future__ import annotations

import os
import re
import stat
from dataclasses import dataclass
from pathlib import Path

from . import digest
from .errors import PackError
from .mp3 import BitrateMismatch, check_frames
from .verify_manifest import safe_name

_NAME = re.compile(r"([0-9]{3})([0-9]{3})\.mp3\Z")
_LISTED = 12


@dataclass(frozen=True)
class AudioFile:
    surah: int
    ayah: int
    path: str  # the file name, relative to the base URL
    bytes: int
    sha256: str


def audio_name(surah: int, ayah: int) -> str:
    return "%03d%03d.mp3" % (surah, ayah)


def read_audio_folder(folder, ayah_counts, kbps) -> list:
    """The `AudioFile` of every ayah, in mushaf order; `ayah_counts` is {surah: ayah count}.
    Every frame of every file must be at the constant bit rate `kbps`; variable bit rate is refused."""
    folder = Path(folder)
    if not folder.is_dir():
        raise PackError("the audio folder does not exist or is not a folder")
    expected = {audio_name(s, a): (s, a) for s, count in ayah_counts.items() for a in range(1, count + 1)}
    found = {}
    extra = []
    for entry in sorted(os.listdir(folder)):
        if entry not in expected:
            extra.append(entry)
            continue
        found[entry] = folder / entry
    if extra:
        raise PackError(_report("%d unexpected entries in the audio folder" % len(extra), [safe_name(n) for n in extra]))
    missing = [name for name in expected if name not in found]
    if missing:
        raise PackError(
            _report("%d of %d ayat have no file in the audio folder" % (len(missing), len(expected)), missing)
        )
    files = []
    wrong_rate = []
    for name, (surah, ayah) in expected.items():
        try:
            files.append(_read(found[name], name, surah, ayah, kbps))
        except BitrateMismatch as error:
            wrong_rate.append("%s (%s)" % (name, "%d kbit/s" % error.found_kbps))
    if wrong_rate:
        raise PackError(
            _report("%d of %d files are not at the declared %d kbit/s" % (len(wrong_rate), len(expected), kbps), wrong_rate)
        )
    return files


def listing_sha256(files) -> str:
    """SHA-256 of the index as text: one line `path TAB bytes TAB sha256 LF` per file, sorted by path.
    It stands for the folder as the manifest's source `file_sha256`."""
    lines = "".join("%s\t%d\t%s\n" % (f.path, f.bytes, f.sha256) for f in sorted(files, key=lambda f: f.path))
    return digest.sha256_bytes(lines.encode("ascii"))


def _read(path, name, surah, ayah, kbps):
    try:
        mode = os.lstat(path).st_mode
    except OSError:
        raise PackError("%s cannot be read" % name) from None
    if not stat.S_ISREG(mode):
        raise PackError("%s is not a regular file" % name)
    try:
        data = path.read_bytes()
    except OSError:
        raise PackError("%s cannot be read" % name) from None
    if not data:
        raise PackError("%s is empty" % name)
    try:
        check_frames(data, kbps)
    except BitrateMismatch:
        raise
    except PackError as error:
        raise PackError("%s is not an MP3 file: %s" % (name, error)) from None
    return AudioFile(surah, ayah, name, len(data), digest.sha256_bytes(data))


def _report(headline, names):
    shown = ", ".join(names[:_LISTED])
    return "%s: %s%s" % (headline, shown, ", ..." if len(names) > _LISTED else "")
