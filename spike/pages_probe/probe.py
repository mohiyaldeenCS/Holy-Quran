"""S2a probe: measures the 604 pages of KFGQPC's 1441H vector mushaf (D-260).

    python3 -I probe.py --zip <1441-mushaf-hafs-ai.zip> --hafs <hafsData_v2-0.json> --out <report.json>

Reads the zip in place (nothing is extracted), checks its size and SHA-256 first,
and writes numbers only. Of hafsData it reads the integer columns, never a text.
"""

import argparse
import hashlib
import json
import multiprocessing
import os
import statistics
import sys
import zipfile
from collections import Counter, defaultdict

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import lines  # noqa: E402
import page  # noqa: E402
from pdf import Surprise  # noqa: E402

ZIP_SIZE = 443825492
ZIP_SHA256 = "c2fa8d93a7c4f689b58eb32756e1ae56cd1b7ce4826f63e09723be8b092224fb"
HAFS_SHA256 = "d2960b3217962e7e4252abdcece67bea3d6b48271e4cd3af45bbbb2dd5c872ca"
FOLDER = "1441-mushaf-hafs-ai/"
ROSETTE_MAX = 25.0
ROSETTE_MIN = 10.0
SLOT_TOLERANCE = 0.25

_zip = None


def member(n):
    return f"{FOLDER}{n:03d}___Hafs39__DM.ai"


