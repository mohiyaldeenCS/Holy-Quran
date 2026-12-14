"""Lossless encodings of flatten.py's operator records, for measuring size only.

A record is a list of (operator, operands). `encode_record` writes it either
interleaved (S2a's layout: operator byte, then its operands as varints) or split
into three streams (operators; path coordinates; everything else). Coordinates are
zigzag varints of the difference from the previous point. Given a table of shared
subpaths, a subpath found in it becomes `REF` (index, start point). Every decoder
gives back the record exactly; the measuring run compares each one.
"""

import lzma
import zlib
from collections import Counter

import encode
from flatten import PATH_OPS
from pdf import Surprise

SYNTHETIC = [b"BX", b"EX", b"DI", b"LY", b"REF"]
OPS = encode.OPS + SYNTHETIC
OP_CODE = {op: i for i, op in enumerate(OPS)}
ARITY = dict(encode.ARITY)
NAME_OPS = {b"gs", b"cs", b"CS", b"ri", b"BMC"}
SUBPATH_OPS = {b"l", b"c", b"v", b"y", b"h"}
MIN_SHARED_COORDS = 8
XZ_FILTERS = [{"id": lzma.FILTER_LZMA2, "preset": 9 | lzma.PRESET_EXTREME}]


def zz(n):
    return n * 2 if n >= 0 else -n * 2 - 1


def unzz(n):
    return n >> 1 if not n & 1 else -((n + 1) >> 1)


def uvarint(out, n):
    while n > 0x7F:
        out.append((n & 0x7F) | 0x80)
        n >>= 7
    out.append(n)


class Reader:
    def __init__(self, data, pos=0):
        self.data, self.pos = data, pos

    def u(self):
        data, pos = self.data, self.pos
        b = data[pos]
        n, shift = b & 0x7F, 7
        pos += 1
        while b & 0x80:
            b = data[pos]
            n |= (b & 0x7F) << shift
            shift += 7
            pos += 1
        self.pos = pos
        return n

    def s(self):
        return unzz(self.u())

    def take(self, n):
        out = self.data[self.pos : self.pos + n]
        self.pos += n
        return out


def subpath_key(events, i):
    """(key, end) of the subpath starting with the `m` at events[i]: ops and coordinates relative to its start."""
    x0, y0 = events[i][1]
    j = i + 1
    while j < len(events) and events[j][0] in SUBPATH_OPS:
        j += 1
    key = tuple((op, tuple(v - (y0 if k & 1 else x0) for k, v in enumerate(args))) for op, args in events[i + 1 : j])
    return key, j


def shared_table(records):
    """Subpaths that occur at least twice across the records, most frequent first."""
    counts = Counter()
    for events in records:
        i = 0
        while i < len(events):
            if events[i][0] == b"m":
                key, j = subpath_key(events, i)
                if sum(len(a) for _, a in key) >= MIN_SHARED_COORDS:
                    counts[key] += 1
                i = j
            else:
                i += 1
    return [k for k, n in sorted(counts.items(), key=lambda kv: -kv[1]) if n >= 2]


def encode_table(table):
    ops, xy = bytearray(), bytearray()
    uvarint(ops, len(table))
    for key in table:
        uvarint(ops, len(key))
        px = py = 0
        for op, args in key:
            ops.append(OP_CODE[op])
            for k, v in enumerate(args):
                if k & 1:
                    uvarint(xy, zz(v - py))
                    py = v
                else:
                    uvarint(xy, zz(v - px))
                    px = v
    head = bytearray()
    uvarint(head, len(ops))
    return bytes(head + ops + xy)


def decode_table(data):
    r = Reader(data)
    n_ops = r.u()
    ops = Reader(data, r.pos)
    xy = Reader(data, r.pos + n_ops)
    table = []
    for _ in range(ops.u()):
        key, px, py = [], 0, 0
        for _ in range(ops.u()):
            op = OPS[ops.data[ops.pos]]
            ops.pos += 1
            args = []
            for k in range(PATH_OPS.get(op, 0)):
                if k & 1:
                    py += xy.s()
                    args.append(py)
                else:
                    px += xy.s()
                    args.append(px)
            key.append((op, tuple(args)))
        table.append(tuple(key))
    return table


def _names(events):
    names = set()
    for op, args in events:
        if op in (b"BX", b"DI"):
            names.add(args[0])
        elif op in NAME_OPS or op == b"BDC":
            names.update(a for a in args if isinstance(a, bytes))
    return sorted(names)


