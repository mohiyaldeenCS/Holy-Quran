"""One 1441H page file as its exact operator list (docs/CONTENT_PACKS.md, "The drawing" and
"Colours, images and graphics state"; S2b's `flatten.py`, reimplemented strictly).

The page's content streams, joined by a line feed, are read operator by operator; a form's
`Do` becomes `BX`, its own operators, `EX`, an image's `Do` becomes `DI`. Only the
operators, layers, fills, colour spaces, images and graphics states the format lists are
accepted; anything else stops the build with a message naming the page part, never a value.
Path operands become integers in thousandths of a point; every other number a decimal
`(digits, places)` of the token as written. Nothing is rounded, merged or dropped.
"""

from __future__ import annotations

import re

from .errors import PackError
from .pdf_objects import Document, Name, Number, Stream, String, decode, filters, inflate, name_bytes

LAYERS = {
    b"Ornaments": 0, b"Ornament": 0, b"  Ornaments": 0,
    b"Header & Marks & Page No.": 1,
    b"Aya No.": 2,
    b"Quran Text": 3, b"QuranText": 3, b"Layer 1": 3,
}
PATH_OPERANDS = {b"m": 2, b"l": 2, b"c": 6, b"v": 4, b"y": 4, b"re": 4}
DECIMAL_OPERANDS = {b"cm": 6, b"k": 4, b"g": 1, b"TL": 1, b"scn": 1}
BARE = frozenset((b"h", b"f", b"f*", b"W", b"n", b"q", b"Q", b"EMC"))
PAINT = frozenset((b"f", b"f*"))
INT32 = (-(2**31), 2**31 - 1)
DIGITS = (-(2**62), 2**62 - 1)
MAX_PLACES = 9
SCALE_PLACES = 3

_WS = rb"[ \t\r\n\f\x00]"
_CONTENT_TOKEN = re.compile(rb"" + _WS + rb"+|(/[^ \t\r\n\f\x00()<>\[\]{}/%]*|[^ \t\r\n\f\x00()<>\[\]{}/%]+|[()<>\[\]{}%])")
_NUMBER = re.compile(rb"[+-]?(?:[0-9]+\.?[0-9]*|\.[0-9]+)")
_OPERATOR = re.compile(rb"[A-Za-z'\"][A-Za-z0-9'\"*]*")

INK, WHITE, OTHER, PENDING = "ink", "white", "other", "pending"
_GS_FREE = frozenset((b"OP", b"op", b"OPM", b"SA", b"SM", b"FL"))
_IMAGE_PARAMETERS = frozenset((b"Predictor", b"Colors", b"BitsPerComponent", b"Columns"))


def read_page(data: bytes, where: str, edition) -> list:
    """The page's operator list: [(operator, operands)], see the module docstring; `edition` gives the MediaBox."""
    try:
        return _Page(Document(data), edition).events()
    except PackError as error:
        raise PackError("%s: %s" % (where, error)) from None
    except (RecursionError, IndexError, ValueError, KeyError, TypeError, AttributeError) as error:
        raise PackError("%s: the PDF structure cannot be read (%s)" % (where, type(error).__name__)) from None


def decimal(token: bytes):
    """(digits, places) of a numeric token within the format's limits; a negative zero is zero."""
    digits, places = Number(token).decimal()
    if places > MAX_PLACES or not DIGITS[0] <= digits <= DIGITS[1]:
        raise PackError("a number is outside the limits of hqpath 1")
    return (digits, places)


def fixed(token: bytes) -> int:
    """A path operand in thousandths of a point, exactly; a finer token stops the build."""
    digits, places = Number(token).decimal()
    if places > SCALE_PLACES:
        raise PackError("a path operand is finer than 0.001 pt")
    value = digits * 10 ** (SCALE_PLACES - places)
    if not INT32[0] <= value <= INT32[1]:
        raise PackError("a path operand is outside the signed 32-bit range")
    return value


def content_tokens(data: bytes) -> list:
    position, out = 0, []
    for match in _CONTENT_TOKEN.finditer(data):
        if match.start() != position:
            raise PackError("a content stream holds an unreadable byte")
        position = match.end()
        token = match.group(1)
        if token is None:
            continue
        if token in (b"(", b")", b"<", b">", b"[", b"]", b"{", b"}", b"%"):
            raise PackError("a content stream holds a string, array, dictionary or comment")
        out.append(token)
    if position != len(data):
        raise PackError("a content stream holds an unreadable byte")
    return out


class _State:
    __slots__ = ("fill", "separation", "darken")

    def __init__(self, fill=INK, separation=False, darken=False):
        self.fill, self.separation, self.darken = fill, separation, darken

    def copy(self):
        return _State(self.fill, self.separation, self.darken)


