"""recitation.sh and the four thin scripts end to end on a synthetic folder served from
127.0.0.1 (RECITATION_DRY_BASE, RECITATION_DRY_COUNTS): no network beyond this machine, no
unit tests, every other step runs. Synthetic audio, no Quran text."""

import json
import os
import re
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))
sys.path.insert(0, str(HERE))

import local_server  # noqa: E402
import recitation_release as rr  # noqa: E402

ROOT = HERE.parents[2]
RELEASE = ROOT / "tools" / "release"
SUPPORT = HERE / "recitation_dry_support.py"
SCRIPTS = {
    "recitation-minshawy-murattal.sh": ("Minshawy_Murattal_128kbps", 128),
    "recitation-abdulbasit-murattal.sh": ("Abdul_Basit_Murattal_64kbps", 64),
    "recitation-abdulbasit-mujawwad.sh": ("Abdul_Basit_Mujawwad_128kbps", 128),
    "recitation-minshawy-mujawwad.sh": ("Minshawy_Mujawwad_192kbps", 128),
}
SHARED = RELEASE / "recitation.sh"
FOLDER, QUALITY = SCRIPTS["recitation-abdulbasit-murattal.sh"]


def synthetic_audio(destination, kbps):
    subprocess.run([sys.executable, "-I", str(SUPPORT), "audio", str(destination), str(kbps)], check=True, capture_output=True)


