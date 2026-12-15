"""The hqpath 1 encoder and the independent reader: integers, records, the shared table, layer runs,
xz containers, page blobs and the round trip of a synthetic page."""

import lzma
import unittest

from hqpack import hqpath, hqpath_decode
from hqpack.errors import PackError
from hqpack.pages_edition import EDITION
from hqpack.pdf_pages import read_page
from tests import pages_vectors, pdf_factory as f
from tests.pages_vectors import R1_EVENTS, R3, TABLE_T, _shape


def uvarint(n):
    out = bytearray()
    hqpath.uvarint(out, n)
    return bytes(out)


def svarint(n):
    out = bytearray()
    hqpath.svarint(out, n)
    return bytes(out)


class IntegerTest(unittest.TestCase):
    def test_uvarint_is_shortest_leb128_below_two_to_the_63(self):
        self.assertEqual(uvarint(0), b"\x00")
        self.assertEqual(uvarint(127), b"\x7f")
        self.assertEqual(uvarint(128), b"\x80\x01")
        self.assertEqual(len(uvarint(2**63 - 1)), 9)
        for bad in (-1, 2**63):
            with self.assertRaises(PackError):
                uvarint(bad)

    def test_svarint_is_zigzag(self):
        self.assertEqual([svarint(n) for n in (0, -1, 1, -2, 2)], [b"\x00", b"\x01", b"\x02", b"\x03", b"\x04"])

    def test_the_reader_takes_back_what_is_written(self):
        for n in (0, 1, 127, 128, 300, 2**31, 2**63 - 1):
            reader = hqpath_decode._Reader(uvarint(n), 0, len(uvarint(n)), "x")
            self.assertEqual(reader.u(), n)


class SplitTest(unittest.TestCase):
    EVENTS = [(b"q", ()), (b"BDC", (b"/OC", b"/MC3", 3)), (b"f", ()), (b"EMC", ()),
              (b"BDC", (b"/OC", b"/MC0", 0)), (b"EMC", ()), (b"Q", ())]

    def test_runs_go_to_their_records_and_join_back(self):
        records = hqpath.split(self.EVENTS)
        self.assertEqual(records[0], [(b"q", ()), (b"LY", (3, 3)), (b"LY", (0, 2)), (b"Q", ())])
        self.assertEqual(records[4], self.EVENTS[1:4])
        self.assertEqual(records[1], self.EVENTS[4:6])
        self.assertEqual(hqpath.join(records), self.EVENTS)
        self.assertEqual(hqpath_decode.joined(records), self.EVENTS)
        hqpath_decode.check_layers(records)

    def test_runs_must_be_whole_and_flat(self):
        for events in (
            self.EVENTS[:3],
            [(b"EMC", ())],
            [(b"BDC", (b"/OC", b"/MC3", 3)), (b"BDC", (b"/OC", b"/MC0", 0)), (b"EMC", ()), (b"EMC", ())],
            [(b"LY", (0, 1))],
        ):
            with self.subTest(events=events), self.assertRaises(PackError):
                hqpath.split(events)

    def test_the_reader_refuses_layer_records_that_do_not_join(self):
        records = hqpath.split(self.EVENTS)
        for change in (
            lambda r: r[0].insert(0, (b"EMC", ())),
            lambda r: r[0].__setitem__(1, (b"LY", (3, 2))),
            lambda r: r[4].append((b"f", ())),
            lambda r: r[1].__setitem__(0, (b"BDC", (b"/OC", b"/MC0", 2))),
        ):
            broken = [list(x) for x in records]
            change(broken)
            with self.assertRaises(PackError):
                hqpath_decode.check_layers(broken)


class TableTest(unittest.TestCase):
    def test_keys_by_count_then_first_occurrence(self):
        small = [(b"m", (0, 0)), (b"l", (1, 1)), (b"h", ())]
        other = [(b"m", (5, 5)), (b"l", (9, 5)), (b"l", (9, 9)), (b"l", (5, 9)), (b"l", (5, 5)), (b"h", ())]
        record = _shape(0, 0) + other + small * 3 + _shape(100, 100) + _shape(7, 7) + [(b"m", (0, 0))] + other[1:]
        table = hqpath.shared_table([record, list(other)])
        self.assertEqual(len(table), 2)
        self.assertEqual(table[0][0], (b"l", (2000, 0)))
        self.assertEqual(table[1][0], (b"l", (4, 0)))
        self.assertEqual(hqpath_decode.decode_table(hqpath.encode_table(table)), table)

    def test_an_empty_table(self):
        self.assertEqual(hqpath.encode_table([]), b"\x01\x00")
        self.assertEqual(hqpath_decode.decode_table(b"\x01\x00"), [])

    def test_the_spec_table(self):
        table = hqpath.shared_table([R1_EVENTS])
        self.assertEqual(hqpath.encode_table(table), TABLE_T)


