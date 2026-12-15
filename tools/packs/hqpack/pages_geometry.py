"""Boxes of what a page paints, read from its operator list (docs/CONTENT_PACKS.md, "Lines and
marks"; S2a's `content.py`). Measuring only: nothing here changes the list.

IEEE doubles from the stored values (path integers / 1000, decimals digits / 10^places),
matrices applied, Bezier control points included. The builder measures the list it encodes,
the verifier the list it decodes; both call `measure`.
"""

from __future__ import annotations

from dataclasses import dataclass

from .errors import PackError

ORNAMENTS, TEXT = 0, 3
_IDENTITY = (1.0, 0.0, 0.0, 1.0, 0.0, 0.0)
_NOTHING = [float("inf"), float("inf"), float("-inf"), float("-inf")]  # a clip that leaves nothing


@dataclass(frozen=True)
class PageGeometry:
    text_boxes: list  # (x0, y0, x1, y1) of every subpath of a painted text-layer path
    ornament_paths: list  # (x0, y0, x1, y1) of each painted ornaments-layer path, its subpaths joined
    ink: tuple | None  # the box of everything painted, each part cut to the clip it is painted in


def measure(events) -> PageGeometry:
    ctm, clip, clipping, after_re = _IDENTITY, None, False, None
    stack, layers = [], []
    path, sub = [], None
    text, ornaments, ink = [], [], None
    for op, args in events:
        if op not in (b"l", b"c", b"v", b"y"):
            after_re = None
        if op in (b"m", b"l", b"c", b"v", b"y"):
            a, b, c, d, e, f = ctm
            points = [(x / 1000 * a + y / 1000 * c + e, x / 1000 * b + y / 1000 * d + f) for x, y in zip(args[::2], args[1::2])]
            if op == b"m":
                if sub:
                    path.append(sub)
                x, y = points[0]
                sub = [x, y, x, y]
            else:
                if sub is None and after_re is not None:
                    sub = list(after_re) * 2
                if sub is None:
                    raise PackError("a path segment has no current point")
                for x, y in points:
                    sub[0], sub[1] = min(sub[0], x), min(sub[1], y)
                    sub[2], sub[3] = max(sub[2], x), max(sub[3], y)
        elif op == b"re":
            if sub:
                path.append(sub)
            sub = None
            path.append(_box(_rectangle(args), ctm))
            a, b, c, d, e, f = ctm
            after_re = (args[0] / 1000 * a + args[1] / 1000 * c + e, args[0] / 1000 * b + args[1] / 1000 * d + f)
            continue
        elif op in (b"f", b"f*", b"n"):
            if sub:
                path.append(sub)
            if op != b"n" and path:
                layer = layers[-1] if layers else None
                if layer == TEXT:
                    text.extend(tuple(s) for s in path)
                joined = _union(path)
                if layer == ORNAMENTS:
                    ornaments.append(joined)
                ink = _add(ink, _cut(joined, clip))
            if clipping and path:
                clip = _cut(_union(path), clip) or _NOTHING
            path, sub, clipping = [], None, False
        elif op == b"W":
            clipping = True
        elif op == b"cm":
            ctm = _multiply(tuple(_value(v) for v in args), ctm)
        elif op == b"q":
            stack.append((ctm, clip))
        elif op in (b"Q", b"EX"):
            if not stack:
                raise PackError("a Q or EX restores when nothing is saved")
            ctm, clip = stack.pop()
        elif op == b"BX":
            stack.append((ctm, clip))
            ctm = _multiply(tuple(_value(v) for v in args[1:7]), ctm)
            box = [_value(v) for v in args[7:11]]
            clip = _cut(_box([(box[0], box[1]), (box[2], box[1]), (box[2], box[3]), (box[0], box[3])], ctm, scaled=False), clip) or _NOTHING
        elif op == b"BDC":
            layers.append(args[2])
        elif op == b"EMC":
            if not layers:
                raise PackError("an EMC ends no layer")
            layers.pop()
        elif op == b"DI":
            square = _box([(0.0, 0.0), (1.0, 0.0), (1.0, 1.0), (0.0, 1.0)], ctm, scaled=False)
            ink = _add(ink, _cut(square, clip))
    return PageGeometry(text, ornaments, None if ink is None else tuple(ink))


def _value(decimal):
    digits, places = decimal
    return digits / 10**places


def _rectangle(args):
    x, y, w, h = args
    return [(x, y), (x + w, y), (x + w, y + h), (x, y + h)]


def _box(corners, ctm, scaled=True):
    a, b, c, d, e, f = ctm
    if scaled:
        corners = [(x / 1000, y / 1000) for x, y in corners]
    points = [(x * a + y * c + e, x * b + y * d + f) for x, y in corners]
    return [min(p[0] for p in points), min(p[1] for p in points), max(p[0] for p in points), max(p[1] for p in points)]


def _cut(box, clip):
    """The part of `box` inside `clip` (None: no clip), or None when nothing is left."""
    if clip is None:
        return box
    cut = [max(box[0], clip[0]), max(box[1], clip[1]), min(box[2], clip[2]), min(box[3], clip[3])]
    return cut if cut[0] <= cut[2] and cut[1] <= cut[3] else None


def _add(ink, box):
    if box is None:
        return ink
    return box if ink is None else _union([ink, box])


def _union(boxes):
    return [min(b[0] for b in boxes), min(b[1] for b in boxes), max(b[2] for b in boxes), max(b[3] for b in boxes)]


def _multiply(m, n):
    return (
        m[0] * n[0] + m[1] * n[2],
        m[0] * n[1] + m[1] * n[3],
        m[2] * n[0] + m[3] * n[2],
        m[2] * n[1] + m[3] * n[3],
        m[4] * n[0] + m[5] * n[2] + n[4],
        m[4] * n[1] + m[5] * n[3] + n[5],
    )
