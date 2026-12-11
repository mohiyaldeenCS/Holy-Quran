"""The `catalogue` and `verify-catalogue` commands on synthetic built packs."""

from __future__ import annotations

import copy
import hashlib
import json
import tempfile
import unittest
from pathlib import Path

from hqpack import cli
from hqpack.verify_catalogue import verify_catalogue
from tests import recitation_factory as rf
from tests import tafsir_pack_factory
from tests.test_recitation_build import run_cli

HOST = "https://downloads.example.test/release/"
RECITATION = "synthetic-recitation"
TAFSIR = "synthetic-tafsir"


def listing(pack_id, directory, files, *, signature=False, role=None, title=None):
    return {
        "dir": str(directory),
        "manifest_url": HOST + pack_id + "-manifest.json",
        "signature_url": HOST + pack_id + "-manifest.json.sig" if signature else None,
        "file_urls": {name: HOST + pack_id + "-" + name for name in files},
        "title": title or "Synthetic title of " + pack_id,
        "source": "Synthetic source of " + pack_id,
        "role": role,
    }


class _Case(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        self.work = rf.Work(self.root)
        self.assertEqual(run_cli(*self.work.args())[0], 0)
        self.recitation_dir = self.work.pack
        self.tafsir_dir = tafsir_pack_factory.write_pack(self.root / "tafsir-out", pack_id=TAFSIR)
        self.config_path = self.root / "catalogue-description.json"
        self.catalogue = self.root / "catalogue.json"

    def description(self):
        return {
            "date": "2026-03-04",
            "packs": [
                listing(TAFSIR, self.tafsir_dir, ["tafsir.sqlite"], role="first-use-tafsir"),
                listing(RECITATION, self.recitation_dir, ["recitation.sqlite"]),
            ],
            "recitations": [{"id": "synthetic-reciter-style", "pack": RECITATION, "rights_complete": True, "word_timing": False}],
        }

    def run_catalogue(self, description=None, out=None):
        self.config_path.write_text(json.dumps(self.description() if description is None else description), encoding="utf-8")
        return run_cli("catalogue", "--config", self.config_path, "--out", out or self.catalogue)

    def built(self):
        code, out, err = self.run_catalogue()
        self.assertEqual((code, err), (0, ""), out)
        return json.loads(self.catalogue.read_bytes())


class BuildTest(_Case):
    def test_writes_the_format_with_everything_read_from_the_packs(self):
        catalogue = self.built()
        self.assertEqual(list(catalogue), ["format", "format_version", "date", "packs", "recitations"])
        self.assertEqual((catalogue["format"], catalogue["format_version"], catalogue["date"]), ("holyquran-catalogue", 1, "2026-03-04"))
        self.assertEqual([p["id"] for p in catalogue["packs"]], [RECITATION, TAFSIR])
        recitation, tafsir = catalogue["packs"]
        self.assertEqual(
            list(recitation),
            ["id", "kind", "version", "title", "manifest", "signature", "files", "source", "changes", "role"],
        )
        manifest_bytes = (self.recitation_dir / "manifest.json").read_bytes()
        self.assertEqual(recitation["manifest"], {"url": HOST + RECITATION + "-manifest.json", "bytes": len(manifest_bytes), "sha256": hashlib.sha256(manifest_bytes).hexdigest()})
        manifest = json.loads(manifest_bytes)
        listed = manifest["files"][0]
        self.assertEqual(
            recitation["files"],
            [{"name": "recitation.sqlite", "url": HOST + RECITATION + "-recitation.sqlite", "bytes": listed["bytes"], "sha256": listed["sha256"]}],
        )
        self.assertEqual((recitation["kind"], recitation["version"], recitation["signature"], recitation["role"]), ("recitation", 1, None, None))
        self.assertEqual(recitation["changes"], "Synthetic first version")
        self.assertEqual((tafsir["kind"], tafsir["role"], tafsir["changes"]), ("tafsir", "first-use-tafsir", "Synthetic pack"))
        self.assertEqual(
            catalogue["recitations"],
            [
                {
                    "id": "synthetic-reciter-style",
                    "reciter": rf.RECITER,
                    "riwaya": "hafs",
                    "style": rf.STYLE,
                    "unit": "ayah",
                    "qualities": [8],
                    "pack": RECITATION,
                    "rights_complete": True,
                    "word_timing": False,
                }
            ],
        )

    def test_the_bytes_are_utf8_without_bom_two_space_indent_and_a_final_line_break(self):
        self.built()
        data = self.catalogue.read_bytes()
        self.assertFalse(data.startswith(b"\xef\xbb\xbf"))
        self.assertTrue(data.endswith(b"}\n"))
        self.assertIn(b'\n  "format": "holyquran-catalogue",\n', data)

    def test_the_same_input_gives_the_same_bytes_whatever_the_order(self):
        self.built()
        first = self.catalogue.read_bytes()
        description = self.description()
        description["packs"].reverse()
        other = self.root / "other-catalogue.json"
        self.assertEqual(self.run_catalogue(description, other)[0], 0)
        self.assertEqual(other.read_bytes(), first)

    def test_it_verifies_with_the_command_and_against_the_packs(self):
        self.built()
        code, out, err = run_cli("verify-catalogue", self.catalogue)
        self.assertEqual((code, err, out), (0, "", "verified\n"))
        packs = self.root / "packs"
        packs.mkdir()
        (packs / RECITATION).symlink_to(self.recitation_dir.parent)
        (packs / TAFSIR).symlink_to(self.tafsir_dir.parent)
        code, out, err = run_cli("verify-catalogue", self.catalogue, "--packs", packs)
        self.assertEqual((code, err, out), (0, "", "verified\n"))

    def test_a_signed_pack_lists_its_signature(self):
        (self.recitation_dir / "manifest.json.sig").write_bytes(bytes(64))
        description = self.description()
        description["packs"][1] = listing(RECITATION, self.recitation_dir, ["recitation.sqlite"], signature=True)
        self.assertEqual(self.run_catalogue(description)[0], 0)
        self.assertEqual(json.loads(self.catalogue.read_bytes())["packs"][0]["signature"], HOST + RECITATION + "-manifest.json.sig")

    def test_an_empty_catalogue_is_valid(self):
        self.assertEqual(self.run_catalogue({"date": "2026-03-04", "packs": [], "recitations": []})[0], 0)


class RefusalTest(_Case):
    def assert_refused(self, description, expected):
        code, out, err = self.run_catalogue(description)
        self.assertEqual(code, cli.EX_DATAERR, out + err)
        self.assertIn(expected, err)
        self.assertFalse(self.catalogue.exists())

    def test_an_output_that_exists_is_not_overwritten(self):
        self.catalogue.write_bytes(b"keep")
        code, _, err = self.run_catalogue()
        self.assertEqual(code, cli.EX_DATAERR)
        self.assertIn("never overwritten", err)
        self.assertEqual(self.catalogue.read_bytes(), b"keep")

    def test_a_recitation_whose_pack_is_not_listed(self):
        description = self.description()
        description["recitations"][0]["pack"] = "other-pack"
        self.assert_refused(description, "its pack is not among the packs")

    def test_a_recitation_on_a_pack_that_is_not_a_recitation_pack(self):
        description = self.description()
        description["recitations"][0]["pack"] = TAFSIR
        self.assert_refused(description, "is not a recitation pack")

    def test_a_signature_url_without_a_signature_file_and_the_reverse(self):
        description = self.description()
        description["packs"][1] = listing(RECITATION, self.recitation_dir, ["recitation.sqlite"], signature=True)
        self.assert_refused(description, "signature_url and manifest.json.sig must go together")
        (self.recitation_dir / "manifest.json.sig").write_bytes(bytes(64))
        self.assert_refused(self.description(), "signature_url and manifest.json.sig must go together")

    def test_file_urls_that_are_not_the_manifests_files(self):
        description = self.description()
        description["packs"][1]["file_urls"] = {"other.sqlite": HOST + "x"}
        self.assert_refused(description, "file_urls does not name exactly the manifest's files")

    def test_urls_that_are_not_https(self):
        description = self.description()
        description["packs"][1]["manifest_url"] = "http://downloads.example.test/m.json"
        self.assert_refused(description, "manifest.url is not an absolute https URL")

    def test_two_recitations_on_one_pack(self):
        description = self.description()
        description["recitations"].append(dict(description["recitations"][0], id="another"))
        self.assert_refused(description, "pack is shared with another recitation")

    def test_a_role_on_a_recitation_pack_and_two_roles(self):
        description = self.description()
        description["packs"][1]["role"] = "first-use-tafsir"
        self.assert_refused(description, "role is on a pack that is not a tafsir pack")

    def test_a_pack_listed_twice(self):
        description = self.description()
        description["packs"].append(description["packs"][0])
        self.assert_refused(description, "repeats a pack id")

    def test_a_description_with_an_unknown_key_or_a_bad_date(self):
        description = self.description()
        description["extra"] = 1
        self.assert_refused(description, "the description has an unknown key extra")
        description = self.description()
        description["date"] = "2026-02-30"
        self.assert_refused(description, "date must be a real date")

    def test_a_pack_directory_that_is_not_a_pack(self):
        description = self.description()
        description["packs"][1]["dir"] = str(self.root / "nowhere")
        self.assert_refused(description, "cannot be read")


class VerifierTest(_Case):
    def setUp(self):
        super().setUp()
        self.catalogue_json = self.built()

    def problems(self, catalogue, directories=None):
        return verify_catalogue((json.dumps(catalogue, indent=2) + "\n").encode(), directories)

    def assert_problem(self, catalogue, expected, directories=None):
        problems = self.problems(catalogue, directories)
        self.assertTrue(any(expected in p for p in problems), "%r not in %r" % (expected, problems))

    def mutated(self, change):
        catalogue = copy.deepcopy(self.catalogue_json)
        change(catalogue)
        return catalogue

    def test_a_sound_catalogue_has_no_problem(self):
        self.assertEqual(self.problems(self.catalogue_json), [])

    def test_the_bytes(self):
        self.assertEqual(verify_catalogue(b"\xef\xbb\xbf{}"), ["catalogue.json begins with a byte order mark"])
        self.assertEqual(verify_catalogue(b"\xff"), ["catalogue.json is not UTF-8"])
        self.assertEqual(verify_catalogue(b'{"a": 1, "a": 2}'), ["catalogue.json repeats a key in an object"])
        self.assertTrue(verify_catalogue(b'{"a": 1.5}')[0].startswith("catalogue.json is not JSON"))
        self.assertEqual(verify_catalogue(b"[]"), ["catalogue.json is not a JSON object"])

    def test_fields_and_values(self):
        for change, expected in (
            (lambda c: c.update(extra=1), "catalogue has unknown field extra"),
            (lambda c: c.pop("date"), "catalogue lacks field date"),
            (lambda c: c.update(format="holyquran-pack"), "catalogue.format is not holyquran-catalogue"),
            (lambda c: c.update(format_version=2), "catalogue.format_version is not 1"),
            (lambda c: c.update(date="2026-13-01"), "catalogue.date is not a calendar date"),
            (lambda c: c["packs"][0].update(extra=1), "has unknown field extra"),
            (lambda c: c["packs"][0].update(id="Bad_Id"), ".id is not ^[a-z0-9][a-z0-9-]*$"),
            (lambda c: c["packs"][0].update(kind="pages"), ".kind is not text, tafsir or recitation"),
            (lambda c: c["packs"][0].update(version=0), ".version is not a positive integer"),
            (lambda c: c["packs"][0].update(title=""), ".title is not a non-empty string"),
            (lambda c: c["packs"][0]["manifest"].update(sha256="A" * 64), "manifest.sha256 is not lowercase hex"),
            (lambda c: c["packs"][0]["manifest"].update(bytes=0), "manifest.bytes is not a positive integer"),
            (lambda c: c["packs"][0]["manifest"].update(url="https://u@h.test/x"), "manifest.url is not an absolute https URL"),
            (lambda c: c["packs"][0]["manifest"].update(url="https://h.test/x#f"), "manifest.url is not an absolute https URL"),
            (lambda c: c["packs"][0].update(signature="ftp://h.test/x"), ".signature is neither null"),
            (lambda c: c["packs"][0].update(files=[]), ".files is not a non-empty list"),
            (lambda c: c["packs"][0]["files"][0].update(name="../x"), "is not a bare file name"),
            (lambda c: c["packs"][0]["files"].append(dict(c["packs"][0]["files"][0])), "repeats a file name"),
            (lambda c: c["packs"][0].update(role="other"), ".role is neither null nor first-use-tafsir"),
            (lambda c: c["recitations"][0].update(unit="juz"), ".unit is not ayah or surah"),
            (lambda c: c["recitations"][0].update(riwaya="Hafs"), ".riwaya is not"),
            (lambda c: c["recitations"][0].update(qualities=[]), ".qualities is not a non-empty rising list"),
            (lambda c: c["recitations"][0].update(qualities=[64, 64]), ".qualities is not a non-empty rising list"),
            (lambda c: c["recitations"][0].update(qualities=[128, 64]), ".qualities is not a non-empty rising list"),
            (lambda c: c["recitations"][0].update(qualities=[0]), ".qualities is not a non-empty rising list"),
            (lambda c: c["recitations"][0].update(pack="nothing"), ".pack is not the id of a pack"),
            (lambda c: c["recitations"][0].update(rights_complete="yes"), ".rights_complete is not a boolean"),
            (lambda c: c["recitations"][0].pop("word_timing"), "lacks field word_timing"),
        ):
            with self.subTest(expected=expected):
                self.assert_problem(self.mutated(change), expected)

    def test_against_the_packs_on_disk(self):
        directories = {RECITATION: self.recitation_dir, TAFSIR: self.tafsir_dir}
        self.assertEqual(self.problems(self.catalogue_json, directories), [])
        for change, expected in (
            (lambda c: c["packs"][0]["manifest"].update(sha256="0" * 64), "listed manifest size or SHA-256"),
            (lambda c: c["packs"][0]["files"][0].update(sha256="0" * 64), "listed files are not the manifest's files"),
            (lambda c: c["packs"][0].update(version=2), "listed id, kind or version is not the manifest's"),
            (lambda c: c["packs"][0].update(signature=HOST + "x.sig"), "signature and manifest.json.sig do not go together"),
            (lambda c: c["recitations"][0].update(qualities=[8, 16]), "differ from its pack's"),
            (lambda c: c["recitations"][0].update(reciter="Other"), "differ from its pack's"),
            (lambda c: c["recitations"][0].update(riwaya="warsh"), "differ from its pack's"),
        ):
            with self.subTest(expected=expected):
                self.assert_problem(self.mutated(change), expected, directories)

    def test_an_id_or_pack_that_is_a_list_or_object_is_a_problem_not_a_crash(self):
        directories = {RECITATION: self.recitation_dir, TAFSIR: self.tafsir_dir}
        for value in ([], ["x"], {"a": 1}):
            for change, expected in (
                (lambda c: c["packs"][0].update(id=value), "catalogue.packs[0].id is not"),
                (lambda c: c["recitations"][0].update(pack=value), "pack"),
            ):
                with self.subTest(value=value, expected=expected):
                    self.assert_problem(self.mutated(change), expected, directories)

    def test_a_data_file_that_is_not_the_one_listed(self):
        (self.recitation_dir / "recitation.sqlite").write_bytes(b"changed")
        problems = self.problems(self.catalogue_json, {RECITATION: self.recitation_dir, TAFSIR: self.tafsir_dir})
        self.assertTrue(any("file recitation.sqlite on disk is not the size and SHA-256" in p for p in problems), problems)

    def test_the_command_reports_problems_with_exit_65(self):
        data = json.loads(self.catalogue.read_bytes())
        data["date"] = "nonsense"
        self.catalogue.write_text(json.dumps(data), encoding="utf-8")
        code, out, _ = run_cli("verify-catalogue", self.catalogue)
        self.assertEqual(code, cli.EX_DATAERR)
        self.assertIn("problem: catalogue.date is not a calendar date", out)
        self.assertEqual(run_cli("verify-catalogue", self.root / "missing.json")[0], cli.EX_DATAERR)


if __name__ == "__main__":
    unittest.main()
