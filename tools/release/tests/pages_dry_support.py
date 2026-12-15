"""Synthetic stand-ins for the dry run of pages-pack.sh. Not Quran text, not a real page.

    pages_dry_support.py dry FOLDER    writes in FOLDER what PAGES_DRY_RUN holds (sources.json,
                                       base_pack.json, known_differences.json, signing_keys.dart,
                                       src/ with hafsData and a zip of four synthetic page files) and,
                                       under FOLDER/releases/, the signed Release of the base text pack
    pages_dry_support.py pack ARGS...  runs tools/packs/pack.py with the "hafs" profile, the pages
                                       edition and the page zip shaped like the synthetic sources

The text pack comes from text-pack.sh's own dry run; the pages from tools/packs/tests/pdf_factory.py,
one rosette per ayah on its hafsData line_end. Only the dry run and its test use this.
"""

import base64
import dataclasses
import hashlib
import io
import json
import os
import sys
import zipfile
from pathlib import Path
from unittest import mock

RELEASE = Path(__file__).resolve().parents[1]
PACKS = RELEASE.parent / "packs"
sys.path.insert(0, str(PACKS))
sys.path.insert(1, str(RELEASE))
sys.path.insert(2, str(Path(__file__).resolve().parent))

from hqpack import pages_edition  # noqa: E402
from hqpack.cli import main as pack_main  # noqa: E402
from tests import pdf_factory  # noqa: E402  (tools/packs/tests, found first)
from tests.build_support import hafs_shaped_profiles  # noqa: E402

import apk_pack  # noqa: E402  (puts tools/release first on the path: import these last)
import dry_run_support  # noqa: E402
import fetch_sources  # noqa: E402
import recitation_dry_support as rds  # noqa: E402
import timing_dry_support  # noqa: E402

EDITION = dataclasses.replace(pages_edition.EDITION, pages=4, parts=2)
SOURCE_ID = "kfgqpc-pages-1441"
ZIP_FILE = "1441-mushaf-hafs-ai.zip"
ZIP_URL = "https://example.invalid/synthetic/1441-mushaf-hafs-ai.zip"


def _page(page, rows):
    lines = EDITION.lines_of(page)
    bands = range(2, lines + 1) if page <= EDITION.opening_pages else range(1, lines + 1)
    text = pdf_factory.text_form(bands, lines)
    if page <= EDITION.opening_pages:
        text += pdf_factory.glyphs(pdf_factory.centre(lines, 1), left=40, right=58) + "\n"
    marks = [(row["line_end"], 300 - 100 * k) for k, row in enumerate(rows)]
    return pdf_factory.page_pdf(text, pdf_factory.page_stream(marks, lines))


def _zip(files):
    buffer = io.BytesIO()
    with zipfile.ZipFile(buffer, "w", zipfile.ZIP_DEFLATED) as archive:
        archive.writestr(zipfile.ZipInfo(pages_edition.ZIP.folder), b"")
        for page, data in enumerate(files, 1):
            archive.writestr(pages_edition.ZIP.member(page), data)
    return buffer.getvalue()


def write_dry_run(folder):
    folder = Path(folder)
    dry_run_support.write_sources(folder)
    key, public = rds.make_key(folder)
    key.rename(folder / "key.pem")
    rds.write_keys_file(folder / "signing_keys.dart", public)
    pin, text_release = timing_dry_support.write_text_release(folder, folder / "key.pem")
    (text_release / apk_pack.KEY_FILE).write_bytes(base64.b64encode(public) + b"\n")
    timing_dry_support._json(folder / "base_pack.json", pin)
    entries = json.loads((folder / "src" / "kfgqpc-hafs" / "data" / "hafsData_v2-0.json").read_bytes())
    files = [_page(p, [e for e in entries if e["page"] == p]) for p in range(1, EDITION.pages + 1)]
    data = _zip(files)
    target = folder / "src" / SOURCE_ID
    target.mkdir()
    (target / ZIP_FILE).write_bytes(data)
    (folder / "src" / fetch_sources.MARKER).write_text("{}\n", encoding="ascii")
    pins = json.loads((folder / "sources.json").read_text(encoding="ascii"))
    pins["sources"].append({
        "id": SOURCE_ID, "kind": "archive", "file": ZIP_FILE, "url": ZIP_URL, "size": len(data),
        "sha256": hashlib.sha256(data).hexdigest(),
        "members": [{"path": pages_edition.ZIP.member(p), "size": len(d), "sha256": hashlib.sha256(d).hexdigest()}
                    for p, d in enumerate(files, 1)],
    })
    timing_dry_support._json(folder / "sources.json", pins)


def _zip_of(pins_path):
    pins = json.loads(Path(pins_path).read_text(encoding="ascii"))
    source = [s for s in pins["sources"] if s["id"] == SOURCE_ID][0]
    return pages_edition.Zip(source["url"], source["size"], source["sha256"], pages_edition.ZIP.folder)


def run_pack(args):
    with hafs_shaped_profiles(), mock.patch.object(pages_edition, "EDITION", EDITION), \
            mock.patch.object(pages_edition, "ZIP", _zip_of(Path(os.environ["PAGES_DRY_RUN"]) / "sources.json")):
        return pack_main(args)


if __name__ == "__main__":
    if len(sys.argv) == 3 and sys.argv[1] == "dry":
        write_dry_run(sys.argv[2])
    elif len(sys.argv) >= 2 and sys.argv[1] == "pack":
        sys.exit(run_pack(sys.argv[2:]))
    else:
        sys.exit("usage: pages_dry_support.py dry FOLDER | pack ARGS...")
