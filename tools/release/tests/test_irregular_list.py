"""The irregular-file list of recitations.json and the gate that compares it with the pack build
(D-220), on synthetic text and synthetic folders. No audio is downloaded, no Quran text."""

import copy
import json
import sys
import tempfile
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))

import recitation_release as rr  # noqa: E402

LISTING = (
    "pack /x\n"
    "counts files 6236, audio bytes 1, quality 64 kbps\n"
    "irregular file 002076.mp3: 183 leading bytes skipped\n"
    "irregular file 003052.mp3: TAG block at byte 18686 skipped\n"
    "irregular file 030051.mp3: truncated last frame of 231 bytes skipped\n"
    "verified\n"
)
LISTED = [
    {"file": "002076.mp3", "shape": "lead_in", "bytes": 183},
    {"file": "003052.mp3", "shape": "inner_tag", "bytes": 18686},
    {"file": "030051.mp3", "shape": "truncated_tail", "bytes": 231},
]


class ParseListingTest(unittest.TestCase):
    def test_the_three_shapes_are_read_with_their_byte_counts(self):
        self.assertEqual(
            rr.parse_listing(LISTING),
            {"002076.mp3": ("lead_in", 183), "003052.mp3": ("inner_tag", 18686), "030051.mp3": ("truncated_tail", 231)},
        )

    def test_a_build_with_no_irregular_file_gives_an_empty_listing(self):
        self.assertEqual(rr.parse_listing("pack /x\nverified\n"), {})

    def test_a_line_or_a_part_that_is_not_known_stops_the_release(self):
        for text in (
            "irregular file 002076.mp3\n",
            "irregular file 002076.mp3: 183 leading bytes were skipped\n",
            "irregular file 002076.mp3: 183 leading bytes skipped, TAG block at byte 9 skipped\n",
            "irregular file 002076.mp3: 183 leading bytes skipped\nirregular file 002076.mp3: 183 leading bytes skipped\n",
        ):
            with self.subTest(text=text), self.assertRaises(rr.ReleaseError):
                rr.parse_listing(text)


class CompareTest(unittest.TestCase):
    def built(self, change=None):
        built = rr.parse_listing(LISTING)
        if change:
            change(built)
        return built

    def test_the_same_files_with_the_same_shapes_and_counts_pass(self):
        self.assertEqual(rr.compare_irregular("x", LISTED, self.built()), 3)
        self.assertEqual(rr.compare_irregular("x", [], {}), 0)

    def test_every_difference_stops_with_the_file_named(self):
        cases = {
            "extra": (lambda b: b.update({"040078.mp3": ("lead_in", 183)}), "040078.mp3 is irregular"),
            "missing": (lambda b: b.pop("003052.mp3"), "003052.mp3 is in the list"),
            "shape": (lambda b: b.update({"002076.mp3": ("inner_tag", 183)}), "002076.mp3 is inner_tag, 183"),
            "bytes": (lambda b: b.update({"030051.mp3": ("truncated_tail", 230)}), "030051.mp3 is truncated_tail, 230"),
        }
        for name, (change, words) in cases.items():
            with self.subTest(name), self.assertRaisesRegex(rr.ReleaseError, words):
                rr.compare_irregular("x", LISTED, self.built(change))

    def test_all_differences_are_reported_together(self):
        with self.assertRaises(rr.ReleaseError) as caught:
            rr.compare_irregular("x", LISTED, {"009012.mp3": ("lead_in", 485)})
        for name in ("009012.mp3", "002076.mp3", "003052.mp3", "030051.mp3"):
            self.assertIn(name, str(caught.exception))


class ListShapeTest(unittest.TestCase):
    def test_every_recitation_has_its_list_and_each_entry_has_the_documented_shape(self):
        for entry in rr.read_catalogue():
            self.assertIsInstance(entry["irregular_files"], list)
            for item in entry["irregular_files"]:
                self.assertIsInstance(item["file"], str)
                self.assertIn(item["shape"], ("lead_in", "inner_tag", "truncated_tail"))
                self.assertIsInstance(item["bytes"], int)
                self.assertNotIsInstance(item["bytes"], bool)
                self.assertGreater(item["bytes"], 0)

    def test_the_committed_lists_are_the_measured_ones(self):
        """D-220: measured by reading every file of each everyayah.com folder."""
        lists = {e["folder"]: [(i["file"], i["shape"], i["bytes"]) for i in e["irregular_files"]] for e in rr.read_catalogue()}
        self.assertEqual(lists["Minshawy_Murattal_128kbps"], [])
        self.assertEqual(lists["Minshawy_Mujawwad_192kbps"], [("030051.mp3", "truncated_tail", 231)])
        self.assertEqual(
            lists["Abdul_Basit_Mujawwad_128kbps"],
            [("003049.mp3", "inner_tag", 2249752), ("003052.mp3", "inner_tag", 18686),
             ("003153.mp3", "inner_tag", 22029), ("031005.mp3", "inner_tag", 17016)],
        )
        murattal = lists["Abdul_Basit_Murattal_64kbps"]
        self.assertEqual(len(murattal), 14)
        self.assertEqual({shape for _, shape, _ in murattal}, {"lead_in"})
        self.assertIn(("040078.mp3", "lead_in", 183), murattal)

    def edited(self, change):
        entries = copy.deepcopy(rr.read_catalogue())
        change(entries[1])
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        path = Path(folder.name) / "recitations.json"
        path.write_text(json.dumps({"format": 1, "recitations": entries}, ensure_ascii=False), encoding="utf-8")
        return path

    def test_a_malformed_list_is_refused(self):
        item = {"file": "001001.mp3", "shape": "lead_in", "bytes": 5}
        for change in (
            lambda e: e.pop("irregular_files"),
            lambda e: e.update(irregular_files={}),
            lambda e: e.update(irregular_files=[dict(item, shape="trailing")]),
            lambda e: e.update(irregular_files=[dict(item, bytes=0)]),
            lambda e: e.update(irregular_files=[dict(item, bytes=True)]),
            lambda e: e.update(irregular_files=[dict(item, file="1.mp3")]),
            lambda e: e.update(irregular_files=[dict(item, extra=1)]),
            lambda e: e.update(irregular_files=[item, item]),
            lambda e: e.update(irregular_files=[dict(item, file="001002.mp3"), item]),
        ):
            with self.subTest(change=change), self.assertRaises(rr.ReleaseError):
                rr.read_catalogue(self.edited(change))


if __name__ == "__main__":
    unittest.main()
