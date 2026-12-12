"""Synthetic stand-ins for the dry run of timing.sh. Not Quran text, not audio, not real timing.

    timing_dry_support.py dry FOLDER   writes in FOLDER what TIMING_DRY_RUN holds (sources.json,
                                       timings.json, recitations.json, base_pack.json,
                                       known_differences.json, word_boundaries.json,
                                       signing_keys.dart, src/) and, under FOLDER/releases/, the
                                       signed Releases of the base text pack and of the recitation
                                       pack that a local server stands in for

The text pack comes from text-pack.sh's own dry run, the recitation pack from `pack.py
recitation` on files of valid MPEG frames with zero audio, the timing from
tools/packs/tests/timing_factory.py. Only the dry run and its test use this.
"""

import base64
import contextlib
import hashlib
import io
import json
import os
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

RELEASE = Path(__file__).resolve().parents[1]
PACKS = RELEASE.parent / "packs"
sys.path.insert(0, str(PACKS))
sys.path.insert(1, str(RELEASE))
sys.path.insert(2, str(Path(__file__).resolve().parent))

from hqpack.cli import main as pack_main  # noqa: E402
from tests import recitation_factory, timing_factory  # noqa: E402  (tools/packs/tests, found first)

import apk_pack  # noqa: E402  (puts tools/release first on the path: import these last)
import dry_run_support  # noqa: E402
import fetch_sources  # noqa: E402
import recitation_dry_support as rds  # noqa: E402
import recitation_release as rr  # noqa: E402

FOLDER = timing_factory.FOLDER
RECITATION_ID = "synthetic-recitation"
MEMBER = FOLDER + ".json"
QURAN_ALIGN_URL = "https://example.invalid/synthetic/quran-align.zip"
ROOT = RELEASE.parents[1]


def _json(path, document):
    Path(path).write_text(json.dumps(document, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")


def recitation_entry():
    return {
        "id": RECITATION_ID, "pack": RECITATION_ID, "version": 1, "folder": FOLDER, "quality_kbps": 64,
        "riwaya": "hafs", "reciter": "Synthetic reciter", "style": "Synthetic style",
        "credit": "Synthetic credit", "rights_complete": True, "word_timing": False, "irregular_files": [],
    }


def timing_entry(dropped=None):
    return {
        "folder": FOLDER, "member": MEMBER, "version": 1,
        "recitation_pack": {"id": RECITATION_ID, "version": 1},
        "dropped": timing_factory.DROPPED[FOLDER] if dropped is None else dropped,
    }


def write_text_release(folder, key):
    """text-pack.sh's own dry run, signed and laid out as the Release the pin names."""
    folder = Path(folder)
    with tempfile.TemporaryDirectory() as work:
        out = Path(work) / "out"
        env = {"PATH": os.environ["PATH"], "HOME": work, "TMPDIR": work, "TEXT_PACK_DRY_RUN": str(folder)}
        done = subprocess.run(
            ["bash", str(ROOT / "tools/release/text-pack.sh"), str(out)], env=env, cwd=ROOT, capture_output=True, text=True
        )
        if done.returncode != 0:
            sys.exit("the synthetic text pack was not built: %s" % done.stderr)
        pin = {"tag": "text-hafs-kfgqpc-2", "id": "hafs-kfgqpc", "version": 2, "apk_version": "0.2.0", "apk_build_number": 3}
        names = apk_pack.asset_names(dict(pin, manifest_sha256="0" * 64))
        release = folder / "releases" / pin["tag"]
        release.mkdir(parents=True)
        for name in (names["manifest"], names["database"], names["comparison"], names["sums"]):
            shutil.copyfile(out / name, release / name)
    for name in (names["manifest"], names["comparison"]):
        rds.sign(key, release / name, release / (name + ".sig"))
    return dict(pin, manifest_sha256=hashlib.sha256((release / names["manifest"]).read_bytes()).hexdigest()), release


def write_recitation_release(folder, key):
    entry = recitation_entry()
    surahs = timing_factory.SURAHS
    with tempfile.TemporaryDirectory() as work:
        work = Path(work)
        (work / "audio").mkdir()
        for number, name in enumerate(recitation_factory.names(surahs), 1):
            (work / "audio" / name).write_bytes(rds.mp3(number, entry["quality_kbps"]))
        (work / "counts.json").write_bytes(recitation_factory.counts_bytes(surahs))
        _json(work / "recitation.json", rr.description(entry, "2026-01-02"))
        with contextlib.redirect_stdout(io.StringIO()):
            code = pack_main([
                "recitation", "--config", str(work / "recitation.json"),
                "--ayah-counts", str(work / "counts.json"), "--out", str(work / "packs"),
            ])
        if code != 0:
            sys.exit("the synthetic recitation pack was not built")
        release = Path(folder) / "releases" / rr.tag_of(entry)
        release.mkdir(parents=True)
        rr.collect(str(work / "packs"), str(release), entry["pack"], entry["version"])
    manifest, _ = rr.release_names(entry["pack"], entry["version"])
    rds.sign(key, release / manifest, release / (manifest + ".sig"))
    (release / "to-sign.txt").unlink()
    return release


def write_dry_run(folder):
    folder = Path(folder)
    dry_run_support.write_sources(folder)
    key, public = rds.make_key(folder)
    key.rename(folder / "key.pem")
    key = folder / "key.pem"
    rds.write_keys_file(folder / "signing_keys.dart", public)
    pin, text_release = write_text_release(folder, key)
    _json(folder / "base_pack.json", pin)
    release = write_recitation_release(folder, key)
    for target in (text_release, release):
        (target / apk_pack.KEY_FILE).write_bytes(base64.b64encode(public) + b"\n")
    (folder / "src" / "quran-align").mkdir()
    (folder / "src" / fetch_sources.MARKER).write_text("{}\n", encoding="ascii")
    data = timing_factory.quran_align()
    (folder / "src" / "quran-align" / MEMBER).write_bytes(data)
    pins = json.loads((folder / "sources.json").read_text(encoding="ascii"))
    pins["sources"].append({
        "id": "quran-align", "kind": "zip", "url": QURAN_ALIGN_URL, "size": 1000, "sha256": "0" * 64,
        "members": [{"path": MEMBER, "out": MEMBER, "size": len(data), "sha256": hashlib.sha256(data).hexdigest()}],
    })
    _json(folder / "sources.json", pins)
    _json(folder / "word_boundaries.json", timing_factory.BOUNDARIES)
    _json(folder / "recitations.json", {"format": 1, "recitations": [recitation_entry()]})
    _json(folder / "timings.json", {"format": 1, "timings": [timing_entry()]})


if __name__ == "__main__":
    if len(sys.argv) == 3 and sys.argv[1] == "dry":
        write_dry_run(sys.argv[2])
    else:
        sys.exit("usage: timing_dry_support.py dry FOLDER")
