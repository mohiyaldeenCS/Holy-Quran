"""The `hqpath` 1 reader the verifier uses (docs/CONTENT_PACKS.md, "The drawing" and
"Verification by the app" step 6). It shares no code with the encoder: its own operator
table, varint reader, record and table layout, xz container check and canonical dump.

Every rule the format gives a reader is enforced: one xz stream of one block with a CRC32
check and nothing before or after it; shortest uvarints of at most 9 bytes; names in
strictly ascending bytewise order, each one used; streams that end exactly where the next
begins; only the allowed operator codes (`l c v y h` in the table); indexes, counts and
numbers within their limits; image data of exactly its rows; one LZMA2 filter with a dictionary
of at most 64 MiB and at most 64 MiB of data per container; at most 2^20 operators in a record
after `REF` expansion and in a page's joined list, counted while they are made; no `Q` or `EX`
on a page with nothing to restore, and no `f`, `f*` or `DI` painted with no fill kind (D-270).
Messages name the rule, never the data.
"""

from __future__ import annotations

import binascii
import lzma

from .errors import PackError

_NAMES = (
    "B B* BDC BMC CS Do EMC F G J K M Q RG S SC SCN TL W W* b b* c cm cs d f f* g gs h i j k l m n q re "
    "rg ri s sc scn v w y BX EX DI LY REF"
).split()
_ALLOWED = frozenset(
    "BDC EMC q Q cm gs cs scn k g TL m l c v y h re f f* W n BX EX DI LY REF".split()
)
_TABLE_CODES = {34: "l", 22: "c", 44: "v", 46: "y", 30: "h"}
_PAIRS = {"m": 1, "l": 1, "c": 3, "v": 2, "y": 2}
_DECIMALS = {"cm": 6, "k": 4, "g": 1, "TL": 1}
_INT32 = (-(2**31), 2**31 - 1)
_DIGITS = (-(2**62), 2**62 - 1)
_MAX_PLACES = 9
_LAYERS = 4
_TABLE_COORDINATE = 2**32
MAX_OPERATORS = 2**20
_MAX_DATA = 64 << 20
_LZMA2 = 0x21
_MAX_DICTIONARY = 28  # LZMA2's dictionary byte for 64 MiB, preset 9's
_XZ_MAGIC = b"\xfd7zXZ\x00"
_XZ_FLAGS = b"\x00\x01"


class _Reader:
    def __init__(self, data, start, end, what):
        self.data, self.pos, self.end, self.what = data, start, end, what

    def byte(self):
        if self.pos >= self.end:
            raise PackError("%s is truncated" % self.what)
        value = self.data[self.pos]
        self.pos += 1
        return value

    def u(self):
        value, shift = 0, 0
        for count in range(1, 10):
            b = self.byte()
            value |= (b & 0x7F) << shift
            shift += 7
            if not b & 0x80:
                if b == 0 and count > 1:
                    raise PackError("%s holds a uvarint that is not in its shortest form" % self.what)
                return value
        raise PackError("%s holds a uvarint longer than 9 bytes" % self.what)

    def s(self):
        n = self.u()
        return -((n + 1) >> 1) if n & 1 else n >> 1

    def take(self, n):
        if n > self.end - self.pos:
            raise PackError("%s is truncated" % self.what)
        out = bytes(self.data[self.pos:self.pos + n])
        self.pos += n
        return out

    def done(self):
        if self.pos != self.end:
            raise PackError("%s does not end where it must" % self.what)