def sha256(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        while chunk := f.read(1 << 20):
            h.update(chunk)
    return h.hexdigest()


def _open(path):
    global _zip
    _zip = zipfile.ZipFile(path)


def measure_page(n):
    info_z = _zip.getinfo(member(n))
    try:
        info, geo = page.measure(_zip.read(member(n)))
    except Surprise as s:
        return n, {"surprise": str(s)}, None
    info["file_size"] = info_z.file_size
    info["zip_compressed"] = info_z.compress_size
    marks = [b for l, b in geo["form_boxes"] if l == page.MARKS]
    rosettes = [b for b in geo["ornament_paths"] if b[2] - b[0] < ROSETTE_MAX and b[3] - b[1] < ROSETTE_MAX]
    green_sizes = Counter((round(b[2] - b[0]), round(b[3] - b[1])) for b in rosettes)
    sized = [b for b in rosettes if b[2] - b[0] >= ROSETTE_MIN and b[3] - b[1] >= ROSETTE_MIN]
    inside = sum(
        1 for m in marks if any(r[0] <= (m[0] + m[2]) / 2 <= r[2] and r[1] <= (m[1] + m[3]) / 2 <= r[3] for r in rosettes)
    )
    small = {
        "marks": marks,
        "rosettes": len(rosettes),
        "rosette_boxes": rosettes,
        "sized_rosette_boxes": sized,
        "green_sizes": green_sizes,
        "marks_in_rosette": inside,
        "header_forms": [b for l, b in geo["form_boxes"] if l == page.HEADER],
        "form_boxes_all": [b for _, b in geo["form_boxes"]],
        "bands": lines.bands(geo["text_subpaths"]),
    }
    return n, info, small


def spread(values):
    values = sorted(values)
    return {"min": values[0], "median": statistics.median(values), "max": values[-1], "total": sum(values)}


def hafs_pages(path):
    rows = json.load(open(path, encoding="utf-8"))
    by_page = defaultdict(list)
    for r in rows:
        by_page[r["page"]].append((r["id"], r["sura_no"], r["aya_no"], r["line_start"], r["line_end"]))
    return {p: sorted(v) for p, v in by_page.items()}


def grid_from(results):
    full = [s["bands"] for n, (_, s) in results.items() if n > 2 and s and len(s["bands"]) == 15]
    slots = [statistics.median(lines.centre(b[i]) for b in full) for i in range(15)]
    devs = [abs(lines.centre(b[i]) - slots[i]) for b in full for i in range(15)]
    return slots, len(full), max(devs)


def own_grid(bands):
    """Pages 1 and 2: eight lines. A top band more than two median gaps above the next
    is the surah name (line 1); the first band below it is line 2."""
    centres = [lines.centre(b) for b in bands]
    gaps = [a - b for a, b in zip(centres, centres[1:])]
    median = statistics.median(gaps)
    if gaps[0] > 2 * median:
        centres, gaps = centres[1:], gaps[1:]
    pitch = statistics.median(gaps)
    return [centres[0] + pitch] + [centres[0] - k * pitch for k in range(0, 7)], pitch


def compare(n, small, hafs, slots, pitch):
    rows = hafs[n]
    want = [r[4] for r in rows]
    order = lines.reading_order(small["marks"], slots)
    got = [line for line, _, _ in order]
    far = sum(1 for _, dist, _ in order if dist > SLOT_TOLERANCE * pitch)
    r_order = lines.reading_order(small["rosette_boxes"], slots)
    r_got = [line for line, _, _ in r_order]
    s_got = [line for line, _, _ in lines.reading_order(small["sized_rosette_boxes"], slots)]
    ayah_lines = {k for r in rows for k in range(r[3], r[4] + 1)}
    band_fit = [lines.slot_of(lines.centre(b), slots) for b in small["bands"]]
    band_slots = Counter(k for k, _ in band_fit)
    return {
        "marks": len(got),
        "ayat": len(rows),
        "count_equal": len(got) == len(rows),
        "lines_equal": got == want,
        "marks_far_from_slot": far,
        "rosettes": len(r_got),
        "rosette_count_equal": len(r_got) == len(rows),
        "rosette_lines_equal": r_got == want,
        "rosettes_far_from_slot": sum(1 for _, dist, _ in r_order if dist > SLOT_TOLERANCE * pitch),
        "sized_rosette_lines_equal": s_got == want,
        "band_distances": [round(d, 3) for _, d in band_fit],
        "lines_without_ayah": len(set(range(1, 16 if n > 2 else 9)) - ayah_lines),
        "lines_without_ayah_with_band": len((set(range(1, 16 if n > 2 else 9)) - ayah_lines) & set(band_slots)),
        "ayah_lines_without_band": sorted(ayah_lines - set(band_slots)),
        "bands_outside_ayah_lines": sorted(set(band_slots) - ayah_lines),
        "slots_with_two_bands": sorted(k for k, v in band_slots.items() if v > 1),
    }


def summarise(results, hafs):
    infos = {n: i for n, (i, _) in results.items()}
    out = {"pages": len(infos)}
    out["file_size"] = spread([i["file_size"] for i in infos.values()])
    out["zip_compressed"] = spread([i["zip_compressed"] for i in infos.values()])
    for key in ("pdf_version", "xref", "mediabox"):
        out[key] = dict(Counter(str(i[key]) for i in infos.values()))
    for key in ("objects", "streams", "form_xobjects", "image_xobjects", "thumb_bytes", "xmp_bytes", "ai_private_bytes", "content_decoded_bytes", "clips"):
        out[key] = spread([i[key] for i in infos.values()])
    out["ai_private_share_where_present"] = spread([round(i["ai_private_bytes"] / i["file_size"], 4) for i in infos.values() if i["ai_private_bytes"]])
    out["ai_private_pages"] = sorted(n for n, i in infos.items() if i["ai_private_bytes"])
    filters = Counter()
    for i in infos.values():
        filters.update(i["filters"])
    out["filters_streams"] = dict(filters)
    out["filters_pages"] = dict(Counter(f for i in infos.values() for f in i["filters"]))
    out["ocg_names"] = dict(Counter(" | ".join(i["ocg_names"]) for i in infos.values()))
    out["layer_order"] = dict(Counter(" > ".join(i["layer_order"]) for i in infos.values()))
    for key in ("ops", "colour_spaces", "fills_by_layer", "paint_ops", "forms_by_layer", "paths_by_layer", "subpaths_by_layer", "segments_by_layer"):
        names = sorted({k for i in infos.values() for k in i[key]})
        out[key] = {k: {"pages": sum(1 for i in infos.values() if k in i[key]), **spread([i[key].get(k, 0) for i in infos.values()])} for k in names}
    out["segments_per_page"] = spread([sum(i["segments_by_layer"].values()) for i in infos.values()])
    dec = Counter()
    other = Counter()
    for i in infos.values():
        dec.update({int(k): v for k, v in i["path_decimals"].items()})
        other.update({int(k): v for k, v in i["other_decimals"].items()})
    out["path_decimals"] = dict(sorted(dec.items()))
    out["cm_decimals"] = dict(sorted(other.items()))
    out["encoded_raw"] = spread([i["encoded"]["raw"] for i in infos.values()])
    out["encoded_zlib"] = spread([i["encoded"]["zlib"] for i in infos.values()])
    out["encoded_text_layer_raw"] = spread([i["encoded"]["raw_by_layer"].get(page.TEXT, 0) for i in infos.values()])
    out["encoded_text_layer_zlib"] = spread([i["encoded"]["zlib_text_layer"] for i in infos.values()])

    smalls = {n: s for n, (_, s) in results.items()}
    out["bands_per_page"] = dict(sorted(Counter(len(s["bands"]) for s in smalls.values()).items()))
    out["band_height"] = spread([round(b[1] - b[0], 2) for s in smalls.values() for b in s["bands"]])
    slots, full_pages, max_dev = grid_from(results)
    pitches = [a - b for a, b in zip(slots, slots[1:])]
    out["grid"] = {"pages_used": full_pages, "slots": [round(x, 2) for x in slots], "pitch": spread([round(p, 3) for p in pitches]), "max_band_deviation": round(max_dev, 3)}
    out["images_drawn"] = {n: i["images_drawn"] for n, i in sorted(infos.items()) if i["images_drawn"]}
    out["zero_bbox_forms"] = {n: k for n, k in sorted((n, sum(1 for b in s["form_boxes_all"] if b[2] - b[0] == 0 and b[3] - b[1] == 0)) for n, s in smalls.items()) if k}
    out["raw_layer_names"] = dict(Counter(name for i in infos.values() for name in set(i["ocg_names"])))
    out["header_forms_per_page"] = dict(sorted(Counter(len(s["header_forms"]) for s in smalls.values()).items()))
    out["marks_per_page"] = spread([len(s["marks"]) for s in smalls.values()])
    out["mark_size"] = {
        "width": spread([round(b[2] - b[0], 2) for s in smalls.values() for b in s["marks"]]),
        "height": spread([round(b[3] - b[1], 2) for s in smalls.values() for b in s["marks"]]),
    }
    green = Counter()
    for sm in smalls.values():
        green.update(sm["green_sizes"])
    out["small_green_path_sizes_pt"] = {f"{w}x{h}": k for (w, h), k in sorted(green.items())}
    out["rosettes_total"] = sum(s["rosettes"] for s in smalls.values())
    out["pages_rosettes_not_marks"] = {n: [s["rosettes"], len(s["marks"])] for n, s in sorted(smalls.items()) if s["rosettes"] != len(s["marks"])}
    out["pages_by_text_paths"] = dict(sorted(Counter(i["paths_by_layer"].get(page.TEXT, 0) for i in infos.values()).items()))
    out["pages_white_text_fill"] = sorted(n for n, i in infos.items() if any(k.startswith("text|") and k.endswith("0,0,0,0") for k in i["fills_by_layer"]))
    out["pages_gray_set"] = sorted(n for n, i in infos.items() if "DeviceGray" in i["colour_spaces"])
    out["pages_separation_all"] = sorted(n for n, i in infos.items() if any("All" in k for k in i["colour_spaces"]))
    out["marks_in_a_rosette"] = sum(s["marks_in_rosette"] for s in smalls.values())
    out["marks_total"] = sum(len(s["marks"]) for s in smalls.values())
    out["ayat_total"] = sum(len(v) for v in hafs.values())

    pitch = statistics.median(pitches)
    per_page = {}
    for n, s in smalls.items():
        if n <= 2:
            g, p = own_grid(s["bands"])
            per_page[n] = compare(n, s, hafs, g, p)
            per_page[n]["own_grid"] = {"line_2": round(g[1], 2), "pitch": round(p, 3), "bands": [round(lines.centre(b), 2) for b in s["bands"]]}
        else:
            per_page[n] = compare(n, s, hafs, slots, pitch)
    c = per_page.values()
    out["compare"] = {
        "count_equal_pages": sum(1 for x in c if x["count_equal"]),
        "lines_equal_pages": sum(1 for x in c if x["lines_equal"]),
        "marks_far_from_slot": sum(x["marks_far_from_slot"] for x in c),
        "pages_with_ayah_line_without_band": sum(1 for x in c if x["ayah_lines_without_band"]),
        "pages_with_band_outside_ayah_lines": sum(1 for x in c if x["bands_outside_ayah_lines"]),
        "pages_with_two_bands_in_a_slot": sum(1 for x in c if x["slots_with_two_bands"]),
        "rosette_count_equal_pages": sum(1 for x in c if x["rosette_count_equal"]),
        "rosette_lines_equal_pages": sum(1 for x in c if x["rosette_lines_equal"]),
        "rosettes_far_from_slot": sum(x["rosettes_far_from_slot"] for x in c),
        "sized_rosette_lines_equal_pages": sum(1 for x in c if x["sized_rosette_lines_equal"]),
        "sized_rosette_mismatch_pages": sorted(n for n, x in per_page.items() if not x["sized_rosette_lines_equal"]),
        "band_distance_pages_3_604": spread([d for n, x in per_page.items() if n > 2 for d in x["band_distances"]]),
        "bands_far_from_slot_pages_3_604": sum(1 for n, x in per_page.items() if n > 2 for d in x["band_distances"] if d > SLOT_TOLERANCE * pitch),
        "pages_with_band_far_from_slot": sorted(n for n, x in per_page.items() if n > 2 and any(d > SLOT_TOLERANCE * pitch for d in x["band_distances"])),
        "lines_without_ayah": sum(x["lines_without_ayah"] for x in c),
        "lines_without_ayah_with_band": sum(x["lines_without_ayah_with_band"] for x in c),
        "mismatch": {n: {k: v for k, v in x.items() if k != "band_distances"} for n, x in sorted(per_page.items()) if not (x["count_equal"] and x["lines_equal"] and x["rosette_count_equal"] and x["rosette_lines_equal"])},
        "ayah_line_without_band": {n: x["ayah_lines_without_band"] for n, x in sorted(per_page.items()) if x["ayah_lines_without_band"]},
        "band_outside_ayah_lines": {n: x["bands_outside_ayah_lines"] for n, x in sorted(per_page.items()) if x["bands_outside_ayah_lines"]},
        "pages_1_2": {n: per_page[n] for n in (1, 2)},
        "slots_with_two_bands": {n: x["slots_with_two_bands"] for n, x in sorted(per_page.items()) if x["slots_with_two_bands"]},
    }
    return out


def main(argv):
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--zip", required=True)
    ap.add_argument("--hafs", required=True)
    ap.add_argument("--out", required=True)
    args = ap.parse_args(argv)
    if os.path.getsize(args.zip) != ZIP_SIZE or sha256(args.zip) != ZIP_SHA256:
        print("STOP: the zip's size or SHA-256 differs from D-260", file=sys.stderr)
        return 1
    if sha256(args.hafs) != HAFS_SHA256:
        print("STOP: hafsData's SHA-256 differs from tools/release/sources.json", file=sys.stderr)
        return 1
    names = [i.filename for i in zipfile.ZipFile(args.zip).infolist() if not i.is_dir()]
    if names != [member(n) for n in range(1, 605)]:
        print("STOP: the zip does not hold exactly the 604 expected members in order", file=sys.stderr)
        return 1
    with multiprocessing.Pool(initializer=_open, initargs=(args.zip,)) as pool:
        results = {n: (i, s) for n, i, s in pool.imap_unordered(measure_page, range(1, 605))}
    surprises = {n: i["surprise"] for n, (i, _) in sorted(results.items()) if "surprise" in i}
    if surprises:
        json.dump({"surprises": surprises}, open(args.out, "w"), indent=1)
        print(f"STOP: {len(surprises)} pages hold a structure the probe was not written for; see {args.out}", file=sys.stderr)
        return 1
    hafs = hafs_pages(args.hafs)
    if sorted(hafs) != list(range(1, 605)):
        print("STOP: hafsData does not cover pages 1..604", file=sys.stderr)
        return 1
    report = summarise(results, hafs)
    with open(args.out, "w") as f:
        json.dump(report, f, indent=1, sort_keys=True)
    print(f"wrote {args.out}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
