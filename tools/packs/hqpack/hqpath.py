"""The `hqpath` 1 encoder (docs/CONTENT_PACKS.md, "The drawing"; S2's `codec.py` with
`split=True`, reimplemented): records of one page, the part's shared-subpath table, the xz
container and the page blob. `hqpath_decode` is the independent reader; the builder and the
verifier decode everything this writes and compare.

An operator is `(op, operands)` as `pdf_pages` gives it: path operands are integers in
thousandths of a point, other numbers `(digits, places)`, names the token with its `/`.
"""

from __future__ import annotations

import lzma
from collections import Counter

from .errors import PackError

OPS = (
    b"B", b"B*", b"BDC", b"BMC", b"CS", b"Do", b"EMC", b"F", b"G", b"J", b"K", b"M", b"Q", b"RG",
    b"S", b"SC", b"SCN", b"TL", b"W", b"W*", b"b", b"b*", b"c", b"cm", b"cs", b"d", b"f", b"f*",
    b"g", b"gs", b"h", b"i", b"j", b"k", b"l", b"m", b"n", b"q", b"re", b"rg", b"ri", b"s", b"sc",
    b"scn", b"v", b"w", b"y", b"BX", b"EX", b"DI", b"LY", b"REF",
)
CODE = {op: code for code, op in enumerate(OPS)}
ALLOWED = frozenset((
    b"BDC", b"EMC", b"q", b"Q", b"cm", b"gs", b"cs", b"scn", b"k", b"g", b"TL", b"m", b"l", b"c",
    b"v", b"y", b"h", b"re", b"f", b"f*", b"W", b"n", b"BX", b"EX", b"DI", b"LY", b"REF",
))
PATH = {b"m": 2, b"l": 2, b"c": 6, b"v": 4, b"y": 4, b"re": 4}
DECIMALS = {b"cm": 6, b"k": 4, b"g": 1, b"TL": 1}
NAMED = frozenset((b"gs", b"cs"))
BARE = frozenset((b"h", b"f", b"f*", b"W", b"n", b"q", b"Q", b"EMC"))
SUBPATH = frozenset((b"l", b"c", b"v", b"y", b"h"))
MIN_SHARED_COORDINATES = 8
LAYER_COUNT = 4
RECORDS = LAYER_COUNT + 1
MAX_UVARINT = 2**63 - 1
XZ_FILTERS = [{"id": lzma.FILTER_LZMA2, "preset": 9 | lzma.PRESET_EXTREME}]


def uvarint(out: bytearray, n: int) -> None:
    if n < 0 or n > MAX_UVARINT:
        raise PackError("an integer is outside the uvarint range")
    while n > 0x7F:
        out.append((n & 0x7F) | 0x80)
        n >>= 7
    out.append(n)


def svarint(out: bytearray, n: int) -> None:
    uvarint(out, n * 2 if n >= 0 else -n * 2 - 1)


def split(events):
    """(scaffold, [ornaments, header, marks, text]): each layer run moved to its record and
    replaced in the scaffold by `LY layer count`."""
    scaffold, layers = [], [[] for _ in range(LAYER_COUNT)]
    layer = None
    for event in events:
        op = event[0]
        if layer is None:
            if op == b"BDC":
                layer, start = event[1][2], len(layers[event[1][2]])
                layers[layer].append(event)
                continue
            if op in (b"EMC", b"LY", b"REF"):
                raise PackError("%s outside a layer run" % op.decode("ascii"))
            scaffold.append(event)
            continue
        if op in (b"BDC", b"LY", b"REF"):
            raise PackError("%s inside a layer run" % op.decode("ascii"))
        layers[layer].append(event)
        if op == b"EMC":
            scaffold.append((b"LY", (layer, len(layers[layer]) - start)))
            layer = None
    if layer is not None:
        raise PackError("a layer run is not closed")
    return [scaffold] + layers


def join(records):
    """The operator list `split` was given."""
    scaffold, layers = records[0], records[1:]
    out, taken = [], [0] * LAYER_COUNT
    for event in scaffold:
        if event[0] == b"LY":
            layer, count = event[1]
            if layer >= LAYER_COUNT or taken[layer] + count > len(layers[layer]):
                raise PackError("an LY takes more operators than its layer record holds")
            out += layers[layer][taken[layer]:taken[layer] + count]
            taken[layer] += count
        else:
            out.append(event)
    if taken != [len(layer) for layer in layers]:
        raise PackError("the layer records hold operators no LY takes")
    return out


def subpath_key(events, i):
    """(key, end): the `m` at `i` and the run of l c v y h after it, relative to the `m`'s point."""
    x0, y0 = events[i][1]
    j = i + 1
    while j < len(events) and events[j][0] in SUBPATH:
        j += 1
    key = tuple(
        (op, tuple(v - (y0 if k & 1 else x0) for k, v in enumerate(args))) for op, args in events[i + 1:j]
    )
    return key, j