class _Page:
    def __init__(self, doc: Document, edition):
        self.doc, self.edition = doc, edition
        self.out = []
        self.in_run = False
        self.off, self.on, self.base_off = set(), set(), False
        root = self._dict(doc.trailer.get(Name(b"Root")), "the catalogue")
        pages = self._dict(root.get(Name(b"Pages")), "the page tree")
        kids = doc.resolve(pages.get(Name(b"Kids")))
        count = doc.resolve(pages.get(Name(b"Count")))
        if not isinstance(kids, list) or len(kids) != 1 or count != b"1":
            raise PackError("the file does not hold exactly one page")
        self.page = self._dict(kids[0], "the page")
        if doc.resolve(self.page.get(Name(b"Type"))) != b"Page":
            raise PackError("the page tree's kid is not a page")
        self._check_page_box()
        self._optional_content(root)

    def _dict(self, value, what):
        value = self.doc.resolve(value)
        if not isinstance(value, dict):
            raise PackError("%s is not a dictionary" % what)
        return value

    def _check_page_box(self):
        box = self.doc.resolve(self.page.get(Name(b"MediaBox")))
        edition = self.edition
        values = [self.doc.resolve(v) for v in box] if isinstance(box, list) else []
        if len(values) != 4 or not all(isinstance(v, Number) for v in values):
            raise PackError("the page has no MediaBox of four numbers")
        thousandths = [_exact_thousandths(v) for v in values]
        if thousandths != [0, 0, edition.width, edition.height]:
            raise PackError("the MediaBox is not 0 0 %s %s" % (_points(edition.width), _points(edition.height)))
        rotate = self.doc.resolve(self.page.get(Name(b"Rotate")))
        if rotate is not None and rotate.decimal() != (0, 0):
            raise PackError("the page is rotated")
        if Name(b"UserUnit") in self.page:
            raise PackError("the page has a UserUnit")

    def _optional_content(self, root):
        properties = self.doc.resolve(root.get(Name(b"OCProperties")))
        if properties is None:
            return
        default = self._dict(self._dict(properties, "OCProperties").get(Name(b"D")), "the default optional-content configuration")
        base = self.doc.resolve(default.get(Name(b"BaseState")))
        self.on = _references(self.doc.resolve(default.get(Name(b"ON"))))
        self.off = _references(self.doc.resolve(default.get(Name(b"OFF"))))
        if base not in (None, b"ON", b"OFF", b"Unchanged"):
            raise PackError("the default optional-content configuration has an unknown BaseState")
        self.base_off = base == b"OFF"

    def events(self):
        contents = self.doc.resolve(self.page.get(Name(b"Contents")))
        streams = contents if isinstance(contents, list) else [contents]
        parts = []
        for item in streams:
            stream = self.doc.resolve(item)
            if not isinstance(stream, Stream):
                raise PackError("the page's Contents is not a stream")
            parts.append(decode(self.doc, stream))
        resources = self._dict(self.page.get(Name(b"Resources")) or {}, "the page's Resources")
        self._walk(b"\n".join(parts), resources, _State(), "the page stream")
        return self.out

    def _walk(self, data, resources, state, where):
        operands, stack, depth = [], [], 0
        for token in content_tokens(data):
            first = token[:1]
            if _NUMBER.fullmatch(token) or first == b"/":
                operands.append(token)
                continue
            if not _OPERATOR.fullmatch(token):
                raise PackError("%s holds a token that is neither a number, a name nor an operator" % where)
            state, depth = self._operator(token, operands, resources, state, stack, depth, where)
            operands = []
        if operands:
            raise PackError("%s ends with operands and no operator" % where)
        if stack or depth:
            raise PackError("%s leaves q or marked content unbalanced" % where)

    def _operator(self, op, operands, resources, state, stack, depth, where):
        out = self.out
        if op in PATH_OPERANDS:
            _arity(op, operands, PATH_OPERANDS[op], where, numbers=True)
            out.append((op, tuple(fixed(t) for t in operands)))
        elif op in DECIMAL_OPERANDS:
            _arity(op, operands, DECIMAL_OPERANDS[op], where, numbers=True)
            values = tuple(decimal(t) for t in operands)
            out.append((op, values))
            self._colour(op, values, state, where)
        elif op in BARE:
            _arity(op, operands, 0, where)
            if op in PAINT:
                _check_fill(state, where)
            elif op == b"q":
                stack.append(state.copy())
            elif op == b"Q":
                if not stack:
                    raise PackError("%s has Q without q" % where)
                state = stack.pop()
            elif op == b"EMC":
                if depth != 1:
                    raise PackError("%s has EMC outside a layer" % where)
                depth = 0
                self.in_run = False
            out.append((op, ()))
        elif op == b"gs":
            _arity(op, operands, 1, where, names=True)
            blend = self._graphics_state(resources, operands[0], where)
            if blend is not None:
                state.darken = blend == b"Darken"
            out.append((op, (operands[0],)))
        elif op == b"cs":
            _arity(op, operands, 1, where, names=True)
            self._colour_space(resources, operands[0], where)
            state.fill, state.separation = PENDING, True
            out.append((op, (operands[0],)))
        elif op == b"BDC":
            depth = self._marked(operands, resources, depth, where)
        elif op == b"Do":
            _arity(op, operands, 1, where, names=True)
            self._draw(resources, operands[0], state, where)
        else:
            raise PackError("%s uses an operator hqpath 1 does not allow" % where)
        return state, depth

    def _colour(self, op, values, state, where):
        if op == b"k":
            state.separation = False
            black = _is(values[3], 1) and all(_is(v, 0) for v in values[:3])
            state.fill = INK if black else WHITE if all(_is(v, 0) for v in values) else OTHER
        elif op == b"g":
            state.separation = False
            state.fill = INK if _is(values[0], 0) else WHITE if _is(values[0], 1) else OTHER
        elif op == b"scn":
            if not state.separation:
                raise PackError("%s sets scn in a colour space that is not a Separation" % where)
            state.fill = INK if _is(values[0], 1) else WHITE if _is(values[0], 0) else OTHER

    def _resource(self, resources, kind, token, where):
        table = self.doc.resolve(resources.get(Name(kind)))
        found = self.doc.resolve(table.get(name_bytes(token))) if isinstance(table, dict) else None
        if found is None:
            raise PackError("%s names a %s resource that does not exist" % (where, kind.decode("ascii")))
        return found

    def _graphics_state(self, resources, token, where):
        """The blend mode the resource sets, or None; refuses every key and value the format does not allow."""
        state = self._resource(resources, b"ExtGState", token, where)
        if not isinstance(state, dict):
            raise PackError("%s: an ExtGState is not a dictionary" % where)
        blend = None
        for key, value in state.items():
            value = self.doc.resolve(value)
            if key in _GS_FREE:
                continue
            if key == b"Type" and value == b"ExtGState":
                continue
            if key in (b"CA", b"ca") and isinstance(value, Number) and _is(value.decimal(), 1):
                continue
            if key == b"AIS" and value is False:
                continue
            if key == b"BM" and value in (b"Normal", b"Compatible", b"Darken"):
                blend = value
                continue
            if key == b"SMask" and value == b"None":
                continue
            raise PackError("%s: an ExtGState holds /%s with a value hqpath 1 does not allow" % (where, _ascii(key)))
        return blend

    def _colour_space(self, resources, token, where):
        space = self._resource(resources, b"ColorSpace", token, where) if token[1:] not in _DEVICE else None
        if not isinstance(space, list) or len(space) != 4 or self.doc.resolve(space[0]) != b"Separation":
            raise PackError("%s: cs names a colour space that is not a Separation" % where)

    def _marked(self, operands, resources, depth, where):
        if len(operands) != 2 or operands[0] != b"/OC" or not operands[1].startswith(b"/"):
            raise PackError("%s has marked content that is not an optional-content layer" % where)
        if depth or self.in_run:
            raise PackError("%s has marked content nested inside a layer" % where)
        group = self._resource(resources, b"Properties", operands[1], where)
        if not isinstance(group, dict) or self.doc.resolve(group.get(Name(b"Type"))) != b"OCG":
            raise PackError("%s: a layer is not an optional-content group" % where)
        name = self.doc.resolve(group.get(Name(b"Name")))
        if not isinstance(name, String) or bytes(name) not in LAYERS:
            raise PackError("%s: a layer's name is not one of the format's layer names" % where)
        reference = self._reference(resources, operands[1])
        if reference is None or reference in self.off or (self.base_off and reference not in self.on):
            raise PackError("%s: the default configuration turns a used layer off, or the layer is not an object" % where)
        self.in_run = True
        self.out.append((b"BDC", (operands[0], operands[1], LAYERS[bytes(name)])))
        return 1

    def _reference(self, resources, token):
        table = self.doc.resolve(resources.get(Name(b"Properties")))
        entry = table.get(name_bytes(token)) if isinstance(table, dict) else None
        return getattr(entry, "number", None)

    def _draw(self, resources, token, state, where):
        xobject = self._resource(resources, b"XObject", token, where)
        if not isinstance(xobject, Stream):
            raise PackError("%s: an XObject is not a stream" % where)
        kind = self.doc.resolve(xobject.dictionary.get(Name(b"Subtype")))
        if kind == b"Image":
            _check_fill(state, where)
            self.out.append((b"DI", (token,) + self._image(xobject, where)))
        elif kind == b"Form":
            self._form(xobject, token, state, where)
        else:
            raise PackError("%s draws an XObject that is neither a form nor an image" % where)

    def _form(self, form, token, state, where):
        d = form.dictionary
        if Name(b"OC") in d:
            raise PackError("%s: a form carries its own optional content" % where)
        matrix = self._numbers(d.get(Name(b"Matrix")), 6, where, "Matrix") if Name(b"Matrix") in d else ((1, 0), (0, 0), (0, 0), (1, 0), (0, 0), (0, 0))
        box = self._numbers(d.get(Name(b"BBox")), 4, where, "BBox")
        self.out.append((b"BX", (token,) + matrix + box))
        resources = self._dict(d.get(Name(b"Resources")) or {}, "a form's Resources")
        self._walk(decode(self.doc, form), resources, state.copy(), "form object %d" % form.number)
        self.out.append((b"EX", ()))

    def _numbers(self, value, count, where, what):
        value = self.doc.resolve(value)
        items = [self.doc.resolve(v) for v in value] if isinstance(value, list) else []
        if len(items) != count or not all(isinstance(v, Number) for v in items):
            raise PackError("%s: a %s is not %d numbers" % (where, what, count))
        return tuple(decimal(v) for v in items)

    def _image(self, image, where):
        d = {k: self.doc.resolve(v) for k, v in image.dictionary.items()}
        if Name(b"OC") in d:
            raise PackError("%s: an image carries its own optional content" % where)
        if d.get(Name(b"ImageMask")) is not True:
            raise PackError("%s draws an image that is not an image mask" % where)
        for key in (b"SMask", b"Mask", b"ColorSpace"):
            if Name(key) in d:
                raise PackError("%s: an image mask has /%s" % (where, key.decode("ascii")))
        bits = d.get(Name(b"BitsPerComponent"))
        if bits is not None and bits.decimal() != (1, 0):
            raise PackError("%s: an image mask is not 1 bit per component" % where)
        width, height = (_positive(d.get(Name(k)), where) for k in (b"Width", b"Height"))
        decode_array = self._numbers(d[Name(b"Decode")], 2, where, "Decode") if Name(b"Decode") in d else ()
        chain = [self.doc.resolve(f) for f in filters(image)]
        if chain not in ([], [b"FlateDecode"]):
            raise PackError("%s: an image mask has a filter other than FlateDecode" % where)
        parameters = d.get(Name(b"DecodeParms"))
        if parameters is not None:
            if not isinstance(parameters, dict) or set(parameters) - _IMAGE_PARAMETERS:
                raise PackError("%s: an image mask has DecodeParms hqpath 1 does not allow" % where)
            predictor = self.doc.resolve(parameters.get(Name(b"Predictor")))
            if predictor is not None and predictor.decimal() != (1, 0):
                raise PackError("%s: an image mask uses a predictor" % where)
        data = inflate(image.raw, image.number) if chain else image.raw
        if len(data) != (width + 7) // 8 * height:
            raise PackError("%s: an image mask's data is not ceil(Width / 8) x Height bytes" % where)
        return (width, height, 1, 1, decode_array, data)