class ScriptTest(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        self.tmp = self.root / "tmp"
        self.tmp.mkdir()
        self.out = self.root / "out"
        self.prepare(QUALITY)

    def prepare(self, kbps):
        self.audio = Path(tempfile.mkdtemp(dir=self.root)) / "synthetic"
        synthetic_audio(self.audio, kbps)
        self.server = local_server.Server(self.audio / "audio")
        self.server.__enter__()
        self.addCleanup(self.server.__exit__)

    def run_script(self, script, *args, extra=None, cwd=ROOT):
        env = {
            "PATH": os.environ["PATH"], "HOME": str(self.root), "TMPDIR": str(self.tmp),
            "RECITATION_DRY_BASE": self.server.url + "/data/folder/",
            "RECITATION_DRY_COUNTS": str(self.audio / "counts.json"),
            "RECITATION_DATE": "2026-01-02", "RECITATION_BACKOFF": "0",
        }
        env.update(extra or {})
        return subprocess.run(
            ["bash", str(script), *args], cwd=cwd, env=env, capture_output=True, text=True, timeout=300
        )

    def run_shared(self, irregular=None):
        """`irregular`: the list the folder is compared with, as the dry run's stand-in for recitations.json (none when None)."""
        extra = None
        if irregular is not None:
            path = self.root / "irregular.json"
            path.write_text(json.dumps([{"file": n, "shape": s, "bytes": b} for n, s, b in irregular]), encoding="utf-8")
            extra = {"RECITATION_DRY_IRREGULAR": str(path)}
        return self.run_script(SHARED, FOLDER, str(QUALITY), str(self.out), extra=extra)

    def assert_nothing_left(self, done):
        self.assertNotEqual(done.returncode, 0, done.stdout)
        self.assertEqual(list(self.out.iterdir()), [])
        self.assertEqual(list(self.tmp.iterdir()), [], "the work folder was not removed")
        self.assertIn("nothing was left in OUT", done.stderr)

    def test_the_shared_script_leaves_the_four_files_and_removes_its_work_folder(self):
        done = self.run_shared()
        self.assertEqual(done.returncode, 0, done.stderr)
        self.assertEqual(
            sorted(p.name for p in self.out.iterdir()),
            ["SHA256SUMS", "abdulbasit-murattal-1-manifest.json", "abdulbasit-murattal-1-recitation.sqlite", "to-sign.txt"],
        )
        self.assertEqual((self.out / "to-sign.txt").read_text(), "abdulbasit-murattal-1-manifest.json\n")
        manifest = json.loads((self.out / "abdulbasit-murattal-1-manifest.json").read_text(encoding="utf-8"))
        self.assertEqual((manifest["id"], manifest["version"], manifest["kind"]), ("abdulbasit-murattal", 1, "recitation"))
        self.assertEqual(list(self.tmp.iterdir()), [])
        for step in ("2/7 reading", "3/7 downloading", "4/7 indexing", "5/7 deleting", "7/7 final check"):
            self.assertIn(step, done.stdout)

    def test_no_audio_reaches_out(self):
        self.assertEqual(self.run_shared().returncode, 0)
        names = [p.name for p in self.out.iterdir()]
        self.assertEqual([n for n in names if n.endswith((".mp3", ".part"))], [])
        self.assertTrue(all((self.out / n).stat().st_size < 64 * 1024 for n in names))

    def test_the_same_inputs_give_the_same_files(self):
        other = self.root / "other"
        self.assertEqual(self.run_shared().returncode, 0)
        self.assertEqual(self.run_script(SHARED, FOLDER, str(QUALITY), str(other)).returncode, 0)
        for path in self.out.iterdir():
            self.assertEqual(path.read_bytes(), (other / path.name).read_bytes(), path.name)

    def test_each_thin_script_makes_its_own_pack(self):
        for script, (folder, quality) in SCRIPTS.items():
            with self.subTest(script=script):
                self.prepare(quality)
                out = self.root / ("out-" + script)
                done = self.run_script(RELEASE / script, str(out))
                self.assertEqual(done.returncode, 0, done.stderr)
                entry = rr.lookup(folder, quality)
                manifest, database = rr.release_names(entry["pack"], entry["version"])
                self.assertEqual(sorted(p.name for p in out.iterdir()), sorted([manifest, database, "SHA256SUMS", "to-sign.txt"]))
                document = json.loads((out / manifest).read_text(encoding="utf-8"))
                self.assertEqual(document["id"], entry["pack"])

    def test_a_missing_file_stops_the_build(self):
        self.server.faults["002001.mp3"] = "missing"
        done = self.run_shared()
        self.assert_nothing_left(done)
        self.assertIn("404", done.stderr)
        self.assertIn("nothing was built", done.stderr)

    def test_an_error_page_stops_the_build(self):
        for fault in ("html", "html-binary"):
            with self.subTest(fault=fault):
                self.server.faults["001001.mp3"] = fault
                self.assert_nothing_left(self.run_shared())

    def test_an_empty_file_stops_the_build(self):
        self.server.faults["001002.mp3"] = "empty"
        done = self.run_shared()
        self.assert_nothing_left(done)
        self.assertIn("empty file", done.stderr)

    def test_an_interrupted_download_is_retried_and_the_build_goes_on(self):
        self.server.faults["001003.mp3"] = "cut-once"
        done = self.run_shared()
        self.assertEqual(done.returncode, 0, done.stderr)
        self.assertEqual(self.server.requests["001003.mp3"], 2)
        self.assertEqual(len(list(self.out.iterdir())), 4)

    def test_a_download_that_never_completes_stops_the_build(self):
        self.server.faults["001003.mp3"] = "cut-always"
        self.assert_nothing_left(self.run_shared())

    def test_a_file_that_is_not_whole_mp3_is_stopped_by_the_pack_build(self):
        (self.audio / "audio" / "001001.mp3").write_bytes(
            (self.audio / "audio" / "001001.mp3").read_bytes()[:-5] + b"TAG" + bytes(125)
        )
        done = self.run_shared()
        self.assert_nothing_left(done)
        self.assertIn("the pack build stopped", done.stderr)

    def test_a_file_of_each_irregular_kind_is_built_and_listed(self):
        """D-217: leading bytes of a cut frame and one mid-file TAG block, each indexed whole and named in the output."""
        audio = self.audio / "audio"
        lead, mid = audio / "001001.mp3", audio / "001002.mp3"
        regular = lead.read_bytes()
        cut = len(regular) // 3
        tag = b"TAG" + bytes(125)
        lead.write_bytes(b"\xff\xff\x90\x00" + bytes(180) + regular + tag)
        mid.write_bytes(mid.read_bytes()[:cut] + tag + mid.read_bytes()[cut:])
        done = self.run_shared([("001001.mp3", "lead_in", 184), ("001002.mp3", "inner_tag", cut)])
        self.assertEqual(done.returncode, 0, done.stderr)
        self.assertIn("irregular file 001001.mp3: 184 leading bytes skipped", done.stdout)
        self.assertIn("irregular file 001002.mp3: TAG block at byte %d skipped" % cut, done.stdout)
        self.assertEqual(len(re.findall(r"^irregular file \d", done.stdout, re.M)), 2)

    def test_a_truncated_last_frame_is_built_and_listed(self):
        """D-218: the cut last frame is indexed with the file, whole and unchanged."""
        path = self.audio / "audio" / "001003.mp3"
        regular = path.read_bytes()
        path.write_bytes(regular + regular[:20])
        done = self.run_shared([("001003.mp3", "truncated_tail", 20)])
        self.assertEqual(done.returncode, 0, done.stderr)
        self.assertIn("irregular file 001003.mp3: truncated last frame of 20 bytes skipped", done.stdout)
        self.assertEqual(len(re.findall(r"^irregular file \d", done.stdout, re.M)), 1)

    def make_irregular(self):
        """001001 with a 184-byte lead-in and 001003 with a truncated last frame of 20 bytes."""
        audio = self.audio / "audio"
        lead, tail = audio / "001001.mp3", audio / "001003.mp3"
        regular = lead.read_bytes()
        lead.write_bytes(b"\xff\xff\x90\x00" + bytes(180) + regular + b"TAG" + bytes(125))
        tail.write_bytes(tail.read_bytes() + regular[:20])
        return [("001001.mp3", "lead_in", 184), ("001003.mp3", "truncated_tail", 20)]

    def test_the_irregular_files_that_are_the_list_pass_the_gate(self):
        done = self.run_shared(self.make_irregular())
        self.assertEqual(done.returncode, 0, done.stderr)
        self.assertIn("the 2 irregular files are the committed list", done.stdout)
        self.assertEqual(len(list(self.out.iterdir())), 4)

    def test_the_gate_stops_the_build_before_out_is_written(self):
        listed = self.make_irregular()
        cases = {
            "an extra irregular file": (listed[:1], "001003.mp3 is irregular (truncated_tail, 20) and is not in the list"),
            "a missing one": (listed + [("002001.mp3", "lead_in", 190)], "002001.mp3 is in the list (lead_in, 190)"),
            "a wrong shape": ([listed[0], ("001003.mp3", "lead_in", 20)], "001003.mp3 is truncated_tail, 20 in the folder and lead_in, 20"),
            "a wrong byte count": ([("001001.mp3", "lead_in", 183), listed[1]], "001001.mp3 is lead_in, 184 in the folder and lead_in, 183"),
            "no list for irregular files": ([], "is irregular"),
        }
        for name, (given, words) in cases.items():
            with self.subTest(name):
                done = self.run_shared(given)
                self.assert_nothing_left(done)
                self.assertIn(words, done.stderr)
                self.assertIn("not the committed list", done.stderr)

    def test_a_regular_folder_with_a_list_entry_is_stopped(self):
        done = self.run_shared([("001001.mp3", "lead_in", 184)])
        self.assert_nothing_left(done)
        self.assertIn("001001.mp3 is in the list", done.stderr)

    def test_the_gate_stops_the_script_at_step_4(self):
        done = self.run_shared([("001001.mp3", "lead_in", 184)])
        self.assertIn("4/7", done.stdout)
        self.assertNotIn("5/7", done.stdout)

    def test_a_file_with_both_irregularities_stops_the_build(self):
        audio = self.audio / "audio" / "001001.mp3"
        data = audio.read_bytes()
        cut = len(data) // 3
        audio.write_bytes(b"\xff\xff\x90\x00" + bytes(180) + data[:cut] + b"TAG" + bytes(125) + data[cut:])
        done = self.run_shared()
        self.assert_nothing_left(done)
        self.assertIn("the pack build stopped", done.stderr)

    def test_a_quality_that_is_not_the_folders_stops_the_build(self):
        done = self.run_script(SHARED, FOLDER, "128", str(self.out))
        self.assert_nothing_left(done)
        self.assertIn("never adjusted", done.stderr)
        self.assertEqual(self.server.requests, {})

    def test_the_quality_the_files_measure_must_equal_the_declared_one(self):
        self.prepare(128)
        done = self.run_script(SHARED, FOLDER, str(QUALITY), str(self.out))
        self.assert_nothing_left(done)
        self.assertIn("the pack build stopped", done.stderr)

    def test_a_folder_that_is_not_in_recitations_json_stops_before_a_download(self):
        done = self.run_script(SHARED, "Another_Folder_64kbps", "64", str(self.out))
        self.assert_nothing_left(done)
        self.assertEqual(self.server.requests, {})

    def test_out_that_is_not_empty_or_inside_the_repository_or_arguments_that_are_missing(self):
        self.out.mkdir()
        (self.out / "x").write_bytes(b"")
        done = self.run_shared()
        self.assertNotEqual(done.returncode, 0)
        self.assertIn("OUT is not empty", done.stderr)
        self.assertEqual([p.name for p in self.out.iterdir()], ["x"])
        inside = self.run_script(SHARED, FOLDER, str(QUALITY), str(ROOT / "recitation-out-test"))
        self.assertIn("outside the repository", inside.stderr)
        self.assertFalse((ROOT / "recitation-out-test").exists())
        self.assertIn("usage", self.run_script(SHARED).stderr)
        self.assertIn("usage", self.run_script(RELEASE / "recitation-minshawy-murattal.sh").stderr)

    def test_only_one_dry_run_variable_is_refused(self):
        done = self.run_script(SHARED, FOLDER, str(QUALITY), str(self.out), extra={"RECITATION_DRY_COUNTS": ""})
        self.assertNotEqual(done.returncode, 0)
        self.assertEqual(list(self.out.iterdir()), [])

    def test_it_runs_from_another_folder(self):
        done = self.run_script(SHARED, FOLDER, str(QUALITY), str(self.out), cwd=self.root)
        self.assertEqual(done.returncode, 0, done.stderr)


if __name__ == "__main__":
    unittest.main()
