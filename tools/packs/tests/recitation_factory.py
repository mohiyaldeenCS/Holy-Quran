"""Synthetic inputs for the recitation pack and catalogue tests: a folder of tiny files that are
whole MPEG audio Layer III by frame (valid headers, zero audio), the P5 counts of a made-up
three-surah edition, and a description. No real audio and no Quran text.
"""

from __future__ import annotations

import json
from collections import OrderedDict
from pathlib import Path

from hqpack import kfgqpc
from hqpack.kfgqpc_counts import encode_counts
from tests import mp3_factory

SURAHS = {"1": 3, "2": 2, "3": 4}  # nine synthetic ayat
BASE_URL = "https://audio.example.test/synthetic-folder/"
PACK_ID = "synthetic-recitation"
RECITER = "Synthetic reciter"
STYLE = "Synthetic style"


def mp3(tag: int, frames: int = 3) -> bytes:
    """MPEG 2 Layer III, 8 kbit/s, 24 kHz, mono: 24-byte frames; `tag` makes the file unique."""
    body = tag.to_bytes(4, "big")
    return b"".join(
        mp3_factory.frame(version="2", sample_rate=24000, kbps=8, mode="mono", body=body) for _ in range(frames)
    )


def counts_bytes(surahs=SURAHS) -> bytes:
    return encode_counts(
        OrderedDict(
            [
                (
                    "kfgqpc_file",
                    OrderedDict(
                        [
                            ("registry_row", kfgqpc.REGISTRY_ROW),
                            ("name", kfgqpc.FILE_NAME),
                            ("version", kfgqpc.VERSION),
                            ("sha256", "0" * 64),
                        ]
                    ),
                ),
                ("date", "2026-01-01"),
                ("surahs", OrderedDict(surahs)),
                ("total", sum(surahs.values())),
            ]
        )
    )


def names(surahs=SURAHS):
    return ["%03d%03d.mp3" % (int(s), a) for s, count in surahs.items() for a in range(1, count + 1)]


def write_folder(folder: Path, surahs=SURAHS) -> Path:
    folder.mkdir(parents=True)
    for number, name in enumerate(names(surahs), 1):
        (folder / name).write_bytes(mp3(number))
    return folder


def description(**replace) -> dict:
    document = {
        "id": PACK_ID,
        "version": 1,
        "changelog": [{"version": 1, "date": "2026-01-02", "summary": "Synthetic first version"}],
        "riwaya": "hafs",
        "reciter": RECITER,
        "style": STYLE,
        "quality_kbps": 8,
        "base_url": BASE_URL,
        "audio": "audio",
        "source": {
            "name": "Synthetic folder",
            "publisher": "Synthetic publisher",
            "url": "https://audio.example.test/",
            "version": "folder of 2026-01-01",
            "fetched_on": "2026-01-01",
            "trust_grade": "B",
            "licence": {"text": None, "permission_ref": "Synthetic permission paper", "allows_export": True},
        },
        "rights_complete": True,
        "reviews": [],
    }
    document.update(replace)
    return document


class Work:
    """A temporary folder holding `audio/`, `counts.json`, `recitation.json` and the output root `out/`."""

    def __init__(self, root: Path, surahs=SURAHS):
        self.root = root
        self.surahs = surahs
        self.audio = write_folder(root / "audio", surahs)
        self.counts = root / "counts.json"
        self.counts.write_bytes(counts_bytes(surahs))
        self.config = root / "recitation.json"
        self.config.write_text(json.dumps(description()), encoding="utf-8")
        self.out = root / "out"

    def rewrite_config(self, **replace) -> None:
        self.config.write_text(json.dumps(description(**replace)), encoding="utf-8")

    @property
    def pack(self) -> Path:
        return self.out / PACK_ID / "1"

    def args(self):
        return ["recitation", "--config", self.config, "--ayah-counts", self.counts, "--out", self.out]
