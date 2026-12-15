"""The strict page reader on synthetic PDFs: what it gives back, and every structure it refuses."""

import unittest
import zlib

from hqpack.errors import PackError
from hqpack.pages_edition import EDITION
from hqpack.pdf_pages import read_page
from tests import pdf_factory as f

TEXT = "0 0 0 1 k\n10 20 m 30.5 20 l 30.5 40.25 l h f\n"
MASK = b"<< /Type /XObject /Subtype /Image /Width 8 /Height 1 /ImageMask true /Decode [1 0] /Filter /FlateDecode"


def read(**options):
    return read_page(f.simple_page(options.pop("text", TEXT), **options), "page 1", EDITION)


class AcceptedTest(unittest.TestCase):
    def test_a_page_becomes_its_operator_list(self):
        events = read()
        self.assertEqual(events[0], (b"BDC", (b"/OC", b"/MC3", 3)))
        self.assertEqual(events[1], (b"BX", (b"/Fm0", (1, 0), (0, 0), (0, 0), (1, 0), (0, 0), (0, 0),
                                             (0, 0), (0, 0), (382677, 3), (547086, 3))))
        self.assertEqual(events[2:8], [
            (b"k", ((0, 0), (0, 0), (0, 0), (1, 0))),
            (b"m", (10000, 20000)), (b"l", (30500, 20000)), (b"l", (30500, 40250)), (b"h", ()), (b"f", ()),
        ])
        self.assertEqual(events[8:], [(b"EX", ()), (b"EMC", ())])

    def test_the_form_may_be_flate_or_unfiltered(self):
        self.assertEqual(read(form_filter="/Filter /FlateDecode"), read())
        self.assertEqual(read(form_filter="none"), read())

    def test_decimals_keep_the_token_as_written(self):
        events = read(text="1.50 0 0 -.5 0 0 cm 0 0 0 1 k 0 0 m 1 1 l h f")
        self.assertEqual(events[2], (b"cm", ((150, 2), (0, 0), (0, 0), (-5, 1), (0, 0), (0, 0))))

    def test_a_darken_blend_never_in_effect_when_painting_is_accepted(self):
        stream = "/OC /MC3 BDC\nq /GS0 gs Q\n/Fm0 Do\nEMC\n"
        for blend in ("Normal", "Darken"):
            data = f.page_pdf(TEXT, stream, gs="/Type /ExtGState /AIS false /BM /%s /SA true /OPM 1" % blend)
            self.assertEqual(read_page(data, "p", EDITION)[2], (b"gs", (b"/GS0",)))

    def test_white_fills_and_a_separation_at_tint_zero_are_accepted(self):
        read(text="0 0 0 0 k 0 0 m 1 1 l h f 1 g 0 0 m 1 1 l h f")
        stream = "/OC /MC3 BDC\n/CS0 cs 0 scn\n/Fm0 Do\nEMC\n"
        read_page(f.page_pdf("0 0 m 1 1 l h f", stream), "p", EDITION)

    def test_an_image_mask_becomes_di_with_its_decoded_bytes(self):
        stream = "/OC /MC3 BDC\n/Im0 Do\nEMC\n"
        events = read_page(f.page_pdf(TEXT, stream, image=(MASK, zlib.compress(b"\xa5"))), "p", EDITION)
        self.assertEqual(events[1], (b"DI", (b"/Im0", 8, 1, 1, 1, ((1, 0), (0, 0)), b"\xa5")))


