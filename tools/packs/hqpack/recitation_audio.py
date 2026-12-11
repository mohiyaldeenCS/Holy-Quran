"""One folder of per-ayah MP3 files, as everyayah.com publishes a recitation, read into index rows.

A file is `SSSAAA.mp3`: three digits of surah, three of ayah. The folder must hold
exactly one file for every ayah of the reference counts (P5) and nothing else; each file
must be a whole MP3 (`mp3.measure_frames`), not empty. Nothing is decoded, renamed,
re-encoded or skipped, and a gap is never filled: the first problems are reported and
the build stops.

The quality is measured, not trusted (D-213): a file's rate is the mean of its audio
frames' header bit rates, rounded down to whole kbit/s, and the declared quality must equal
the lowest file rate in the folder. Constant, variable and changing rates are all accepted. A file may hold one of the
three irregularities of D-217 and D-218, never more than one (leading bytes that are the tail of a cut frame, one
mid-file `TAG` block, a truncated last frame); the file is indexed whole and unchanged and the build lists it (the release compares the list with the committed one, D-220). Messages name file names and numbers only.
"""

from __future__ import annotations

import os
import re
import stat
from dataclasses import dataclass
from pathlib import Path
from typing import Optional

from . import digest
from .errors import PackError
from .mp3 import measure_frames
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
    kbps: int  # the mean header bit rate of the audio frames, rounded down
    variable: bool  # whether the frames' header bit rates differ
    lead_in_bytes: int  # leading bytes that are not audio (D-217); 0 for none
    inner_tag_offset: Optional[int]  # the byte offset of the one mid-file TAG block (D-217), or None
    truncated_tail_bytes: int  # the bytes of a truncated last frame, not audio (D-218); 0 for none


@dataclass(frozen=True)
class AudioFolder:
    files: list
    quality_kbps: int  # the lowest file rate

    def rate_counts(self):
        """((whole kbit/s, number of files), ...), lowest rate first."""
        counts = {}
        for f in self.files:
            counts[f.kbps] = counts.get(f.kbps, 0) + 1
        return tuple(sorted(counts.items()))

    def variable_files(self):
        return [f for f in self.files if f.variable]

    def irregular_files(self):
        """The files that used a rule of D-217 or D-218, in mushaf order."""
        return [
            f for f in self.files if f.lead_in_bytes or f.inner_tag_offset is not None or f.truncated_tail_bytes
        ]


def audio_name(surah: int, ayah: int) -> str:
    return "%03d%03d.mp3" % (surah, ayah)


def read_audio_folder(folder, ayah_counts, declared_kbps) -> AudioFolder:
    """The `AudioFile` of every ayah, in mushaf order; `ayah_counts` is {surah: ayah count}.
    `declared_kbps` must equal the lowest file rate; a description is refused, never adjusted."""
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
    files = [_read(found[name], name, surah, ayah) for name, (surah, ayah) in expected.items()]
    lowest = min(f.kbps for f in files)
    if lowest != declared_kbps:
        slowest = ["%s (%d kbit/s)" % (f.path, f.kbps) for f in files if f.kbps == lowest]
        raise PackError(
            _report(
                "the declared quality_kbps %d is not the lowest file rate: the measured minimum is %d kbit/s, "
                "in %d of %d files" % (declared_kbps, lowest, len(slowest), len(files)),
                slowest,
            )
        )
    return AudioFolder(files, lowest)


def listing_sha256(files) -> str:
    """SHA-256 of the index as text: one line `path TAB bytes TAB sha256 LF` per file, sorted by path.
    It stands for the folder as the manifest's source `file_sha256`."""
    lines = "".join("%s\t%d\t%s\n" % (f.path, f.bytes, f.sha256) for f in sorted(files, key=lambda f: f.path))
    return digest.sha256_bytes(lines.encode("ascii"))


def _read(path, name, surah, ayah):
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
        measure = measure_frames(data)
    except PackError as error:
        raise PackError("%s is not an MP3 file: %s" % (name, error)) from None
    return AudioFile(
        surah,
        ayah,
        name,
        len(data),
        digest.sha256_bytes(data),
        measure.kbps,
        measure.variable,
        measure.lead_in_bytes,
        measure.inner_tag_offset,
        measure.truncated_tail_bytes,
    )


def _report(headline, names):
    shown = ", ".join(names[:_LISTED])
    return "%s: %s%s" % (headline, shown, ", ..." if len(names) > _LISTED else "")
