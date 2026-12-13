"""timing.sh end to end on synthetic inputs (TIMING_DRY_RUN, TIMING_DRY_BASE): the base text pack and
the recitation pack are signed Releases served from 127.0.0.1 with a throwaway Ed25519 key; no
network beyond this machine, no unit tests, every other step runs. No Quran text, no audio."""

import hashlib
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
SCRIPT = ROOT / "tools" / "release" / "timing.sh"
SUPPORT = HERE / "timing_dry_support.py"
FOLDER = "Synthetic_Folder"
PACK_ID = "synthetic-recitation-timing"
PREFIX = PACK_ID + "-1-"
FIVE = sorted([PREFIX + "manifest.json", PREFIX + "timing.sqlite", PREFIX + "timing-report.json", "SHA256SUMS", "to-sign.txt"])
TEXT_TAG = "text-hafs-kfgqpc-2"
RECITATION_TAG = "recitation-synthetic-recitation-1"


class TimingScriptTest(unittest.TestCase):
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

    def run_script(self, *args, extra=None, cwd=ROOT):
        env = {
            "PATH": os.environ["PATH"], "HOME": str(self.root), "TMPDIR": str(self.tmp),
            "TIMING_DRY_RUN": str(self.dry), "TIMING_DRY_BASE": self.server.url + "/download",
            "TIMING_DATE": "2026-01-03",
        }
        env.update(extra or {})
        return subprocess.run(
            ["bash", str(SCRIPT), *(args or (FOLDER, str(self.out)))], cwd=cwd, env=env,
            capture_output=True, text=True, timeout=600,
        )

    def assert_stopped(self, done, message):
        self.assertNotEqual(done.returncode, 0, done.stdout)
        self.assertIn(message, done.stderr)
        self.assertEqual(list(self.out.iterdir()) if self.out.exists() else [], [])
        self.assertEqual(list(self.tmp.iterdir()), [], "the work folder was not removed")

    def edit_json(self, name, change):
        path = self.dry / name
        document = json.loads(path.read_text(encoding="utf-8"))
        change(document)
        path.write_text(json.dumps(document, indent=2), encoding="utf-8")

    def test_the_dry_run_leaves_exactly_the_five_files(self):
        done = self.run_script()
        self.assertEqual(done.returncode, 0, done.stderr)
        self.assertEqual(sorted(p.name for p in self.out.iterdir()), FIVE)
        self.assertEqual(list(self.tmp.iterdir()), [])
        self.assertEqual((self.out / "to-sign.txt").read_text(), "%smanifest.json\n%stiming-report.json\n" % (PREFIX, PREFIX))

    def test_the_manifest_is_bound_to_the_two_packs(self):
        self.assertEqual(self.run_script().returncode, 0)
        manifest = json.loads((self.out / (PREFIX + "manifest.json")).read_bytes())
        self.assertEqual((manifest["id"], manifest["version"], manifest["kind"]), (PACK_ID, 1, "timing"))
        self.assertEqual(manifest["format_version"], 4)
        self.assertEqual(manifest["recitation_pack"], {"id": "synthetic-recitation", "version": 1})
        self.assertEqual(manifest["text_pack"]["id"], "hafs-kfgqpc")
        source = manifest["sources"][0]
        member = (self.dry / "src" / "quran-align" / (FOLDER + ".json")).read_bytes()
        self.assertEqual(source["file_sha256"], hashlib.sha256(member).hexdigest())
        self.assertEqual(source["version"], "2016-11-24")

    def test_the_same_inputs_give_the_same_files(self):
        other = self.root / "other"
        self.assertEqual(self.run_script().returncode, 0)
        self.assertEqual(self.run_script(FOLDER, str(other)).returncode, 0)
        for name in FIVE:
            self.assertEqual((self.out / name).read_bytes(), (other / name).read_bytes(), name)

    def test_the_report_is_ascii_and_lists_what_was_dropped(self):
        self.assertEqual(self.run_script().returncode, 0)
        report = (self.out / (PREFIX + "timing-report.json")).read_bytes()
        self.assertTrue(report.isascii())
        self.assertIn(b"hafs:2:3", report)

    def test_a_folder_that_timings_json_does_not_list_is_refused(self):
        for folder in ("Minshawy_Mujawwad_192kbps", "Abdul_Basit_Murattal_64kbps", "No_Such_Folder"):
            done = self.run_script(folder, str(self.out))
            self.assertNotEqual(done.returncode, 0)
            self.assertIn("not a recitation of timings.json", done.stderr)
            self.assertFalse(self.out.exists(), "nothing is created for an unlisted folder")
            self.assertEqual(self.server.requests, {}, "nothing is downloaded for an unlisted folder")

    def test_a_folder_that_recitations_json_does_not_list_stops_timings_json(self):
        self.edit_json("recitations.json", lambda d: d["recitations"][0].update(folder="Other_Folder"))
        done = self.run_script()
        self.assertNotEqual(done.returncode, 0)
        self.assertIn("recitations.json does not", done.stderr)

    def test_usage(self):
        for args in ((), (FOLDER,), (FOLDER, str(self.out), "extra")):
            done = self.run_script(*args) if args else self.run_script("")
            self.assertNotEqual(done.returncode, 0)
            self.assertIn("usage", done.stderr)

    def test_out_that_is_not_empty(self):
        self.out.mkdir()
        (self.out / "x").write_bytes(b"")
        done = self.run_script()
        self.assertNotEqual(done.returncode, 0)
        self.assertIn("OUT is not empty", done.stderr)
        self.assertEqual([p.name for p in self.out.iterdir()], ["x"])

    def test_out_inside_the_repository_creates_nothing(self):
        top = ROOT / "never-made-parent"
        done = self.run_script(FOLDER, str(top / "child"))
        self.assertNotEqual(done.returncode, 0)
        self.assertIn("outside the repository", done.stderr)
        self.assertFalse(top.exists())

    def test_a_member_of_another_size_than_its_pin_stops_the_build(self):
        member = self.dry / "src" / "quran-align" / (FOLDER + ".json")
        member.write_bytes(member.read_bytes() + b" ")
        self.assert_stopped(self.run_script(), "the size is not the pin's")

    def test_a_member_of_the_same_size_and_another_hash_stops_the_build(self):
        member = self.dry / "src" / "quran-align" / (FOLDER + ".json")
        data = bytearray(member.read_bytes())
        data[-2] = ord("1") if data[-2] != ord("1") else ord("2")
        member.write_bytes(bytes(data))
        self.assert_stopped(self.run_script(), "the SHA-256 is not the pin's")

    def test_a_member_that_is_not_pinned_stops_the_build(self):
        self.edit_json("sources.json", lambda d: d["sources"][-1]["members"][0].update(path="Other.json", out="Other.json"))
        self.assert_stopped(self.run_script(), "is not a pinned member")

    def test_an_ayah_missing_from_the_dropped_list_stops_the_build(self):
        self.edit_json("timings.json", lambda d: d["timings"][0].update(dropped=[]))
        self.assert_stopped(self.run_script(), "the timing build stopped")

    def test_a_dropped_ayah_that_is_not_found_stops_the_build(self):
        extra = {"address": "hafs:1:1", "kind": "lone_mark"}
        self.edit_json("timings.json", lambda d: d["timings"][0]["dropped"].append(extra))
        self.assert_stopped(self.run_script(), "the timing build stopped")

    def test_a_dropped_ayah_of_another_kind_stops_the_build(self):
        self.edit_json("timings.json", lambda d: d["timings"][0]["dropped"][0].update(kind="past_the_ayah"))
        self.assert_stopped(self.run_script(), "the timing build stopped")

    def test_a_base_pack_that_is_not_the_pinned_one_stops_the_build(self):
        self.edit_json("base_pack.json", lambda d: d.update(manifest_sha256="1" * 64))
        self.assert_stopped(self.run_script(), "a Release is missing or is not the signed pack it must be")

    def test_a_release_signed_by_a_key_the_app_does_not_hold_stops_the_build(self):
        (self.dry / "signing_keys.dart").write_text(
            "const List<List<int>> manifestPublicKeys = [\n  [%s],\n];\n" % ",".join(["7"] * 32), encoding="ascii"
        )
        self.assert_stopped(self.run_script(), "is not one the app holds")

    def test_a_missing_release_stops_the_build(self):
        self.server.faults["synthetic-recitation-1-manifest.json"] = "missing"
        self.assert_stopped(self.run_script(), "a Release is missing")

    def test_a_recitation_pack_that_is_not_the_one_recitations_json_describes_stops_the_build(self):
        self.edit_json("recitations.json", lambda d: d["recitations"][0].update(reciter="Another reciter"))
        self.assert_stopped(self.run_script(), "a Release is missing or is not the signed pack it must be")


if __name__ == "__main__":
    unittest.main()
