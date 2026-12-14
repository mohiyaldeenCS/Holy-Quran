"""S2b encoder tests on synthetic paths and synthetic PDFs; no source file is read.

    python3 -I -m unittest discover -s spike/pages_probe -p 'test_*.py'
"""

import json
import os
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import codec  # noqa: E402
import flatten  # noqa: E402
import s2b  # noqa: E402
from pdf import Document, Surprise  # noqa: E402
from test_probe import sample  # noqa: E402


def square(x, y, size=4000):
    return [
        (b"m", (x, y)),
        (b"c", (x + 10, y, x + size, y + 10, x + size, y)),
        (b"l", (x + size, y + size)),
        (b"y", (x + 5, y + size, x, y + size)),
        (b"h", ()),
    ]


def record():
    return (
        [(b"BDC", (b"/OC", b"/MC0", 3)), (b"q", ()), (b"k", ((0, 0), (0, 0), (0, 0), (1, 0)))]
        + [(b"BX", (b"/Fm0",) + ((1, 0), (0, 0), (0, 0), (1, 0), (-125, 1), (30, 0)) + ((0, 0),) * 4)]
        + square(1000, 2000)
        + square(-7000, 12345)
        + [(b"re", (-5, 6, 7000, -8000)), (b"v", (1, 2, 3, 4)), (b"f*", ()), (b"EX", ())]
        + [(b"cm", ((1, 0), (0, 0), (0, 0), (1, 0), (12345678, 7), (-3, 4)))]
        + [(b"gs", (b"/GS0",)), (b"cs", (b"/CS0",)), (b"scn", ((1, 0),)), (b"TL", ((0, 0),))]
        + [(b"DI", (b"/Im0", 80, 1, 1, 1, ((0, 0), (1, 0)), b"\x00\xff\x10"))]
        + [(b"Q", ()), (b"EMC", ()), (b"LY", (2, 17))]
    )


class RecordTest(unittest.TestCase):
    def test_interleaved_and_split_round_trip(self):
        for split in (False, True):
            self.assertEqual(codec.decode_record(codec.encode_record(record(), split), split), record())

    def test_shared_subpaths_round_trip_and_shrink(self):
        events = record() + square(500, -500) + square(90000, 90000)
        table = codec.shared_table([events])
        self.assertEqual(len(table), 1)
        self.assertEqual(codec.decode_table(codec.encode_table(table)), table)
        index = {k: i for i, k in enumerate(table)}
        blob = codec.encode_record(events, True, index)
        self.assertEqual(codec.decode_record(blob, True, table), events)
        self.assertLess(len(blob), len(codec.encode_record(events, True)))

    def test_a_moved_point_is_not_shared(self):
        moved = square(0, 0)
        moved[2] = (b"l", (4000, 4001))
        self.assertEqual(codec.shared_table([square(0, 0) + moved]), [])

    def test_compressors_round_trip(self):
        raw = codec.encode_record(record(), True)
        zdict = codec.build_zdict([raw, raw[::-1], raw])
        self.assertLessEqual(len(zdict), 32768)
        self.assertEqual(zdict, codec.build_zdict([raw, raw[::-1], raw]))
        self.assertEqual(codec.inflate(codec.deflate(raw, zdict), zdict), raw)
        self.assertEqual(codec.inflate(codec.deflate(raw)), raw)
        self.assertEqual(codec.unxz(codec.xz(raw)), raw)

    def test_operand_of_wrong_kind_stops(self):
        with self.assertRaises(Surprise):
            codec.encode_record([(b"scn", (b"/P0",))], True)


class FlattenTest(unittest.TestCase):
    def test_numbers_are_exact(self):
        self.assertEqual(flatten.fixed(b"-.5"), -500)
        self.assertEqual(flatten.fixed(b"12.345"), 12345)
        self.assertEqual(flatten.dec(b"0.0145"), (145, 4))
        self.assertEqual(flatten.dec(b"-3"), (-3, 0))
        with self.assertRaisesRegex(Surprise, "finer"):
            flatten.fixed(b"1.2345")

    def test_page_splits_into_layers_and_joins_back(self):
        doc = Document(sample())
        page = doc.resolve(doc.resolve(doc.resolve(doc.trailer["Root"])["Pages"])["Kids"][0])
        events = flatten.page_events(doc, page)
        scaffold, layers = flatten.split(events)
        self.assertEqual(flatten.join(scaffold, layers), events)
        self.assertEqual([op for op, _ in scaffold], [b"LY", b"LY", b"LY"])
        self.assertEqual([len(l) > 0 for l in layers], [True, False, True, True])
        self.assertEqual(sum(op == b"BX" for op, _ in layers[2]), 2)
        self.assertIn((b"re", (0, 0, 300000, 500000)), layers[0])
        for rec in [scaffold] + layers:
            self.assertEqual(codec.decode_record(codec.encode_record(rec, True), True), rec)

    def test_unclosed_layer_stops(self):
        with self.assertRaisesRegex(Surprise, "not closed"):
            flatten.split([(b"BDC", (b"/OC", b"/MC0", 0)), (b"q", ())])


class PartsTest(unittest.TestCase):
    def test_parts_cut_where_a_juz_begins(self):
        rows = [{"jozz": j, "page": p} for j in range(1, 31) for p in (20 * j - 19, 20 * j - 10)]
        rows.append({"jozz": 30, "page": 604})
        with tempfile.TemporaryDirectory() as d:
            path = os.path.join(d, "rows.json")
            with open(path, "w") as f:
                json.dump(rows, f)
            parts = s2b.juz_parts(path)
        self.assertEqual(len(parts), 30)
        self.assertEqual(parts[0], list(range(1, 21)))
        self.assertEqual(parts[-1], list(range(581, 605)))


if __name__ == "__main__":
    unittest.main()
