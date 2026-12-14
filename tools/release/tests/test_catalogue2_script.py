"""catalogue-2.sh and catalogue2_release.py on synthetic, signed Releases served from 127.0.0.1
(CATALOGUE_DRY_RUN_BASE, CATALOGUE_DRY_KEYS, CATALOGUE_DRY_COUNTS), with throwaway Ed25519 keys: no
network beyond this machine, no unit tests, every other step runs. No Quran text, no audio."""

import base64
import hashlib
import json
import os
import shutil
import sqlite3
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))
sys.path.insert(0, str(HERE))

import catalogue2_release as c2  # noqa: E402
import local_server  # noqa: E402
import recitation_release as rr  # noqa: E402
import tafsir_release as tfr  # noqa: E402
import timing_fake_release as support  # noqa: E402
import timing_release as tr  # noqa: E402

ROOT = HERE.parents[2]
SCRIPT = ROOT / "tools" / "release" / "catalogue-2.sh"
PUBLIC = "https://github.com/mohiyaldeenCS/Holy-Quran/releases/download"
TIMINGS = tr.read_timings()
FIRST = TIMINGS[0]
TIMED = {e["recitation_pack"]["id"]: e for e in TIMINGS}
FIRST_TIMING_MANIFEST = tr.release_names(tr.pack_id_of(FIRST), FIRST["version"])[0]
TAFSIRS = tfr.read_tafsirs()["tafsirs"]
BOOK = TAFSIRS[0]
BOOK_TAG = tfr.tag_of(BOOK)
BOOK_MANIFEST, BOOK_DATABASE = tfr.release_names(BOOK["id"], BOOK["version"])


