"""A strict reader of the PDF objects a 1441H page file holds (docs/CONTENT_PACKS.md, "Format version 5").

One revision with a classic cross-reference table: a trailer with `/Prev`, `/XRefStm` or
`/Encrypt`, or a cross-reference stream (and so any object stream, which needs one) is
refused, since S2a met none. Objects are parsed only when reached, so Illustrator's
`AIPrivateData` streams are never read. Stream filters: none, `FlateDecode`, or
`ASCII85Decode` then `FlateDecode`; any other is refused. Numbers keep the token as written.
Messages name object numbers and keys only.
"""

from __future__ import annotations

import re
import zlib

from .errors import PackError

WHITESPACE = b" \t\r\n\f\x00"
_REGULAR = rb"[^ \t\r\n\f\x00()<>\[\]{}/%]"
_TOKEN = re.compile(rb"(<<|>>|[\[\]()<>{}]|/" + _REGULAR + rb"*|" + _REGULAR + rb"+)")
_SKIP = re.compile(rb"(?:[ \t\r\n\f\x00]+|%[^\r\n]*)*")
_NUMBER = re.compile(rb"[+-]?(?:[0-9]+\.?[0-9]*|\.[0-9]+)")
_INTEGER = re.compile(rb"[+-]?[0-9]+")
_NAME_ESCAPE = re.compile(rb"#([0-9A-Fa-f]{2})")
_ESCAPES = {ord("n"): b"\n", ord("r"): b"\r", ord("t"): b"\t", ord("b"): b"\b", ord("f"): b"\f"}


class Ref:
    __slots__ = ("number", "generation")

    def __init__(self, number, generation):
        self.number, self.generation = number, generation


class Name(bytes):
    """A name without its `/`, its `#xx` escapes decoded."""


class Number(bytes):
    """A numeric token as written."""

    def decimal(self):
        """(digits, places): the digits with the point removed, signed, and the count after the point."""
        negative = self.startswith(b"-")
        whole, _, fraction = self.lstrip(b"+-").partition(b".")
        digits = int((whole or b"0") + fraction)
        return (-digits if negative else digits, len(fraction))

    def integer(self):
        if not _INTEGER.fullmatch(self):
            raise PackError("a number that must be an integer has a decimal point")
        return int(self)

    def value(self):
        digits, places = self.decimal()
        return digits / 10**places


class String(bytes):
    """A literal or hexadecimal string, decoded."""


class Stream:
    def __init__(self, number, dictionary, raw):
        self.number, self.dictionary, self.raw = number, dictionary, raw


def name_bytes(token: bytes) -> Name:
    """The name a `/name` token denotes, with `#xx` escapes decoded."""
    return Name(_NAME_ESCAPE.sub(lambda m: bytes([int(m.group(1), 16)]), token[1:]))


