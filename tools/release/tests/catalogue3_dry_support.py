"""Synthetic Releases for the tests and the dry run of catalogue-3.sh: a Release `catalogue-2` holding a signed
catalogue.json of format 2, and the Release `pages-kfgqpc-1441-1` with a signed manifest of format 5 over thirty
placeholder parts, the report, SHA256SUMS and the key. Throwaway Ed25519 key. Not Quran text, not a drawing.

    catalogue3_dry_support.py releases DEST KEYS   the two Releases under DEST/<tag>/; KEYS/signing_keys.dart
                                                   holds the key
"""

import base64
import json
import sys
from pathlib import Path

RELEASE = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(RELEASE))
sys.path.insert(1, str(Path(__file__).resolve().parent))

import pages_release as pr  # noqa: E402
import timing_fake_release as fake  # noqa: E402

BASE = "https://example.invalid/synthetic"
PUBLISHER = "King Fahd Glorious Quran Printing Complex"
REPORT = b'{"synthetic": "pages report"}\n'


def part_bytes(n):
    return b"synthetic pages part %d\n" % n


def pages_manifest(**replace):
    parts = []
    for n in range(1, pr.PARTS + 1):
        first = (n - 1) * 20 + 1
        data = part_bytes(n)
        parts.append({"file": "pages-%02d.sqlite" % n, "first_page": first, "last_page": 604 if n == 30 else first + 19,
                      "bytes": len(data), "sha256": fake.sha(data)})
    manifest = {
        "format": "holyquran-pack", "format_version": 5, "id": pr.PACK_ID, "kind": "pages", "version": pr.VERSION,
        "changelog": [{"version": pr.VERSION, "date": "2026-01-02", "summary": "Synthetic first version"}],
        "riwaya": "hafs",
        "text_pack": {"id": "hafs-kfgqpc", "surah_sha256": {}},
        "edition": {"id": "kfgqpc-madinah-1441", "pages": 604, "lines": 15},
        "sources": [{"role": "pages", "name": "Synthetic pages source", "publisher": PUBLISHER, "version": "1441H"},
                    {"role": "page_lines", "name": "Synthetic lines"}],
        "parts": parts,
    }
    manifest.update(replace)
    return manifest


def write_pages_release(release, key, public, manifest=None, parts=None):
    """`parts` maps a part number to the bytes written for it (default: part_bytes)."""
    release = Path(release)
    release.mkdir(parents=True)
    names = pr.release_names()
    manifest_bytes = (json.dumps(manifest or pages_manifest(), indent=2) + "\n").encode("ascii")
    files = {names[0]: manifest_bytes, names[-1]: REPORT}
    for n in range(1, pr.PARTS + 1):
        files[names[n]] = (parts or {}).get(n, part_bytes(n))
    for name, data in files.items():
        (release / name).write_bytes(data)
    for name in (names[0], names[-1]):
        fake.sign(key, release / name, release / (name + ".sig"))
    sums = "".join("%s  %s\n" % (fake.sha(files[name]), name) for name in sorted(files))
    (release / "SHA256SUMS").write_bytes(sums.encode("ascii"))
    (release / "pack-signing-public-key.b64").write_bytes(base64.b64encode(public) + b"\n")


def _pack(pack_id, kind, **replace):
    url = "%s/%s-1/" % (BASE, pack_id)
    entry = {
        "id": pack_id, "kind": kind, "version": 1, "title": "Synthetic ünï title of " + pack_id,
        "manifest": {"url": url + "manifest.json", "bytes": 10, "sha256": "ab" * 32},
        "signature": url + "manifest.json.sig",
        "files": [{"name": "data.sqlite", "url": url + "data.sqlite", "bytes": 20, "sha256": "cd" * 32}],
        "source": "synthetic", "changes": "Synthetic first version", "role": None,
    }
    entry.update(replace)
    return entry


def catalogue2_document():
    """A format 2 catalogue of the shapes catalogue-2 has: a recitation pack with its timing pack, a second
    recitation without one, and two tafsir packs, one with the role. Packs are in order of id."""
    packs = [
        _pack("recitation-syn-a", "recitation"), _pack("recitation-syn-b", "recitation"),
        _pack("tafsir-syn-a", "tafsir", role="first-use-tafsir"), _pack("tafsir-syn-b", "tafsir"),
        _pack("timing-syn-a", "timing", source="quran-align"),
    ]
    recitations = [
        {"id": "syn-a", "reciter": "Synthetic A", "riwaya": "hafs", "style": "murattal", "unit": "ayah",
         "qualities": [64, 128], "pack": "recitation-syn-a", "timing_pack": "timing-syn-a",
         "rights_complete": True, "word_timing": True},
        {"id": "syn-b", "reciter": "Synthetic B", "riwaya": "hafs", "style": "mujawwad", "unit": "ayah",
         "qualities": [64], "pack": "recitation-syn-b", "timing_pack": None,
         "rights_complete": True, "word_timing": False},
    ]
    return {"format": "holyquran-catalogue", "format_version": 2, "date": "2026-01-01", "packs": packs,
            "recitations": recitations}


def catalogue2_bytes(document=None):
    return (json.dumps(document or catalogue2_document(), ensure_ascii=False, indent=2) + "\n").encode("utf-8")


def write_catalogue_release(release, key, public, data=None):
    release = Path(release)
    release.mkdir(parents=True)
    (release / "catalogue.json").write_bytes(data or catalogue2_bytes())
    fake.sign(key, release / "catalogue.json", release / "catalogue.json.sig")
    (release / "pack-signing-public-key.b64").write_bytes(base64.b64encode(public) + b"\n")


def write_releases(dest, keys):
    # Imported here: it puts tools/packs/tests first on the path, which an in-process test must not see.
    import recitation_dry_support as rds

    dest, keys = Path(dest), Path(keys)
    keys.mkdir(parents=True, exist_ok=True)
    key, public = rds.make_key(keys)
    rds.write_keys_file(keys / "signing_keys.dart", public)
    write_catalogue_release(dest / "catalogue-2", key, public)
    write_pages_release(dest / pr.TAG, key, public)


if __name__ == "__main__":
    if len(sys.argv) == 4 and sys.argv[1] == "releases":
        write_releases(sys.argv[2], sys.argv[3])
    else:
        sys.exit("usage: catalogue3_dry_support.py releases DEST KEYS")
