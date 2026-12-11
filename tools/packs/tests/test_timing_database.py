"""The timing data file's writer: its refusal of an empty input (W1b, D-221 (3))."""

from __future__ import annotations

import tempfile
import unittest
from pathlib import Path

from hqpack.errors import PackError
from hqpack.timing_database import write_timing_database


class WriteRefusalTest(unittest.TestCase):
    def test_no_segment_is_refused_and_nothing_is_written(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "timing.sqlite"
            with self.assertRaisesRegex(PackError, "there is no segment"):
                write_timing_database(path, [])
            self.assertFalse(path.exists())
