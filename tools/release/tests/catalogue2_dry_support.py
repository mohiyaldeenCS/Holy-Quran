"""Synthetic stand-ins for the dry run of catalogue-2.sh. Not Quran text, not audio, not real timing.

    catalogue2_dry_support.py releases DEST KEYS   the four recitation Releases of
                                                   recitation_dry_support.py, and for each timing of
                                                   timings.json a Release timing-<id>-<version>: a
                                                   manifest of kind timing (format 4) over placeholder
                                                   bytes, signed with the same throwaway key; and
                                                   for each book of tafsirs.json a Release
                                                   tafsir-ziydia-<book>-<version> of a synthetic
                                                   tafsir pack (tafsir_dry_support.py), signed so

The catalogue builder reads the manifest, its signature and the hashes, not the database, so the
placeholder bytes are enough here; the real packs are built and verified by timing.sh.
"""

import subprocess
import sys
from pathlib import Path

RELEASE = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(RELEASE.parent / "packs"))
sys.path.insert(1, str(RELEASE))
sys.path.insert(2, str(Path(__file__).resolve().parent))

import recitation_dry_support as rds  # noqa: E402
import tafsir_dry_support as tds  # noqa: E402
import tafsir_release as tfr  # noqa: E402
import timing_fake_release as fake  # noqa: E402
import timing_release as tr  # noqa: E402

def write_releases(dest, keys):
    rds.write_releases(dest, keys)
    key = Path(keys) / "key.pem"
    der = subprocess.run(
        ["openssl", "pkey", "-in", str(key), "-pubout", "-outform", "DER"], check=True, capture_output=True
    ).stdout
    for entry in tr.read_timings():
        fake.write_timing_release(Path(dest) / tr.tag_of(entry), entry, key, der[-32:])
    for entry in tfr.read_tafsirs()["tafsirs"]:
        tds.write_signed_release(Path(dest) / tfr.tag_of(entry), entry, key, der[-32:])


if __name__ == "__main__":
    if len(sys.argv) == 4 and sys.argv[1] == "releases":
        write_releases(sys.argv[2], sys.argv[3])
    else:
        sys.exit("usage: catalogue2_dry_support.py releases DEST KEYS")
