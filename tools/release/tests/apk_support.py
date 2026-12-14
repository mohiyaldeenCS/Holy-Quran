"""A synthetic signed pack, Release and dry-run folder for the tests of apk.sh and
apk_pack.py. The bytes are placeholders (no Quran text); the key is a throwaway
Ed25519 key made with openssl."""

import hashlib
import json
import subprocess
import zipfile
from pathlib import Path

PACK_ID = "hafs-kfgqpc"
VERSION = 1
TAG = "text-hafs-kfgqpc-1"
APK_VERSION = "0.1.0"
APK_BUILD_NUMBER = 1
PREFIX = "%s-%d-" % (PACK_ID, VERSION)
DATABASE = b"synthetic database bytes\n"
COMPARISON = b'{"synthetic": "comparison report"}\n'
FONT = b"synthetic font bytes\n"
PUBSPEC = """name: synthetic
flutter:
  uses-material-design: true

  fonts:
    - family: Synthetic
      fonts:
        - asset: assets/fonts/Synthetic.ttf

  assets:
    - assets/licenses/
"""


def sha(data):
    return hashlib.sha256(data).hexdigest()


def sign(key, data_path, sig_path):
    subprocess.run(
        ["openssl", "pkeyutl", "-sign", "-rawin", "-inkey", str(key), "-in", str(data_path), "-out", str(sig_path)],
        check=True, capture_output=True,
    )


def make_key(folder):
    """Returns (private key path, raw 32-byte public key)."""
    key = Path(folder) / "key.pem"
    subprocess.run(["openssl", "genpkey", "-algorithm", "ed25519", "-out", str(key)], check=True, capture_output=True)
    der = subprocess.run(
        ["openssl", "pkey", "-in", str(key), "-pubout", "-outform", "DER"], check=True, capture_output=True
    ).stdout
    return key, der[-32:]


def make_release(folder, key_folder, font=FONT):
    """Writes the files of the text-pack Release into FOLDER; returns the pin dict."""
    import base64

    folder = Path(folder)
    folder.mkdir(parents=True, exist_ok=True)
    key, public = make_key(key_folder)
    manifest = {
        "format": "holyquran-pack",
        "format_version": 3,
        "id": PACK_ID,
        "version": VERSION,
        "kind": "text",
        "font": {"family": "Synthetic", "version": "1", "sha256": sha(font), "copyright": None},
        "sources": [
            {"role": "text"},
            {"role": "witness", "options": {"comparison_sha256": sha(COMPARISON)}},
        ],
        "files": [{"name": "text.sqlite", "sha256": sha(DATABASE), "bytes": len(DATABASE)}],
    }
    manifest_bytes = (json.dumps(manifest, indent=2) + "\n").encode("ascii")
    files = {
        PREFIX + "manifest.json": manifest_bytes,
        PREFIX + "text.sqlite": DATABASE,
        PREFIX + "comparison.json": COMPARISON,
    }
    for name, data in files.items():
        (folder / name).write_bytes(data)
    for name in (PREFIX + "manifest.json", PREFIX + "comparison.json"):
        sign(key, folder / name, folder / (name + ".sig"))
    sums = "".join("%s  %s\n" % (sha(files[n]), n) for n in files)
    (folder / "SHA256SUMS").write_bytes(sums.encode("ascii"))
    (folder / "pack-signing-public-key.b64").write_bytes(base64.b64encode(public))
    return {
        "tag": TAG,
        "id": PACK_ID,
        "version": VERSION,
        "manifest_sha256": sha(manifest_bytes),
    }


def write_pin(path, pin):
    Path(path).write_text(json.dumps(pin, indent=2) + "\n", encoding="ascii")


def make_apk(path, release, font=FONT, extra=None):
    """A zip shaped like the APK of a build that bundled the pack."""
    root = "assets/flutter_assets/assets/packs/%s/%d/" % (PACK_ID, VERSION)
    release = Path(release)
    entries = {
        root + "manifest.json": (release / (PREFIX + "manifest.json")).read_bytes(),
        root + "manifest.json.sig": (release / (PREFIX + "manifest.json.sig")).read_bytes(),
        root + "text.sqlite": (release / (PREFIX + "text.sqlite")).read_bytes(),
        root + "font.ttf": font,
        "classes.dex": b"synthetic",
    }
    entries.update(extra or {})
    with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as archive:
        for name, data in entries.items():
            archive.writestr(name, data)


def make_font_source(src, font=FONT):
    folder = Path(src) / "kfgqpc-hafs" / "font"
    folder.mkdir(parents=True)
    (folder / "uthmanic_hafs_v20.ttf").write_bytes(font)
    (Path(src) / "SOURCES-VERIFIED.json").write_text("{}\n", encoding="ascii")


def make_catalogue(path, recitations=None, packs=None):
    """A synthetic catalogue of format 2 with the fields the size check reads: two recitations (the first
    with a timing pack), a first-use tafsir. Sizes are small numbers."""

    def pack(pack_id, kind, manifest, files, role=None):
        return {
            "id": pack_id, "kind": kind, "version": 1, "role": role,
            "manifest": {"bytes": manifest},
            "files": [{"name": "f%d" % i, "bytes": size} for i, size in enumerate(files)],
        }

    def recitation(pack_id, timing, complete=True):
        return {"id": pack_id, "pack": pack_id, "timing_pack": timing, "rights_complete": complete}

    document = {
        "format": "holyquran-catalogue",
        "format_version": 2,
        "date": "2026-01-02",
        "packs": packs if packs is not None else [
            pack("first", "recitation", 100, [1000]),
            pack("first-timing", "timing", 50, [2000, 10]),
            pack("second", "recitation", 100, [4000]),
            pack("book", "tafsir", 10, [700], role="first-use-tafsir"),
        ],
        "recitations": recitations if recitations is not None else [recitation("first", "first-timing"), recitation("second", None)],
    }
    Path(path).write_text(json.dumps(document), encoding="ascii")
    return document


def make_dry_run(folder, keys):
    """The whole dry-run folder of apk.sh; returns the folder."""
    folder = Path(folder)
    pin = make_release(folder / "release", keys)
    write_pin(folder / "base_pack.json", dict(pin, apk_version=APK_VERSION, apk_build_number=APK_BUILD_NUMBER))
    make_font_source(folder / "src")
    (folder / "app").mkdir()
    (folder / "app" / "pubspec.yaml").write_text(PUBSPEC, encoding="ascii")
    make_apk(folder / "app.apk", folder / "release")
    make_catalogue(folder / "catalogue.json")
    (folder / "size_targets.json").write_text('{"apk_bytes": 100000, "base_download_bytes": 100000}\n')
    return folder
