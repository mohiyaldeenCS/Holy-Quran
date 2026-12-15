"""The shared hqpath 1 test vectors of testing/packs/pages_vectors/ (docs/CONTENT_PACKS.md, "Test
vectors"): synthetic records only, written with the builder's encoder.

    cd tools/packs && python3 -m tests.pages_vectors ../../testing/packs/pages_vectors

writes the directory; test_pages_vectors checks that the committed files are exactly these.
"""

from __future__ import annotations

import binascii
import json
import lzma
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
MASK = (b"/Im0", 8, 2, 1, 1, (ONE, ZERO), b"\xa5\x5a")
R5_WHITE_EVENTS = [
    (b"q", ()), (b"cs", (b"/CS0",)), (b"scn", (ZERO,)), (b"re", (0, 0, 1000, 1000)), (b"f", ()), (b"DI", MASK), (b"Q", ()),
    (b"re", (2000, 0, 1000, 1000)), (b"f", ()),
]
R6_INK_EVENTS = [(b"cs", (b"/CS0",)), (b"scn", (ONE,)), (b"re", (0, 0, 1000, 1000)), (b"f*", ()), (b"DI", MASK)]
PAGE_EVENTS = (
    [(b"q", ()), (b"BDC", (b"/OC", b"/MC0", 0)), (b"re", (0, 0, 382677, 547086)), (b"f", ()), (b"EMC", ())]
    + [(b"BDC", (b"/OC", b"/MC3", 3)), (b"k", (ZERO, ZERO, ZERO, ONE))] + _shape(-5000, 300000)
    + _shape(40000, 300000) + [(b"f", ()), (b"EMC", ()), (b"Q", ())]
)


def _table():
    return hqpath_decode.decode_table(TABLE_T)


def good():
    """{name: (events, table name or None, fills)} and {page name: (records, table name, fills)}; `fills` is the
    fill kind (docs/CONTENT_PACKS.md, "Colours, images and graphics state") at each f, f* and DI in order."""
    records = {
        "r1": (R1_EVENTS, "t", ["ink", "ink"]),
        "r1-plain": (R1_EVENTS, None, ["ink", "ink"]),
        "r2": (hqpath_decode.decode_record(R2, []), None, ["ink"]),
        "r3": (hqpath_decode.decode_record(R3, []), None, ["ink"]),
        "r4": (R4_EVENTS, None, ["ink"]),
        "r5-white": (R5_WHITE_EVENTS, None, ["white", "white", "ink"]),
        "r6-ink": (R6_INK_EVENTS, None, ["ink", "ink"]),
    }
    return records, {"p1": (hqpath.split(PAGE_EVENTS), "t", ["ink", "ink"])}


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


def _xz_with(data, filters):
    return lzma.compress(data, format=lzma.FORMAT_XZ, check=lzma.CHECK_CRC32, filters=filters)


def _dictionary_byte(container, value):
    """The container with its LZMA2 dictionary byte set to `value` and the block header's CRC32 made again (the
    LZMA2 data does not hold the dictionary size, so the container stays whole)."""
    end = 12 + (container[12] + 1) * 4 - 4
    header = bytearray(container[12:end])
    assert header[2:4] == b"\x21\x01", "one LZMA2 filter with no size fields"
    header[4] = value
    return container[:12] + bytes(header) + _crc(bytes(header)) + container[end + 4:]


def _ref_record(refs, layer=None, extra=b""):
    """A raw record of `refs` REFs to table T's one entry (each expands to 4 operators), all at (0, 0) so that
    every delta is 0, inside a run of `layer` when one is given, then the bare operator codes `extra`."""
    head, ops, misc = bytearray(), bytearray(b"\x33" * refs), bytearray(b"\x00" * refs)
    names = [] if layer is None else [b"/MC0", b"/OC"]
    if layer is not None:
        ops = bytearray([hqpath.CODE[b"BDC"]]) + ops + bytearray([hqpath.CODE[b"EMC"]])
        misc = bytearray([1, 0, layer]) + misc
    ops += extra
    hqpath.uvarint(head, len(names))
    for name in names:
        hqpath.uvarint(head, len(name))
        head += name
    for value in (len(ops), len(ops), 2 * refs):
        hqpath.uvarint(head, value)
    return bytes(head + ops + b"\x00" * (2 * refs) + misc)