def encode_record(events, split, table_index=None):
    names = _names(events)
    name_index = {n: i for i, n in enumerate(names)}
    ops, xy, misc = (bytearray(), bytearray(), bytearray()) if split else (bytearray(),) * 3
    px = py = 0
    count = 0
    i = 0
    while i < len(events):
        op, args = events[i]
        if table_index is not None and op == b"m":
            key, j = subpath_key(events, i)
            idx = table_index.get(key)
            if idx is not None:
                ops.append(OP_CODE[b"REF"])
                uvarint(misc, idx)
                uvarint(xy, zz(args[0] - px))
                uvarint(xy, zz(args[1] - py))
                px, py = args
                for k_op, k_args in key:
                    if k_args:
                        px, py = args[0] + k_args[-2], args[1] + k_args[-1]
                count += 1
                i = j
                continue
        if op not in OP_CODE or op == b"REF":
            raise Surprise(f"operator {op!r} has no code")
        ops.append(OP_CODE[op])
        count += 1
        i += 1
        if op in PATH_OPS:
            for k, v in enumerate(args):
                if op == b"re" and k >= 2:
                    uvarint(xy, zz(v))
                elif k & 1:
                    uvarint(xy, zz(v - py))
                    py = v
                else:
                    uvarint(xy, zz(v - px))
                    px = v
        elif op == b"BX":
            uvarint(misc, name_index[args[0]])
            _decs(misc, args[1:])
        elif op == b"DI":
            name, w, h, bpc, mask, dec_arr, data = args
            uvarint(misc, name_index[name])
            for v in (w, h, bpc, mask, len(dec_arr)):
                uvarint(misc, v)
            _decs(misc, dec_arr)
            uvarint(misc, len(data))
            misc += data
        elif op == b"LY":
            uvarint(misc, args[0])
            uvarint(misc, args[1])
        elif op == b"BDC":
            uvarint(misc, name_index[args[0]])
            uvarint(misc, name_index[args[1]])
            uvarint(misc, args[2])
        else:
            if op in ARITY:
                if len(args) != ARITY[op]:
                    raise Surprise(f"{op!r} with {len(args)} operands")
            else:
                uvarint(misc, len(args))
            for a in args:
                if (op in NAME_OPS) != isinstance(a, bytes):
                    raise Surprise(f"{op!r} operand of unexpected kind")
                if op in NAME_OPS:
                    uvarint(misc, name_index[a])
                else:
                    _decs(misc, (a,))
    head = bytearray()
    uvarint(head, len(names))
    for n in names:
        uvarint(head, len(n))
        head += n
    uvarint(head, count)
    if not split:
        return bytes(head + ops)
    uvarint(head, len(ops))
    uvarint(head, len(xy))
    return bytes(head + ops + xy + misc)


def _decs(out, values):
    for digits, places in values:
        uvarint(out, places)
        uvarint(out, zz(digits))


def _read_decs(r, n):
    out = []
    for _ in range(n):
        places = r.u()
        out.append((r.s(), places))
    return tuple(out)


def decode_record(data, split, table=None):
    r = Reader(data)
    names = []
    for _ in range(r.u()):
        names.append(bytes(r.take(r.u())))
    count = r.u()
    if split:
        n_ops, n_xy = r.u(), r.u()
        ops = Reader(data, r.pos)
        xy = Reader(data, r.pos + n_ops)
        misc = Reader(data, r.pos + n_ops + n_xy)
    else:
        ops = xy = misc = r
    out = []
    px = py = 0
    for _ in range(count):
        op = OPS[ops.data[ops.pos]]
        ops.pos += 1
        if op in PATH_OPS:
            args = []
            for k in range(PATH_OPS[op]):
                if op == b"re" and k >= 2:
                    args.append(xy.s())
                elif k & 1:
                    py += xy.s()
                    args.append(py)
                else:
                    px += xy.s()
                    args.append(px)
            out.append((op, tuple(args)))
        elif op == b"REF":
            key = table[misc.u()]
            px += xy.s()
            py += xy.s()
            x0, y0 = px, py
            out.append((b"m", (x0, y0)))
            for k_op, k_args in key:
                absolute = tuple(v + (y0 if k & 1 else x0) for k, v in enumerate(k_args))
                if absolute:
                    px, py = absolute[-2], absolute[-1]
                out.append((k_op, absolute))
        elif op == b"BX":
            out.append((op, (names[misc.u()],) + _read_decs(misc, 10)))
        elif op == b"DI":
            name = names[misc.u()]
            w, h, bpc, mask, n_dec = (misc.u() for _ in range(5))
            dec_arr = _read_decs(misc, n_dec)
            data_bytes = bytes(misc.take(misc.u()))
            out.append((op, (name, w, h, bpc, mask, dec_arr, data_bytes)))
        elif op == b"LY":
            out.append((op, (misc.u(), misc.u())))
        elif op == b"BDC":
            out.append((op, (names[misc.u()], names[misc.u()], misc.u())))
        else:
            n = ARITY[op] if op in ARITY else misc.u()
            if op in NAME_OPS:
                out.append((op, tuple(names[misc.u()] for _ in range(n))))
            else:
                out.append((op, _read_decs(misc, n)))
    return out


def build_zdict(samples, size=32768, piece=24, step=4):
    """A preset dictionary from byte pieces that recur across samples; the most frequent last."""
    counts = Counter()
    for s in samples:
        counts.update(list(dict.fromkeys(s[i : i + piece] for i in range(0, len(s) - piece + 1, step))))
    chosen, joined = [], bytearray()
    for p, n in counts.most_common():
        if n < 2 or len(joined) + piece > size:
            break
        if p not in joined:
            chosen.append(p)
            joined += p
    out = b"".join(reversed(chosen))
    return bytes(out[-size:])


def deflate(data, zdict=None):
    if zdict is None:
        return zlib.compress(data, 9)
    c = zlib.compressobj(9, zlib.DEFLATED, 15, 9, zlib.Z_DEFAULT_STRATEGY, zdict)
    return c.compress(data) + c.flush()


def inflate(data, zdict=None):
    if zdict is None:
        return zlib.decompress(data)
    d = zlib.decompressobj(15, zdict)
    return d.decompress(data) + d.flush()


def xz(data):
    return lzma.compress(data, format=lzma.FORMAT_RAW, filters=XZ_FILTERS)


def unxz(data):
    return lzma.decompress(data, format=lzma.FORMAT_RAW, filters=XZ_FILTERS)
