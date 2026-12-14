"""S2b: sizes of candidate lossless encodings of the 604 pages, in thirty juz parts.

    python3 -I s2b.py --zip <1441-mushaf-hafs-ai.zip> --hafs <hafsData_v2-0.json> --out <report.json>

Checks both inputs first. Each page is flattened into a scaffold and four layer
records (flatten.py); every candidate encodes every record, decodes it again and
must give back the same operators and operands, or the run stops. Part-level
tables (dictionaries, shared subpaths) are built from the part's own pages and
counted in the part. Writes numbers only.
"""

import argparse
import json
import multiprocessing
import os
import statistics
import sys
import time
import zipfile
from collections import Counter, defaultdict

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import codec  # noqa: E402
import flatten  # noqa: E402
import probe  # noqa: E402
from pdf import Document, Surprise  # noqa: E402

RECORDS = ("scaffold",) + flatten.ROLES
CANDIDATES = ("a", "b", "c", "d", "e_b", "e_d")


def juz_parts(path):
    rows = json.load(open(path, encoding="utf-8"))
    starts = {}
    for r in rows:
        starts[r["jozz"]] = min(starts.get(r["jozz"], 605), r["page"])
    if sorted(starts) != list(range(1, 31)) or starts[1] != 1:
        raise Surprise("hafsData does not give juz 1..30 starting on page 1")
    firsts = [starts[j] for j in range(1, 31)]
    if firsts != sorted(set(firsts)):
        raise Surprise("juz start pages do not increase")
    return [list(range(a, b)) for a, b in zip(firsts, firsts[1:] + [605])]


def page_records(zf, n):
    doc = Document(zf.read(probe.member(n)))
    pages = doc.resolve(doc.resolve(doc.trailer["Root"])["Pages"])
    if pages.get("Count") != 1:
        raise Surprise(f"page {n}: {pages.get('Count')} pages in one file")
    events = flatten.page_events(doc, doc.resolve(pages["Kids"][0]))
    scaffold, layers = flatten.split(events)
    if flatten.join(scaffold, layers) != events:
        raise Surprise(f"page {n}: layer split does not join back")
    ops = Counter(op for op, _ in events)
    return [scaffold] + layers, ops


class Tally:
    def __init__(self):
        self.bytes = defaultdict(int)
        self.overhead = 0
        self.enc = self.dec = 0.0
        self.page_dec = defaultdict(float)

    def put(self, n, i, blob, enc, dec):
        self.bytes[(n, i)] = len(blob)
        self.enc += enc
        self.dec += dec
        self.page_dec[n] += dec

    def out(self, pages):
        return {
            "layers": [sum(self.bytes[(n, i)] for n in pages) for i in range(len(RECORDS))],
            "overhead": self.overhead,
            "pages": {n: sum(self.bytes[(n, i)] for i in range(len(RECORDS))) for n in pages},
            "encode_s": self.enc,
            "decode_s": self.dec,
            "page_decode_s": dict(self.page_dec),
        }


def _check(n, i, got, want, name):
    if got != want:
        raise Surprise(f"candidate {name}: page {n} {RECORDS[i]} does not decode to the source operators")


def _run(name, recs, tally, encode, decode):
    for n, rs in recs.items():
        for i, events in enumerate(rs):
            t0 = time.process_time()
            blob = encode(i, events)
            t1 = time.process_time()
            got = decode(i, blob)
            t2 = time.process_time()
            _check(n, i, got, events, name)
            tally.put(n, i, blob, t1 - t0, t2 - t1)