class _Parser:
    def __init__(self, data, position):
        self.data, self.position = data, position

    def token(self):
        self.position = _SKIP.match(self.data, self.position).end()
        match = _TOKEN.match(self.data, self.position)
        if match is None:
            raise PackError("an unreadable byte at offset %d" % self.position)
        self.position = match.end()
        return match.group(1)

    def value(self, token=None):
        token = self.token() if token is None else token
        if token == b"<<":
            dictionary = {}
            while True:
                key = self.token()
                if key == b">>":
                    return dictionary
                if not key.startswith(b"/"):
                    raise PackError("a dictionary key is not a name at offset %d" % self.position)
                name = name_bytes(key)
                if name in dictionary:
                    raise PackError("a dictionary repeats a key at offset %d" % self.position)
                dictionary[name] = self.value()
        if token == b"[":
            array = []
            while True:
                item = self.token()
                if item == b"]":
                    return array
                array.append(self.value(item))
        if token == b"(":
            return self._literal()
        if token == b"<":
            return self._hexadecimal()
        if token.startswith(b"/"):
            return name_bytes(token)
        if token in (b"true", b"false"):
            return token == b"true"
        if token == b"null":
            return None
        if _NUMBER.fullmatch(token):
            if _INTEGER.fullmatch(token) and not token.startswith((b"+", b"-")):
                saved = self.position
                generation = self._try_token()
                if generation is not None and _INTEGER.fullmatch(generation) and self._try_token() == b"R":
                    return Ref(int(token), int(generation))
                self.position = saved
            return Number(token)
        raise PackError("an unexpected token at offset %d" % self.position)

    def _try_token(self):
        try:
            return self.token()
        except PackError:
            return None

    def _literal(self):
        data, out, depth = self.data, bytearray(), 1
        while True:
            if self.position >= len(data):
                raise PackError("a string is not closed")
            c = data[self.position]
            self.position += 1
            if c == 0x5C:
                nxt = data[self.position]
                self.position += 1
                if nxt in _ESCAPES:
                    out += _ESCAPES[nxt]
                elif 0x30 <= nxt <= 0x37:
                    digits = bytes([nxt])
                    while len(digits) < 3 and 0x30 <= data[self.position] <= 0x37:
                        digits += bytes([data[self.position]])
                        self.position += 1
                    out.append(int(digits, 8) & 0xFF)
                elif nxt in (0x0D, 0x0A):
                    if nxt == 0x0D and data[self.position] == 0x0A:
                        self.position += 1
                else:
                    out.append(nxt)
                continue
            if c == 0x28:
                depth += 1
            elif c == 0x29:
                depth -= 1
                if depth == 0:
                    return String(bytes(out))
            out.append(c)

    def _hexadecimal(self):
        end = self.data.find(b">", self.position)
        if end < 0:
            raise PackError("a hexadecimal string is not closed")
        digits = re.sub(rb"[ \t\r\n\f\x00]", b"", self.data[self.position:end])
        self.position = end + 1
        if not re.fullmatch(rb"[0-9A-Fa-f]*", digits):
            raise PackError("a hexadecimal string holds a byte that is not a hex digit")
        if len(digits) % 2:
            digits += b"0"
        return String(bytes.fromhex(digits.decode("ascii")))


class Document:
    def __init__(self, data: bytes):
        self.data = data
        self._cache = {}
        if data[:8] != b"%PDF-1.5" or data[8:9] not in (b"\r", b"\n"):
            raise PackError("the file's header is not %PDF-1.5 on a line of its own")
        tail = data[-1024:]
        found = list(re.finditer(rb"startxref[ \t\r\n\f\x00]+([0-9]+)[ \t\r\n\f\x00]+%%EOF[ \t\r\n\f\x00]*\Z", tail))
        if len(found) != 1:
            raise PackError("the file does not end with startxref and %%EOF")
        parser = _Parser(data, int(found[0].group(1)))
        if parser.token() != b"xref":
            raise PackError("the cross-reference section is not a classic xref table (a stream is refused)")
        self.offsets = self._xref(parser)
        self.trailer = parser.value()
        if not isinstance(self.trailer, dict):
            raise PackError("the trailer is not a dictionary")
        for key in (b"Prev", b"XRefStm", b"Encrypt"):
            if key in self.trailer:
                raise PackError("the trailer has /%s: one unencrypted revision is required" % key.decode("ascii"))

    def _xref(self, parser):
        offsets = {}
        while True:
            saved = parser.position
            token = parser.token()
            if token == b"trailer":
                return offsets
            if not _INTEGER.fullmatch(token):
                raise PackError("the xref table is malformed at offset %d" % saved)
            first, count = int(token), int(parser.token())
            for number in range(first, first + count):
                offset, generation, kind = parser.token(), parser.token(), parser.token()
                if kind == b"n":
                    if number in offsets:
                        raise PackError("the xref table lists object %d twice" % number)
                    offsets[number] = (int(offset), int(generation))
                elif kind != b"f":
                    raise PackError("the xref table has an entry that is neither n nor f")

    def resolve(self, value):
        seen = 0
        while isinstance(value, Ref):
            value = self.get(value.number, value.generation)
            seen += 1
            if seen > 32:
                raise PackError("a chain of references does not end")
        return value

    def get(self, number, generation=0):
        if number in self._cache:
            return self._cache[number]
        if number not in self.offsets or self.offsets[number][1] != generation:
            raise PackError("object %d is not in the xref table" % number)
        parser = _Parser(self.data, self.offsets[number][0])
        head = (parser.token(), parser.token(), parser.token())
        if head != (str(number).encode(), str(generation).encode(), b"obj"):
            raise PackError("object %d is not at its xref offset" % number)
        value = parser.value()
        token = parser.token()
        if token == b"stream":
            value = self._stream(number, value, parser.position)
        elif token != b"endobj":
            raise PackError("object %d: the value is not followed by endobj" % number)
        self._cache[number] = value
        return value

    def _stream(self, number, dictionary, position):
        data = self.data
        if data[position:position + 2] == b"\r\n":
            position += 2
        elif data[position:position + 1] == b"\n":
            position += 1
        else:
            raise PackError("object %d: stream is not followed by an end of line" % number)
        length = self.resolve(dictionary.get(Name(b"Length")))
        if not isinstance(length, Number):
            raise PackError("object %d: the stream has no Length" % number)
        end = position + length.integer()
        if not data[end:end + 32].lstrip(WHITESPACE).startswith(b"endstream"):
            raise PackError("object %d: the stream's Length does not reach endstream" % number)
        return Stream(number, dictionary, data[position:end])


