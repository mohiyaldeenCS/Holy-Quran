"""The read.me header of KFGQPC's Hafs data, taken as its credit (D-203 (6)), on synthetic bytes."""

import json
import unittest
from pathlib import Path

import synthetic_source as synthetic
from hqpack.errors import PackError
from hqpack.kfgqpc_release import PUBLISHED_SHA256, readme_notice

SOURCES = Path(__file__).resolve().parents[2] / "release" / "sources.json"

HEADER = b"-- Synthetic data\r\n-- Version: 2.0\r\n-- Date: 2000-01-01 \r\n-- Update: 13.0"


class PinsAgreeWithTheReleaseRegistryTest(unittest.TestCase):
    """The build keeps its own copy of the pins, so that it never reads another tool's file;
    this test is what keeps the copy equal to tools/release/sources.json."""

    def test_the_three_file_pins_are_those_of_sources_json(self):
        sources = json.loads(SOURCES.read_text(encoding="utf-8"))["sources"]
        (zipped,) = [source for source in sources if source["id"] == "kfgqpc-hafs"]
        recorded = {member["out"].rsplit("/", 1)[-1]: member["sha256"] for member in zipped["members"]}
        self.assertEqual(PUBLISHED_SHA256, recorded)


class ReadmeNoticeTest(unittest.TestCase):
    def test_the_four_header_lines_as_their_bytes_hold_them(self):
        self.assertEqual(readme_notice(HEADER + b"\r\n-- Synthetic change\r\n").encode("ascii"), HEADER)
        self.assertEqual(
            readme_notice(synthetic.KFGQPC_README),
            "-- Synthetic KFGQPC-shaped data, not Quran text\r\n-- Version: 2.0\r\n-- Date: 2000-01-01 \r\n-- Update: 13.0",
        )

    def test_refusals_name_the_line(self):
        for data, line in (
            (b"\xef\xbb\xbf" + HEADER + b"\r\n", 1),
            (HEADER.replace(b"\r\n", b"\n") + b"\n", 1),
            (HEADER.replace(b"Version: 2.0", b"Version: 1.0") + b"\r\n", 2),
            (HEADER.replace(b"2000-01-01", b"1 January") + b"\r\n", 3),
            (HEADER, 4),
            (HEADER.replace(b"Synthetic", b"Synth\xc3\xa9tic") + b"\r\n", 1),
        ):
            with self.subTest(data=data):
                with self.assertRaises(PackError) as caught:
                    readme_notice(data)
                self.assertIn("read.me: line %d is not the header line" % line, str(caught.exception))
