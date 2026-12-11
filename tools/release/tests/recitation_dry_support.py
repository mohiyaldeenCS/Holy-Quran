"""Synthetic stand-ins for the dry runs of recitation.sh and catalogue.sh. Not Quran text,
not audio: files of valid MPEG frames with zero audio, and a three-surah edition.

    recitation_dry_support.py audio DEST KBPS      DEST/audio/SSSAAA.mp3 and DEST/counts.json
    recitation_dry_support.py releases DEST KEYS   for each recitation of recitations.json a pack
                                                   built, signed with a throwaway key made in
                                                   KEYS, and laid out as its Release under
                                                   DEST/<tag>/; KEYS/signing_keys.dart holds the key

Only the dry runs use it: the real scripts run tools/packs/pack.py themselves.
"""

import base64
import json
import subprocess
import sys
import tempfile
from pathlib import Path

RELEASE = Path(__file__).resolve().parents[1]
PACKS = RELEASE.parent / "packs"
sys.path.insert(0, str(PACKS))
sys.path.insert(1, str(RELEASE))

from hqpack.cli import main as pack_main  # noqa: E402
from tests import mp3_factory, recitation_factory  # noqa: E402  (tools/packs/tests, found first)

import recitation_release as rr  # noqa: E402  (puts tools/release first on the path: import it last)


def mp3(tag, kbps):
    """MPEG 1 Layer III, 44.1 kHz, mono: whole frames at a constant KBPS; `tag` makes the file unique."""
    body = tag.to_bytes(4, "big")
    return b"".join(
        mp3_factory.frame(version="1", sample_rate=44100, kbps=kbps, mode="mono", body=body) for _ in range(3)
    )


def write_audio(dest, kbps):
    dest = Path(dest)
    audio = dest / "audio"
    audio.mkdir(parents=True)
    for number, name in enumerate(recitation_factory.names(), 1):
        (audio / name).write_bytes(mp3(number, kbps))
    (dest / "counts.json").write_bytes(recitation_factory.counts_bytes())


def make_key(folder):
    key = Path(folder) / "key.pem"
    subprocess.run(["openssl", "genpkey", "-algorithm", "ed25519", "-out", str(key)], check=True, capture_output=True)
    der = subprocess.run(
        ["openssl", "pkey", "-in", str(key), "-pubout", "-outform", "DER"], check=True, capture_output=True
    ).stdout
    return key, der[-32:]


def sign(key, data, signature):
    subprocess.run(
        ["openssl", "pkeyutl", "-sign", "-rawin", "-inkey", str(key), "-in", str(data), "-out", str(signature)],
        check=True, capture_output=True,
    )


def write_keys_file(path, public):
    rows = ",\n".join("    %d" % byte for byte in public)
    Path(path).write_text(
        "const List<List<int>> manifestPublicKeys = [\n  // Throwaway key.\n  [\n%s,\n  ],\n];\n" % rows,
        encoding="ascii",
    )


def write_releases(dest, keys):
    dest, keys = Path(dest), Path(keys)
    keys.mkdir(parents=True, exist_ok=True)
    key, public = make_key(keys)
    write_keys_file(keys / "signing_keys.dart", public)
    for entry in rr.read_catalogue():
        with tempfile.TemporaryDirectory() as work:
            work = Path(work)
            write_audio(work, entry["quality_kbps"])
            description = rr.description(entry, "2026-01-02")
            (work / "recitation.json").write_text(json.dumps(description, ensure_ascii=False), encoding="utf-8")
            code = pack_main([
                "recitation", "--config", str(work / "recitation.json"),
                "--ayah-counts", str(work / "counts.json"), "--out", str(work / "packs"),
            ])
            if code != 0:
                sys.exit("the synthetic pack for %s was not built" % entry["id"])
            release = dest / rr.tag_of(entry)
            release.mkdir(parents=True)
            rr.collect(str(work / "packs"), str(release), entry["pack"], entry["version"])
        manifest, _ = rr.release_names(entry["pack"], entry["version"])
        sign(key, release / manifest, release / (manifest + ".sig"))
        (release / "pack-signing-public-key.b64").write_bytes(base64.b64encode(public) + b"\n")
        (release / "to-sign.txt").unlink()


if __name__ == "__main__":
    if len(sys.argv) == 4 and sys.argv[1] == "audio":
        write_audio(sys.argv[2], int(sys.argv[3]))
    elif len(sys.argv) == 4 and sys.argv[1] == "releases":
        write_releases(sys.argv[2], sys.argv[3])
    else:
        sys.exit("usage: recitation_dry_support.py audio DEST KBPS | releases DEST KEYS")
