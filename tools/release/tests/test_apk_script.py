"""apk.sh end to end on a synthetic signed pack (APK_DRY_RUN): no network, no
integrity suite, no Flutter build; every other step runs. No Quran text."""

import hashlib
import json
import os
import re
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))

import apk_support as support  # noqa: E402

ROOT = HERE.parents[2]
SCRIPT = ROOT / "tools" / "release" / "apk.sh"
TWO = ["holyquran-0.1.0.apk", "holyquran-0.1.0.apk.sha256", "holyquran-0.1.0.size.json"]


class ScriptTest(unittest.TestCase):
    def setUp(self):
        self._work = tempfile.TemporaryDirectory()
        self.addCleanup(self._work.cleanup)
        self.root = Path(self._work.name)
        self.keys = self.root / "keys"
        self.keys.mkdir()
        self.dry = support.make_dry_run(self.root / "dry", self.keys)
        self.out = self.root / "out"
        self.tmp = self.root / "tmp"
        self.tmp.mkdir()
        self.pubspec = self.dry / "app" / "pubspec.yaml"

    def run_script(self, *args, dry=None, cwd=ROOT):
        env = {"PATH": os.environ["PATH"], "HOME": str(self.root), "TMPDIR": str(self.tmp)}
        env["APK_DRY_RUN"] = str(self.dry if dry is None else dry)
        return subprocess.run(
            ["bash", str(SCRIPT), *args], cwd=cwd, env=env, capture_output=True, text=True, timeout=300
        )

    def assert_checkout_untouched(self):
        self.assertEqual(self.pubspec.read_text(), support.PUBSPEC)
        self.assertFalse((self.dry / "app" / "assets" / "packs").exists())
        self.assertEqual(list(self.tmp.iterdir()), [])

    def test_the_dry_run_leaves_exactly_the_apk_its_checksum_and_its_size_file(self):
        done = self.run_script(str(self.out))
        self.assertEqual(done.returncode, 0, done.stderr)
        self.assertEqual(sorted(p.name for p in self.out.iterdir()), TWO)
        apk = (self.out / TWO[0]).read_bytes()
        self.assertEqual(apk, (self.dry / "app.apk").read_bytes())
        self.assertEqual((self.out / TWO[1]).read_text(), "%s  %s\n" % (hashlib.sha256(apk).hexdigest(), TWO[0]))

    def test_the_steps_ran_and_the_checkout_is_put_back(self):
        done = self.run_script(str(self.out))
        self.assertEqual(done.returncode, 0, done.stderr)
        for step in ("2/11 reading the pin", "5/11 assembling", "6/11 placing", "9/11 checking", "10/11 NF-06"):
            self.assertIn(step, done.stdout)
        self.assert_checkout_untouched()

    def test_the_same_inputs_give_the_same_files(self):
        other = self.root / "other"
        self.assertEqual(self.run_script(str(self.out)).returncode, 0)
        self.assertEqual(self.run_script(str(other)).returncode, 0)
        for name in TWO:
            self.assertEqual((self.out / name).read_bytes(), (other / name).read_bytes())

    def test_the_font_and_the_pack_never_reach_out(self):
        self.assertEqual(self.run_script(str(self.out)).returncode, 0)
        names = [p.name for p in self.out.iterdir()]
        self.assertEqual([n for n in names if n.endswith((".ttf", ".zip", ".sqlite")) or "manifest" in n], [])

    def test_the_outputs_are_named_after_the_pin_version(self):
        pin = self.dry / "base_pack.json"
        document = json.loads(pin.read_text())
        document["apk_version"] = "1.2.3"
        support.write_pin(pin, document)
        done = self.run_script(str(self.out))
        self.assertEqual(done.returncode, 0, done.stderr)
        self.assertEqual(sorted(p.name for p in self.out.iterdir()), ["holyquran-1.2.3.apk", "holyquran-1.2.3.apk.sha256", "holyquran-1.2.3.size.json"])

    def test_a_bad_apk_version_or_build_number_stops_before_anything_is_built(self):
        for key, value in (("apk_version", "1.0"), ("apk_build_number", 0)):
            with self.subTest(key=key):
                pin = self.dry / "base_pack.json"
                document = json.loads(pin.read_text())
                document.update(apk_version="0.1.0", apk_build_number=1)
                document[key] = value
                support.write_pin(pin, document)
                done = self.run_script(str(self.out))
                self.assertNotEqual(done.returncode, 0)
                self.assertIn(key, done.stderr)
                self.assertEqual(list(self.out.iterdir()), [])
                self.assert_checkout_untouched()

    def test_the_size_file_holds_the_figures_and_their_targets(self):
        self.assertEqual(self.run_script(str(self.out)).returncode, 0)
        report = json.loads((self.out / TWO[2]).read_text())
        apk = (self.dry / "app.apk").stat().st_size
        self.assertEqual(report["apk"], {"bytes": apk, "target_bytes": 100000, "over_target": False})
        self.assertEqual(report["base_download"]["bytes"], apk + 1100 + 2060)
        self.assertIn("estimate", report["per_abi_estimate"]["note"])

    def test_the_sizes_are_printed(self):
        done = self.run_script(str(self.out))
        self.assertIn("the base download", done.stdout)

    def test_an_apk_over_its_target_warns_and_the_release_still_publishes(self):
        (self.dry / "size_targets.json").write_text('{"apk_bytes": 1, "base_download_bytes": 100000}')
        done = self.run_script(str(self.out))
        self.assertEqual(done.returncode, 0)
        self.assertIn("WARNING", done.stdout)
        self.assertIn("NF-06", done.stdout)
        report = json.loads((self.out / TWO[2]).read_text())
        self.assertTrue(report["apk"]["over_target"])
        self.assertEqual(sorted(p.name for p in self.out.iterdir()), sorted(TWO))
        self.assert_checkout_untouched()

    def test_a_catalogue_the_size_check_cannot_read_still_publishes_without_the_base_download(self):
        (self.dry / "catalogue.json").write_text("{}")
        done = self.run_script(str(self.out))
        self.assertEqual(done.returncode, 0)
        self.assertIn("WARNING", done.stdout)
        report = json.loads((self.out / TWO[2]).read_text())
        self.assertIsNone(report["base_download"])
        self.assertTrue(report["base_download_error"])
        self.assertEqual(sorted(p.name for p in self.out.iterdir()), sorted(TWO))

    def test_the_committed_pin_holds_the_apk_version_and_build_number(self):
        document = json.loads((ROOT / "tools/release/base_pack.json").read_text())
        version, build = document["apk_version"], document["apk_build_number"]
        self.assertRegex(version, r"\A\d+\.\d+\.\d+\Z")
        self.assertIsInstance(build, int)
        self.assertNotIsInstance(build, bool)
        self.assertGreaterEqual(build, 1)

    def test_the_readme_states_the_committed_pin(self):
        document = json.loads((ROOT / "tools/release/base_pack.json").read_text())
        readme = " ".join((ROOT / "tools/release/README.md").read_text().split())
        stated = re.search(r"today `(\d+\.\d+\.\d+)` and `(\d+)`, as read from `base_pack.json`", readme)
        self.assertIsNotNone(stated, "README no longer states the pin in the expected sentence")
        self.assertEqual(
            (stated.group(1), int(stated.group(2))),
            (document["apk_version"], document["apk_build_number"]),
        )
        self.assertIn(f"today `apk-{document['apk_version']}`", readme)

    def test_the_pin_placeholder_stops_with_a_k1_message(self):
        pin = self.dry / "base_pack.json"
        document = json.loads(pin.read_text())
        document["manifest_sha256"] = "<to be pinned by K1>"
        support.write_pin(pin, document)
        done = self.run_script(str(self.out))
        self.assertNotEqual(done.returncode, 0)
        self.assertIn("K1 not done", done.stderr)
        self.assertEqual(list(self.out.iterdir()), [])
        self.assert_checkout_untouched()

    def test_a_changed_manifest_stops_at_the_pin(self):
        manifest = self.dry / "release" / (support.PREFIX + "manifest.json")
        manifest.write_bytes(manifest.read_bytes() + b" ")
        done = self.run_script(str(self.out))
        self.assertNotEqual(done.returncode, 0)
        self.assertIn("not the pinned, signed pack", done.stderr)
        self.assertEqual(list(self.out.iterdir()), [])

    def test_a_font_that_is_not_the_manifests_stops_before_anything_is_placed(self):
        font = self.dry / "src" / "kfgqpc-hafs" / "font" / "uthmanic_hafs_v20.ttf"
        font.write_bytes(b"another font")
        done = self.run_script(str(self.out))
        self.assertNotEqual(done.returncode, 0)
        self.assertIn("could not be assembled", done.stderr)
        self.assertEqual(list(self.out.iterdir()), [])
        self.assert_checkout_untouched()

    def test_a_pubspec_that_cannot_take_the_line_stops_and_is_unchanged(self):
        text = support.PUBSPEC.replace("    - assets/licenses/\n", "")
        self.pubspec.write_text(text)
        done = self.run_script(str(self.out))
        self.assertNotEqual(done.returncode, 0)
        self.assertIn("pubspec.yaml was not changed", done.stderr)
        self.assertEqual(self.pubspec.read_text(), text)
        self.assertEqual(list(self.out.iterdir()), [])

    def test_an_apk_without_the_verified_pack_stops_and_the_checkout_is_restored(self):
        support.make_apk(self.dry / "app.apk", self.dry / "release", font=b"another font")
        done = self.run_script(str(self.out))
        self.assertNotEqual(done.returncode, 0)
        self.assertIn("does not hold exactly the verified pack", done.stderr)
        self.assertEqual(list(self.out.iterdir()), [])
        self.assert_checkout_untouched()

    def test_a_pack_folder_that_is_already_there_is_not_touched(self):
        existing = self.dry / "app" / "assets" / "packs" / "hafs-kfgqpc"
        existing.mkdir(parents=True)
        (existing / "keep").write_bytes(b"x")
        done = self.run_script(str(self.out))
        self.assertNotEqual(done.returncode, 0)
        self.assertIn("already exists", done.stderr)
        self.assertEqual((existing / "keep").read_bytes(), b"x")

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
        inside = ROOT / "tools" / "release" / "never-made-apk-out"
        done = self.run_script(str(inside))
        self.assertNotEqual(done.returncode, 0)
        self.assertIn("outside the repository", done.stderr)
        if inside.exists():
            inside.rmdir()

    def test_out_inside_the_repository_with_a_missing_parent_creates_nothing(self):
        top = ROOT / "never-made-apk-parent"
        done = self.run_script(str(top / "child"))
        self.assertNotEqual(done.returncode, 0)
        self.assertIn("outside the repository", done.stderr)
        self.assertFalse(top.exists())

    def test_a_relative_out_is_resolved_from_the_callers_folder(self):
        done = self.run_script("rel-out", cwd=self.root)
        self.assertEqual(done.returncode, 0, done.stderr)
        self.assertEqual(sorted(p.name for p in (self.root / "rel-out").iterdir()), TWO)


if __name__ == "__main__":
    unittest.main()
