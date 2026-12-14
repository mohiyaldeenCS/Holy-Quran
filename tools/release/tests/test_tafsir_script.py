"""tafsir.sh and its six wrappers end to end on synthetic inputs (TAFSIR_DRY_RUN, TAFSIR_DRY_BASE): the
source Release of the unsigned packs and the signed base text pack served from 127.0.0.1, with a
throwaway Ed25519 key; no network beyond this machine, no unit tests, no integrity suite, every other
step runs. No Quran text, no tafsir."""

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
import tafsir_release as tfr  # noqa: E402

ROOT = HERE.parents[2]
RELEASE = ROOT / "tools" / "release"
SCRIPT = RELEASE / "tafsir.sh"
SUPPORT = HERE / "tafsir_dry_support.py"
BOOKS = [entry["book"] for entry in tfr.read_tafsirs()["tafsirs"]]
SOURCE = tfr.read_tafsirs()["source_release"]


def names(book):
    return tfr.release_names("tafsir-ziydia-%d" % book, 1)


def four(book):
    return sorted(list(names(book)) + ["SHA256SUMS", "to-sign.txt"])


class TafsirScriptTest(unittest.TestCase):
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
        self.source = self.dry / "releases" / SOURCE
        self.tmp = self.root / "tmp"
        self.tmp.mkdir()
        self.out = self.root / "out"
        self.server = local_server.Server(self.dry / "releases")
        self.server.__enter__()
        self.addCleanup(self.server.__exit__)

    def run_script(self, *args, script=SCRIPT):
        env = {
            "PATH": os.environ["PATH"], "HOME": str(self.root), "TMPDIR": str(self.tmp),
            "TAFSIR_DRY_RUN": str(self.dry), "TAFSIR_DRY_BASE": self.server.url + "/download",
        }
        return subprocess.run(
            ["bash", str(script), *(args or ("183", str(self.out)))], cwd=self.root, env=env,
            capture_output=True, text=True, timeout=300,
        )

    def assert_stopped(self, done, message):
        self.assertNotEqual(done.returncode, 0, done.stdout)
        self.assertIn(message, done.stderr)
        self.assertEqual(list(self.out.iterdir()) if self.out.exists() else [], [])
        self.assertEqual(list(self.tmp.iterdir()), [], "the work folder was not removed")

    def tafsirs(self):
        return json.loads((self.dry / "tafsirs.json").read_text(encoding="utf-8"))

    def edit_pin(self, book, key, **replace):
        found = self.tafsirs()
        entry = next(e for e in found["tafsirs"] if e["book"] == book)
        entry[key].update(replace)
        (self.dry / "tafsirs.json").write_text(json.dumps(found, indent=2), encoding="utf-8")
        return entry

    def pin(self, book, key):
        return next(e for e in self.tafsirs()["tafsirs"] if e["book"] == book)[key]

    def test_each_wrapper_leaves_exactly_the_four_files_of_its_book(self):
        for book in BOOKS:
            with self.subTest(book=book):
                out = self.root / ("out-%d" % book)
                done = self.run_script(str(out), script=RELEASE / ("tafsir-ziydia-%d.sh" % book))
                self.assertEqual(done.returncode, 0, done.stderr)
                self.assertEqual(sorted(p.name for p in out.iterdir()), four(book))
                self.assertEqual(list(self.tmp.iterdir()), [])
                manifest, database = names(book)
                self.assertEqual((out / "to-sign.txt").read_text(), manifest + "\n")
                self.assertEqual((out / manifest).read_bytes(), (self.source / self.pin(book, "manifest")["name"]).read_bytes())
                self.assertEqual((out / database).read_bytes(), (self.source / self.pin(book, "database")["name"]).read_bytes())
                sums = "".join("%s  %s\n" % (hashlib.sha256((out / n).read_bytes()).hexdigest(), n) for n in sorted(names(book)))
                self.assertEqual((out / "SHA256SUMS").read_text(), sums)
                self.assertEqual(json.loads((out / manifest).read_bytes())["id"], "tafsir-ziydia-%d" % book)

    def test_the_same_inputs_give_the_same_bytes(self):
        self.assertEqual(self.run_script().returncode, 0)
        other = self.root / "other"
        self.assertEqual(self.run_script("183", str(other)).returncode, 0)
        for name in four(183):
            self.assertEqual((self.out / name).read_bytes(), (other / name).read_bytes(), name)

    def test_a_book_not_in_tafsirs_json_is_refused_before_anything_is_made(self):
        for book in ("184", "tafsir-ziydia-183", ""):
            done = self.run_script(book, str(self.out))
            self.assertNotEqual(done.returncode, 0)
            self.assertIn("is not a book of tafsirs.json", done.stderr)
            self.assertFalse(self.out.exists())
            self.assertEqual(list(self.tmp.iterdir()), [])

    def test_a_book_whose_pin_is_not_filled_in_is_refused_before_anything_is_made(self):
        self.edit_pin(183, "database", name=None, bytes=None, sha256=None)
        done = self.run_script()
        self.assertIn("the database pin is not filled in", done.stderr)
        self.assertFalse(self.out.exists())

    def test_a_file_larger_than_its_pin_is_refused(self):
        pin = self.pin(183, "database")
        self.edit_pin(183, "database", bytes=pin["bytes"] - 1)
        self.assert_stopped(self.run_script(), "longer than the pinned size")

    def test_a_file_smaller_than_its_pin_is_refused(self):
        pin = self.pin(183, "manifest")
        self.edit_pin(183, "manifest", bytes=pin["bytes"] + 1)
        self.assert_stopped(self.run_script(), "the size is %d, the pin says %d" % (pin["bytes"], pin["bytes"] + 1))

    def test_a_file_whose_sha256_is_not_the_pin_is_refused(self):
        self.edit_pin(183, "manifest", sha256="0" * 64)
        self.assert_stopped(self.run_script(), "the SHA-256 is not the pin's")

    def test_a_served_file_changed_in_place_is_refused(self):
        path = self.source / self.pin(183, "database")["name"]
        data = bytearray(path.read_bytes())
        data[-1] ^= 0x01
        path.write_bytes(bytes(data))
        self.assert_stopped(self.run_script(), "the SHA-256 is not the pin's")

    def test_a_missing_file_stops_the_build(self):
        (self.source / self.pin(183, "manifest")["name"]).unlink()
        self.assert_stopped(self.run_script(), "not found (HTTP 404)")

    def test_the_files_of_another_book_are_refused(self):
        for key in ("manifest", "database"):
            other = self.pin(276, key)
            self.edit_pin(183, key, name=other["name"], bytes=other["bytes"], sha256=other["sha256"])
        self.assert_stopped(self.run_script(), "is not the format 2 tafsir pack tafsir-ziydia-183 1")

    def test_a_pack_the_verifier_refuses_stops_the_build(self):
        shutil.copyfile(self.dry / "short-counts.json", self.dry / "counts.json")
        self.assert_stopped(self.run_script(), "the pack verifier found a problem")

    def test_a_base_text_pack_that_is_not_the_pinned_one_stops_the_build(self):
        pin = json.loads((self.dry / "base_pack.json").read_text(encoding="utf-8"))
        pin["manifest_sha256"] = "0" * 64
        (self.dry / "base_pack.json").write_text(json.dumps(pin), encoding="utf-8")
        self.assert_stopped(self.run_script(), "the base text pack's Release is missing or is not the signed pack")

    def test_a_base_text_pack_key_the_app_does_not_hold_stops_the_build(self):
        (self.dry / "signing_keys.dart").write_text(
            "const List<List<int>> manifestPublicKeys = [\n  [%s],\n];\n" % ",".join(["7"] * 32), encoding="ascii"
        )
        self.assert_stopped(self.run_script(), "is not one the app holds")

    def test_out_inside_the_repository_not_empty_and_usage(self):
        done = self.run_script("183", str(ROOT / "build" / "tafsir-out"))
        self.assertIn("OUT must be outside the repository", done.stderr)
        self.assertFalse((ROOT / "build" / "tafsir-out").exists())
        self.out.mkdir()
        (self.out / "x").write_bytes(b"")
        self.assertIn("OUT is not empty", self.run_script().stderr)
        self.assertEqual([p.name for p in self.out.iterdir()], ["x"])
        self.assertIn("usage", self.run_script("183").stderr)

    def test_the_dry_run_variables_go_together(self):
        env = {"PATH": os.environ["PATH"], "HOME": str(self.root), "TMPDIR": str(self.tmp), "TAFSIR_DRY_RUN": str(self.dry)}
        done = subprocess.run(["bash", str(SCRIPT), "183", str(self.out)], env=env, capture_output=True, text=True, timeout=60)
        self.assertIn("TAFSIR_DRY_RUN and TAFSIR_DRY_BASE go together", done.stderr)


class WrapperTest(unittest.TestCase):
    def test_one_wrapper_per_book_and_no_other(self):
        found = sorted(p.name for p in RELEASE.glob("tafsir-ziydia-*.sh"))
        self.assertEqual(found, sorted("tafsir-ziydia-%d.sh" % book for book in BOOKS))
        for book in BOOKS:
            text = (RELEASE / ("tafsir-ziydia-%d.sh" % book)).read_text(encoding="ascii")
            self.assertIn('/tafsir.sh" %d "$@"' % book, text)


if __name__ == "__main__":
    unittest.main()
