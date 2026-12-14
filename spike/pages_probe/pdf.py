"""A minimal PDF object reader: classic xref tables, FlateDecode and ASCII85Decode.

Anything outside that (an xref stream, an object stream, another filter, a
second revision) raises Surprise instead of being worked around.
"""

import re
import zlib


class Surprise(Exception):
    """A structure the probe was not written for; the run stops and reports it."""


class Ref:
    __slots__ = ("num", "gen")

    def __init__(self, num, gen):
        self.num, self.gen = num, gen

    def __repr__(self):
        return f"{self.num} {self.gen} R"


class Name(str):
    pass


class Stream:
    def __init__(self, dic, raw, offset):
        self.dic, self.raw, self.offset = dic, raw, offset


WS = b" \t\r\n\f\x00"
DELIM = b"()<>[]{}/%"
_TOKEN = re.compile(
    rb"[ \t\r\n\f\x00]*(?:%[^\r\n]*[ \t\r\n\f\x00]*)*"
    rb"(<<|>>|\[|\]|\(|<|/[^ \t\r\n\f\x00()<>\[\]{}/%]*|[^ \t\r\n\f\x00()<>\[\]{}/%]+)"
)
_NUMBER = re.compile(rb"^[+-]?(?:\d+\.?\d*|\.\d+)$")


class Parser:
    def __init__(self, data, pos=0):
        self.data, self.pos = data, pos

    def token(self):
        m = _TOKEN.match(self.data, self.pos)
        if not m:
            raise Surprise(f"unreadable bytes at offset {self.pos}")
        self.pos = m.end()
        return m.group(1)

    def literal_string(self):
        depth, out, d = 1, bytearray(), self.data
        while depth:
            c = d[self.pos]
            self.pos += 1
            if c == 0x5C:
                out.append(c)
                out.append(d[self.pos])
                self.pos += 1
                continue
            if c == 0x28:
                depth += 1
            elif c == 0x29:
                depth -= 1
                if not depth:
                    break
            out.append(c)
        return bytes(out)

    def hex_string(self):
        end = self.data.index(b">", self.pos)
        raw = self.data[self.pos : end]
        self.pos = end + 1
        return bytes.fromhex(re.sub(rb"\s", b"", raw).decode())

    def value(self, tok=None):
        tok = self.token() if tok is None else tok
        if tok == b"<<":
            dic = {}
            while True:
                key = self.token()
                if key == b">>":
                    return dic
                if not key.startswith(b"/"):
                    raise Surprise(f"dictionary key {key[:20]!r} at {self.pos}")
                dic[Name(key[1:].decode("latin1"))] = self.value()
        if tok == b"[":
            arr = []
            while True:
                t = self.token()
                if t == b"]":
                    return arr
                arr.append(self.value(t))
        if tok == b"(":
            return self.literal_string()
        if tok == b"<":
            return self.hex_string()
        if tok.startswith(b"/"):
            return Name(tok[1:].decode("latin1"))
        if tok in (b"true", b"false"):
            return tok == b"true"
        if tok == b"null":
            return None
        if _NUMBER.match(tok):
            save = self.pos
            if b"." not in tok:
                m = _TOKEN.match(self.data, self.pos)
                m2 = m and _TOKEN.match(self.data, m.end())
                if m2 and m2.group(1) == b"R" and m.group(1).isdigit():
                    self.pos = m2.end()
                    return Ref(int(tok), int(m.group(1)))
                self.pos = save
                return int(tok)
            return float(tok)
        raise Surprise(f"token {tok[:20]!r} at {self.pos}")


class Document:
    def __init__(self, data):
        self.data = data
        self.cache = {}
        if not data.startswith(b"%PDF-"):
            raise Surprise("no %PDF- header")
        self.version = data[5:8].decode("latin1")
        if data.count(b"startxref") != 1 or data.count(b"%%EOF") != 1:
            raise Surprise("more than one revision (incremental update)")
        start = int(re.search(rb"startxref\s+(\d+)", data[-64:]).group(1))
        p = Parser(data, start)
        if p.token() != b"xref":
            raise Surprise("cross-reference stream instead of an xref table")
        self.offsets = {}
        while True:
            save = p.pos
            t = p.token()
            if t == b"trailer":
                break
            first, count = int(t), int(p.token())
            for i in range(count):
                off, gen, kind = p.token(), p.token(), p.token()
                if kind == b"n":
                    self.offsets[first + i] = int(off)
            if p.pos == save:
                raise Surprise("xref table")
        self.trailer = p.value()
        if "Prev" in self.trailer or "XRefStm" in self.trailer:
            raise Surprise("xref with /Prev or /XRefStm")
        self.xref_kind = "table"

    def get(self, num):
        if num in self.cache:
            return self.cache[num]
        off = self.offsets[num]
        p = Parser(self.data, off)
        n, g, o = p.token(), p.token(), p.token()
        if int(n) != num or o != b"obj":
            raise Surprise(f"object {num} not at its xref offset")
        val = p.value()
        t = p.token()
        if t == b"stream":
            d = self.data
            q = p.pos
            if d[q : q + 2] == b"\r\n":
                q += 2
            elif d[q : q + 1] in (b"\n", b"\r"):
                q += 1
            length = self.resolve(val["Length"])
            if not d[q + length : q + length + 12].lstrip(WS).startswith(b"endstream"):
                raise Surprise(f"object {num}: stream length does not reach endstream")
            val = Stream(val, d[q : q + length], q)
        elif t != b"endobj":
            raise Surprise(f"object {num}: {t[:20]!r} after the value")
        self.cache[num] = val
        return val

    def resolve(self, v):
        while isinstance(v, Ref):
            v = self.get(v.num)
        return v

    def all_objects(self):
        return {n: self.get(n) for n in sorted(self.offsets)}


def filters_of(stream):
    f = stream.dic.get("Filter")
    if f is None:
        return []
    return [f] if isinstance(f, str) else list(f)


def ascii85(data):
    data = re.sub(rb"\s", b"", data)
    if data.endswith(b"~>"):
        data = data[:-2]
    out, group = bytearray(), []
    for c in data:
        if c == 0x7A and not group:
            out += b"\0\0\0\0"
            continue
        group.append(c - 33)
        if len(group) == 5:
            v = 0
            for x in group:
                v = v * 85 + x
            out += v.to_bytes(4, "big")
            group = []
    if group:
        n = len(group)
        group += [84] * (5 - n)
        v = 0
        for x in group:
            v = v * 85 + x
        out += v.to_bytes(4, "big")[: n - 1]
    return bytes(out)


def decode(stream):
    data = stream.raw
    for f in filters_of(stream):
        if f == "FlateDecode":
            if stream.dic.get("DecodeParms"):
                raise Surprise("FlateDecode with DecodeParms")
            data = zlib.decompress(data)
        elif f == "ASCII85Decode":
            data = ascii85(data)
        else:
            raise Surprise(f"filter {f}")
    return data