def bad():
    """[(file name, decoded as, table or None, why)] and their bytes."""
    r1 = _record(R1_EVENTS, _table())
    gs = _record([(b"gs", (b"/GS0",))], [])
    xz3 = hqpath.xz_container(R3)
    check = len(xz3) - 12 - (int.from_bytes(xz3[-8:-4], "little") + 1) * 4 - 1
    page = _page_blob(*good()[1]["p1"][:2])
    gs_unused = b"\x02\x02/A\x04/GS0\x01\x01\x00\x1d\x01"
    short_entry = b"\x05\x01\x03\x22\x22\x22" + b"\x02" * 6
    image = (b"/Im0", 8, 1, 1, 1, ())
    begin, end = (b"BDC", (b"/OC", b"/MC0", 0)), (b"EMC", ())
    f, half, cs = (b"f", ()), (5, 1), (b"cs", (b"/CS0",))
    lzma2 = hqpath.XZ_FILTERS
    n = bytes([hqpath.CODE[b"n"]])
    quarter = hqpath_decode.MAX_OPERATORS // 4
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
        ("page-truncated", "page", "t", page[:-1], "the fifth record's container is one byte short"),
        ("record-name-no-slash", "record", None, _record([(b"gs", (b"GS0",))], []), "a name that does not begin with /"),
        ("record-name-unused", "record", None, gs_unused, "the record lists /A, which no operator uses"),
        ("record-bdc-not-oc", "record", None, _record([(b"BDC", (b"/OX", b"/MC0", 3)), end], []), "a BDC whose first operand is /OX, not /OC"),
        ("record-layer-limit", "record", None, _record([(b"LY", (4, 1))], []), "an LY of layer 4, outside 0 to 3"),
        ("record-scn-count", "record", None, b"\x00\x01\x01\x00\x2b\x02\x00\x00\x00\x00", "an scn whose operand count is 2, not 1"),
        ("record-ex-operands", "record", None, b"\x00\x01\x01\x00\x30\x01", "an EX whose operand count is 1, not 0"),
        ("record-digits-limit", "record", None, b"\x00\x01\x01\x00\x1c\x00" + b"\x80" * 9 + b"\x01",
         "a g whose digits are 2^62, beyond the limit: its zigzag 2^63 needs a 10-byte uvarint"),
        ("record-ref-coordinate-limit", "record", "t", _record(_shape(2**31 - 1000, 0), _table()),
         "a REF at x = 2^31 - 1000 whose expansion reaches x = 2^31 + 1000, outside the signed 32-bit range"),
        ("record-image-width", "record", None, _record([(b"DI", (b"/Im0", 0, 1, 1, 1, (), b""))], []), "a DI of width 0"),
        ("record-image-height", "record", None, _record([(b"DI", (b"/Im0", 8, 0, 1, 1, (), b""))], []), "a DI of height 0"),
        ("record-image-bits", "record", None, _record([(b"DI", (b"/Im0", 8, 1, 8, 1, (), b"\xa5"))], []), "a DI of 8 bits per component, not 1"),
        ("record-image-mask", "record", None, _record([(b"DI", (b"/Im0", 8, 1, 1, 0, (), b"\xa5"))], []), "a DI whose mask flag is 0, not 1"),
        ("record-image-decode", "record", None, _record([(b"DI", (b"/Im0", 8, 1, 1, 1, (ONE,), b"\xa5"))], []), "a DI whose Decode has 1 number, not 0 or 2"),
        ("record-image-short", "record", None, _record([(b"DI", image + (b"",))], []), "a DI of width 8 and height 1 with 0 data bytes, not ceil(8 / 8) x 1 = 1"),
        ("record-image-long", "record", None, _record([(b"DI", image + (b"\xa5\x00",))], []), "a DI of width 8 and height 1 with 2 data bytes, not 1"),
        ("table-entry-short", "table", None, short_entry, "an entry of three l, 6 coordinate numbers, fewer than 8"),
        ("xz-crc64", "xz", None, lzma.compress(R3, format=lzma.FORMAT_XZ, check=lzma.CHECK_CRC64), "an xz stream whose check is CRC64, not CRC32"),
        ("xz-header-check", "xz", None, xz3[:8] + bytes([xz3[8] ^ 0xFF]) + xz3[9:], "the stream header's CRC32 does not match"),
        ("xz-index-size", "xz", None, _index_size_plus_one(xz3), "the index gives an uncompressed size one more than the block's data"),
        ("xz-backward-size", "xz", None, _backward_plus_one(xz3), "the footer's backward size is 4 bytes too large: the index does not fit where it says"),
        ("xz-index-check", "xz", None, xz3[:-13] + bytes([xz3[-13] ^ 0xFF]) + xz3[-12:], "the index's CRC32 does not match"),
        ("page-restore-q", "page", None, _page_blob([[(b"Q", ())], [], [], [], []], None), "a Q with nothing saved"),
        ("page-restore-ex", "page", None, _page_blob([[(b"q", ()), (b"Q", ()), (b"EX", ())], [], [], [], []], None),
         "an EX with nothing saved (the q before it is already restored)"),
        ("page-scaffold-marked", "page", None, _page_blob([[begin, end], [], [], [], []], None), "a BDC and EMC in the scaffold"),
        ("page-ly-run", "page", None, _page_blob([[(b"LY", (0, 3))], [begin, end], [], [], []], None),
         "an LY that takes 3 operators from a layer record of 2"),
        ("page-ly-layer", "page", None, _page_blob([[(b"LY", (1, 2))], [], [begin, end], [], []], None),
         "an LY of layer 1 whose run's BDC names layer 0"),
        ("page-layer-leftover", "page", None, _page_blob([[], [begin, end], [], [], []], None),
         "a layer run in the ornaments record that no LY takes"),
        ("page-fill-cs", "page", None, _page_blob([[cs, (b"re", (0, 0, 1000, 1000)), f], [], [], [], []], None),
         "an f after a cs with no scn: a fill with no fill kind"),
        ("page-fill-scn-tint", "page", None, _page_blob([[cs, (b"scn", (half,)), (b"DI", MASK)], [], [], [], []], None),
         "a DI after scn 0.5, a tint other than 0 or 1: a fill with no fill kind"),
        ("page-fill-k-tint", "page", None, _page_blob([[(b"k", (ZERO, ZERO, ZERO, half)), (b"re", (0, 0, 1000, 1000)), f],
                                                        [], [], [], []], None),
         "an f after k 0 0 0 0.5, a tint other than 0 or 1: a fill with no fill kind"),
        ("page-fill-k-colour", "page", None, _page_blob([[(b"k", (ONE, ZERO, ZERO, ONE)), (b"re", (0, 0, 1000, 1000)), f],
                                                          [], [], [], []], None),
         "an f after k 1 0 0 1, a cyan other than 0: a fill with no fill kind"),
        ("page-fill-g-tint", "page", None, _page_blob([[(b"g", (half,)), (b"re", (0, 0, 1000, 1000)), (b"f*", ())],
                                                        [], [], [], []], None),
         "an f* after g 0.5, a tint other than 0 or 1: a fill with no fill kind"),
        ("table-coordinate-limit", "table", None, hqpath.encode_table([((b"l", (2**32, 0)),) + ((b"l", (2**32, 0)),) * 3]),
         "an entry whose relative x is 2^32, outside 33 bits, though no REF uses it"),
        ("xz-x86", "xz", None, _xz_with(R3, [{"id": lzma.FILTER_X86}] + lzma2), "an x86 BCJ filter before the LZMA2 filter"),
        ("xz-delta", "xz", None, _xz_with(R3, [{"id": lzma.FILTER_DELTA, "dist": 1}] + lzma2), "a delta filter before the LZMA2 filter"),
        ("xz-dictionary", "xz", None, _dictionary_byte(xz3, 29), "an LZMA2 dictionary of 96 MiB, over 64 MiB"),
        ("xz-data-limit", "xz", None, _xz_with(bytes((64 << 20) + 1), [{"id": lzma.FILTER_LZMA2, "preset": 0}]),
         "a container of 64 MiB and one byte of data, over 64 MiB"),
        ("record-image-width-limit", "record", None, _record([(b"DI", (b"/Im0", 2**31, 1, 1, 1, (), b""))], []),
         "a DI of width 2^31, outside the signed 32-bit range (refused before its data, which would be 2^28 bytes)"),
        ("record-image-height-limit", "record", None, _record([(b"DI", (b"/Im0", 8, 2**31, 1, 1, (), b""))], []),
         "a DI of height 2^31, outside the signed 32-bit range (refused before its data, which would be 2^31 bytes)"),
        ("page-record-operators", "page", "t", hqpath.page_blob(
            [hqpath.xz_container(_ref_record(quarter, extra=n))] + [hqpath.xz_container(b"\x00" * 4)] * 4),
         "a scaffold of 2^18 REFs and an n: 2^20 + 1 operators after REF expansion, over the limit of 2^20"),
        ("page-joined-operators", "page", "t", hqpath.page_blob(
            [hqpath.xz_container(_record([(b"LY", (0, 4 * (quarter // 2) - 2)), (b"LY", (3, 4 * (quarter // 2) + 2)),
                                          (b"n", ())], []))]
            + [hqpath.xz_container(_ref_record(quarter // 2 - 1, 0))] + [hqpath.xz_container(b"\x00" * 4)] * 2
            + [hqpath.xz_container(_ref_record(quarter // 2, 3))]),
         "records each within 2^20 operators whose joined list is 2^20 + 1, over the limit"),
    ]
    return [("%s.bad" % name, kind, table, why, data) for name, kind, table, data, why in cases]


def _index_size_plus_one(container):
    """The container with its index record's uncompressed size (one byte for record r3) plus one, the index CRC32 made again."""
    start = len(container) - 12 - (int.from_bytes(container[-8:-4], "little") + 1) * 4
    index = bytearray(container[start:-16])
    unpadded, rest = _read_vli(bytes(index[2:]))
    at = len(index) - len(rest)
    index[at] += 1
    return container[:start] + bytes(index) + _crc(bytes(index)) + container[-12:]


def _backward_plus_one(container):
    backward = (int.from_bytes(container[-8:-4], "little") + 1).to_bytes(4, "little")
    return container[:-12] + _crc(backward + b"\x00\x01") + backward + b"\x00\x01YZ"


def _svarint(n):
    out = bytearray()
    hqpath.svarint(out, n)
    return bytes(out)


def _page_blob(records, table_name):
    index = {key: i for i, key in enumerate(_table())} if table_name else {}
    return hqpath.page_blob([hqpath.xz_container(hqpath.encode_record(r, index)) for r in records])


def files() -> dict:
    """{file name: bytes} of the whole directory but README.md."""
    out = {"t.table": TABLE_T}
    records, pages = good()
    index = {"format": "holyquran-hqpath-vectors", "version": 1, "tables": ["t"], "records": [], "pages": [], "bad": []}
    for name, (events, table, fills) in records.items():
        raw = _record(events, _table() if table else [])
        out[name + ".record"] = raw
        out[name + ".record.xz"] = hqpath.xz_container(raw)
        out[name + ".dump"] = hqpath_decode.dump(events)
        index["records"].append({"name": name, "table": table, "fills": fills})
    for name, (page_records, table, fills) in pages.items():
        out[name + ".page"] = _page_blob(page_records, table)
        out[name + ".dump"] = hqpath_decode.page_dump(page_records)
        index["pages"].append({"name": name, "table": table, "fills": fills})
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