_DEVICE = frozenset((b"DeviceGray", b"DeviceRGB", b"DeviceCMYK", b"Pattern"))


def _arity(op, operands, count, where, numbers=False, names=False):
    if len(operands) != count:
        raise PackError("%s: %s has %d operands, not %d" % (where, op.decode("ascii"), len(operands), count))
    for token in operands:
        if numbers and token.startswith(b"/"):
            raise PackError("%s: %s has a name where a number is required" % (where, op.decode("ascii")))
        if names and not token.startswith(b"/"):
            raise PackError("%s: %s has a number where a name is required" % (where, op.decode("ascii")))


def _check_fill(state, where):
    if state.darken:
        raise PackError("%s paints while the blend mode is Darken" % where)
    if state.fill == PENDING:
        raise PackError("%s paints after cs and before scn" % where)
    if state.fill == OTHER:
        raise PackError("%s paints with a fill that is neither ink nor white" % where)


def _references(items):
    if items is None:
        return set()
    if not isinstance(items, list) or not all(hasattr(r, "number") for r in items):
        raise PackError("the default optional-content configuration lists a layer that is not a reference")
    return {r.number for r in items}


def _is(dec, value):
    digits, places = dec
    return digits == value * 10**places


def _exact_thousandths(number):
    digits, places = number.decimal()
    if places > 3:
        raise PackError("the MediaBox is finer than 0.001 pt")
    return digits * 10 ** (3 - places)


def _points(thousandths):
    return "%d.%03d" % divmod(thousandths, 1000)


def _positive(value, where):
    if not isinstance(value, Number) or value.integer() < 1:
        raise PackError("%s: an image mask's size is not a positive integer" % where)
    return value.integer()


def _ascii(name):
    return name.decode("ascii") if name.isascii() and name.decode("ascii").isprintable() else "(a key)"
