"""catalogue.sh and catalogue_release.py on four synthetic, signed Releases served from 127.0.0.1
(CATALOGUE_DRY_RUN_BASE, CATALOGUE_DRY_KEYS, CATALOGUE_DRY_COUNTS), with throwaway Ed25519 keys:
no network beyond this machine, no unit tests, every other step runs. No Quran text, no audio."""

import base64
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

import catalogue_release as cr  # noqa: E402
import local_server  # noqa: E402
import recitation_release as rr  # noqa: E402

ROOT = HERE.parents[2]
SCRIPT = ROOT / "tools" / "release" / "catalogue.sh"
SUPPORT = HERE / "recitation_dry_support.py"
PUBLIC = "https://github.com/mohiyaldeenCS/Holy-Quran/releases/download"
ENTRIES = rr.read_catalogue()
FIRST = ENTRIES[0]
FIRST_TAG = rr.tag_of(FIRST)
FIRST_MANIFEST, FIRST_DATABASE = rr.release_names(FIRST["pack"], FIRST["version"])


def openssl(*args):
    return subprocess.run(["openssl", *args], check=True, capture_output=True).stdout


class CatalogueScriptTest(unittest.TestCase):
    built = None

    @classmethod
    def setUpClass(cls):
        cls.built = tempfile.TemporaryDirectory()
        base = Path(cls.built.name)
        cls.releases = base / "rel"
        cls.keys = base / "keys"
        subprocess.run(
            [sys.executable, "-I", str(SUPPORT), "releases", str(cls.releases), str(cls.keys)],
            check=True, capture_output=True,
        )
        synthetic = base / "audio"
        subprocess.run([sys.executable, "-I", str(SUPPORT), "audio", str(synthetic), "64"], check=True, capture_output=True)
        cls.counts = synthetic / "counts.json"

    @classmethod
    def tearDownClass(cls):
        cls.built.cleanup()

    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        self.rel = self.root / "rel"
        shutil.copytree(self.releases, self.rel)
        self.keys_file = self.root / "signing_keys.dart"
        shutil.copyfile(self.keys / "signing_keys.dart", self.keys_file)
        self.tmp = self.root / "tmp"
        self.tmp.mkdir()
        self.out = self.root / "out"
        self.server = local_server.Server(self.rel)
        self.server.__enter__()
        self.addCleanup(self.server.__exit__)

    def run_script(self, *args, extra=None, cwd=ROOT):
        env = {
            "PATH": os.environ["PATH"], "HOME": str(self.root), "TMPDIR": str(self.tmp),
            "CATALOGUE_DRY_RUN_BASE": self.server.url + "/download",
            "CATALOGUE_DRY_KEYS": str(self.keys_file),
            "CATALOGUE_DRY_COUNTS": str(self.counts),
            "CATALOGUE_DATE": "2026-01-03",
        }
        env.update(extra or {})
        return subprocess.run(
            ["bash", str(SCRIPT), *(args or (str(self.out),))], cwd=cwd, env=env, capture_output=True, text=True, timeout=300
        )

    def assert_stopped(self, done, message):
        self.assertNotEqual(done.returncode, 0, done.stdout)
        self.assertIn(message, done.stderr)
        self.assertEqual(list(self.out.iterdir()), [])
        self.assertEqual(list(self.tmp.iterdir()), [], "the work folder was not removed")
        self.assertIn("nothing was left in OUT", done.stderr)

    def test_the_catalogue_of_four_verified_releases(self):
        done = self.run_script()
        self.assertEqual(done.returncode, 0, done.stderr)
        self.assertEqual(sorted(p.name for p in self.out.iterdir()), ["catalogue.json", "to-sign.txt"])
        self.assertEqual((self.out / "to-sign.txt").read_text(), "catalogue.json\n")
        self.assertEqual(list(self.tmp.iterdir()), [])
        document = json.loads((self.out / "catalogue.json").read_text(encoding="utf-8"))
        self.assertEqual(document["date"], "2026-01-03")
        self.assertEqual([r["id"] for r in document["recitations"]], sorted(e["id"] for e in ENTRIES))
        for entry in ENTRIES:
            recitation = next(r for r in document["recitations"] if r["id"] == entry["id"])
            self.assertEqual(recitation["reciter"], entry["reciter"])
            self.assertEqual(recitation["style"], entry["style"])
            self.assertEqual(recitation["qualities"], [entry["quality_kbps"]])
            self.assertEqual((recitation["pack"], recitation["rights_complete"], recitation["word_timing"]), (entry["pack"], True, False))
            pack = next(p for p in document["packs"] if p["id"] == entry["pack"])
            tag = rr.tag_of(entry)
            manifest, database = rr.release_names(entry["pack"], entry["version"])
            self.assertEqual(pack["manifest"]["url"], "%s/%s/%s" % (PUBLIC, tag, manifest))
            self.assertEqual(pack["signature"], "%s/%s/%s.sig" % (PUBLIC, tag, manifest))
            self.assertEqual(pack["files"][0]["url"], "%s/%s/%s" % (PUBLIC, tag, database))
            release = self.rel / tag
            self.assertEqual(pack["manifest"]["sha256"], hashlib.sha256((release / manifest).read_bytes()).hexdigest())
            self.assertEqual(pack["files"][0]["sha256"], hashlib.sha256((release / database).read_bytes()).hexdigest())
            self.assertEqual((pack["kind"], pack["title"], pack["role"]), ("recitation", entry["credit"], None))
        self.assertEqual(self.server.requests[FIRST_MANIFEST + ".sig"], 1)

    def test_the_same_releases_give_the_same_catalogue(self):
        other = self.root / "other"
        self.assertEqual(self.run_script().returncode, 0)
        self.assertEqual(self.run_script(str(other)).returncode, 0)
        self.assertEqual((self.out / "catalogue.json").read_bytes(), (other / "catalogue.json").read_bytes())

    def test_a_signature_that_does_not_verify_stops_the_catalogue(self):
        (self.rel / FIRST_TAG / (FIRST_MANIFEST + ".sig")).write_bytes(bytes(64))
        self.assert_stopped(self.run_script(), "does not verify")

    def test_a_signature_by_another_key_stops_the_catalogue(self):
        other = self.root / "other.pem"
        openssl("genpkey", "-algorithm", "ed25519", "-out", str(other))
        manifest = self.rel / FIRST_TAG / FIRST_MANIFEST
        openssl("pkeyutl", "-sign", "-rawin", "-inkey", str(other), "-in", str(manifest), "-out", str(self.rel / FIRST_TAG / (FIRST_MANIFEST + ".sig")))
        self.assert_stopped(self.run_script(), "does not verify")

    def test_a_manifest_changed_after_signing_stops_the_catalogue(self):
        manifest = self.rel / FIRST_TAG / FIRST_MANIFEST
        manifest.write_bytes(manifest.read_bytes() + b" ")
        self.assert_stopped(self.run_script(), "does not verify")

    def test_a_signature_of_the_wrong_length_stops_the_catalogue(self):
        (self.rel / FIRST_TAG / (FIRST_MANIFEST + ".sig")).write_bytes(bytes(63))
        self.assert_stopped(self.run_script(), "64 bytes")

    def test_a_release_key_that_the_app_does_not_hold_stops_the_catalogue(self):
        other = self.root / "other.pem"
        openssl("genpkey", "-algorithm", "ed25519", "-out", str(other))
        public = openssl("pkey", "-in", str(other), "-pubout", "-outform", "DER")[-32:]
        (self.rel / FIRST_TAG / "pack-signing-public-key.b64").write_bytes(base64.b64encode(public) + b"\n")
        self.assert_stopped(self.run_script(), "not one the app holds")

    def test_an_app_without_the_releases_key_stops_the_catalogue(self):
        other = self.root / "other.pem"
        openssl("genpkey", "-algorithm", "ed25519", "-out", str(other))
        public = openssl("pkey", "-in", str(other), "-pubout", "-outform", "DER")[-32:]
        rows = ",\n".join("    %d" % b for b in public)
        self.keys_file.write_text("const List<List<int>> k = [\n  [\n%s,\n  ],\n];\n" % rows, encoding="ascii")
        self.assert_stopped(self.run_script(), "not one the app holds")

    def test_a_keys_file_without_a_key_stops_the_catalogue(self):
        self.keys_file.write_text("const List<List<int>> manifestPublicKeys = [];\n", encoding="ascii")
        self.assert_stopped(self.run_script(), "no signing key")

    def test_a_release_that_is_not_published_stops_the_catalogue(self):
        self.server.faults[rr.release_names("minshawy-mujawwad", 1)[0]] = "missing"
        self.assert_stopped(self.run_script(), "404")

    def test_an_index_that_is_not_the_one_the_release_lists_stops_the_catalogue(self):
        database = self.rel / FIRST_TAG / FIRST_DATABASE
        database.write_bytes(database.read_bytes() + b"\x00")
        self.assert_stopped(self.run_script(), "SHA256SUMS does not match")

    def test_a_pack_whose_reciter_is_not_the_descriptions_stops_the_catalogue(self):
        swap = rr.tag_of(ENTRIES[1])
        for name in os.listdir(self.rel / swap):
            if name.endswith("-recitation.sqlite"):
                other = self.rel / FIRST_TAG / FIRST_DATABASE
                database = self.rel / swap / name
                self.assertNotEqual(other.read_bytes(), database.read_bytes())
                shutil.copyfile(other, database)
                sums = self.rel / swap / "SHA256SUMS"
                digest = hashlib.sha256(database.read_bytes()).hexdigest()
                sums.write_text("".join(
                    "%s  %s\n" % (digest if line.split("  ")[1] == name else line.split("  ")[0], line.split("  ")[1])
                    for line in sums.read_text().splitlines()
                ))
        self.assert_stopped(self.run_script(), "is not recitations.json's")

    def test_only_some_dry_run_variables_are_refused(self):
        done = self.run_script(extra={"CATALOGUE_DRY_KEYS": ""})
        self.assertNotEqual(done.returncode, 0)
        self.assertEqual(list(self.out.iterdir()), [])

    def test_out_that_is_not_empty_or_inside_the_repository_or_missing_arguments(self):
        self.out.mkdir()
        (self.out / "x").write_bytes(b"")
        done = self.run_script()
        self.assertIn("OUT is not empty", done.stderr)
        self.assertEqual([p.name for p in self.out.iterdir()], ["x"])
        self.assertIn("outside the repository", self.run_script(str(ROOT / "catalogue-out-test")).stderr)
        self.assertFalse((ROOT / "catalogue-out-test").exists())
        self.assertIn("usage", subprocess.run(["bash", str(SCRIPT)], cwd=ROOT, capture_output=True, text=True).stderr)

    def test_it_runs_from_another_folder(self):
        done = self.run_script(cwd=self.root)
        self.assertEqual(done.returncode, 0, done.stderr)


