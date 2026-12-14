"""Content-stream tokens and a small interpreter that measures, never renders.

It tracks the transformation matrix, the fill colour, the optional-content layer
and the paths, and records per painted path its layer, colour, segment count and
the bounding box of each subpath in page space (Bezier control points included,
so a box may be slightly larger than the ink).
"""

import re
from collections import Counter

from pdf import Name, Surprise, decode

_TOK = re.compile(
    rb"[+-]?(?:\d+\.?\d*|\.\d+)|/[^ \t\r\n\f\x00()<>\[\]{}/%]*|[A-Za-z'\"*][A-Za-z0-9'\"*]*|\[|\]|<<|>>|[(<%{}]"
)
PATH_CONSTRUCT = {b"m": 2, b"l": 2, b"c": 6, b"v": 4, b"y": 4, b"h": 0, b"re": 4}
PAINT = {b"f", b"F", b"f*", b"B", b"B*", b"b", b"b*", b"S", b"s", b"n"}
COLOUR_OPS = {b"cs", b"CS", b"sc", b"scn", b"SC", b"SCN", b"g", b"G", b"k", b"K", b"rg", b"RG"}
KNOWN = {b"gs", b"w", b"J", b"j", b"M", b"d", b"i", b"ri", b"TL"} | COLOUR_OPS
NUMERIC_START = frozenset(b"+-.0123456789")


def tokens(data):
    out = _TOK.findall(data)
    if sum(map(len, out)) + len(re.findall(rb"[ \t\r\n\f\x00]", data)) != len(data):
        raise Surprise("content stream holds bytes outside plain operators and operands")
    for t in out:
        if t in (b"(", b"<", b"%", b"{", b"}", b"<<", b">>"):
            raise Surprise(f"content stream holds {t!r} (string, dictionary or comment)")
    return out


def decimals(tok):
    i = tok.find(b".")
    return 0 if i < 0 else len(tok) - i - 1


def mul(a, b):
    return (
        a[0] * b[0] + a[1] * b[2],
        a[0] * b[1] + a[1] * b[3],
        a[2] * b[0] + a[3] * b[2],
        a[2] * b[1] + a[3] * b[3],
        a[4] * b[0] + a[5] * b[2] + b[4],
        a[4] * b[1] + a[5] * b[3] + b[5],
    )


IDENTITY = (1.0, 0.0, 0.0, 1.0, 0.0, 0.0)


class PageStats:
    def __init__(self):
        self.ops = Counter()
        self.ops_by_layer = Counter()
        self.colour_spaces = Counter()
        self.fills = Counter()
        self.fills_by_layer = Counter()
        self.path_decimals = Counter()
        self.other_decimals = Counter()
        self.segments_by_layer = Counter()
        self.paths = []
        self.forms_by_layer = Counter()
        self.form_boxes = []
        self.streams = []
        self.clips = 0
        self.decoded_bytes = 0
        self.layer_order = []
        self.images = []