def unxz(container: bytes) -> bytes:
    """The data of one xz stream of one block with a CRC32 check; anything more is refused."""
    if len(container) < 24 or container[:6] != _XZ_MAGIC or container[6:8] != _XZ_FLAGS:
        raise PackError("an xz container does not begin with a CRC32 stream header")
    if _crc(container[6:8]) != container[8:12]:
        raise PackError("an xz stream header fails its CRC32")
    footer = container[-12:]
    if footer[10:12] != b"YZ" or footer[8:10] != _XZ_FLAGS or _crc(footer[4:10]) != footer[:4]:
        raise PackError("an xz container does not end with its stream footer (padding or trailing bytes)")
    index_size = (int.from_bytes(footer[4:8], "little") + 1) * 4
    index_start = len(container) - 12 - index_size
    if index_start < 12:
        raise PackError("an xz container's index does not fit")
    index = _Reader(container, index_start, len(container) - 12, "an xz index")
    if index.byte() != 0 or index.u() != 1:
        raise PackError("an xz container does not hold exactly one block")
    unpadded, size = index.u(), index.u()
    if container[index.pos:index.end - 4].strip(b"\x00") or (index.end - 4 - index.pos) > 3:
        raise PackError("an xz index is malformed")
    if _crc(container[index_start:index.end - 4]) != container[index.end - 4:index.end]:
        raise PackError("an xz index fails its CRC32")
    if 12 + unpadded + (-unpadded % 4) != index_start:
        raise PackError("an xz block does not fill the space before the index")
    if size > _MAX_DATA:
        raise PackError("an xz container holds more than 64 MiB of data")
    _check_filters(container, index_start)
    decompressor = lzma.LZMADecompressor(format=lzma.FORMAT_XZ)
    try:
        data = decompressor.decompress(container, max_length=size + 1)
    except lzma.LZMAError:
        raise PackError("an xz container is damaged or fails its check") from None
    if not decompressor.eof or decompressor.unused_data or len(data) != size:
        raise PackError("an xz container is more than one stream or is truncated")
    return data


def _check_filters(container, index_start):
    """The block's filter chain is one LZMA2 filter whose dictionary is at most 64 MiB: no BCJ or delta filter."""
    header_end = 12 + (container[12] + 1) * 4 - 4
    if container[12] == 0 or header_end + 4 > index_start:
        raise PackError("an xz block header does not fit")
    header = _Reader(container, 13, header_end, "an xz block header")
    flags = header.byte()
    if flags & 0x03:
        raise PackError("an xz block's filter chain is not exactly one LZMA2 filter")
    for present in (0x40, 0x80):
        if flags & present:
            header.u()
    if header.u() != _LZMA2 or header.u() != 1:
        raise PackError("an xz block's filter chain is not exactly one LZMA2 filter")
    if header.byte() > _MAX_DICTIONARY:
        raise PackError("an xz block's LZMA2 dictionary is over 64 MiB")


def _crc(data):
    return (binascii.crc32(data) & 0xFFFFFFFF).to_bytes(4, "little")


def decode_table(data: bytes) -> list:
    """The shared-subpath table: [((op, (relative coordinates...)), ...)]."""
    head = _Reader(data, 0, len(data), "a shared-subpath table")
    ops_length = head.u()
    if ops_length > len(data) - head.pos:
        raise PackError("a shared-subpath table is truncated")
    ops = _Reader(data, head.pos, head.pos + ops_length, "a shared-subpath table's operators")
    coords = _Reader(data, head.pos + ops_length, len(data), "a shared-subpath table's coordinates")
    table = []
    for _ in range(ops.u()):
        entry, px, py = [], 0, 0
        for _ in range(ops.u()):
            code = ops.byte()
            if code not in _TABLE_CODES:
                raise PackError("a shared-subpath table holds a code other than l c v y h")
            op = _TABLE_CODES[code]
            values = []
            for _ in range(_PAIRS.get(op, 0)):
                px, py = px + coords.s(), py + coords.s()
                if abs(px) >= _TABLE_COORDINATE or abs(py) >= _TABLE_COORDINATE:
                    raise PackError("a shared-subpath table holds a relative coordinate outside 33 bits")
                values += [px, py]
            entry.append((op.encode("ascii"), tuple(values)))
        if sum(len(values) for _, values in entry) < 8:
            raise PackError("a shared-subpath table holds an entry of fewer than 8 coordinates")
        table.append(tuple(entry))
    ops.done()
    coords.done()
    return table


def decode_record(data: bytes, table) -> list:
    head = _Reader(data, 0, len(data), "a record")
    names = [head.take(head.u()) for _ in range(head.u())]
    if any(not name.startswith(b"/") for name in names):
        raise PackError("a record holds a name that does not begin with /")
    if any(a >= b for a, b in zip(names, names[1:])):
        raise PackError("a record's names are not in strictly ascending order")
    count, ops_length, coords_length = head.u(), head.u(), head.u()
    if ops_length != count:
        raise PackError("a record's ops_length is not its op_count")
    start = head.pos
    if ops_length + coords_length > len(data) - start:
        raise PackError("a record is truncated")
    state = _Record(
        names, table,
        _Reader(data, start, start + ops_length, "a record's operators"),
        _Reader(data, start + ops_length, start + ops_length + coords_length, "a record's coordinates"),
        _Reader(data, start + ops_length + coords_length, len(data), "a record's operands"),
    )
    for _ in range(count):
        state.operator()
    for reader in (state.ops, state.coords, state.misc):
        reader.done()
    if len(state.used) != len(names):
        raise PackError("a record lists a name no operator uses")
    return state.out