class RecordTest(unittest.TestCase):
    def test_operators_outside_hqpath_1_are_not_encoded(self):
        for events in ([(b"S", ())], [(b"REF", ())], [(b"k", ((0, 0),))], [(b"m", (1,))]):
            with self.subTest(events=events), self.assertRaises(PackError):
                hqpath.encode_record(events, {})

    def test_the_reader_refuses_counts_and_values_outside_the_format(self):
        cases = {
            "an unused name": b"\x01\x03/GS\x01\x01\x00\x1e",
            "scn with two operands": b"\x00\x01\x01\x00\x2b\x02\x00\x02\x00\x02",
            "EX with an operand": b"\x00\x01\x01\x00\x30\x01",
            "a fifth layer": b"\x00\x01\x01\x00\x32\x04\x01",
            "an image of 8 bits": b"\x01\x03/Im\x01\x01\x00\x31\x00\x01\x01\x08\x01\x00\x00",
        }
        for why, raw in cases.items():
            with self.subTest(why=why), self.assertRaises(PackError):
                hqpath_decode.decode_record(raw, [])

    def test_containers_are_deterministic_and_strict(self):
        first, second = hqpath.xz_container(R3), hqpath.xz_container(R3)
        self.assertEqual(first, second)
        self.assertEqual(hqpath_decode.unxz(first), R3)
        for broken in (first[:-1], first[1:], b"x" + first):
            with self.assertRaises(PackError):
                hqpath_decode.unxz(broken)

    def test_a_page_blob_holds_five_records(self):
        with self.assertRaises(PackError):
            hqpath.page_blob([b""] * 4)
        blob = hqpath.page_blob([hqpath.xz_container(b"\x00\x00\x00\x00")] * 5)
        self.assertEqual(hqpath_decode.decode_page(blob, []), [[]] * 5)
        with self.assertRaises(PackError):
            hqpath_decode.split_blob(blob[:-1])


class RoundTripTest(unittest.TestCase):
    def test_a_synthetic_page_decodes_to_its_operators(self):
        text = f.text_form(range(1, 16), 15)
        events = read_page(f.page_pdf(text, f.page_stream([(7, 300), (15, 100)], 15)), "page 3", EDITION)
        records = hqpath.split(events)
        table = hqpath.shared_table(records)
        self.assertTrue(table)
        index = {key: i for i, key in enumerate(table)}
        raws = [hqpath.encode_record(r, index) for r in records]
        self.assertIn(hqpath.CODE[b"REF"], raws[4])
        blob = hqpath.page_blob([hqpath.xz_container(raw) for raw in raws])
        decoded = hqpath_decode.decode_page(blob, hqpath_decode.decode_table(hqpath.encode_table(table)))
        self.assertEqual(decoded, records)
        self.assertEqual(hqpath_decode.joined(decoded), events)
        self.assertEqual([hqpath.encode_record(r, index) for r in decoded], raws)


