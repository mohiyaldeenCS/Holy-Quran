"""pages_release.py: the description and the files a pages release may hold."""

import json
import os
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import pages_release as pr  # noqa: E402
import recitation_release as rr  # noqa: E402


class PagesReleaseTest(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        self.built = self.root / "built"
        pack = self.built / pr.PACK_ID / "1"
        pack.mkdir(parents=True)
        for name in ["manifest.json"] + pr.part_names(3):
            (pack / name).write_bytes(name.encode("ascii"))
        (self.built / pr.PACK_ID / "1.pages-report.json").write_bytes(b"{}\n")
        self.out = self.root / "out"
        self.out.mkdir()

    def test_describe(self):
        pr.describe(str(self.root), "2026-12-15")
        config = json.loads((self.root / "pages.json").read_text(encoding="ascii"))
        self.assertEqual((config["version"], config["fetched_on"], config["rights_complete"]), (1, "2026-12-15", True))
        with self.assertRaises(rr.ReleaseError):
            pr.describe(str(self.root / "x"), "15-12-2026")

    def test_the_release_names(self):
        names = pr.release_names()
        self.assertEqual(len(names), 32)
        self.assertEqual((names[0], names[1], names[30], names[31]), (
            "pages-kfgqpc-1441-1-manifest.json", "pages-kfgqpc-1441-1-pages-01.sqlite",
            "pages-kfgqpc-1441-1-pages-30.sqlite", "pages-kfgqpc-1441-1-pages-report.json"))

    def test_collect_writes_exactly_the_allowed_files(self):
        pr.collect(str(self.built), str(self.out), 3)
        pr.check_out(str(self.out), 3)
        self.assertEqual(len(os.listdir(self.out)), 7)

    def test_check_out_refuses_anything_else(self):
        pr.collect(str(self.built), str(self.out), 3)
        for change in (
            lambda: (self.out / "1441-mushaf-hafs-ai.zip").write_bytes(b"x"),
            lambda: (self.out / "001___Hafs39__DM.ai").write_bytes(b"x"),
            lambda: (self.out / "pages-kfgqpc-1441-1-pages-02.sqlite").write_bytes(b"changed"),
            lambda: (self.out / "to-sign.txt").write_text("other\n"),
            lambda: (self.out / "SHA256SUMS").unlink(),
        ):
            out = self.root / "check"
            if out.exists():
                for p in out.iterdir():
                    p.unlink()
                out.rmdir()
            pr.collect(str(self.built), str(out.mkdir() or out), 3)
            self.out = out
            change()
            with self.assertRaises(rr.ReleaseError):
                pr.check_out(str(out), 3)

    def test_collect_refuses_a_pack_with_another_file(self):
        (self.built / pr.PACK_ID / "1" / "page.pdf").write_bytes(b"x")
        with self.assertRaises(rr.ReleaseError):
            pr.collect(str(self.built), str(self.out), 3)


if __name__ == "__main__":
    unittest.main()
