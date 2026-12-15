"""pages-pack.sh end to end on synthetic inputs (PAGES_DRY_RUN, PAGES_DRY_BASE): the base text pack is a
signed Release served from 127.0.0.1 with a throwaway Ed25519 key, the page zip four synthetic page
files; no network beyond this machine, no unit tests, every other step runs. No Quran text, no real page."""

import json
import os
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))
sys.path.insert(0, str(HERE))

import local_server  # noqa: E402

ROOT = HERE.parents[2]
SCRIPT = ROOT / "tools" / "release" / "pages-pack.sh"
SUPPORT = HERE / "pages_dry_support.py"
PREFIX = "pages-kfgqpc-1441-1-"
SIX = sorted([PREFIX + "manifest.json", PREFIX + "pages-01.sqlite", PREFIX + "pages-02.sqlite",
              PREFIX + "pages-report.json", "SHA256SUMS", "to-sign.txt"])


class PagesScriptTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.built = tempfile.TemporaryDirectory()
        cls.dry_source = Path(cls.built.name) / "dry"
        subprocess.run([sys.executable, "-I", str(SUPPORT), "dry", str(cls.dry_source)], check=True, capture_output=True)

    @classmethod
    def tearDownClass(cls):
        cls.built.cleanup()

    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        self.dry = self.root / "dry"
        shutil.copytree(self.dry_source, self.dry)
        self.tmp = self.root / "tmp"
        self.tmp.mkdir()
        self.out = self.root / "out"
        self.server = local_server.Server(self.dry / "releases")
        self.server.__enter__()
        self.addCleanup(self.server.__exit__)

    def run_script(self, *args, extra=None):
        env = {
            "PATH": os.environ["PATH"], "HOME": str(self.root), "TMPDIR": str(self.tmp),
            "PAGES_DRY_RUN": str(self.dry), "PAGES_DRY_BASE": self.server.url + "/download", "PAGES_DATE": "2026-01-03",
        }
        env.update(extra or {})
        return subprocess.run(["bash", str(SCRIPT), *args], env=env, cwd=ROOT, capture_output=True, text=True)

    def test_the_dry_run_writes_exactly_the_release_files(self):
        done = self.run_script(str(self.out))
        self.assertEqual(done.returncode, 0, done.stdout + done.stderr)
        self.assertEqual(sorted(os.listdir(self.out)), SIX)
        self.assertEqual((self.out / "to-sign.txt").read_text(encoding="ascii"),
                         PREFIX + "manifest.json\n" + PREFIX + "pages-report.json\n")
        manifest = json.loads((self.out / (PREFIX + "manifest.json")).read_text(encoding="utf-8"))
        self.assertEqual((manifest["kind"], manifest["format_version"], manifest["counts"]["marks"]), ("pages", 5, 8))
        self.assertEqual(os.listdir(self.tmp), [])

    def test_a_changed_page_file_stops_with_nothing_in_out(self):
        zip_path = self.dry / "src" / "kfgqpc-pages-1441" / "1441-mushaf-hafs-ai.zip"
        zip_path.write_bytes(zip_path.read_bytes() + b"\0")
        done = self.run_script(str(self.out))
        self.assertNotEqual(done.returncode, 0)
        self.assertIn("the pages build stopped", done.stderr)
        self.assertEqual(os.listdir(self.out), [])

    def test_out_inside_the_repository_or_not_empty_is_refused(self):
        done = self.run_script(str(ROOT / "build" / "pages-out"))
        self.assertIn("OUT must be outside the repository", done.stderr)
        self.out.mkdir()
        (self.out / "x").write_text("x")
        done = self.run_script(str(self.out))
        self.assertIn("OUT is not empty", done.stderr)
        self.assertEqual(self.run_script().returncode, 1)
        self.assertIn("PAGES_DRY_RUN and PAGES_DRY_BASE go together",
                      self.run_script(str(self.root / "o2"), extra={"PAGES_DRY_BASE": ""}).stderr)


if __name__ == "__main__":
    unittest.main()
