"""Synthetic timing Releases for the tests of catalogue-2.sh: a manifest of kind timing (format 4) over
placeholder bytes, signed with a throwaway Ed25519 key. Light on purpose: a test imports it in-process,
and it reads no pack. Not Quran text, not real timing."""

import base64
import hashlib
import json
import subprocess
from pathlib import Path

import timing_release as tr

DATABASE = b"synthetic timing database bytes\n"
REPORT = b'{"synthetic": "timing report"}\n'


def sign(key, data, signature):
    subprocess.run(
        ["openssl", "pkeyutl", "-sign", "-rawin", "-inkey", str(key), "-in", str(data), "-out", str(signature)],
        check=True, capture_output=True,
    )


def sha(data):
    return hashlib.sha256(data).hexdigest()


def timing_manifest(entry, **replace):
    manifest = {
        "format": "holyquran-pack",
        "format_version": 4,
        "id": tr.pack_id_of(entry),
        "version": entry["version"],
        "kind": "timing",
        "riwaya": "hafs",
        "changelog": [{"version": entry["version"], "date": "2026-01-02", "summary": "Synthetic first version"}],
        "recitation_pack": dict(entry["recitation_pack"]),
        "text_pack": {"id": "hafs-kfgqpc", "surah_sha256": {}},
        "files": [{"name": "timing.sqlite", "sha256": sha(DATABASE), "bytes": len(DATABASE)}],
    }
    manifest.update(replace)
    return manifest


def write_timing_release(release, entry, key, public, manifest=None):
    release = Path(release)
    release.mkdir(parents=True)
    manifest_name, database_name, report_name = tr.release_names(tr.pack_id_of(entry), entry["version"])
    manifest_bytes = (json.dumps(manifest or timing_manifest(entry), indent=2) + "\n").encode("ascii")
    files = {manifest_name: manifest_bytes, database_name: DATABASE, report_name: REPORT}
    for name, data in files.items():
        (release / name).write_bytes(data)
    for name in (manifest_name, report_name):
        sign(key, release / name, release / (name + ".sig"))
    sums = "".join("%s  %s\n" % (sha(files[name]), name) for name in sorted(files))
    (release / "SHA256SUMS").write_bytes(sums.encode("ascii"))
    (release / "pack-signing-public-key.b64").write_bytes(base64.b64encode(public) + b"\n")