class RefusedTest(unittest.TestCase):
    def assert_refused(self, data, pattern):
        with self.assertRaisesRegex(PackError, pattern):
            read_page(data, "page 9", EDITION)

    def refuses_text(self, text, pattern):
        self.assert_refused(f.simple_page(text), pattern)

    def test_structure(self):
        good = f.simple_page(TEXT)
        self.assert_refused(f.simple_page(TEXT, header=b"%PDF-1.4\n"), "PDF-1.5")
        self.assert_refused(f.simple_page(TEXT, header=b"%PDF-1.50\n"), "PDF-1.5")
        self.assert_refused(f.simple_page(TEXT, header=b"%PDF-1.5 \n"), "PDF-1.5")
        self.assertEqual(read_page(f.simple_page(TEXT, header=b"%PDF-1.5\r%\xe2\xe3\xcf\xd3\r\n"), "p", EDITION), read())
        self.assert_refused(good.replace(b"/Root 1 0 R >>", b"/Root 1 0 R /Prev 9 >>"), "Prev")
        self.assert_refused(good.replace(b"/Root 1 0 R >>", b"/Root 1 0 R /Encrypt 9 >>"), "Encrypt")
        cut = good.rindex(b"startxref")
        self.assert_refused(good[:cut] + b"startxref\n0\n%%EOF\n", "classic xref table")
        self.assert_refused(good + b"trailing", "startxref and %%EOF")
        self.assert_refused(good.replace(b"/Count 1", b"/Count 2"), "exactly one page")
        self.assert_refused(f.simple_page(TEXT, media="0 0 382.677 547.087"), "MediaBox")
        self.assert_refused(f.simple_page(TEXT, page_extra="/Rotate 90"), "rotated")

    def test_filters(self):
        self.assert_refused(f.simple_page(TEXT, form_filter="/Filter /LZWDecode"), "filter")
        self.assert_refused(f.simple_page(TEXT, form_filter="/Filter /FlateDecode /DecodeParms << /Predictor 12 >>"), "DecodeParms")
        self.assert_refused(f.simple_page(TEXT).replace(b"~>", b"x>"), "ASCII85")

    def test_operators_and_operands(self):
        for text, pattern in (
            ("0 0 m 1 1 l S", "does not allow"),
            ("BT ET", "does not allow"),
            ("0 0 m 1 1 l h B", "does not allow"),
            ("0 0 m 1 1 l h W* n", "does not allow"),
            ("(x) Tj", "string"),
            ("[1 2] 0 d", "array"),
            ("0 0 m 1 l", "operands"),
            ("0.0001 0 m 1 1 l h f", "finer than 0.001"),
            ("3000000 0 m 1 1 l h f", "32-bit"),
            ("1.0000000001 0 0 1 0 0 cm", "limits"),
            ("Q", "Q without q"),
            ("q", "unbalanced"),
            ("1 2", "ends with operands"),
            ("/x 0 0 1 k", "name where a number"),
            ("1 gs", "number where a name"),
        ):
            with self.subTest(text=text):
                self.refuses_text(text, pattern)

    def test_marked_content(self):
        for stream, pattern in (
            ("/Tag BMC EMC\n/OC /MC3 BDC\n/Fm0 Do\nEMC\n", "does not allow"),
            ("/Span /MC3 BDC\n/Fm0 Do\nEMC\n", "not an optional-content layer"),
            ("/OC /MC3 BDC\n/OC /MC0 BDC\nEMC\n/Fm0 Do\nEMC\n", "nested"),
            ("EMC\n", "outside a layer"),
            ("/OC /MC9 BDC\nEMC\n", "does not exist"),
        ):
            with self.subTest(stream=stream):
                self.assert_refused(f.page_pdf(TEXT, stream), pattern)
        self.assert_refused(f.simple_page(TEXT, layer_names=["Ornaments", "Header & Marks & Page No.", "Aya No.", "Text"]),
                            "layer names")
        self.assert_refused(f.page_pdf(TEXT, "/OC /MC0 BDC\nEMC\n/OC /MC3 BDC\n/Fm0 Do\nEMC\n", default_off=True), "turns a used layer off")

    def test_graphics_states(self):
        for gs, pattern in (
            ("/Type /ExtGState /ca 0.5", "/ca"),
            ("/Type /ExtGState /BM /Multiply", "/BM"),
            ("/Type /ExtGState /SMask /Luminosity", "/SMask"),
            ("/Type /ExtGState /AIS true", "/AIS"),
            ("/Type /ExtGState /LW 2", "/LW"),
        ):
            with self.subTest(gs=gs):
                self.assert_refused(f.page_pdf(TEXT, "q /GS0 gs Q\n/OC /MC3 BDC\n/Fm0 Do\nEMC\n", gs=gs), pattern)
        darken = f.page_pdf(TEXT, "/GS0 gs\n/OC /MC3 BDC\n/Fm0 Do\nEMC\n", gs="/BM /Darken")
        self.assert_refused(darken, "blend mode is Darken")

    def test_fills_and_colour_spaces(self):
        for text, pattern in (
            ("0 0 0 0.5 k 0 0 m 1 1 l h f", "neither ink nor white"),
            ("0.5 g 0 0 m 1 1 l h f", "neither ink nor white"),
            ("/DeviceRGB cs 0 0 m 1 1 l h f", "not a Separation"),
            ("1 scn", "not a Separation"),
        ):
            with self.subTest(text=text):
                self.refuses_text(text, pattern)
        stream = "/OC /MC3 BDC\n/CS0 cs\n/Fm0 Do\nEMC\n"
        self.assert_refused(f.page_pdf("0 0 m 1 1 l h f", stream), "after cs and before scn")
        stream = "/OC /MC3 BDC\n/CS0 cs 0.5 scn\n/Fm0 Do\nEMC\n"
        self.assert_refused(f.page_pdf("0 0 m 1 1 l h f", stream), "neither ink nor white")
        self.assert_refused(f.simple_page("/CS0 cs 1 scn", colour_space="[/Indexed /DeviceRGB 1 <000000ffffff>]"), "does not exist|Separation")

    def test_images(self):
        stream = "/OC /MC3 BDC\n/Im0 Do\nEMC\n"
        for head, pattern in (
            (MASK.replace(b"/ImageMask true", b"/ImageMask false"), "not an image mask"),
            (MASK + b" /SMask 9 0 R", "SMask"),
            (MASK + b" /ColorSpace /DeviceGray", "ColorSpace"),
            (MASK + b" /BitsPerComponent 8", "1 bit"),
            (MASK + b" /DecodeParms << /Predictor 15 >>", "predictor"),
            (MASK.replace(b"/FlateDecode", b"/DCTDecode"), "FlateDecode"),
        ):
            with self.subTest(head=head):
                self.assert_refused(f.page_pdf(TEXT, stream, image=(head, zlib.compress(b"\xa5"))), pattern)
        for decode in (b"[1]", b"[1 0 1]", b"[]"):
            with self.subTest(decode=decode):
                head = MASK.replace(b"[1 0]", decode)
                self.assert_refused(f.page_pdf(TEXT, stream, image=(head, zlib.compress(b"\xa5"))), "Decode")

    def test_an_image_mask_holds_exactly_its_rows(self):
        stream = "/OC /MC3 BDC\n/Im0 Do\nEMC\n"
        nine = MASK.replace(b"/Width 8 /Height 1", b"/Width 9 /Height 2")
        read_page(f.page_pdf(TEXT, stream, image=(nine, zlib.compress(b"\xa5\x80\x5a\x00"))), "p", EDITION)
        for head, data in ((MASK, b""), (MASK, b"\xa5\x00"), (nine, b"\xa5\x80\x5a"), (nine, b"\xa5\x80\x5a\x00\x00")):
            with self.subTest(head=head, data=data):
                self.assert_refused(f.page_pdf(TEXT, stream, image=(head, zlib.compress(data))), "ceil")


if __name__ == "__main__":
    unittest.main()
