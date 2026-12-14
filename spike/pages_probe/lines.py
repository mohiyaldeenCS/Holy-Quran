"""Horizontal line bands from the text layer's geometry, and line slots for marks.

A band is a run of 0.25 pt rows whose ink, measured as the summed width of the
subpath boxes crossing the row, is at least BAND_SHARE of the page's densest row.
Runs closer than MERGE_GAP are one band. Nothing here reads hafsData; the
comparison with it happens in probe.py.
"""

BIN = 0.25
BAND_SHARE = 0.4
MERGE_GAP = 3.0


def profile(boxes):
    lo = min(b[1] for b in boxes)
    hi = max(b[3] for b in boxes)
    n = int((hi - lo) / BIN) + 2
    prof = [0.0] * n
    for x0, y0, x1, y1 in boxes:
        w = x1 - x0
        for i in range(int((y0 - lo) / BIN), int((y1 - lo) / BIN) + 1):
            prof[i] += w
    return lo, prof


def bands(boxes):
    """Bands as (bottom, top) in page space, from the top of the page down."""
    if not boxes:
        return []
    lo, prof = profile(boxes)
    limit = BAND_SHARE * max(prof)
    runs, start = [], None
    for i, v in enumerate(prof + [0.0]):
        if v >= limit and start is None:
            start = i
        elif v < limit and start is not None:
            runs.append([lo + start * BIN, lo + i * BIN])
            start = None
    merged = []
    for r in runs:
        if merged and r[0] - merged[-1][1] < MERGE_GAP:
            merged[-1][1] = r[1]
        else:
            merged.append(r)
    return [tuple(r) for r in reversed(merged)]


def centre(band):
    return (band[0] + band[1]) / 2


def slot_of(y, slots):
    """1-based index of the nearest slot centre (slots run top to bottom) and the distance."""
    best = min(range(len(slots)), key=lambda i: abs(slots[i] - y))
    return best + 1, abs(slots[best] - y)


def reading_order(boxes, slots):
    """Mark boxes ordered by line slot, then right to left."""
    keyed = []
    for b in boxes:
        line, dist = slot_of((b[1] + b[3]) / 2, slots)
        keyed.append((line, -(b[0] + b[2]) / 2, dist, b))
    keyed.sort(key=lambda k: (k[0], k[1]))
    return [(line, dist, b) for line, _, dist, b in keyed]
