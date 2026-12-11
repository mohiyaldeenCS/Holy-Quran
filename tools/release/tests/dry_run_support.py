"""Synthetic stand-ins for the dry run of text-pack.sh. Not Quran text.

    dry_run_support.py sources FOLDER   writes FOLDER/src (laid out as
                                        fetch_sources.py lays out its output) and
                                        FOLDER/sources.json (pins of those files)
    dry_run_support.py pack ARGS...     runs tools/packs/pack.py with the "hafs"
                                        profile shaped like the synthetic source

Only the dry run uses it: the real script runs tools/packs/pack.py itself.
"""

import dataclasses
import hashlib
import json
import shutil
import sys
import tempfile
from pathlib import Path
from unittest import mock

PACKS = Path(__file__).resolve().parents[2] / "packs"
sys.path.insert(0, str(PACKS))

import synthetic_source as synthetic  # noqa: E402
from hqpack.cli import main as pack_main  # noqa: E402
from hqpack.profiles import PROFILES  # noqa: E402
from tests.build_support import synthetic_kfgqpc_font, synthetic_table_document  # noqa: E402

KFGQPC_SOURCE = "kfgqpc-hafs"
FONT_NAME = "uthmanic_hafs_v20.ttf"


def _sha(data):
    return hashlib.sha256(data).hexdigest()


def write_sources(folder):
    folder = Path(folder)
    src = folder / "src"
    work = Path(tempfile.mkdtemp())
    try:
        synthetic.write_synthetic_kfgqpc_source(work, witness=True)
        font = synthetic_kfgqpc_font()
        parts = {
            (KFGQPC_SOURCE, "data/" + synthetic.KFGQPC_FILE): (work / synthetic.KFGQPC_FILE).read_bytes(),
            (KFGQPC_SOURCE, "data/" + synthetic.KFGQPC_README_FILE): (work / synthetic.KFGQPC_README_FILE).read_bytes(),
            (KFGQPC_SOURCE, "font/" + FONT_NAME): font,
            ("tanzil-text", "quran-uthmani.xml"): (work / synthetic.TEXT_FILE).read_bytes(),
            ("tanzil-metadata", "quran-data.xml"): (work / synthetic.METADATA_FILE).read_bytes(),
        }
    finally:
        shutil.rmtree(work)
    for (source, name), data in parts.items():
        path = src / source / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(data)
    members = [
        {"path": name, "out": name, "size": len(data), "sha256": _sha(data)}
        for (source, name), data in parts.items()
        if source == KFGQPC_SOURCE
    ]
    pins = {
        "format": 1,
        "sources": [
            {
                "id": KFGQPC_SOURCE,
                "kind": "zip",
                "url": "https://example.invalid/synthetic/kfgqpc.zip",
                "members": members,
            },
            _file_pin(parts, "tanzil-text", "quran-uthmani.xml", "https://example.invalid/synthetic/text?marks=true&sajdah=true&outType=xml&agree=true"),
            _file_pin(parts, "tanzil-metadata", "quran-data.xml", "https://example.invalid/synthetic/metadata"),
        ],
    }
    (folder / "known_differences.json").write_text(json.dumps(synthetic_table_document(), indent=2) + "\n", encoding="ascii")
    (folder / "sources.json").write_text(json.dumps(pins, indent=2) + "\n", encoding="ascii")


def _file_pin(parts, source, name, url):
    data = parts[(source, name)]
    return {"id": source, "kind": "file", "file": name, "url": url, "size": len(data), "sha256": _sha(data)}


def run_pack(argv):
    shaped = dataclasses.replace(PROFILES["synthetic"], needs_kfgqpc_comparison=True)
    with mock.patch.dict(PROFILES, {"hafs": shaped}):
        return pack_main(argv)


if __name__ == "__main__":
    if len(sys.argv) == 3 and sys.argv[1] == "sources":
        write_sources(sys.argv[2])
    elif len(sys.argv) >= 3 and sys.argv[1] == "pack":
        sys.exit(run_pack(sys.argv[2:]))
    else:
        sys.exit("usage: dry_run_support.py sources FOLDER | pack ARGS...")
