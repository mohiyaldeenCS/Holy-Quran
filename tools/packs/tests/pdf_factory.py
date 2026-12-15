"""Synthetic PDF 1.5 page files shaped like KFGQPC's 1441H pages, for the pages tests. Never a real page.

`page_pdf` writes one page: a catalogue with four optional-content layers, a page stream that
draws the ornaments layer (rosettes in a Separation colour) and a text-layer form (ASCII85 and
Flate) of glyph-like boxes in bands, one band per line. Every piece can be replaced to make a
file the reader must refuse.
"""

from __future__ import annotations

import base64
import zlib

WIDTH, HEIGHT = "382.677", "547.086"
PITCH = 30.0
TOP = 500.0  # the centre of line 1 after the opening pages
OPENING_TOP = 430.0  # the centre of line 1 on an opening page (line 2 is the first band)


def centre(page_lines, line):
    top = OPENING_TOP if page_lines == 8 else TOP
    return top - PITCH * (line - 1)


def glyphs(y, left=40, right=340, step=6):
    """A band of small closed shapes: the same shape repeated, so the shared table has an entry."""
    out = []
    for x in range(left, right, step):
        out.append("%d %.3f m %d %.3f l %d %.3f %d %.3f %d %.3f c h" % (
            x, y - 5, x + 4, y - 5, x + 4, y + 5, x, y + 5, x, y - 5))
    return "\n".join(out) + "\nf"


def rosette(x, y, r=7.0):
    k = r * 0.5523
    return ("%.3f %.3f m %.3f %.3f %.3f %.3f %.3f %.3f c %.3f %.3f %.3f %.3f %.3f %.3f c "
            "%.3f %.3f %.3f %.3f %.3f %.3f c %.3f %.3f %.3f %.3f %.3f %.3f c h f") % (
        x + r, y, x + r, y + k, x + k, y + r, x, y + r,
        x - k, y + r, x - r, y + k, x - r, y,
        x - r, y - k, x - k, y - r, x, y - r,
        x + k, y - r, x + r, y - k, x + r, y)


def text_form(lines, page_lines):
    """The text layer: a band on each of `lines`."""
    return "0 0 0 1 k\n" + "\n".join(glyphs(centre(page_lines, k)) for k in lines) + "\n"


def page_stream(marks, page_lines, extra=""):
    """`marks` are (line, x) of each rosette."""
    rosettes = "\n".join(rosette(x, centre(page_lines, line)) for line, x in marks)
    return (
        "q /GS0 gs\n/OC /MC0 BDC\n/CS0 cs 1 scn\n%s\nEMC\n/OC /MC3 BDC\n/Fm0 Do\nEMC\n%sQ\n" % (rosettes, extra)
    )


def page_pdf(text, stream, *, layer_names=None, gs="/Type /ExtGState /CA 1 /ca 1 /BM /Normal /SMask /None /OP false",
             header=b"%PDF-1.5\n", media=None, form_extra="", form_filter="a85", default_off=False,
             page_extra="", image=None, colour_space="[/Separation /Light#20Green /DeviceCMYK 11 0 R]"):
    names = layer_names or ["Ornaments", "Header & Marks & Page No.", "Aya No.", "Quran Text"]
    off = "/OFF [5 0 R]" if default_off else ""
    form_data = text.encode("ascii")
    if form_filter == "a85":
        body = base64.a85encode(zlib.compress(form_data)) + b"~>"
        form_filters = "/Filter [/ASCII85Decode /FlateDecode]"
    elif form_filter == "none":
        body, form_filters = form_data, ""
    else:
        body, form_filters = zlib.compress(form_data), form_filter
    content = zlib.compress(stream.encode("ascii"))
    xobjects = "/Fm0 12 0 R" + (" /Im0 13 0 R" if image is not None else "")
    objects = [
        b"<< /Type /Catalog /Pages 2 0 R /OCProperties << /OCGs [5 0 R 6 0 R 7 0 R 8 0 R] /D << /Order [] %s >> >> >>" % off.encode(),
        b"<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
        ("<< /Type /Page /Parent 2 0 R /MediaBox [%s] /Contents 4 0 R %s /Resources << /ExtGState << /GS0 9 0 R >> "
         "/ColorSpace << /CS0 10 0 R >> /Properties << /MC0 5 0 R /MC1 6 0 R /MC2 7 0 R /MC3 8 0 R >> "
         "/XObject << %s >> >> >>" % (media or "0 0 %s %s" % (WIDTH, HEIGHT), page_extra, xobjects)).encode(),
        _stream(b"<< /Filter /FlateDecode", content),
    ] + [b"<< /Type /OCG /Name (%s) >>" % n.encode("latin-1") for n in names] + [
        ("<< %s >>" % gs).encode(),
        colour_space.encode(),
        _stream(b"<< /FunctionType 4 /Domain [0 1] /Range [0 1 0 1 0 1 0 1]", b"{0 0 0}"),
        _stream(("<< /Type /XObject /Subtype /Form /BBox [0 0 %s %s] %s /Resources << >> %s" % (
            WIDTH, HEIGHT, form_filters, form_extra)).encode(), body),
    ]
    if image is not None:
        objects.append(_stream(image[0], image[1]))
    return _file(header, objects)


def _stream(head, data):
    return head + b" /Length %d >>\nstream\n" % len(data) + data + b"\nendstream"


def _file(header, objects):
    out = bytearray(header)
    offsets = []
    for number, body in enumerate(objects, 1):
        offsets.append(len(out))
        out += b"%d 0 obj\n" % number + body + b"\nendobj\n"
    xref = len(out)
    out += b"xref\n0 %d\n0000000000 65535 f \n" % (len(objects) + 1)
    for offset in offsets:
        out += b"%010d 00000 n \n" % offset
    out += b"trailer\n<< /Size %d /Root 1 0 R >>\nstartxref\n%d\n%%%%EOF\n" % (len(objects) + 1, xref)
    return bytes(out)


def simple_page(stream_text="", **options):
    """A page whose text form is `stream_text` and whose page stream draws only that form."""
    return page_pdf(stream_text, "/OC /MC3 BDC\n/Fm0 Do\nEMC\n", **options)
