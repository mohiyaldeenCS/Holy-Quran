"""catalogue-3.sh on synthetic, signed Releases served from 127.0.0.1 (CATALOGUE_DRY_RUN_BASE,
CATALOGUE_DRY_KEYS), with a throwaway Ed25519 key: no network beyond this machine, no unit tests, every other
step runs. No Quran text, no drawing."""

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

import catalogue3_dry_support as support  # noqa: E402
import catalogue3_release as c3  # noqa: E402
import format3_parser  # noqa: E402
import local_server  # noqa: E402
import pages_release as pr  # noqa: E402

ROOT = HERE.parents[2]
SCRIPT = ROOT / "tools" / "release" / "catalogue-3.sh"
PUBLIC = "https://github.com/mohiyaldeenCS/Holy-Quran/releases/download"
TAG = pr.TAG
NAMES = pr.release_names()
MANIFEST = NAMES[0]


class Catalogue3ScriptTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.built = tempfile.TemporaryDirectory()
        base = Path(cls.built.name)
        cls.releases = base / "rel"
        cls.keys = base / "keys"
        subprocess.run(
            [sys.executable, "-I", str(HERE / "catalogue3_dry_support.py"), "releases", str(cls.releases), str(cls.keys)],
            check=True, capture_output=True,
        )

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

    def run_script(self, *args, extra=None):
        env = {
            "PATH": os.environ["PATH"], "HOME": str(self.root), "TMPDIR": str(self.tmp),
            "CATALOGUE_DRY_RUN_BASE": self.server.url + "/download",
            "CATALOGUE_DRY_KEYS": str(self.keys_file),
            "CATALOGUE_DATE": "2026-01-03",
        }
        env.update(extra or {})
        return subprocess.run(
            ["bash", str(SCRIPT), *(args or (str(self.out),))], cwd=ROOT, env=env, capture_output=True, text=True,
            timeout=300,
        )

    def assert_stopped(self, done, message):
        self.assertNotEqual(done.returncode, 0, done.stdout)
        self.assertIn(message, done.stderr)
        self.assertEqual(list(self.out.iterdir()), [])
        self.assertEqual(list(self.tmp.iterdir()), [], "the work folder was not removed")
        self.assertIn("nothing was left in OUT", done.stderr)

    def catalogue(self):
        done = self.run_script()
        self.assertEqual(done.returncode, 0, done.stderr)
        return json.loads((self.out / "catalogue.json").read_text(encoding="utf-8"))

    def resign(self, name):
        key = self.keys / "key.pem"
        support.fake.sign(key, self.rel / TAG / name, self.rel / TAG / (name + ".sig"))

    def rewrite_sums(self):
        folder = self.rel / TAG
        names = [n for n in NAMES]
        text = "".join("%s  %s\n" % (hashlib.sha256((folder / n).read_bytes()).hexdigest(), n) for n in sorted(names))
        (folder / "SHA256SUMS").write_text(text)

    def test_the_catalogue_of_format_3(self):
        document = self.catalogue()
        self.assertEqual(sorted(p.name for p in self.out.iterdir()), ["catalogue.json", "to-sign.txt"])
        self.assertEqual((self.out / "to-sign.txt").read_text(), "catalogue.json\n")
        self.assertEqual(list(self.tmp.iterdir()), [])
        self.assertEqual((document["format"], document["format_version"], document["date"]),
                         ("holyquran-catalogue", 3, "2026-01-03"))
        format3_parser.parse((self.out / "catalogue.json").read_bytes())

    def test_catalogue_2_is_carried_over_unchanged(self):
        document = self.catalogue()
        before = json.loads((self.rel / "catalogue-2" / "catalogue.json").read_text(encoding="utf-8"))
        self.assertEqual([p for p in document["packs"] if p["kind"] != "pages"], before["packs"])
        self.assertEqual(document["recitations"], before["recitations"])
        self.assertEqual([p["kind"] for p in document["packs"]].count("pages"), 1)

    def test_the_pages_entry_is_read_from_the_signed_manifest_and_the_release(self):
        document = self.catalogue()
        pack = next(p for p in document["packs"] if p["kind"] == "pages")
        data = (self.rel / TAG / MANIFEST).read_bytes()
        manifest = json.loads(data)
        self.assertEqual(pack["manifest"], {"url": "%s/%s/%s" % (PUBLIC, TAG, MANIFEST), "bytes": len(data),
                                            "sha256": hashlib.sha256(data).hexdigest()})
        self.assertEqual(pack["signature"], "%s/%s/%s.sig" % (PUBLIC, TAG, MANIFEST))
        self.assertEqual(len(pack["files"]), 30)
        for file, part, name in zip(pack["files"], manifest["parts"], NAMES[1:-1]):
            part_bytes = (self.rel / TAG / name).read_bytes()
            self.assertEqual(file, {"name": part["file"], "url": "%s/%s/%s" % (PUBLIC, TAG, name),
                                    "bytes": len(part_bytes), "sha256": hashlib.sha256(part_bytes).hexdigest()})
        self.assertEqual((pack["id"], pack["version"], pack["role"]), ("pages-kfgqpc-1441", 1, None))
        self.assertEqual((pack["title"], pack["source"]), (c3.PAGES_TITLE, c3.PAGES_SOURCE))
        self.assertEqual(pack["changes"], "Synthetic first version")

    def test_the_same_inputs_give_the_same_bytes(self):
        self.catalogue()
        first = (self.out / "catalogue.json").read_bytes()
        shutil.rmtree(self.out)
        self.catalogue()
        self.assertEqual((self.out / "catalogue.json").read_bytes(), first)

    def test_the_dry_run_variables_go_together(self):
        done = self.run_script(extra={"CATALOGUE_DRY_KEYS": ""})
        self.assertNotEqual(done.returncode, 0)
        self.assertIn("go together", done.stderr)

    def test_an_out_inside_the_repository_or_not_empty_is_refused(self):
        done = self.run_script(str(ROOT / "catalogue3-out"))
        self.assertIn("OUT must be outside the repository", done.stderr)
        self.assertFalse((ROOT / "catalogue3-out").exists())
        self.out.mkdir()
        (self.out / "keep").write_text("x")
        done = self.run_script()
        self.assertIn("OUT is not empty", done.stderr)
        self.assertEqual([p.name for p in self.out.iterdir()], ["keep"])

    def test_a_catalogue_2_whose_signature_fails_is_refused(self):
        (self.rel / "catalogue-2" / "catalogue.json.sig").write_bytes(bytes(64))
        self.assert_stopped(self.run_script(), "catalogue.json does not verify against the app's key")

    def test_a_catalogue_2_changed_after_signing_is_refused(self):
        path = self.rel / "catalogue-2" / "catalogue.json"
        path.write_bytes(path.read_bytes().replace(b"Synthetic A", b"Synthetic Z"))
        self.assert_stopped(self.run_script(), "catalogue.json does not verify against the app's key")

    def test_a_catalogue_2_signed_with_a_key_the_app_does_not_hold_is_refused(self):
        (self.rel / "catalogue-2" / "pack-signing-public-key.b64").write_bytes(base64.b64encode(bytes(range(32))) + b"\n")
        self.assert_stopped(self.run_script(), "is not one the app holds")

    def test_a_missing_catalogue_2_stops_the_build(self):
        shutil.rmtree(self.rel / "catalogue-2")
        self.assert_stopped(self.run_script(), "catalogue-2 or the pages Release is missing")

    def test_a_missing_pages_release_or_part_stops_the_build(self):
        (self.rel / TAG / NAMES[7]).unlink()
        self.assert_stopped(self.run_script(), "catalogue-2 or the pages Release is missing")
        shutil.rmtree(self.rel / TAG)
        self.assert_stopped(self.run_script(), "catalogue-2 or the pages Release is missing")

    def test_a_manifest_whose_signature_fails_is_refused(self):
        (self.rel / TAG / (MANIFEST + ".sig")).write_bytes(bytes(64))
        self.assert_stopped(self.run_script(), "%s does not verify against the app's key" % MANIFEST)

    def test_a_manifest_changed_after_signing_is_refused(self):
        path = self.rel / TAG / MANIFEST
        path.write_bytes(path.read_bytes().replace(b"Synthetic first version", b"Synthetic second version"))
        self.rewrite_sums()
        self.assert_stopped(self.run_script(), "%s does not verify against the app's key" % MANIFEST)

    def test_a_report_whose_signature_fails_is_refused(self):
        (self.rel / TAG / (NAMES[-1] + ".sig")).write_bytes(bytes(64))
        self.assert_stopped(self.run_script(), "%s does not verify against the app's key" % NAMES[-1])

    def test_a_pages_release_signed_with_a_key_the_app_does_not_hold_is_refused(self):
        (self.rel / TAG / "pack-signing-public-key.b64").write_bytes(base64.b64encode(bytes(range(32))) + b"\n")
        self.assert_stopped(self.run_script(), "is not one the app holds")

    def test_a_part_that_sha256sums_does_not_match_is_refused(self):
        (self.rel / TAG / NAMES[3]).write_bytes(b"changed")
        self.assert_stopped(self.run_script(), "SHA256SUMS does not match %s" % NAMES[3])

    def test_a_part_that_is_not_what_the_signed_manifest_records_is_refused(self):
        (self.rel / TAG / NAMES[3]).write_bytes(b"changed")
        self.rewrite_sums()
        self.assert_stopped(self.run_script(), "pages-03.sqlite is not what the manifest records")

    def test_a_signed_manifest_whose_part_hash_disagrees_with_the_release_is_refused(self):
        manifest = support.pages_manifest()
        manifest["parts"][5]["sha256"] = "0" * 64
        path = self.rel / TAG / MANIFEST
        path.write_bytes((json.dumps(manifest, indent=2) + "\n").encode("ascii"))
        self.resign(MANIFEST)
        self.rewrite_sums()
        self.assert_stopped(self.run_script(), "pages-06.sqlite is not what the manifest records")

    def test_a_signed_manifest_with_another_part_list_is_refused(self):
        manifest = support.pages_manifest()
        del manifest["parts"][-1]
        path = self.rel / TAG / MANIFEST
        path.write_bytes((json.dumps(manifest, indent=2) + "\n").encode("ascii"))
        self.resign(MANIFEST)
        self.rewrite_sums()
        self.assert_stopped(self.run_script(), "the manifest does not list exactly 30 parts")

    def test_a_manifest_of_another_pack_is_refused(self):
        path = self.rel / TAG / MANIFEST
        path.write_bytes((json.dumps(support.pages_manifest(version=2), indent=2) + "\n").encode("ascii"))
        self.resign(MANIFEST)
        self.rewrite_sums()
        self.assert_stopped(self.run_script(), "is not the format 5 pages pack pages-kfgqpc-1441 1")

    def test_a_cut_off_download_is_refused(self):
        self.server.faults[NAMES[2]] = "cut-always"
        self.assert_stopped(self.run_script(), NAMES[2])


if __name__ == "__main__":
    unittest.main()
