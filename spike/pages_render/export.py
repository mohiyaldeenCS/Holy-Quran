"""S2c: encode the 604 pages as candidate (d) + xz and write them, with test vectors, to a directory.

    python3 -I export.py --zip <1441-mushaf-hafs-ai.zip> --hafs <hafsData_v2-0.json> --out <new empty dir>

Uses spike/pages_probe (flatten, codec) unchanged. Per page the five records
(scaffold, ornaments, header, marks, text) are encoded with the split-stream layout
and the part's shared-subpath table (candidate d), then wrapped in an xz container
(LZMA2, preset 9 extreme, CRC32) because package:archive's XZDecoder reads the
container, not S2b's raw stream. Per juz part the table is stored the same way.

Writes, in --out only (never in the repository):
  manifest.json            parts, page sizes, SHA-256 of each page's canonical dump
  part_PP.table.xz         the part's shared-subpath table
  page_NNN.rK.xz           record K of page NNN, K = 0..4
  page_NNN.dump            the canonical dump of what the Python decoder gives back
                           (only for the pages in VECTOR_PAGES)
The canonical dump is one line per operator: the operator, then its operands.
"""

import argparse
import hashlib
import json
import lzma
import multiprocessing
import os
import sys
import time
import zipfile

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "pages_probe"))

import codec  # noqa: E402
import probe  # noqa: E402
import s2b  # noqa: E402
from pdf import Surprise  # noqa: E402

XZ_FILTERS = [{"id": lzma.FILTER_LZMA2, "preset": 9 | lzma.PRESET_EXTREME}]
# 26 pages spread over the mushaf: both short opening pages, one per juz boundary
# region, page 7 (image masks), 50 and 77 (white fills), 86 (digits in the text layer).
VECTOR_PAGES = (1, 2, 7, 22, 50, 77, 86, 102, 142, 182, 222, 262, 302, 342, 382, 422, 462, 502, 542, 582, 598, 600, 602, 603, 604)


def xz_container(data):
    return lzma.compress(data, format=lzma.FORMAT_XZ, check=lzma.CHECK_CRC32, filters=XZ_FILTERS)


def render(a):
    if isinstance(a, bool):
        raise Surprise("bool operand")
    if isinstance(a, int):
        return str(a)
    if isinstance(a, bytes):
        return "/" + a.hex()
    if isinstance(a, tuple):
        if len(a) == 2 and all(isinstance(v, int) for v in a):
            return f"{a[0]}e{a[1]}"
        return "[" + ",".join(render(v) for v in a) + "]"
    raise Surprise(f"operand {a!r}")


def dump(events):
    out = bytearray()
    for op, args in events:
        out += op + b" " + " ".join(render(a) for a in args).encode() + b"\n"
    return bytes(out)


def run_part(job):
    part, pages, zip_path, out = job
    zf = zipfile.ZipFile(zip_path)
    recs = {n: s2b.page_records(zf, n)[0] for n in pages}
    table = codec.shared_table([e for rs in recs.values() for e in rs])
    index = {k: j for j, k in enumerate(table)}
    table_bytes = codec.encode_table(table)
    table_xz = xz_container(table_bytes)
    with open(os.path.join(out, f"part_{part:02d}.table.xz"), "wb") as f:
        f.write(table_xz)
    if codec.decode_table(table_bytes) != table:
        raise Surprise("shared table does not decode")
    result = {"part": part, "table_bytes": len(table_xz), "table_raw": len(table_bytes), "pages": {}}
    for n, rs in recs.items():
        sizes, raws = [], []
        text = bytearray()
        for k, events in enumerate(rs):
            blob = codec.encode_record(events, True, index)
            decoded = codec.decode_record(lzma.decompress(xz_container(blob)), True, table)
            if decoded != events:
                raise Surprise(f"page {n} record {k} does not decode to the source")
            x = xz_container(blob)
            with open(os.path.join(out, f"page_{n:03d}.r{k}.xz"), "wb") as f:
                f.write(x)
            sizes.append(len(x))
            raws.append(len(blob))
            text += b"#record %d\n" % k + dump(decoded)
        if n in VECTOR_PAGES:
            with open(os.path.join(out, f"page_{n:03d}.dump"), "wb") as f:
                f.write(text)
        result["pages"][n] = {"xz": sizes, "raw": raws, "dump_sha256": hashlib.sha256(text).hexdigest()}
    return result


def main(argv):
    ap = argparse.ArgumentParser()
    ap.add_argument("--zip", required=True)
    ap.add_argument("--hafs", required=True)
    ap.add_argument("--out", required=True)
    a = ap.parse_args(argv)
    if os.path.getsize(a.zip) != probe.ZIP_SIZE or probe.sha256(a.zip) != probe.ZIP_SHA256:
        print("STOP: the zip's size or SHA-256 differs from D-260", file=sys.stderr)
        return 2
    if probe.sha256(a.hafs) != probe.HAFS_SHA256:
        print("STOP: hafsData's SHA-256 differs from tools/release/sources.json", file=sys.stderr)
        return 2
    if os.listdir(a.out):
        print("STOP: --out must be empty", file=sys.stderr)
        return 2
    parts = s2b.juz_parts(a.hafs)
    jobs = sorted(((p + 1, pages, a.zip, a.out) for p, pages in enumerate(parts)), key=lambda j: -len(j[1]))
    start = time.time()
    with multiprocessing.Pool() as pool:
        results = sorted(pool.imap_unordered(run_part, jobs), key=lambda r: r["part"])
    manifest = {
        "parts": [{"part": r["part"], "pages": sorted(r["pages"]), "table_bytes": r["table_bytes"], "table_raw": r["table_raw"]} for r in results],
        "pages": {str(n): v for r in results for n, v in sorted(r["pages"].items())},
        "vector_pages": list(VECTOR_PAGES),
    }
    with open(os.path.join(a.out, "manifest.json"), "w") as f:
        json.dump(manifest, f, sort_keys=True)
    sizes = sorted((sum(v["xz"]), n) for n, v in ((int(k), v) for k, v in manifest["pages"].items()))
    print("pages", len(sizes), "wall_s", round(time.time() - start, 1))
    print("smallest", sizes[0], "median", sizes[len(sizes) // 2], "largest", sizes[-1])
    print("total page bytes", sum(s for s, _ in sizes), "tables", sum(p["table_bytes"] for p in manifest["parts"]))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