class Interpreter:
    def __init__(self, doc, stats, layer_names):
        self.doc, self.s, self.layer_names = doc, stats, layer_names

    def run_page(self, page):
        contents = self.doc.resolve(page["Contents"])
        streams = contents if isinstance(contents, list) else [contents]
        data = b"\n".join(decode(self.doc.resolve(c)) for c in streams)
        res = self.doc.resolve(page.get("Resources", {}))
        self.run(data, res, IDENTITY, [], "page", "page")

    def run(self, data, res, ctm, layers, label, owner, fill=("DeviceGray", (0.0,)), space="DeviceGray"):
        doc, s = self.doc, self.s
        toks = tokens(data)
        s.decoded_bytes += len(data)
        s.streams.append((owner, label, toks))
        props = doc.resolve(res.get("Properties", {}))
        xobjects = doc.resolve(res.get("XObject", {}))
        spaces = doc.resolve(res.get("ColorSpace", {}))
        stack, operands = [], []
        layers = list(layers)
        depth = len(layers)
        path, sub = [], None
        seg = 0
        in_array = None
        for t in toks:
            c = t[0]
            if c in NUMERIC_START:
                (operands if in_array is None else in_array).append(t)
                continue
            if c == 0x2F:
                (operands if in_array is None else in_array).append(t)
                continue
            if t == b"[":
                in_array = []
                continue
            if t == b"]":
                operands.append(in_array)
                in_array = None
                continue
            layer = layers[-1] if layers else "(none)"
            s.ops[t] += 1
            s.ops_by_layer[(layer, t)] += 1
            if t in PATH_CONSTRUCT:
                if len(operands) != PATH_CONSTRUCT[t]:
                    raise Surprise(f"{t!r} with {len(operands)} operands")
                for o in operands:
                    s.path_decimals[decimals(o)] += 1
                v = [float(o) for o in operands]
                a, b, cc, d, e, f = ctm
                pts = [(v[i] * a + v[i + 1] * cc + e, v[i] * b + v[i + 1] * d + f) for i in range(0, len(v), 2)]
                if t == b"m":
                    if sub:
                        path.append(sub)
                    sub = [pts[0][0], pts[0][1], pts[0][0], pts[0][1]]
                elif t == b"re":
                    if sub:
                        path.append(sub)
                    x, y, w, h = v
                    corners = [(x, y), (x + w, y), (x + w, y + h), (x, y + h)]
                    pts = [(px * a + py * cc + e, px * b + py * d + f) for px, py in corners]
                    sub = [min(p[0] for p in pts), min(p[1] for p in pts), max(p[0] for p in pts), max(p[1] for p in pts)]
                    path.append(sub)
                    sub = None
                    seg += 4
                elif t == b"h":
                    pass
                else:
                    if sub is None:
                        raise Surprise(f"{t!r} without a current point")
                    for px, py in pts:
                        if px < sub[0]:
                            sub[0] = px
                        if py < sub[1]:
                            sub[1] = py
                        if px > sub[2]:
                            sub[2] = px
                        if py > sub[3]:
                            sub[3] = py
                    seg += 1
            elif t in PAINT:
                if sub:
                    path.append(sub)
                sub = None
                if t != b"n":
                    s.paths.append((layer, t, fill, seg, path))
                    s.segments_by_layer[layer] += seg
                    s.fills[(t, fill)] += 1
                    s.fills_by_layer[(layer, fill)] += 1
                path, seg = [], 0
            elif t in (b"W", b"W*"):
                s.clips += 1
            elif t == b"cm":
                for o in operands:
                    s.other_decimals[decimals(o)] += 1
                ctm = mul(tuple(float(o) for o in operands), ctm)
            elif t == b"q":
                stack.append((ctm, fill, space))
            elif t == b"Q":
                ctm, fill, space = stack.pop()
            elif t in (b"cs", b"CS"):
                name = operands[0][1:].decode("latin1")
                if name in ("DeviceGray", "DeviceRGB", "DeviceCMYK", "Pattern"):
                    desc = name
                else:
                    cs = doc.resolve(spaces[name])
                    desc = "/".join(str(doc.resolve(x)) for x in cs[:2]) if isinstance(cs, list) else str(cs)
                    if isinstance(cs, list) and len(cs) > 2:
                        desc += "/" + str(doc.resolve(cs[2]))
                s.colour_spaces[desc] += 1
                if t == b"cs":
                    space = desc
            elif t in (b"sc", b"scn"):
                if any(isinstance(o, list) or o.startswith(b"/") for o in operands):
                    raise Surprise("pattern fill")
                fill = (space, tuple(float(o) for o in operands))
            elif t in (b"g", b"k", b"rg"):
                space = {b"g": "DeviceGray", b"k": "DeviceCMYK", b"rg": "DeviceRGB"}[t]
                s.colour_spaces[space] += 1
                fill = (space, tuple(float(o) for o in operands))
            elif t == b"BDC":
                tag, prop = operands
                if tag != b"/OC":
                    raise Surprise(f"marked content {tag!r}")
                ocg = doc.resolve(props[prop[1:].decode("latin1")])
                name = doc.resolve(ocg.get("Name")).decode("latin1")
                if name not in self.layer_names:
                    raise Surprise(f"layer named {name!r}")
                layers.append(self.layer_names[name])
                s.layer_order.append(self.layer_names[name])
            elif t == b"BMC":
                layers.append("(BMC)")
            elif t == b"EMC":
                layers.pop()
            elif t == b"Do":
                name = operands[0][1:].decode("latin1")
                ref = xobjects[name]
                xo = doc.resolve(ref)
                if xo.dic.get("Subtype") == "Image":
                    a, b, cc, d, e, f = ctm
                    s.images.append((layer, xo.dic.get("Width"), xo.dic.get("Height"), xo.dic.get("BitsPerComponent"), (e, f, abs(a) + abs(cc), abs(b) + abs(d))))
                    operands = []
                    continue
                if xo.dic.get("Subtype") != "Form":
                    raise Surprise(f"XObject {name} of subtype {xo.dic.get('Subtype')}")
                matrix = tuple(float(x) for x in xo.dic.get("Matrix", IDENTITY))
                fctm = mul(matrix, ctm)
                bb = [float(x) for x in xo.dic["BBox"]]
                pts = [(x * fctm[0] + y * fctm[2] + fctm[4], x * fctm[1] + y * fctm[3] + fctm[5]) for x, y in ((bb[0], bb[1]), (bb[2], bb[3]), (bb[0], bb[3]), (bb[2], bb[1]))]
                box = (min(p[0] for p in pts), min(p[1] for p in pts), max(p[0] for p in pts), max(p[1] for p in pts))
                s.forms_by_layer[layer] += 1
                s.form_boxes.append((layer, ref.num, box))
                fres = doc.resolve(xo.dic.get("Resources", {}))
                merged = dict(fres)
                for key in ("Properties", "XObject", "ColorSpace"):
                    merged.setdefault(key, {})
                self.run(decode(xo), merged, fctm, layers, f"form {ref.num}", layer, fill, space)
            elif t not in KNOWN:
                raise Surprise(f"operator {t!r}")
            operands = []
        if len(layers) != depth or stack:
            raise Surprise(f"{label}: unbalanced marked content or q/Q")
