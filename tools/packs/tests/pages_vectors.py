"""The shared hqpath 1 test vectors of testing/packs/pages_vectors/ (docs/CONTENT_PACKS.md, "Test
vectors"): synthetic records only, written with the builder's encoder.

    cd tools/packs && python3 -m tests.pages_vectors ../../testing/packs/pages_vectors

writes the directory; test_pages_vectors checks that the committed files are exactly these.
"""

from __future__ import annotations

import binascii
import json
import sys
from pathlib import Path

from hqpack import hqpath, hqpath_decode

DIRECTORY = Path(__file__).resolve().parents[3] / "testing" / "packs" / "pages_vectors"
TABLE_T = bytes.fromhex("05010322161ea01f0000a01f9f1f00009f1f")
R2 = bytes.fromhex(
    "04042f435330042f466d30042f475330042f496d300e0e0425172f1d182b232212243130320c0000010e0002000000000002010a02"
    "31010002000000000002000000000000000000c801006402000100020308010101020002000001a500030e")
R3 = bytes.fromhex("0004040c26221e1ad00fa01fef2ec03ee807c801")
ONE = (1, 0)
ZERO = (0, 0)
SUBPATH = [(b"l", (2000, 0)), (b"c", (2000, 2000, 0, 2000, 0, 0)), (b"h", ())]


def _shape(x, y):
    return [(b"m", (x, y))] + [(op, tuple(v + (y if k & 1 else x) for k, v in enumerate(a))) for op, a in SUBPATH]


R1_EVENTS = (
    [(b"BDC", (b"/OC", b"/MC0", 3)), (b"k", (ZERO, ZERO, ZERO, ONE))] + _shape(1000, 2000) + _shape(11000, 2000)
    + [(b"f*", ()), (b"re", (500, -500, 2000, 1500)), (b"f", ()), (b"EMC", ())]
)
R4_EVENTS = [
    (b"q", ()), (b"g", (ZERO,)), (b"TL", ((125, 1),)), (b"cm", ((-(2**62), 9), (2**62 - 1, 0), ZERO, ONE, (-7, 3), ZERO)),
    (b"m", (-123456, 2**31 - 1)), (b"v", (1, 2, -(2**31), -4)), (b"y", (100000, -100000, 5, 6)), (b"h", ()),
    (b"f", ()), (b"Q", ()),
]
PAGE_EVENTS = (
    [(b"q", ()), (b"BDC", (b"/OC", b"/MC0", 0)), (b"re", (0, 0, 382677, 547086)), (b"f", ()), (b"EMC", ())]
    + [(b"BDC", (b"/OC", b"/MC3", 3)), (b"k", (ZERO, ZERO, ZERO, ONE))] + _shape(-5000, 300000)
    + _shape(40000, 300000) + [(b"f", ()), (b"EMC", ()), (b"Q", ())]
)


def _table():
    return hqpath_decode.decode_table(TABLE_T)


def good():
    """{name: (events, table name or None)} and {page name: (records, table name)}."""
    records = {
        "r1": (R1_EVENTS, "t"),
        "r1-plain": (R1_EVENTS, None),
        "r2": (hqpath_decode.decode_record(R2, []), None),
        "r3": (hqpath_decode.decode_record(R3, []), None),
        "r4": (R4_EVENTS, None),
    }
    return records, {"p1": (hqpath.split(PAGE_EVENTS), "t")}


def _record(events, table):
    return hqpath.encode_record(events, {key: i for i, key in enumerate(table)})


def _uvarint(n):
    out = bytearray()
    hqpath.uvarint(out, n)
    return bytes(out)


