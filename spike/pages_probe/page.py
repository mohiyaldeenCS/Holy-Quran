"""Measures one page file: structure, operators, colours, precision, sizes, geometry."""

import zlib
from collections import Counter

import encode
from content import Interpreter, PageStats
from pdf import Document, Stream, Surprise, decode, filters_of

TEXT, MARKS, HEADER, ORNAMENTS = "text", "marks", "header", "ornaments"
# Every layer name met in the 604 files. "QuranText" (page 7) and "Layer 1"
# (pages 10, 11, 545, 598) each hold the single page-size text form that
# "Quran Text" holds elsewhere; "  Ornaments" (page 24) holds the green frame.
LAYERS = {
    "Quran Text": TEXT,
    "QuranText": TEXT,
    "Layer 1": TEXT,
    "  Ornaments": ORNAMENTS,
    "Aya No.": MARKS,
    "Header & Marks & Page No.": HEADER,
    "Ornaments": ORNAMENTS,
    "Ornament": ORNAMENTS,
}


def structure(doc):
    objs = doc.all_objects()
    filters, streams, forms, images = Counter(), 0, 0, 0
    private = meta_xmp = thumb = 0
    for num, o in objs.items():
        if not isinstance(o, Stream):
            continue
        streams += 1
        filters["+".join(filters_of(o)) or "(none)"] += 1
        sub = o.dic.get("Subtype")
        if sub == "Form":
            forms += 1
        elif sub == "Image":
            images += 1
        if o.dic.get("Type") == "ObjStm":
            raise Surprise("object stream")
    for o in objs.values():
        if isinstance(o, dict) and any(str(k).startswith("AIPrivateData") for k in o):
            for k, v in o.items():
                if str(k).startswith("AIPrivateData") or k == "AIMetaData":
                    private += len(doc.resolve(v).raw)
    root = doc.resolve(doc.trailer["Root"])
    if "Metadata" in root:
        meta_xmp = len(doc.resolve(root["Metadata"]).raw)
    pages = doc.resolve(root["Pages"])
    if pages.get("Count") != 1:
        raise Surprise(f"{pages.get('Count')} pages in one file")
    page = doc.resolve(pages["Kids"][0])
    if "Thumb" in page:
        thumb = len(doc.resolve(page["Thumb"]).raw)
    ocgs = [doc.resolve(doc.resolve(r)["Name"]).decode("latin1") for r in root.get("OCProperties", {}).get("OCGs", [])]
    return page, {
        "pdf_version": doc.version,
        "xref": doc.xref_kind,
        "objects": len(objs),
        "streams": streams,
        "filters": dict(filters),
        "form_xobjects": forms,
        "image_xobjects": images,
        "ai_private_bytes": private,
        "xmp_bytes": meta_xmp,
        "thumb_bytes": thumb,
        "ocg_names": ocgs,
        "mediabox": [float(x) for x in page["MediaBox"]],
    }


def encoded_sizes(stats):
    by_layer, blobs, original = Counter(), [], 0
    for owner, label, toks in stats.streams:
        d, ops = encode.canonical(toks)
        blob = encode.encode(d, ops)
        if encode.decode(blob) != (d, ops):
            raise Surprise(f"{label}: fixed-point round trip differs")
        by_layer[owner] += len(blob)
        blobs.append(blob)
    joined = b"".join(blobs)
    return {
        "raw": len(joined),
        "zlib": len(zlib.compress(joined, 9)),
        "raw_by_layer": dict(by_layer),
        "zlib_text_layer": len(zlib.compress(b"".join(b for (o, _, _), b in zip(stats.streams, blobs) if o == TEXT), 9)),
    }


def measure(data):
    doc = Document(data)
    page, info = structure(doc)
    stats = PageStats()
    Interpreter(doc, stats, LAYERS).run_page(page)
    info["content_decoded_bytes"] = stats.decoded_bytes
    info["ops"] = {k.decode(): v for k, v in stats.ops.items()}
    info["ops_by_layer"] = {f"{l}|{k.decode()}": v for (l, k), v in stats.ops_by_layer.items()}
    info["colour_spaces"] = dict(stats.colour_spaces)
    info["fills_by_layer"] = {f"{l}|{c[0]}|{','.join(f'{x:g}' for x in c[1])}": v for (l, c), v in stats.fills_by_layer.items()}
    info["paint_ops"] = {f"{op.decode()}": n for op, n in Counter(op for _, op, _, _, _ in stats.paths).items()}
    info["path_decimals"] = dict(stats.path_decimals)
    info["other_decimals"] = dict(stats.other_decimals)
    info["segments_by_layer"] = dict(stats.segments_by_layer)
    info["paths_by_layer"] = dict(Counter(l for l, _, _, _, _ in stats.paths))
    info["subpaths_by_layer"] = dict(Counter({l: 0 for l, *_ in stats.paths}))
    for l, _, _, _, subs in stats.paths:
        info["subpaths_by_layer"][l] += len(subs)
    info["forms_by_layer"] = dict(stats.forms_by_layer)
    info["clips"] = stats.clips
    info["encoded"] = encoded_sizes(stats)
    info["layer_order"] = stats.layer_order
    info["images_drawn"] = [
        {"layer": l, "pixels": [w, h], "bits": bits, "placed_at_pt": [round(v, 2) for v in place]}
        for l, w, h, bits, place in stats.images
    ]
    geometry = {
        "text_subpaths": [tuple(s) for l, _, _, _, subs in stats.paths if l == TEXT for s in subs],
        "form_boxes": [(l, box) for l, _, box in stats.form_boxes],
        "ornament_paths": [_union(subs) for l, _, _, _, subs in stats.paths if l == ORNAMENTS and subs],
    }
    return info, geometry


def _union(boxes):
    return (min(b[0] for b in boxes), min(b[1] for b in boxes), max(b[2] for b in boxes), max(b[3] for b in boxes))
