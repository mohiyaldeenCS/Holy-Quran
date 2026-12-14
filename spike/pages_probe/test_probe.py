"""Tests on synthetic PDFs built here; no source file is read.

    python3 -I -m unittest discover -s spike/pages_probe -p 'test_*.py'
"""

import base64
import os
import sys
import unittest
import zlib

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import content  # noqa: E402
import encode  # noqa: E402
import lines  # noqa: E402
import page  # noqa: E402
from pdf import Document, Surprise, ascii85, decode  # noqa: E402


def build(objects):
    """A one-revision PDF with a classic xref table from {num: body bytes}."""
    out = bytearray(b"%PDF-1.5\r%\xe2\xe3\xcf\xd3\r\n")
    offsets = {}
    for num in sorted(objects):
        offsets[num] = len(out)
        out += b"%d 0 obj\r" % num + objects[num] + b"\rendobj\r"
    start = len(out)
    size = max(objects) + 1
    out += b"xref\r\n0 %d\r\n0000000000 65535 f\r\n" % size
    for num in range(1, size):
        out += b"%010d 00000 n\r\n" % offsets[num] if num in offsets else b"0000000000 65535 f\r\n"
    out += b"trailer\r<</Size %d/Root 1 0 R>>\rstartxref\r%d\r%%%%EOF\r" % (size, start)
    return bytes(out)


def stream(dic, data, flate=False):
    if flate:
        data = zlib.compress(data)
        dic += b"/Filter/FlateDecode"
    return b"<<" + dic + b"/Length %d>>stream\r\n" % len(data) + data + b"\r\nendstream"


def lines_form(count, pitch=20.0, top=400.0):
    body = b"".join(b"10 %.3f m 200 %.3f l 200 %.3f l 10 %.3f l h " % (top - k * pitch, top - k * pitch, top - k * pitch + 10, top - k * pitch + 10) for k in range(count))
    return body + b"f*"


def sample(layer_text=b"Quran Text", mark_count=2):
    page_content = (
        b"/OC /MC0 BDC q 0 0 300 500 re W n /CS0 cs 1 scn 5 5 m 13 5 l 13 22 l h f* Q EMC "
        b"/OC /MC1 BDC q 0 0 0 1 k " + b" ".join(b"/Fm%d Do" % (i + 1) for i in range(mark_count)) + b" Q EMC "
        b"/OC /MC2 BDC q /Fm0 Do Q EMC"
    )
    forms = {
        20: stream(b"/Subtype/Form/BBox[0 0 300 500]/Matrix[1 0 0 1 0 0]", lines_form(3), flate=True),
    }
    xobjects = b"/Fm0 20 0 R"
    for i in range(mark_count):
        forms[21 + i] = stream(b"/Subtype/Form/BBox[%d 405 %d 410]" % (20 + 10 * i, 24 + 10 * i), b"%d 405 m %d 405 l %d 410 l h f*" % (20 + 10 * i, 24 + 10 * i, 22 + 10 * i))
        xobjects += b"/Fm%d %d 0 R" % (i + 1, 21 + i)
    objects = {
        1: b"<</Type/Catalog/Pages 2 0 R/OCProperties<</OCGs[5 0 R 6 0 R 7 0 R]>>>>",
        2: b"<</Type/Pages/Count 1/Kids[3 0 R]>>",
        3: b"<</Type/Page/Parent 2 0 R/MediaBox[0 0 382.677 547.086]/Contents 4 0 R/Resources<</ColorSpace<</CS0 8 0 R>>"
        b"/Properties<</MC0 5 0 R/MC1 6 0 R/MC2 7 0 R>>/XObject<<" + xobjects + b">>>>>>",
        4: stream(b"", page_content, flate=True),
        5: b"<</Type/OCG/Name(Ornaments)>>",
        6: b"<</Type/OCG/Name(Aya No.)>>",
        7: b"<</Type/OCG/Name(" + layer_text + b")>>",
        8: b"[/Separation/Light#20Green/DeviceCMYK<</FunctionType 2/Domain[0 1]/C0[0 0 0 0]/C1[0.25 0 0.25 0]/N 1>>]",
    }
    objects.update(forms)
    return build(objects)


class ReaderTest(unittest.TestCase):
    def test_reads_objects_and_filters(self):
        doc = Document(sample())
        self.assertEqual(doc.version, "1.5")
        self.assertIn(b"BDC", decode(doc.get(4)))

    def test_refuses_a_second_revision(self):
        with self.assertRaisesRegex(Surprise, "revision"):
            Document(sample() + b"startxref\r0\r%%EOF\r")

    def test_ascii85_matches_the_standard_library(self):
        for data in (b"", b"a", b"abcd", b"\0\0\0\0xyz", bytes(range(256))):
            self.assertEqual(ascii85(base64.a85encode(data, foldspaces=False) + b"~>"), data)


class MeasureTest(unittest.TestCase):
    def test_layers_colours_and_counts(self):
        info, geo = page.measure(sample())
        self.assertEqual(info["layer_order"], ["ornaments", "marks", "text"])
        self.assertEqual(info["forms_by_layer"], {"marks": 2, "text": 1})
        self.assertEqual(info["paths_by_layer"], {"ornaments": 1, "marks": 2, "text": 1})
        self.assertEqual(info["subpaths_by_layer"]["text"], 3)
        self.assertEqual(info["segments_by_layer"]["text"], 9)
        self.assertIn("ornaments|Separation/Light#20Green/DeviceCMYK|1", info["fills_by_layer"])
        self.assertEqual(info["path_decimals"], {0: 34, 3: 12})
        self.assertEqual(len(lines.bands(geo["text_subpaths"])), 3)

    def test_unknown_layer_stops(self):
        with self.assertRaisesRegex(Surprise, "layer named"):
            page.measure(sample(layer_text=b"Something Else"))

    def test_text_operator_stops(self):
        with self.assertRaisesRegex(Surprise, "BT"):
            content.Interpreter(Document(sample()), content.PageStats(), {}).run(b"BT ET", {}, content.IDENTITY, [], "t", "t")


class EncodeTest(unittest.TestCase):
    def test_round_trip_is_exact(self):
        toks = content.tokens(b"q 1 0 0 1 12.5 -3 cm 1.25 2 m 3.125 4 5 6 7.5 8 c h f* Q 0 0 0 1 k /Fm0 Do")
        d, ops = encode.canonical(toks)
        self.assertEqual(d, 3)
        self.assertEqual(encode.decode(encode.encode(d, ops)), (d, ops))
        self.assertEqual(ops[2], (b"m", [1250, 2000]))

    def test_scaled_keeps_sign_and_digits(self):
        self.assertEqual(encode.scaled(b"-.5", 3), -500)
        self.assertEqual(encode.scaled(b"12.345", 3), 12345)


class LinesTest(unittest.TestCase):
    def test_bands_top_down_and_slots(self):
        boxes = [(0, 100 - 20 * k, 200, 110 - 20 * k) for k in range(4)]
        found = lines.bands(boxes)
        self.assertEqual([round(lines.centre(b)) for b in found], [105, 85, 65, 45])
        slots = [105, 85, 65, 45]
        order = lines.reading_order([(10, 84, 14, 88), (150, 84, 154, 88), (50, 104, 54, 108)], slots)
        self.assertEqual([(line, b[0]) for line, _, b in order], [(1, 50), (2, 150), (2, 10)])


if __name__ == "__main__":
    unittest.main()