def _two_blocks(first, second):
    """One xz stream whose two blocks are those of two one-block streams."""
    blocks, records = b"", b""
    for container in (first, second):
        index_size = (int.from_bytes(container[-8:-4], "little") + 1) * 4
        index_start = len(container) - 12 - index_size
        blocks += container[12:index_start]
        reader = container[index_start + 2:]
        unpadded, rest = _read_vli(reader)
        size, _ = _read_vli(rest)
        records += _uvarint(unpadded) + _uvarint(size)
    index = b"\x00" + _uvarint(2) + records
    index += b"\x00" * (-len(index) % 4)
    index += _crc(index)
    backward = (len(index) // 4 - 1).to_bytes(4, "little")
    footer = _crc(backward + b"\x00\x01") + backward + b"\x00\x01YZ"
    return first[:12] + blocks + index + footer


def _read_vli(data):
    value, shift, i = 0, 0, 0
    while True:
        b = data[i]
        value |= (b & 0x7F) << shift
        i += 1
        shift += 7
        if not b & 0x80:
            return value, data[i:]


def _crc(data):
    return (binascii.crc32(data) & 0xFFFFFFFF).to_bytes(4, "little")


def bad():
    """[(file name, decoded as, table or None, why)] and their bytes."""
    r1 = _record(R1_EVENTS, _table())
    gs = _record([(b"gs", (b"/GS0",))], [])
    xz3 = hqpath.xz_container(R3)
    check = len(xz3) - 12 - (int.from_bytes(xz3[-8:-4], "little") + 1) * 4 - 1
    page = _page_blob(*good()[1]["p1"])
    cases = [
        ("record-unknown-code", "record", None, R3[:4] + b"\x34" + R3[5:], "operator code 52, which is no operator"),
        ("record-code-not-allowed", "record", None, R3[:4] + b"\x0e" + R3[5:], "operator code 14 (S), which hqpath 1 does not allow"),
        ("record-ops-length", "record", None, b"\x00\x04\x05\x0c" + R3[4:8] + b"\x1e" + R3[8:], "ops_length 5 with op_count 4: a byte after the last operator"),
        ("record-coords-trailing", "record", None, R3[:3] + b"\x0d" + R3[4:] + b"\x00", "coords_length counts one byte no operator reads"),
        ("record-misc-trailing", "record", None, R3 + b"\x00", "a byte after the last operand: the record does not end where its operands end"),
        ("record-truncated", "record", "t", r1[:-1], "the last operand byte is missing"),
        ("record-name-index", "record", None, gs[:-1] + b"\x09", "gs names index 9 of a record with one name"),
        ("record-table-index", "record", "t", r1[:-1] + b"\x05", "REF names entry 5 of a table with one entry"),
        ("record-names-unsorted", "record", "t", b"\x02\x03/OC\x04/MC0" + r1[11:], "names not in ascending bytewise order"),
        ("record-names-repeated", "record", None, b"\x02\x03/GS\x03/GS\x01\x01\x00\x1d\x00", "a name listed twice"),
        ("record-varint-non-shortest", "record", None, R3[:1] + b"\x84\x00" + R3[2:], "op_count written 84 00, not in its shortest form"),
        ("record-varint-too-long", "record", None, b"\x80" * 9 + b"\x01" + R3[1:], "a name count of ten bytes, over the 9-byte limit"),
        ("record-places-limit", "record", None, b"\x00\x01\x01\x00\x1c\x0a\x02", "a decimal with 10 places, over the limit of 9"),
        ("record-coordinate-limit", "record", None, b"\x00\x01\x01\x06\x23" + _svarint(2**31) + b"\x00", "an m at x = 2^31, outside the signed 32-bit range"),
        ("table-trailing", "table", None, TABLE_T + b"\x00", "a byte after the table's last coordinate"),
        ("table-code-not-allowed", "table", None, TABLE_T[:4] + b"\x23" + TABLE_T[5:], "code 35 (m) in an entry, where only l c v y h may be"),
        ("xz-bad-check", "xz", None, xz3[:check] + bytes([xz3[check] ^ 0xFF]) + xz3[check + 1:], "the block's CRC32 does not match its data"),
        ("xz-two-streams", "xz", None, xz3 + xz3, "two xz streams, one after the other"),
        ("xz-two-blocks", "xz", None, _two_blocks(xz3, hqpath.xz_container(R2)), "one xz stream of two blocks"),
        ("xz-padding", "xz", None, xz3 + b"\x00" * 4, "stream padding after the stream"),
        ("page-trailing", "page", "t", page + b"\x00", "a byte after the fifth record of a page drawing"),
    ]
    return [("%s.bad" % name, kind, table, why, data) for name, kind, table, data, why in cases]


def _svarint(n):
    out = bytearray()
    hqpath.svarint(out, n)
    return bytes(out)


def _page_blob(records, _table_name):
    index = {key: i for i, key in enumerate(_table())}
    return hqpath.page_blob([hqpath.xz_container(hqpath.encode_record(r, index)) for r in records])


def files() -> dict:
    """{file name: bytes} of the whole directory but README.md."""
    out = {"t.table": TABLE_T}
    records, pages = good()
    index = {"format": "holyquran-hqpath-vectors", "version": 1, "tables": ["t"], "records": [], "pages": [], "bad": []}
    for name, (events, table) in records.items():
        raw = _record(events, _table() if table else [])
        out[name + ".record"] = raw
        out[name + ".record.xz"] = hqpath.xz_container(raw)
        out[name + ".dump"] = hqpath_decode.dump(events)
        index["records"].append({"name": name, "table": table})
    for name, (page_records, table) in pages.items():
        out[name + ".page"] = _page_blob(page_records, table)
        out[name + ".dump"] = hqpath_decode.page_dump(page_records)
        index["pages"].append({"name": name, "table": table})
    for file, kind, table, why, data in bad():
        out[file] = data
        index["bad"].append({"file": file, "as": kind, "table": table, "why": why})
    out["vectors.json"] = (json.dumps(index, indent=2) + "\n").encode("ascii")
    return out


def write(directory):
    directory = Path(directory)
    directory.mkdir(parents=True, exist_ok=True)
    for name, data in files().items():
        (directory / name).write_bytes(data)


if __name__ == "__main__":
    write(sys.argv[1])