class HelperTest(unittest.TestCase):
    def test_the_apps_keys_are_read_from_the_dart_file(self):
        keys = cr.read_keys(str(ROOT / "lib" / "config" / "signing_keys.dart"))
        self.assertGreaterEqual(len(keys), 1)
        self.assertTrue(all(len(key) == 32 for key in keys))

    def test_a_key_of_the_wrong_length_is_refused(self):
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / "keys.dart"
            path.write_text("const k = [\n  [1, 2, 3],\n];\n", encoding="ascii")
            with self.assertRaisesRegex(rr.ReleaseError, "32 bytes"):
                cr.read_keys(str(path))

    def test_the_description_lists_the_public_addresses_of_the_four_releases(self):
        document = cr.description("2026-01-03")
        self.assertEqual(document["date"], "2026-01-03")
        self.assertEqual(len(document["packs"]), 4)
        for item in document["packs"]:
            self.assertTrue(item["manifest_url"].startswith(PUBLIC + "/recitation-"))
            self.assertTrue(item["manifest_url"].endswith("-1-manifest.json"))
            self.assertEqual(item["signature_url"], item["manifest_url"] + ".sig")
            self.assertEqual(list(item["file_urls"]), ["recitation.sqlite"])
            self.assertIsNone(item["role"])
        self.assertTrue(all(r["rights_complete"] and not r["word_timing"] for r in document["recitations"]))

    def test_the_output_check_refuses_extra_files(self):
        with tempfile.TemporaryDirectory() as folder:
            out = Path(folder)
            (out / "catalogue.json").write_bytes(b"{}")
            (out / "to-sign.txt").write_bytes(b"catalogue.json\n")
            cr.check_out(str(out))
            (out / "catalogue.json.sig").write_bytes(b"")
            with self.assertRaisesRegex(rr.ReleaseError, "not exactly"):
                cr.check_out(str(out))


if __name__ == "__main__":
    unittest.main()