def filters(stream):
    found = stream.dictionary.get(Name(b"Filter"))
    if found is None:
        return []
    return [found] if isinstance(found, Name) else list(found)


def decode(doc, stream, allow_parameters=False):
    """The stream's bytes after its filters; refuses every filter chain S2a did not meet."""
    chain = [doc.resolve(f) for f in filters(stream)]
    if chain not in ([], [b"FlateDecode"], [b"ASCII85Decode", b"FlateDecode"]):
        raise PackError("object %d: a stream filter other than FlateDecode and ASCII85Decode" % stream.number)
    parameters = doc.resolve(stream.dictionary.get(Name(b"DecodeParms")))
    if parameters is not None and not allow_parameters:
        raise PackError("object %d: a stream has DecodeParms" % stream.number)
    data = stream.raw
    if chain and chain[0] == b"ASCII85Decode":
        data = ascii85(data, stream.number)
    if b"FlateDecode" in chain:
        data = inflate(data, stream.number)
    return data


def inflate(data, number):
    inflater = zlib.decompressobj()
    try:
        out = inflater.decompress(data) + inflater.flush()
    except zlib.error:
        raise PackError("object %d: the Flate data is damaged" % number) from None
    if not inflater.eof or inflater.unused_data.strip(WHITESPACE):
        raise PackError("object %d: the Flate data is truncated or followed by other bytes" % number)
    return out


def ascii85(data, number):
    body = bytes(b for b in data if b not in WHITESPACE)
    if not body.endswith(b"~>"):
        raise PackError("object %d: the ASCII85 data does not end with ~>" % number)
    out, group = bytearray(), []
    for c in body[:-2]:
        if c == 0x7A and not group:
            out += b"\0\0\0\0"
            continue
        if not 0x21 <= c <= 0x75:
            raise PackError("object %d: the ASCII85 data holds a byte outside its alphabet" % number)
        group.append(c - 33)
        if len(group) == 5:
            out += _base85(group, 4, number)
            group = []
    if len(group) == 1:
        raise PackError("object %d: the ASCII85 data ends with a single character" % number)
    if group:
        count = len(group)
        out += _base85(group + [84] * (5 - count), count - 1, number)
    return bytes(out)


def _base85(group, keep, number):
    value = 0
    for digit in group:
        value = value * 85 + digit
    if value > 0xFFFFFFFF:
        raise PackError("object %d: an ASCII85 group is out of range" % number)
    return value.to_bytes(4, "big")[:keep]