def shared_table(records):
    """Keys of 8 or more coordinates that occur at least twice, by count, ties by first occurrence."""
    counts = Counter()
    for events in records:
        i = 0
        while i < len(events):
            if events[i][0] == b"m":
                key, j = subpath_key(events, i)
                if sum(len(args) for _, args in key) >= MIN_SHARED_COORDINATES:
                    counts[key] += 1
                i = j
            else:
                i += 1
    return [key for key, n in sorted(counts.items(), key=lambda item: -item[1]) if n >= 2]


def encode_table(table) -> bytes:
    ops, coords = bytearray(), bytearray()
    uvarint(ops, len(table))
    for key in table:
        uvarint(ops, len(key))
        px = py = 0
        for op, args in key:
            ops.append(CODE[op])
            for k, v in enumerate(args):
                if k & 1:
                    svarint(coords, v - py)
                    py = v
                else:
                    svarint(coords, v - px)
                    px = v
    head = bytearray()
    uvarint(head, len(ops))
    return bytes(head + ops + coords)


def record_names(events):
    names = set()
    for op, args in events:
        if op in (b"BX", b"DI") or op in NAMED:
            names.add(args[0])
        elif op == b"BDC":
            names.update(args[:2])
    return sorted(names)


def encode_record(events, table_index) -> bytes:
    names = record_names(events)
    index = {name: i for i, name in enumerate(names)}
    ops, coords, misc = bytearray(), bytearray(), bytearray()
    base = [0, 0]
    i = 0
    while i < len(events):
        op, args = events[i]
        if op == b"m":
            _count(op, args, 2)
            key, j = subpath_key(events, i)
            entry = table_index.get(key)
            if entry is not None:
                ops.append(CODE[b"REF"])
                _pair(coords, base, args[0], args[1])
                uvarint(misc, entry)
                for _, key_args in key:
                    if key_args:
                        base[0], base[1] = args[0] + key_args[-2], args[1] + key_args[-1]
                i = j
                continue
        if op not in ALLOWED or op in (b"REF",):
            raise PackError("an operator hqpath 1 does not allow")
        ops.append(CODE[op])
        _operands(op, args, coords, misc, base, index)
        i += 1
    head = bytearray()
    uvarint(head, len(names))
    for name in names:
        uvarint(head, len(name))
        head += name
    uvarint(head, len(ops))
    uvarint(head, len(ops))
    uvarint(head, len(coords))
    return bytes(head + ops + coords + misc)


def _pair(coords, base, x, y):
    svarint(coords, x - base[0])
    svarint(coords, y - base[1])
    base[0], base[1] = x, y


def _operands(op, args, coords, misc, base, index):
    if op in PATH:
        _count(op, args, PATH[op])
        if op == b"re":
            _pair(coords, base, args[0], args[1])
            svarint(coords, args[2])
            svarint(coords, args[3])
        else:
            for k in range(0, len(args), 2):
                _pair(coords, base, args[k], args[k + 1])
    elif op in BARE:
        _count(op, args, 0)
    elif op in DECIMALS:
        _count(op, args, DECIMALS[op])
        _decimals(misc, args)
    elif op == b"scn":
        _count(op, args, 1)
        uvarint(misc, 1)
        _decimals(misc, args)
    elif op == b"EX":
        _count(op, args, 0)
        uvarint(misc, 0)
    elif op in NAMED:
        _count(op, args, 1)
        uvarint(misc, index[args[0]])
    elif op == b"BDC":
        _count(op, args, 3)
        for value in (index[args[0]], index[args[1]], args[2]):
            uvarint(misc, value)
    elif op == b"BX":
        _count(op, args, 11)
        uvarint(misc, index[args[0]])
        _decimals(misc, args[1:])
    elif op == b"DI":
        name, width, height, bits, mask, decode, data = args
        uvarint(misc, index[name])
        for value in (width, height, bits, mask, len(decode)):
            uvarint(misc, value)
        _decimals(misc, decode)
        uvarint(misc, len(data))
        misc += data
    elif op == b"LY":
        _count(op, args, 2)
        uvarint(misc, args[0])
        uvarint(misc, args[1])


def _count(op, args, n):
    if len(args) != n:
        raise PackError("%s has %d operands, not %d" % (op.decode("ascii"), len(args), n))


def _decimals(misc, values):
    for digits, places in values:
        uvarint(misc, places)
        svarint(misc, digits)


def xz_container(data: bytes) -> bytes:
    return lzma.compress(data, format=lzma.FORMAT_XZ, check=lzma.CHECK_CRC32, filters=XZ_FILTERS)


def page_blob(containers) -> bytes:
    if len(containers) != RECORDS:
        raise PackError("a page has %d records, not %d" % (len(containers), RECORDS))
    out = bytearray()
    for container in containers:
        uvarint(out, len(container))
        out += container
    return bytes(out)