def run_part(args):
    part, pages, zip_path = args
    zf = zipfile.ZipFile(zip_path)
    recs, ops = {}, Counter()
    for n in pages:
        recs[n], o = page_records(zf, n)
        ops += o
    t = {c: Tally() for c in CANDIDATES}

    _run("a", recs, t["a"], lambda i, e: codec.deflate(codec.encode_record(e, False)), lambda i, b: codec.decode_record(codec.inflate(b), False))
    _run("b", recs, t["b"], lambda i, e: codec.deflate(codec.encode_record(e, True)), lambda i, b: codec.decode_record(codec.inflate(b), True))

    t0 = time.process_time()
    dicts = [None] + [codec.build_zdict([codec.encode_record(rs[i], True) for rs in recs.values()]) for i in range(1, len(RECORDS))]
    stored = [codec.deflate(d) for d in dicts[1:]]
    t["c"].enc += time.process_time() - t0
    t0 = time.process_time()
    if [codec.inflate(s) for s in stored] != dicts[1:]:
        raise Surprise("candidate c: a dictionary does not decode")
    t["c"].dec += time.process_time() - t0
    t["c"].overhead = sum(map(len, stored))
    _run("c", recs, t["c"], lambda i, e: codec.deflate(codec.encode_record(e, True), dicts[i]), lambda i, b: codec.decode_record(codec.inflate(b, dicts[i]), True))

    t0 = time.process_time()
    table = codec.shared_table([e for rs in recs.values() for e in rs])
    index = {k: j for j, k in enumerate(table)}
    table_bytes = codec.encode_table(table)
    stored_z, stored_x = codec.deflate(table_bytes), codec.xz(table_bytes)
    table_enc = time.process_time() - t0
    t0 = time.process_time()
    if codec.decode_table(codec.inflate(stored_z)) != table:
        raise Surprise("candidate d: the shared table does not decode")
    table_dec = time.process_time() - t0
    t["d"].enc, t["d"].dec, t["d"].overhead = table_enc, table_dec, len(stored_z)
    t["e_d"].enc, t["e_d"].dec, t["e_d"].overhead = table_enc, table_dec, len(stored_x)
    _run("d", recs, t["d"], lambda i, e: codec.deflate(codec.encode_record(e, True, index)), lambda i, b: codec.decode_record(codec.inflate(b), True, table))

    _run("e_b", recs, t["e_b"], lambda i, e: codec.xz(codec.encode_record(e, True)), lambda i, b: codec.decode_record(codec.unxz(b), True))
    _run("e_d", recs, t["e_d"], lambda i, e: codec.xz(codec.encode_record(e, True, index)), lambda i, b: codec.decode_record(codec.unxz(b), True, table))

    raw = {
        "b": sum(len(codec.encode_record(e, True)) for rs in recs.values() for e in rs),
        "d": sum(len(codec.encode_record(e, True, index)) for rs in recs.values() for e in rs) + len(table_bytes),
    }
    refs = sum(1 for rs in recs.values() for e in rs for i, ev in enumerate(e) if ev[0] == b"m" and codec.subpath_key(e, i)[0] in index)
    subpaths = sum(1 for rs in recs.values() for e in rs for ev in e if ev[0] == b"m")
    return part, {
        "pages": pages,
        "ops": {k.decode(): v for k, v in ops.items()},
        "raw": raw,
        "shared": {"entries": len(table), "references": refs, "subpaths": subpaths},
        "candidates": {c: t[c].out(pages) for c in CANDIDATES},
    }


def spread(values):
    values = sorted(values)
    return {"min": values[0], "median": statistics.median(values), "max": values[-1], "total": sum(values)}


def summarise(parts):
    out = {"parts": {}, "candidates": {}}
    ops = Counter()
    for p, r in sorted(parts.items()):
        ops.update(r["ops"])
        out["parts"][p] = {"first_page": r["pages"][0], "last_page": r["pages"][-1], "raw": r["raw"], "shared": r["shared"]}
    out["ops"] = dict(sorted(ops.items()))
    for c in CANDIDATES:
        per = [parts[p]["candidates"][c] for p in sorted(parts)]
        pages = {n: v for r in per for n, v in r["pages"].items()}
        page_dec = sorted(v for r in per for v in r["page_decode_s"].values())
        layers = [sum(r["layers"][i] for r in per) for i in range(len(RECORDS))]
        out["candidates"][c] = {
            "total": sum(layers) + sum(r["overhead"] for r in per),
            "layers": dict(zip(RECORDS, layers)),
            "part_tables": sum(r["overhead"] for r in per),
            "parts": [sum(r["layers"]) + r["overhead"] for r in per],
            "page": spread(list(pages.values())),
            "encode_cpu_s": round(sum(r["encode_s"] for r in per), 1),
            "decode_cpu_s": round(sum(r["decode_s"] for r in per), 1),
            "page_decode_s": {"median": round(statistics.median(page_dec), 3), "max": round(page_dec[-1], 3)},
        }
    return out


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
    names = [i.filename for i in zipfile.ZipFile(a.zip).infolist() if not i.filename.endswith("/")]
    if names != [probe.member(n) for n in range(1, 605)]:
        print("STOP: the zip's members are not the 604 expected pages", file=sys.stderr)
        return 2
    parts = juz_parts(a.hafs)
    jobs = sorted(((p + 1, pages, a.zip) for p, pages in enumerate(parts)), key=lambda j: -len(j[1]))
    start = time.time()
    with multiprocessing.Pool() as pool:
        results = dict(pool.imap_unordered(run_part, jobs))
    report = summarise(results)
    report["wall_s"] = round(time.time() - start, 1)
    with open(a.out, "w") as f:
        json.dump(report, f, indent=1, sort_keys=True)
    for c, r in report["candidates"].items():
        print(c, r["total"], r["layers"], r["page"]["median"], r["page"]["max"], r["encode_cpu_s"], r["decode_cpu_s"])
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