class _Record:
    def __init__(self, names, table, ops, coords, misc):
        self.names, self.table, self.ops, self.coords, self.misc = names, table, ops, coords, misc
        self.out, self.used, self.px, self.py = [], set(), 0, 0

    def name(self):
        index = self.misc.u()
        if index >= len(self.names):
            raise PackError("a record's name index is out of range")
        self.used.add(index)
        return self.names[index]

    def pair(self):
        self.px, self.py = self.px + self.coords.s(), self.py + self.coords.s()
        for value in (self.px, self.py):
            _int32(value)
        return [self.px, self.py]

    def decimals(self, n):
        out = []
        for _ in range(n):
            places, digits = self.misc.u(), self.misc.s()
            if places > _MAX_PLACES or not _DIGITS[0] <= digits <= _DIGITS[1]:
                raise PackError("a record holds a decimal outside its limits")
            out.append((digits, places))
        return tuple(out)

    def operator(self):
        code = self.ops.byte()
        op = _NAMES[code] if code < len(_NAMES) else None
        if op not in _ALLOWED:
            raise PackError("a record holds an operator code hqpath 1 does not allow")
        misc = self.misc
        if op in _PAIRS:
            values = []
            for _ in range(_PAIRS[op]):
                values += self.pair()
            args = tuple(values)
        elif op == "re":
            args = tuple(self.pair() + [_int32(self.coords.s()), _int32(self.coords.s())])
        elif op == "REF":
            self.reference()
            return
        elif op in _DECIMALS:
            args = self.decimals(_DECIMALS[op])
        elif op == "scn":
            if misc.u() != 1:
                raise PackError("a record's scn does not have one operand")
            args = self.decimals(1)
        elif op == "EX":
            if misc.u() != 0:
                raise PackError("a record's EX has operands")
            args = ()
        elif op in ("gs", "cs"):
            args = (self.name(),)
        elif op == "BDC":
            args = (self.name(), self.name(), _layer(misc.u()))
            if args[0] != b"/OC":
                raise PackError("a record's BDC is not tagged /OC")
        elif op == "BX":
            args = (self.name(),) + self.decimals(10)
        elif op == "DI":
            args = self.image()
        elif op == "LY":
            args = (_layer(misc.u()), misc.u())
        else:
            args = ()
        if len(self.out) >= MAX_OPERATORS:
            raise PackError("a record holds more than 2^20 operators after REF expansion")
        self.out.append((op.encode("ascii"), args))

    def reference(self):
        index = self.misc.u()
        if index >= len(self.table):
            raise PackError("a record's table index is out of range")
        x0, y0 = self.pair()
        if len(self.out) + 1 + len(self.table[index]) > MAX_OPERATORS:
            raise PackError("a record holds more than 2^20 operators after REF expansion")
        self.out.append((b"m", (x0, y0)))
        for op, relative in self.table[index]:
            absolute = tuple(_int32(v + (y0 if k & 1 else x0)) for k, v in enumerate(relative))
            if absolute:
                self.px, self.py = absolute[-2], absolute[-1]
            self.out.append((op, absolute))

    def image(self):
        name = self.name()
        width, height, bits, mask, n = (self.misc.u() for _ in range(5))
        if width > _INT32[1] or height > _INT32[1]:
            raise PackError("a record's image width or height is outside the signed 32-bit range")
        if width < 1 or height < 1 or bits != 1 or mask != 1 or n not in (0, 2):
            raise PackError("a record's image is not a 1-bit image mask")
        decode = self.decimals(n)
        data = self.misc.take(self.misc.u())
        if len(data) != (width + 7) // 8 * height:
            raise PackError("a record's image data is not ceil(width / 8) x height bytes")
        return (name, width, height, bits, mask, decode, data)


def _int32(value):
    if not _INT32[0] <= value <= _INT32[1]:
        raise PackError("a record holds a coordinate outside the signed 32-bit range")
    return value


def _layer(value):
    if value >= _LAYERS:
        raise PackError("a record names a layer outside 0 to 3")
    return value