class Catalogue2ScriptTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.built = tempfile.TemporaryDirectory()
        base = Path(cls.built.name)
        cls.releases = base / "rel"
        cls.keys = base / "keys"
        subprocess.run(
            [sys.executable, "-I", str(HERE / "catalogue2_dry_support.py"), "releases", str(cls.releases), str(cls.keys)],
            check=True, capture_output=True,
        )
        subprocess.run(
            [sys.executable, "-I", str(HERE / "recitation_dry_support.py"), "audio", str(base / "audio"), "64"],
            check=True, capture_output=True,
        )
        cls.counts = base / "audio" / "counts.json"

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
        self.tafsirs = self.root / "tafsirs.json"
        listed = json.loads(Path(tfr.TAFSIRS).read_text(encoding="utf-8"))
        self.tafsirs.write_text(json.dumps(dict(listed, in_catalogue=True, first_use_tafsir=None)), encoding="utf-8")
        self.server = local_server.Server(self.rel)
        self.server.__enter__()
        self.addCleanup(self.server.__exit__)

    def run_script(self, *args, extra=None):
        env = {
            "PATH": os.environ["PATH"], "HOME": str(self.root), "TMPDIR": str(self.tmp),
            "CATALOGUE_DRY_RUN_BASE": self.server.url + "/download",
            "CATALOGUE_DRY_KEYS": str(self.keys_file),
            "CATALOGUE_DRY_COUNTS": str(self.counts),
            "CATALOGUE_DATE": "2026-01-03",
            "CATALOGUE_DRY_TAFSIRS": str(self.tafsirs),
        }
        env.update(extra or {})
        return subprocess.run(
            ["bash", str(SCRIPT), *(args or (str(self.out),))], cwd=ROOT, env=env, capture_output=True, text=True, timeout=300
        )

    def assert_stopped(self, done, message):
        self.assertNotEqual(done.returncode, 0, done.stdout)
        self.assertIn(message, done.stderr)
        self.assertEqual(list(self.out.iterdir()), [])
        self.assertEqual(list(self.tmp.iterdir()), [], "the work folder was not removed")
        self.assertIn("nothing was left in OUT", done.stderr)

    def replace_timing_release(self, entry, manifest=None):
        tag = tr.tag_of(entry)
        shutil.rmtree(self.rel / tag)
        key = self.keys / "key.pem"
        public = base64.b64decode((self.releases / tr.tag_of(FIRST) / "pack-signing-public-key.b64").read_bytes())
        support.write_timing_release(self.rel / tag, entry, key, public, manifest)

    def catalogue(self):
        done = self.run_script()
        self.assertEqual(done.returncode, 0, done.stderr)
        return json.loads((self.out / "catalogue.json").read_text(encoding="utf-8"))

    def test_the_catalogue_of_format_2(self):
        document = self.catalogue()
        self.assertEqual(sorted(p.name for p in self.out.iterdir()), ["catalogue.json", "to-sign.txt"])
        self.assertEqual((self.out / "to-sign.txt").read_text(), "catalogue.json\n")
        self.assertEqual(list(self.tmp.iterdir()), [])
        self.assertEqual((document["format"], document["format_version"], document["date"]), ("holyquran-catalogue", 2, "2026-01-03"))
        kinds = sorted((p["id"], p["kind"]) for p in document["packs"])
        self.assertEqual(len(kinds), 4 + len(TIMINGS) + len(TAFSIRS))
        self.assertEqual([k for k in kinds if k[1] == "tafsir"], sorted((e["id"], "tafsir") for e in TAFSIRS))
        self.assertEqual([k for k in kinds if k[1] == "timing"], sorted((tr.pack_id_of(e), "timing") for e in TIMINGS))
        self.assertEqual([p["id"] for p in document["packs"]], sorted(p["id"] for p in document["packs"]))

    def test_word_timing_is_true_exactly_when_there_is_a_timing_pack(self):
        document = self.catalogue()
        for recitation in document["recitations"]:
            entry = TIMED.get(recitation["pack"])
            self.assertEqual(recitation["timing_pack"], tr.pack_id_of(entry) if entry else None, recitation["id"])
            self.assertEqual(recitation["word_timing"], entry is not None, recitation["id"])
        self.assertEqual(sorted(r["id"] for r in document["recitations"] if r["word_timing"]), sorted(TIMED))

    def test_a_timing_pack_entry_is_read_from_its_release(self):
        document = self.catalogue()
        entry = FIRST
        pack = next(p for p in document["packs"] if p["id"] == tr.pack_id_of(entry))
        manifest, database, _ = tr.release_names(pack["id"], 1)
        release = self.rel / tr.tag_of(entry)
        tag = tr.tag_of(entry)
        self.assertEqual(pack["manifest"]["url"], "%s/%s/%s" % (PUBLIC, tag, manifest))
        self.assertEqual(pack["signature"], "%s/%s/%s.sig" % (PUBLIC, tag, manifest))
        self.assertEqual(pack["files"][0]["url"], "%s/%s/%s" % (PUBLIC, tag, database))
        self.assertEqual(pack["manifest"]["sha256"], hashlib.sha256((release / manifest).read_bytes()).hexdigest())
        self.assertEqual(pack["files"][0]["sha256"], hashlib.sha256((release / database).read_bytes()).hexdigest())
        self.assertEqual((pack["kind"], pack["role"], pack["source"], pack["version"]), ("timing", None, "quran-align", 1))
        self.assertEqual(pack["title"], rr.entry_of_folder(entry["folder"])["credit"])
        self.assertEqual(pack["changes"], "Synthetic first version")

    def test_a_tafsir_pack_entry_is_read_from_its_release_and_its_pack(self):
        document = self.catalogue()
        release = self.rel / BOOK_TAG
        pack = next(p for p in document["packs"] if p["id"] == BOOK["id"])
        manifest = json.loads((release / BOOK_MANIFEST).read_bytes())
        self.assertEqual(pack["manifest"]["url"], "%s/%s/%s" % (PUBLIC, BOOK_TAG, BOOK_MANIFEST))
        self.assertEqual(pack["signature"], "%s/%s/%s.sig" % (PUBLIC, BOOK_TAG, BOOK_MANIFEST))
        self.assertEqual(pack["files"], [{
            "name": "tafsir.sqlite", "url": "%s/%s/%s" % (PUBLIC, BOOK_TAG, BOOK_DATABASE),
            "bytes": (release / BOOK_DATABASE).stat().st_size,
            "sha256": hashlib.sha256((release / BOOK_DATABASE).read_bytes()).hexdigest(),
        }])
        self.assertEqual(pack["manifest"]["sha256"], hashlib.sha256((release / BOOK_MANIFEST).read_bytes()).hexdigest())
        self.assertEqual((pack["kind"], pack["version"], pack["role"]), ("tafsir", 1, None))
        self.assertEqual(pack["source"], manifest["sources"][0]["name"])
        self.assertEqual(pack["changes"], manifest["changelog"][0]["summary"])
        database = sqlite3.connect("file:%s?mode=ro" % (release / BOOK_DATABASE), uri=True)
        self.addCleanup(database.close)
        self.assertEqual(pack["title"], database.execute("SELECT title FROM book").fetchone()[0])

    def test_no_tafsir_pack_is_listed_or_fetched_while_in_catalogue_is_false(self):
        for entry in TAFSIRS:
            shutil.rmtree(self.rel / tfr.tag_of(entry))
        listed = json.loads(self.tafsirs.read_text(encoding="utf-8"))
        self.tafsirs.write_text(json.dumps(dict(listed, in_catalogue=False)), encoding="utf-8")
        done = self.run_script()
        self.assertEqual(done.returncode, 0, done.stderr)
        document = json.loads((self.out / "catalogue.json").read_text(encoding="utf-8"))
        self.assertEqual([p["id"] for p in document["packs"] if p["kind"] == "tafsir"], [])
        self.assertEqual(len(document["packs"]), 4 + len(TIMINGS))

    def test_the_tafsirs_stand_in_is_for_the_dry_run_only(self):
        env = {"PATH": os.environ["PATH"], "HOME": str(self.root), "TMPDIR": str(self.tmp),
               "CATALOGUE_DRY_TAFSIRS": str(self.tafsirs)}
        done = subprocess.run(["bash", str(SCRIPT), str(self.out)], cwd=ROOT, env=env, capture_output=True, text=True,
                              timeout=60)
        self.assertIn("CATALOGUE_DRY_TAFSIRS is for the dry run only", done.stderr)
        self.assertEqual(list(self.tmp.iterdir()), [])

    def test_no_tafsir_pack_has_a_role_while_first_use_tafsir_is_null(self):
        self.assertIsNone(json.loads(self.tafsirs.read_text(encoding="utf-8"))["first_use_tafsir"])
        self.assertEqual([p["id"] for p in self.catalogue()["packs"] if p["role"] is not None], [])

    def test_a_tafsir_manifest_whose_signature_fails_is_refused(self):
        signature = self.rel / BOOK_TAG / (BOOK_MANIFEST + ".sig")
        signature.write_bytes(bytes(64))
        self.assert_stopped(self.run_script(), "%s does not verify against the app's key" % BOOK_MANIFEST)

    def test_a_tafsir_manifest_changed_after_signing_is_refused(self):
        manifest = self.rel / BOOK_TAG / BOOK_MANIFEST
        manifest.write_bytes(manifest.read_bytes().replace(b'"Synthetic pack"', b'"Synthetic pack 2"'))
        self.assert_stopped(self.run_script(), "%s does not verify against the app's key" % BOOK_MANIFEST)

    def test_a_tafsir_release_of_another_book_is_refused(self):
        other = TAFSIRS[1]
        shutil.rmtree(self.rel / BOOK_TAG)
        shutil.copytree(self.rel / tfr.tag_of(other), self.rel / BOOK_TAG)
        manifest, database = tfr.release_names(other["id"], 1)
        for name, wanted in ((manifest, BOOK_MANIFEST), (manifest + ".sig", BOOK_MANIFEST + ".sig"),
                             (database, BOOK_DATABASE)):
            (self.rel / BOOK_TAG / name).rename(self.rel / BOOK_TAG / wanted)
        sums = self.rel / BOOK_TAG / "SHA256SUMS"
        sums.write_text(sums.read_text().replace(other["id"], BOOK["id"]))
        self.assert_stopped(self.run_script(), "is not the format 2 tafsir pack %s 1" % BOOK["id"])

    def test_a_missing_tafsir_release_stops_the_build(self):
        shutil.rmtree(self.rel / BOOK_TAG)
        self.assert_stopped(self.run_script(), "a tafsir Release is missing")

    def test_first_use_tafsir_puts_the_role_on_that_pack_only(self):
        work = self.root / "work"
        for entry in TAFSIRS:
            pack = work / "packs" / entry["id"] / "1"
            pack.mkdir(parents=True)
            manifest, database = tfr.release_names(entry["id"], 1)
            shutil.copyfile(self.rel / tfr.tag_of(entry) / manifest, pack / "manifest.json")
            shutil.copyfile(self.rel / tfr.tag_of(entry) / database, pack / "tafsir.sqlite")
        listed = json.loads(self.tafsirs.read_text(encoding="utf-8"))
        chosen = TAFSIRS[-1]["id"]
        listed["first_use_tafsir"] = chosen
        path = self.root / "tafsirs.json"
        path.write_text(json.dumps(listed), encoding="utf-8")
        packs = c2.description(str(work), "2026-01-03", tafsirs=str(path))["packs"]
        roles = {p["dir"]: p["role"] for p in packs if p["dir"].startswith("packs/tafsir-")}
        self.assertEqual(roles, {"packs/%s/1" % e["id"]: "first-use-tafsir" if e["id"] == chosen else None for e in TAFSIRS})
        listed["first_use_tafsir"] = "tafsir-ziydia-1"
        path.write_text(json.dumps(listed), encoding="utf-8")
        with self.assertRaises(rr.ReleaseError):
            c2.description(str(work), "2026-01-03", tafsirs=str(path))

    def test_the_four_recitation_packs_are_those_of_format_1(self):
        document = self.catalogue()
        recitations = [p for p in document["packs"] if p["kind"] == "recitation"]
        self.assertEqual(sorted(p["id"] for p in recitations), sorted(e["pack"] for e in rr.read_catalogue()))

    def test_the_same_releases_give_the_same_catalogue(self):
        self.catalogue()
        other = self.root / "other"
        self.assertEqual(self.run_script(str(other)).returncode, 0)
        self.assertEqual((self.out / "catalogue.json").read_bytes(), (other / "catalogue.json").read_bytes())

    def test_a_timing_pack_bound_to_another_recitation_pack_is_refused(self):
        manifest = support.timing_manifest(FIRST, recitation_pack={"id": "abdulbasit-murattal", "version": 1})
        self.replace_timing_release(FIRST, manifest)
        self.assert_stopped(self.run_script(), "the timing pack's recitation_pack is not %s" % FIRST["recitation_pack"]["id"])

    def test_a_timing_pack_bound_to_another_version_is_refused(self):
        manifest = support.timing_manifest(FIRST, recitation_pack={"id": FIRST["recitation_pack"]["id"], "version": 2})
        self.replace_timing_release(FIRST, manifest)
        self.assert_stopped(self.run_script(), "bound to another version")

    def test_a_manifest_that_is_not_a_timing_pack_of_that_id_is_refused(self):
        for change in ({"kind": "recitation"}, {"format_version": 3}, {"id": "other-timing"}, {"version": 2}):
            self.replace_timing_release(FIRST, support.timing_manifest(FIRST, **change))
            self.assert_stopped(self.run_script(), "is not the format 4 timing pack")
            shutil.rmtree(self.out)

    def test_a_timing_database_that_is_not_the_manifests_is_refused(self):
        database = self.rel / tr.tag_of(FIRST) / tr.release_names(tr.pack_id_of(FIRST), 1)[1]
        database.write_bytes(database.read_bytes() + b"x")
        sums = self.rel / tr.tag_of(FIRST) / "SHA256SUMS"
        sums.write_text(sums.read_text().replace(hashlib.sha256(support.DATABASE).hexdigest(), hashlib.sha256(database.read_bytes()).hexdigest()))
        self.assert_stopped(self.run_script(), "timing.sqlite is not what the manifest records")

    def test_a_manifest_signed_by_another_key_is_refused(self):
        signature = self.rel / tr.tag_of(FIRST) / (FIRST_TIMING_MANIFEST + ".sig")
        signature.write_bytes(bytes(64))
        self.assert_stopped(self.run_script(), "does not verify against the app's key")

    def test_a_release_key_the_app_does_not_hold_is_refused(self):
        self.keys_file.write_text(
            "const List<List<int>> manifestPublicKeys = [\n  [%s],\n];\n" % ",".join(["7"] * 32), encoding="ascii"
        )
        self.assert_stopped(self.run_script(), "is not one the app holds")

    def test_a_missing_timing_release_stops_the_build(self):
        shutil.rmtree(self.rel / tr.tag_of(FIRST))
        self.assert_stopped(self.run_script(), "a timing Release is missing")

    def test_sums_that_do_not_match_stop_the_build(self):
        sums = self.rel / tr.tag_of(FIRST) / "SHA256SUMS"
        sums.write_text(sums.read_text().replace("a", "b", 1).replace("0", "1", 1))
        done = self.run_script()
        self.assertNotEqual(done.returncode, 0)
        self.assertIn("a timing Release is missing", done.stderr)

    def test_out_that_is_not_empty_and_usage(self):
        self.out.mkdir()
        (self.out / "x").write_bytes(b"")
        done = self.run_script()
        self.assertIn("OUT is not empty", done.stderr)
        self.assertEqual([p.name for p in self.out.iterdir()], ["x"])
        self.assertIn("usage", self.run_script("a", "b").stderr)