class LimitsTest(unittest.TestCase):
    """D-270: the refusals the Dart reader made and the verifier did not, and the operator limit."""

    LIMIT = hqpath_decode.MAX_OPERATORS
    N, BDC, EMC = (b"n", ()), (b"BDC", (b"/OC", b"/MC0", 0)), (b"EMC", ())

    def refuses(self, reason, read, *args):
        with self.assertRaises(PackError) as caught:
            read(*args)
        self.assertIn(reason, str(caught.exception))

    def test_a_record_holds_at_most_two_to_the_20_operators(self):
        def plain(count):
            return b"\x00" + uvarint(count) * 2 + b"\x00" + b"\x24" * count

        self.assertEqual(self.LIMIT, 1048576)
        self.assertEqual(len(hqpath_decode.decode_record(plain(self.LIMIT), [])), self.LIMIT)
        self.refuses("more than 2^20 operators after REF expansion", hqpath_decode.decode_record, plain(self.LIMIT + 1), [])

    def test_a_ref_is_refused_before_it_expands_past_the_limit(self):
        table = hqpath_decode.decode_table(TABLE_T)

        def with_ref(count):
            ops = b"\x24" * count + b"\x33"
            return b"\x00" + uvarint(len(ops)) * 2 + b"\x02" + ops + b"\x00\x00" + b"\x00"

        self.assertEqual(len(hqpath_decode.decode_record(with_ref(self.LIMIT - 4), table)), self.LIMIT)
        self.refuses("after REF expansion", hqpath_decode.decode_record, with_ref(self.LIMIT - 3), table)

    def test_a_joined_list_holds_at_most_two_to_the_20_operators(self):
        half = self.LIMIT // 2

        def records(in_scaffold):
            return [[(b"LY", (0, half + 2))] + [self.N] * in_scaffold, [self.BDC] + [self.N] * half + [self.EMC], [], [], []]

        self.assertEqual(len(hqpath_decode.joined(records(half - 2))), self.LIMIT)
        self.refuses("joined operator list holds more than 2^20", hqpath_decode.check_page, records(half - 1))

    def test_every_fill_has_a_kind(self):
        f, cs = (b"f", ()), (b"cs", (b"/CS0",))
        accepted = [
            [f],
            [cs, (b"scn", ((1, 0),)), f],
            [cs, (b"scn", ((0, 0),)), (b"DI", ())],
            [(b"k", ((0, 0), (0, 2), (0, 0), (10, 1))), f],
            [(b"g", ((100, 2),)), (b"f*", ())],
            [(b"q", ()), cs, (b"Q", ()), f],
        ]
        refused = [
            [cs, f],
            [cs, (b"scn", ((5, 1),)), (b"DI", ())],
            [(b"k", ((0, 0), (0, 0), (0, 0), (5, 1))), f],
            [(b"k", ((1, 0), (0, 0), (0, 0), (1, 0))), f],
            [(b"g", ((1, 1),)), (b"f*", ())],
            [(b"q", ()), (b"g", ((0, 0),)), (b"Q", ()), cs, f],
        ]
        for scaffold in accepted:
            with self.subTest(accepted=scaffold):
                hqpath_decode.check_page([scaffold, [], [], [], []])
        for scaffold in refused:
            with self.subTest(refused=scaffold):
                self.refuses("no fill kind", hqpath_decode.check_page, [scaffold, [], [], [], []])

    def test_a_table_coordinate_lies_within_33_bits(self):
        def table(x):
            return hqpath.encode_table([((b"l", (x, 0)),) * 4])

        for x in (2**32 - 1, -(2**32 - 1)):
            self.assertEqual(hqpath_decode.decode_table(table(x))[0][0], (b"l", (x, 0)))
        for x in (2**32, -(2**32)):
            with self.subTest(x=x):
                self.refuses("relative coordinate outside 33 bits", hqpath_decode.decode_table, table(x))

    def test_an_image_dimension_lies_within_32_bits(self):
        for width, height in ((2**31, 1), (8, 2**31)):
            raw = hqpath.encode_record([(b"DI", (b"/Im0", width, height, 1, 1, (), b""))], {})
            with self.subTest(width=width, height=height):
                self.refuses("width or height is outside the signed 32-bit range", hqpath_decode.decode_record, raw, [])

    def test_a_container_is_one_lzma2_filter_of_at_most_64_mib(self):
        xz = hqpath.xz_container(R3)
        self.assertEqual(xz[12:17], b"\x02\x00\x21\x01\x1c")
        self.assertEqual(hqpath_decode.unxz(xz), R3)
        self.assertEqual(lzma.decompress(pages_vectors._dictionary_byte(xz, 29)), R3)
        self.refuses("dictionary is over 64 MiB", hqpath_decode.unxz, pages_vectors._dictionary_byte(xz, 29))
        for chain in ([{"id": lzma.FILTER_X86}], [{"id": lzma.FILTER_DELTA, "dist": 1}], [{"id": lzma.FILTER_ARM}]):
            container = pages_vectors._xz_with(R3, chain + hqpath.XZ_FILTERS)
            with self.subTest(chain=chain):
                self.assertEqual(lzma.decompress(container), R3)
                self.refuses("not exactly one LZMA2 filter", hqpath_decode.unxz, container)

    def test_a_container_holds_at_most_64_mib(self):
        exact = pages_vectors._xz_with(bytes(64 << 20), [{"id": lzma.FILTER_LZMA2, "preset": 0}])
        self.assertEqual(len(hqpath_decode.unxz(exact)), 64 << 20)
        over = pages_vectors._xz_with(bytes((64 << 20) + 1), [{"id": lzma.FILTER_LZMA2, "preset": 0}])
        self.refuses("more than 64 MiB of data", hqpath_decode.unxz, over)


if __name__ == "__main__":
    unittest.main()


class GeometryTest(unittest.TestCase):
    def test_a_segment_after_re_starts_at_its_corner(self):
        from hqpack.pages_geometry import measure
        ink = measure(hqpath_decode.decode_record(R3, [])).ink
        self.assertEqual(ink, (-2.0, 2.0, 1.5, 6.0))