def split_blob(blob: bytes) -> list:
    """The five xz containers of `page.drawing`, with nothing after the fifth."""
    reader = _Reader(blob, 0, len(blob), "a page drawing")
    containers = [reader.take(reader.u()) for _ in range(5)]
    reader.done()
    return containers


def decode_page(blob: bytes, table) -> list:
    """The five records of a page, checked as a scaffold and four layer records that join."""
    records = [decode_record(unxz(c), table) for c in split_blob(blob)]
    check_page(records)
    return records


def check_page(records):
    """The four layer records join the scaffold, every Q and EX of the joined list restores a save, and every
    f, f* and DI paints with a fill kind (docs/CONTENT_PACKS.md, "Colours, images and graphics state")."""
    check_layers(records)
    kind, saved = _INK, []
    for op, args in joined(records):
        if op in (b"q", b"BX"):
            saved.append(kind)
        elif op in (b"Q", b"EX"):
            if not saved:
                raise PackError("a page restores with Q or EX when nothing is saved")
            kind = saved.pop()
        elif op in _SETS_FILL:
            kind = _SETS_FILL[op](args)
        elif op in (b"f", b"f*", b"DI") and kind is None:
            raise PackError("a page paints an f, f* or DI with no fill kind")


_INK, _WHITE = "ink", "white"


def _zero(decimal):
    return decimal[0] == 0


def _one(decimal):
    return decimal[0] == 10 ** decimal[1]


def _tint(decimal, at_zero, at_one):
    return at_zero if _zero(decimal) else at_one if _one(decimal) else None


def _cmyk(args):
    return _tint(args[3], _WHITE, _INK) if all(_zero(d) for d in args[:3]) else None


_SETS_FILL = {
    b"k": _cmyk,
    b"g": lambda args: _tint(args[0], _INK, _WHITE),
    b"scn": lambda args: _tint(args[0], _WHITE, _INK),
    b"cs": lambda args: None,
}


def check_layers(records):
    taken = [0] * _LAYERS
    for op, args in records[0]:
        if op in (b"BDC", b"EMC"):
            raise PackError("the scaffold holds marked content")
        if op == b"LY":
            layer, count = args
            run = records[layer + 1][taken[layer]:taken[layer] + count]
            inner = [o for o, _ in run[1:-1]]
            if len(run) != count or count < 2 or run[0][0] != b"BDC" or run[-1][0] != b"EMC" \
                    or run[0][1][2] != layer or b"BDC" in inner or b"EMC" in inner or b"LY" in inner:
                raise PackError("an LY does not take one whole layer run of its layer")
            taken[layer] += count
    if taken != [len(r) for r in records[1:]]:
        raise PackError("a layer record holds operators no LY takes")


def joined(records) -> list:
    out, taken = [], [0] * _LAYERS
    for event in records[0]:
        count = event[1][1] if event[0] == b"LY" else 1
        if len(out) + count > MAX_OPERATORS:
            raise PackError("a page's joined operator list holds more than 2^20 operators")
        if event[0] == b"LY":
            layer = event[1][0]
            out += records[layer + 1][taken[layer]:taken[layer] + count]
            taken[layer] += count
        else:
            out.append(event)
    return out


def dump(events) -> bytes:
    out = bytearray()
    for op, args in events:
        out += op + b" " + b" ".join(_render(op, args)) + b"\n"
    return bytes(out)


def page_dump(records) -> bytes:
    return b"".join(b"#record %d\n" % k + dump(events) for k, events in enumerate(records))


def _render(op, args):
    if op == b"DI":
        name, width, height, bits, mask, decode, data = args
        return [_name(name)] + [b"%d" % v for v in (width, height, bits, mask)] + [
            b"[" + b",".join(_decimal(d) for d in decode) + b"]", b"/" + data.hex().encode("ascii")]
    if op == b"BDC":
        return [_name(args[0]), _name(args[1]), b"%d" % args[2]]
    if op == b"LY":
        return [b"%d" % v for v in args]
    out = []
    for a in args:
        if isinstance(a, bytes):
            out.append(_name(a))
        elif isinstance(a, tuple):
            out.append(_decimal(a))
        else:
            out.append(b"%d" % a)
    return out


def _name(token):
    return b"/" + token.hex().encode("ascii")


def _decimal(value):
    return b"%de%d" % value