class VerifyTest(unittest.TestCase):
    """The format-2 rules on a small catalogue made by hand."""

    def document(self):
        def pack(pack_id, kind):
            return {
                "id": pack_id, "kind": kind, "version": 1, "title": "t",
                "manifest": {"url": "u", "bytes": 1, "sha256": "0" * 64}, "signature": None,
                "files": [], "source": "s", "changes": "c", "role": None,
            }

        recitation = {
            "id": "r", "reciter": "x", "riwaya": "hafs", "style": "y", "unit": "ayah", "qualities": [64], "pack": "r",
            "timing_pack": "r-timing", "rights_complete": True, "word_timing": True,
        }
        return {
            "format": "holyquran-catalogue", "format_version": 2, "date": "2026-01-03",
            "packs": [pack("r", "recitation"), pack("r-timing", "timing")], "recitations": [recitation],
        }

    def problems(self, document):
        return c2.verify(json.dumps(document).encode("utf-8"))

    def test_a_catalogue_that_follows_the_rules(self):
        self.assertEqual(self.problems(self.document()), [])

    def test_word_timing_must_follow_timing_pack(self):
        document = self.document()
        document["recitations"][0]["word_timing"] = False
        self.assertTrue(any("exactly when" in p for p in self.problems(document)))
        document = self.document()
        document["recitations"][0]["timing_pack"] = None
        self.assertTrue(any("exactly when" in p for p in self.problems(document)))
        document["recitations"][0]["word_timing"] = False
        self.assertEqual(self.problems(document)[0], "timing pack r-timing belongs to no recitation")

    def test_timing_pack_must_be_a_timing_pack_of_the_catalogue(self):
        document = self.document()
        document["recitations"][0]["timing_pack"] = "r"
        self.assertTrue(any("not the id of a timing pack" in p for p in self.problems(document)))
        document["recitations"][0]["timing_pack"] = "absent"
        self.assertTrue(any("not the id of a timing pack" in p for p in self.problems(document)))

    def test_a_timing_pack_cannot_be_shared(self):
        document = self.document()
        document["recitations"].append(dict(document["recitations"][0], id="s"))
        self.assertTrue(any("shared" in p for p in self.problems(document)))

    def test_a_role_only_on_one_tafsir_pack(self):
        document = self.document()
        document["packs"].append(dict(document["packs"][0], id="t", kind="tafsir", role="first-use-tafsir"))
        self.assertEqual(self.problems(document), [])
        document["packs"].append(dict(document["packs"][-1], id="u"))
        self.assertIn("more than one pack has a role", self.problems(document))
        document = self.document()
        document["packs"][0]["role"] = "first-use-tafsir"
        self.assertTrue(any("role is neither null" in p for p in self.problems(document)))

    def test_format_1_is_not_format_2(self):
        document = self.document()
        document["format_version"] = 1
        self.assertTrue(any("format 2" in p for p in self.problems(document)))

    def test_a_recitation_without_timing_pack_key(self):
        document = self.document()
        del document["recitations"][0]["timing_pack"]
        self.assertTrue(any("exactly its keys" in p for p in self.problems(document)))

    def test_bind_refuses_another_pack_or_version(self):
        recitation = {"pack": "r"}
        c2.bind({"recitation_pack": {"id": "r", "version": 1}}, recitation, 1, "w")
        for manifest in ({"recitation_pack": {"id": "s", "version": 1}}, {"recitation_pack": {"id": "r", "version": 2}},
                         {"recitation_pack": "r"}, {}):
            with self.assertRaises(rr.ReleaseError):
                c2.bind(manifest, recitation, 1, "w")


if __name__ == "__main__":
    unittest.main()
