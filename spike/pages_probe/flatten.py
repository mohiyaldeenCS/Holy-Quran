"""One page as exact operator records: a scaffold and the four layers in painting order.

Every operator of the page stream and of each form it draws is listed where it is
painted. A form's `Do` becomes `BX` (its name, Matrix and BBox) … `EX` around the
form's own operators; an image's `Do` becomes `DI` carrying the image's size, bit
depth, mask flag, Decode array and decoded bytes. Path operands (`m l c v y re`) are
integers at 0.001 pt; a finer one stops the run. Every other number is kept as
(digits, decimals) exactly as written. Operators outside every layer form the
scaffold, where `LY` (layer, operator count) marks where each layer's run belongs.
"""

import zlib

from content import tokens
from pdf import Surprise, decode, filters_of
from page import LAYERS

ROLES = ("ornaments", "header", "marks", "text")
ROLE_INDEX = {r: i for i, r in enumerate(ROLES)}
PATH_OPS = {b"m": 2, b"l": 2, b"c": 6, b"v": 4, b"y": 4, b"re": 4}
SCALE_DECIMALS = 3
IDENTITY = ((1, 0), (0, 0), (0, 0), (1, 0), (0, 0), (0, 0))


def dec(tok):
    """(digits, decimals) of a numeric token, exactly."""
    neg = tok.startswith(b"-")
    whole, _, frac = tok.lstrip(b"+-").partition(b".")
    digits = int((whole or b"0") + frac)
    return (-digits if neg else digits, len(frac))


def fixed(tok):
    digits, places = dec(tok)
    if places > SCALE_DECIMALS:
        raise Surprise(f"path operand {tok!r} finer than 0.001")
    return digits * 10 ** (SCALE_DECIMALS - places)


def _dec_value(v):
    if isinstance(v, bool) or not isinstance(v, (int, float)):
        raise Surprise(f"non-numeric array value {v!r}")
    return dec(repr(v).encode()) if isinstance(v, float) else (v, 0)


def page_events(doc, page):
    contents = doc.resolve(page["Contents"])
    streams = contents if isinstance(contents, list) else [contents]
    data = b"\n".join(decode(doc.resolve(c)) for c in streams)
    events = []
    _walk(doc, data, doc.resolve(page.get("Resources", {})), events)
    return events


def _walk(doc, data, res, events):
    props = doc.resolve(res.get("Properties", {}))
    xobjects = doc.resolve(res.get("XObject", {}))
    operands, array = [], None
    for t in tokens(data):
        c = t[0]
        if c in b"+-.0123456789" or c == 0x2F:
            (operands if array is None else array).append(t)
            continue
        if t == b"[":
            array = []
            continue
        if t == b"]":
            operands.append(tuple(array))
            array = None
            continue
        if t in PATH_OPS:
            if len(operands) != PATH_OPS[t]:
                raise Surprise(f"{t!r} with {len(operands)} operands")
            events.append((t, tuple(fixed(o) for o in operands)))
        elif t == b"Do":
            xo = doc.resolve(xobjects[operands[0][1:].decode("latin1")])
            kind = xo.dic.get("Subtype")
            if kind == "Image":
                events.append((b"DI", (operands[0],) + _image(doc, xo)))
            elif kind == "Form":
                matrix = tuple(_dec_value(v) for v in xo.dic.get("Matrix", [1, 0, 0, 1, 0, 0]))
                bbox = tuple(_dec_value(v) for v in xo.dic["BBox"])
                if len(matrix) != 6 or len(bbox) != 4:
                    raise Surprise("form Matrix or BBox of unexpected length")
                events.append((b"BX", (operands[0],) + matrix + bbox))
                fres = doc.resolve(xo.dic.get("Resources", {}))
                _walk(doc, decode(xo), fres, events)
                events.append((b"EX", ()))
            else:
                raise Surprise(f"XObject of subtype {kind}")
        else:
            out = []
            for o in operands:
                if isinstance(o, tuple):
                    raise Surprise(f"array operand to {t!r}")
                out.append(o if o[0] == 0x2F else dec(o))
            if t == b"BDC":
                if out[0] != b"/OC":
                    raise Surprise(f"marked content {out[0]!r}")
                ocg = doc.resolve(props[out[1][1:].decode("latin1")])
                name = doc.resolve(ocg.get("Name")).decode("latin1")
                if name not in LAYERS:
                    raise Surprise(f"layer named {name!r}")
                out.append(ROLE_INDEX[LAYERS[name]])
            events.append((t, tuple(out)))
        operands = []
    if operands or array is not None:
        raise Surprise("operands left at the end of a stream")


def _image(doc, xo):
    d = xo.dic
    decode_array = tuple(_dec_value(v) for v in d.get("Decode", []))
    mask = d.get("ImageMask", False)
    if not isinstance(mask, bool) or "SMask" in d or "Mask" in d:
        raise Surprise("image with a mask other than ImageMask")
    if not mask and "ColorSpace" in d:
        raise Surprise("image with a colour space")
    return (d["Width"], d["Height"], d.get("BitsPerComponent", 1), int(mask), decode_array, _image_bytes(doc, xo))


def _image_bytes(doc, xo):
    # Page 7's masks carry DecodeParms without a Predictor, which means none.
    parms = doc.resolve(xo.dic.get("DecodeParms") or {})
    if not parms:
        return decode(xo)
    if filters_of(xo) != ["FlateDecode"] or parms.get("Predictor", 1) != 1:
        raise Surprise("image filter with a predictor")
    return zlib.decompress(xo.raw)


def split(events):
    """(scaffold, [ornaments, header, marks, text]) records; join() inverts it."""
    scaffold, layers = [], [[] for _ in ROLES]
    depth, role, start = 0, None, 0
    for e in events:
        op = e[0]
        if role is None:
            if op == b"BDC" and depth == 0:
                role, start = e[1][2], len(layers[e[1][2]])
                layers[role].append(e)
                depth = 1
                continue
            scaffold.append(e)
            if op in (b"BDC", b"BMC"):
                raise Surprise("marked content outside a layer")
            continue
        layers[role].append(e)
        if op in (b"BDC", b"BMC"):
            depth += 1
        elif op == b"EMC":
            depth -= 1
            if depth == 0:
                scaffold.append((b"LY", (role, len(layers[role]) - start)))
                role = None
    if role is not None:
        raise Surprise("a layer is not closed")
    return scaffold, layers


def join(scaffold, layers):
    out, taken = [], [0] * len(layers)
    for e in scaffold:
        if e[0] == b"LY":
            role, n = e[1]
            out += layers[role][taken[role] : taken[role] + n]
            taken[role] += n
        else:
            out.append(e)
    if taken != [len(l) for l in layers]:
        raise Surprise("layer runs do not add up")
    return out
