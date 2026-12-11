"""text-pack.sh end to end on synthetic sources (TEXT_PACK_DRY_RUN): no network,
no Quran text."""

import hashlib
import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]
SCRIPT = ROOT / "tools" / "release" / "text-pack.sh"
FIVE = [
    "SHA256SUMS",
    "hafs-kfgqpc-1-comparison.json",
    "hafs-kfgqpc-1-manifest.json",
    "hafs-kfgqpc-1-text.sqlite",
    "to-sign.txt",
]


class ScriptTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls._tmp = tempfile.TemporaryDirectory()
        cls.dry = Path(cls._tmp.name) / "dry"
        subprocess.run([sys.executable, str(HERE / "dry_run_support.py"), "sources", str(cls.dry)], check=True)

    @classmethod
    def tearDownClass(cls):
        cls._tmp.cleanup()

    def setUp(self):
        self._work = tempfile.TemporaryDirectory()
        self.addCleanup(self._work.cleanup)
        self.root = Path(self._work.name)
        self.out = self.root / "out"
        self.tmp = self.root / "tmp"
        self.tmp.mkdir()

    def run_script(self, *args, dry=None, extra=None):
        env = {"PATH": os.environ["PATH"], "HOME": str(self.root), "TMPDIR": str(self.tmp)}
        env["TEXT_PACK_DRY_RUN"] = str(self.dry if dry is None else dry)
        env.update(extra or {})
        return subprocess.run(
            ["bash", str(SCRIPT), *args], cwd=ROOT, env=env, capture_output=True, text=True, timeout=300
        )

    def test_the_dry_run_leaves_exactly_the_five_files(self):
        done = self.run_script(str(self.out))
        self.assertEqual(done.returncode, 0, done.stderr)
        self.assertEqual(sorted(p.name for p in self.out.iterdir()), FIVE)

    def test_no_font_and_the_work_folder_is_removed(self):
        self.assertEqual(self.run_script(str(self.out)).returncode, 0)
        self.assertEqual(list(self.out.glob("*.ttf")), [])
        self.assertEqual(list(self.tmp.iterdir()), [])

    def test_the_manifest_is_the_packs_and_binds_the_report(self):
        self.assertEqual(self.run_script(str(self.out)).returncode, 0)
        manifest = json.loads((self.out / "hafs-kfgqpc-1-manifest.json").read_bytes())
        self.assertEqual((manifest["id"], manifest["version"]), ("hafs-kfgqpc", 1))
        self.assertEqual(manifest["format_version"], 3)
        report = hashlib.sha256((self.out / "hafs-kfgqpc-1-comparison.json").read_bytes()).hexdigest()
        witness = [s for s in manifest["sources"] if s["role"] == "witness"][0]
        self.assertEqual(witness["options"]["comparison_sha256"], report)

    def test_the_same_sources_give_the_same_files(self):
        other = self.root / "other"
        self.assertEqual(self.run_script(str(self.out)).returncode, 0)
        self.assertEqual(self.run_script(str(other)).returncode, 0)
        for name in FIVE:
            self.assertEqual((self.out / name).read_bytes(), (other / name).read_bytes(), name)

    def test_out_that_is_not_empty(self):
        self.out.mkdir()
        (self.out / "x").write_bytes(b"")
        done = self.run_script(str(self.out))
        self.assertNotEqual(done.returncode, 0)
        self.assertIn("OUT is not empty", done.stderr)
        self.assertEqual([p.name for p in self.out.iterdir()], ["x"])

    def test_no_argument(self):
        done = self.run_script()
        self.assertNotEqual(done.returncode, 0)
        self.assertIn("usage", done.stderr)

    def test_out_inside_the_repository(self):
        inside = ROOT / "tools" / "release" / "never-made-out"
        done = self.run_script(str(inside))
        self.assertNotEqual(done.returncode, 0)
        self.assertIn("outside the repository", done.stderr)
        self.assertFalse(inside.exists() and any(inside.iterdir()))
        if inside.exists():
            inside.rmdir()

    def test_out_inside_the_repository_with_a_missing_parent_creates_nothing(self):
        top = ROOT / "never-made-parent"
        done = self.run_script(str(top / "child"))
        self.assertNotEqual(done.returncode, 0)
        self.assertIn("outside the repository", done.stderr)
        self.assertFalse(top.exists())

    def test_a_relative_out_is_resolved_from_the_callers_folder(self):
        env = {"PATH": os.environ["PATH"], "HOME": str(self.root), "TMPDIR": str(self.tmp)}
        env["TEXT_PACK_DRY_RUN"] = str(self.dry)
        done = subprocess.run(
            ["bash", str(SCRIPT), "rel-out"], cwd=self.root, env=env, capture_output=True, text=True, timeout=300
        )
        self.assertEqual(done.returncode, 0, done.stderr)
        self.assertEqual(sorted(p.name for p in (self.root / "rel-out").iterdir()), FIVE)

    def test_a_source_that_does_not_match_its_pin_stops_the_build_and_empties_out(self):
        broken = self.root / "broken"
        subprocess.run([sys.executable, str(HERE / "dry_run_support.py"), "sources", str(broken)], check=True)
        target = broken / "src" / "tanzil-metadata" / "quran-data.xml"
        target.write_bytes(target.read_bytes() + b" ")
        done = self.run_script(str(self.out), dry=broken)
        self.assertNotEqual(done.returncode, 0)
        self.assertIn("text-pack: the pack build stopped", done.stderr)
        self.assertEqual(list(self.out.iterdir()), [])
        self.assertEqual(list(self.tmp.iterdir()), [])


if __name__ == "__main__":
    unittest.main()
