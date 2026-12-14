"""A size estimate for a lossless fixed-point encoding of a content stream.

Each number becomes an integer scaled by 10^D, where D is the largest number of
decimal places in the stream, so every value is kept exactly. Path coordinates
are delta-coded against the previous point; integers are zigzag varints; an
operator is one byte; names go once into a table. decode() rebuilds the
operators and the exact scaled integers, and the probe checks that round trip.
"""

from content import PATH_CONSTRUCT, decimals

OPS = sorted(
    [b"m", b"l", b"c", b"v", b"y", b"h", b"re", b"f", b"F", b"f*", b"B", b"B*", b"b", b"b*", b"S", b"s", b"n"]
    + [b"W", b"W*", b"q", b"Q", b"cm", b"gs", b"Do", b"BDC", b"BMC", b"EMC", b"cs", b"CS", b"sc", b"scn"]
    + [b"SC", b"SCN", b"g", b"G", b"k", b"K", b"rg", b"RG", b"w", b"J", b"j", b"M", b"d", b"i", b"ri", b"TL"]
)
OP_CODE = {op: i for i, op in enumerate(OPS)}
ARITY = dict(PATH_CONSTRUCT)
ARITY.update({op: 0 for op in (b"f", b"F", b"f*", b"B", b"B*", b"b", b"b*", b"S", b"s", b"n", b"W", b"W*", b"q", b"Q", b"EMC")})
ARITY.update({b"cm": 6, b"gs": 1, b"Do": 1, b"BDC": 2, b"BMC": 1, b"cs": 1, b"CS": 1, b"g": 1, b"G": 1})
ARITY.update({b"k": 4, b"K": 4, b"rg": 3, b"RG": 3, b"w": 1, b"J": 1, b"j": 1, b"M": 1, b"d": 2, b"i": 1, b"ri": 1, b"TL": 1})
NAME_OPS = {b"Do", b"gs", b"cs", b"CS", b"ri", b"BMC"}
DELTA_PAIRS = {b"m": 1, b"l": 1, b"c": 3, b"v": 2, b"y": 2, b"re": 1}


class Unencodable(Exception):
    pass


def scaled(tok, d):
    neg = tok.startswith(b"-")
    body = tok.lstrip(b"+-")
    whole, _, frac = body.partition(b".")
    value = int(whole or b"0") * 10**d + int((frac + b"0" * d)[:d] or b"0")
    return -value if neg else value


def canonical(toks):
    d = max((decimals(t) for t in toks if t[0] in b"+-.0123456789"), default=0)
    out, operands, arr = [], [], None
    for t in toks:
        if t[0] in b"+-.0123456789":
            (operands if arr is None else arr).append(scaled(t, d))
        elif t.startswith(b"/"):
            (operands if arr is None else arr).append(t)
        elif t == b"[":
            arr = []
        elif t == b"]":
            operands.append(arr)
            arr = None
        else:
            out.append((t, operands))
            operands = []
    return d, out


def _zz(n):
    return n * 2 if n >= 0 else -n * 2 - 1


def _unzz(n):
    return n >> 1 if not n & 1 else -((n + 1) >> 1)


def _uvarint(out, n):
    while True:
        b = n & 0x7F
        n >>= 7
        if n:
            out.append(b | 0x80)
        else:
            out.append(b)
            return


def encode(d, ops):
    names = sorted({o for _, operands in ops for o in operands if isinstance(o, bytes)})
    name_index = {n: i for i, n in enumerate(names)}
    out = bytearray()
    _uvarint(out, d)
    _uvarint(out, len(names))
    for n in names:
        _uvarint(out, len(n))
        out += n
    _uvarint(out, len(ops))
    px = py = 0
    for op, operands in ops:
        if op not in OP_CODE:
            raise Unencodable(op)
        out.append(OP_CODE[op])
        if op in ARITY:
            if len(operands) != ARITY[op]:
                raise Unencodable(f"{op!r} with {len(operands)} operands")
        else:
            _uvarint(out, len(operands))
        pairs = DELTA_PAIRS.get(op, 0)
        for i, o in enumerate(operands):
            kind = _kind(op, i)
            if kind != ("name" if isinstance(o, bytes) else "array" if isinstance(o, list) else "num"):
                raise Unencodable(f"{op!r} operand {i}")
            if kind == "name":
                _uvarint(out, name_index[o])
            elif kind == "array":
                _uvarint(out, len(o))
                for x in o:
                    _uvarint(out, _zz(x))
            elif i < pairs * 2:
                if i % 2 == 0:
                    _uvarint(out, _zz(o - px))
                    px = o
                else:
                    _uvarint(out, _zz(o - py))
                    py = o
            else:
                _uvarint(out, _zz(o))
    return bytes(out)


class _Reader:
    def __init__(self, data):
        self.data, self.pos = data, 0

    def byte(self):
        b = self.data[self.pos]
        self.pos += 1
        return b

    def uvarint(self):
        n = shift = 0
        while True:
            b = self.byte()
            n |= (b & 0x7F) << shift
            shift += 7
            if not b & 0x80:
                return n


def decode(data):
    """Rebuilds (d, ops) from encode()'s bytes."""
    r = _Reader(data)
    d = r.uvarint()
    names = []
    for _ in range(r.uvarint()):
        n = r.uvarint()
        names.append(r.data[r.pos : r.pos + n])
        r.pos += n
    ops = []
    px = py = 0
    for _ in range(r.uvarint()):
        op = OPS[r.byte()]
        count = ARITY[op] if op in ARITY else r.uvarint()
        pairs = DELTA_PAIRS.get(op, 0)
        operands = []
        for i in range(count):
            kind = _kind(op, i)
            if kind == "name":
                operands.append(names[r.uvarint()])
            elif kind == "array":
                operands.append([_unzz(r.uvarint()) for _ in range(r.uvarint())])
            elif i < pairs * 2:
                if i % 2 == 0:
                    px += _unzz(r.uvarint())
                    operands.append(px)
                else:
                    py += _unzz(r.uvarint())
                    operands.append(py)
            else:
                operands.append(_unzz(r.uvarint()))
        ops.append((op, operands))
    return d, ops


def _kind(op, i):
    if op in NAME_OPS or (op == b"BDC" and i < 2):
        return "name"
    if op == b"d" and i == 0:
        return "array"
    return "num"
