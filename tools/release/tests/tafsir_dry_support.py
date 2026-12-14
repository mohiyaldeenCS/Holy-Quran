"""Synthetic stand-ins for the dry runs of tafsir.sh and of the tafsir part of catalogue-2.sh. Not Quran
text, not a tafsir: Latin words and the synthetic Arabic-script phrase of tools/packs/tests.

    tafsir_dry_support.py dry FOLDER   writes in FOLDER what TAFSIR_DRY_RUN holds (tafsirs.json listing
                                       the six books of the committed file, each pinned to a synthetic
                                       pack, base_pack.json, signing_keys.dart, counts.json,
                                       short-counts.json, src/) and, under FOLDER/releases/, the Release
                                       tafsir-ziydia-unsigned of those packs and the signed base text pack

The text pack comes from text-pack.sh's own dry run. Only the dry runs and their tests use this.
"""

import base64
import hashlib
import json
import sys
import tempfile
from pathlib import Path

RELEASE = Path(__file__).resolve().parents[1]
PACKS = RELEASE.parent / "packs"
sys.path.insert(0, str(PACKS))
sys.path.insert(1, str(RELEASE))
sys.path.insert(2, str(Path(__file__).resolve().parent))

from tests import recitation_factory, tafsir_pack_factory as factory  # noqa: E402  (tools/packs/tests, found first)

import apk_pack  # noqa: E402  (puts tools/release first on the path: import these last)
import dry_run_support  # noqa: E402
import fetch_sources  # noqa: E402
import recitation_dry_support as rds  # noqa: E402
import tafsir_release as tfr  # noqa: E402
import timing_dry_support as tds  # noqa: E402

SHORT_SURAHS = {"1": 1, "2": 2, "3": 4}


def _json(path, document):
    Path(path).write_text(json.dumps(document, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")


def write_pack(root, entry):
    """`<root>/<id>/<version>/` of a synthetic tafsir pack whose ranges fit recitation_factory's counts and the
    synthetic text pack of text-pack.sh's dry run."""
    book = entry["book"]
    facts = ("Synthetic book %d %s" % (book, factory.PHRASE), "Synthetic author", "Synthetic publisher", None, None)
    passages = (
        (1, 1, 0, 0, "Synthetic surah-level paragraph"),
        (2, 1, 1, 3, "Synthetic passage " + factory.PHRASE),
        (3, 2, 1, 2, "Synthetic passage of book %d" % book),
    )
    return factory.write_pack(root, book=facts, passages=passages, pack_id=entry["id"], version=entry["version"])


def write_signed_release(release, entry, key, public):
    """The Release tafsir-ziydia-<book>-<version> as the publish job leaves it: the pack's two files under
    their release names, SHA256SUMS, the manifest's signature and the public key."""
    release = Path(release)
    release.mkdir(parents=True)
    with tempfile.TemporaryDirectory() as work:
        write_pack(work, entry)
        tfr.collect(work, str(release), entry["id"], entry["version"])
    (release / "to-sign.txt").unlink()
    manifest, _ = tfr.release_names(entry["id"], entry["version"])
    rds.sign(key, release / manifest, release / (manifest + ".sig"))
    (release / apk_pack.KEY_FILE).write_bytes(base64.b64encode(public) + b"\n")


def write_dry_run(folder):
    folder = Path(folder)
    dry_run_support.write_sources(folder)
    (folder / "src" / fetch_sources.MARKER).write_text("{}\n", encoding="ascii")
    key, public = rds.make_key(folder)
    rds.write_keys_file(folder / "signing_keys.dart", public)
    pin, text_release = tds.write_text_release(folder, key)
    (text_release / apk_pack.KEY_FILE).write_bytes(base64.b64encode(public) + b"\n")
    _json(folder / "base_pack.json", pin)
    (folder / "counts.json").write_bytes(recitation_factory.counts_bytes())
    (folder / "short-counts.json").write_bytes(recitation_factory.counts_bytes(SHORT_SURAHS))
    committed = tfr.read_tafsirs()
    source = folder / "releases" / committed["source_release"]
    source.mkdir(parents=True)
    entries = []
    for entry in committed["tafsirs"]:
        with tempfile.TemporaryDirectory() as work:
            pack = write_pack(work, entry)
            pins = {}
            for key_name, file_name in (("manifest", "manifest.json"), ("database", "tafsir.sqlite")):
                name = "book-%d-%s" % (entry["book"], file_name)
                data = (pack / file_name).read_bytes()
                (source / name).write_bytes(data)
                pins[key_name] = {"name": name, "bytes": len(data), "sha256": hashlib.sha256(data).hexdigest()}
        entries.append(dict(entry, **pins))
    _json(folder / "tafsirs.json", dict(committed, tafsirs=entries))


if __name__ == "__main__":
    if len(sys.argv) == 3 and sys.argv[1] == "dry":
        write_dry_run(sys.argv[2])
    else:
        sys.exit("usage: tafsir_dry_support.py dry FOLDER")
