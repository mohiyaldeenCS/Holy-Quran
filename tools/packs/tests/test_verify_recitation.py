"""The independent verifier of a recitation pack: a sound pack, then one fault at a time."""

from __future__ import annotations

import hashlib
import io
import json
import shutil
import sqlite3
import tempfile
import unittest
from pathlib import Path

from hqpack import cli
from hqpack.ayah_counts import read_ayah_counts
from hqpack.verify_recitation import verify_recitation_pack
from tests import recitation_factory as rf
from tests.test_recitation_build import run_cli

COUNTS = {1: 3, 2: 2, 3: 4}


class _Case(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        work = rf.Work(Path(temporary.name))
        code, out, err = run_cli(*work.args())
        self.assertEqual(code, 0, out + err)
        self.work = work
        self.pack = work.pack

    def problems(self):
        report = verify_recitation_pack(self.pack, COUNTS)
        for problem in report.problems:
            self.assertTrue(problem.isascii(), problem)
            self.assertNotIn(rf.RECITER, problem)
        return report.problems

    def assert_problem(self, expected):
        problems = self.problems()
        self.assertTrue(any(expected in p for p in problems), "%r not in %r" % (expected, problems))

    def edit(self, *statements, files=None):
        """Runs SQL on recitation.sqlite, then makes the manifest agree with it, so that only the fault under test shows."""
        path = self.pack / "recitation.sqlite"
        db = sqlite3.connect(path, isolation_level=None)
        for statement in statements:
            db.execute(statement)
        count = db.execute("SELECT count(*) FROM file").fetchone()[0]
        db.close()
        manifest = self.manifest()
        data = path.read_bytes()
        manifest["files"][0] = {"name": "recitation.sqlite", "sha256": hashlib.sha256(data).hexdigest(), "bytes": len(data)}
        manifest["counts"]["files"] = count if files is None else files
        self.write_manifest(manifest)

    def manifest(self):
        return json.loads((self.pack / "manifest.json").read_bytes())

    def write_manifest(self, manifest):
        (self.pack / "manifest.json").write_bytes((json.dumps(manifest, indent=2) + "\n").encode())


class SoundPackTest(_Case):
    def test_a_built_pack_has_no_problem(self):
        report = verify_recitation_pack(self.pack, COUNTS)
        self.assertEqual((report.problems, report.counts, report.signed), ([], {"files": 9}, False))

    def test_the_command_verifies_it(self):
        code, out, err = run_cli("verify", self.pack, "--ayah-counts", self.work.counts)
        self.assertEqual((code, err), (0, ""))
        self.assertIn("counts files 9", out)
        self.assertIn("verified", out)

    def test_the_command_needs_the_counts_and_refuses_text_pack_options(self):
        self.assertEqual(run_cli("verify", self.pack)[0], cli.EX_USAGE)
        for flag in ("--font", "--mark-table", "--table"):
            code, _, err = run_cli("verify", self.pack, "--ayah-counts", self.work.counts, flag, self.work.counts)
            self.assertEqual(code, cli.EX_USAGE, flag)
            self.assertIn("not for a recitation pack", err)

    def test_the_command_reports_a_problem_with_exit_65(self):
        self.edit("UPDATE file SET bytes = 0 WHERE path = '001001.mp3'")
        code, out, _ = run_cli("verify", self.pack, "--ayah-counts", self.work.counts)
        self.assertEqual(code, cli.EX_DATAERR)
        self.assertIn("problem: file 001001.mp3: bytes 0 is not positive", out)
        self.assertIn("1 problems", out)


class ManifestFaultTest(_Case):
    def test_a_wrong_total(self):
        manifest = self.manifest()
        manifest["counts"]["files"] = 8
        self.write_manifest(manifest)
        self.assert_problem("counts.files is 8; the file table holds 9")

    def test_a_file_hash_that_is_not_the_files(self):
        data = bytearray((self.pack / "recitation.sqlite").read_bytes())
        data[-1] ^= 1
        (self.pack / "recitation.sqlite").write_bytes(bytes(data))
        self.assertTrue(self.problems())

    def test_unknown_and_missing_fields_and_other_kinds(self):
        for change, expected in (
            (lambda m: m.update(edition="x"), "manifest has unknown field edition"),
            (lambda m: m.pop("counts"), "manifest lacks field counts"),
            (lambda m: m.update(kind="tafsir"), "manifest.kind is not recitation"),
            (lambda m: m.update(riwaya=None), "riwaya of a recitation pack is null"),
            (lambda m: m.update(format_version=1), "manifest.format_version is not 2"),
            (lambda m: m["counts"].update(files=0), "manifest.counts.files is not positive"),
            (lambda m: m["counts"].update(passages=1), "has unknown field passages"),
            (lambda m: m["sources"][0].update(role="tafsir"), "is not recitation"),
            (lambda m: m["files"][0].update(name="text.sqlite"), "is not exactly recitation.sqlite"),
        ):
            with self.subTest(expected=expected):
                original = self.manifest()
                manifest = json.loads(json.dumps(original))
                change(manifest)
                self.write_manifest(manifest)
                self.assert_problem(expected)
                self.write_manifest(original)

    def test_the_directory_names_must_be_the_id_and_version(self):
        moved = self.pack.parent.parent / "other-id"
        shutil.move(str(self.pack.parent), str(moved))
        self.pack = moved / "1"
        self.assert_problem("manifest.id is not the name of the directory")

    def test_an_unexpected_entry_in_the_directory(self):
        (self.pack / "audio.mp3").write_bytes(b"x")
        self.assert_problem("unexpected entry audio.mp3")


class DatabaseFaultTest(_Case):
    def test_rows_that_break_a_rule(self):
        cases = (
            ("UPDATE file SET bytes = 0 WHERE path = '001001.mp3'", "bytes 0 is not positive"),
            ("UPDATE file SET sha256 = 'ABC' WHERE path = '001001.mp3'", "sha256 is not lowercase hex SHA-256"),
            ("UPDATE file SET sha256 = upper(sha256) WHERE path = '001001.mp3'", "sha256 is not lowercase hex SHA-256"),
            ("UPDATE file SET duration_ms = 0 WHERE path = '001001.mp3'", "duration_ms 0 is not positive"),
            ("UPDATE file SET path = '../001001.mp3' WHERE path = '001001.mp3'", "the path is not segments"),
            ("UPDATE file SET path = 'a b.mp3' WHERE path = '001001.mp3'", "the path is not segments"),
            ("UPDATE file SET path = '/001001.mp3' WHERE path = '001001.mp3'", "the path is not segments"),
            ("UPDATE file SET surah = 9 WHERE path = '001001.mp3'", "surah is not a surah of the ayah counts"),
            ("UPDATE file SET ayah = 4 WHERE path = '001001.mp3'", "ayah is not an ayah of surah 1 (1 to 3)"),
            ("UPDATE file SET ayah = NULL WHERE path = '001001.mp3'", "ayah is not an ayah of surah 1"),
            ("UPDATE file SET part = 'surah' WHERE path = '001001.mp3'", "a file of part surah in a recitation of unit ayah"),
            ("UPDATE recitation SET unit = 'surah'", "a file of part ayah in a recitation of unit surah"),
            ("UPDATE recitation SET base_url = 'http://audio.example.test/x/'", "recitation.base_url is not an https URL"),
            ("UPDATE recitation SET base_url = 'https://audio.example.test/x'", "recitation.base_url does not end with /"),
            ("UPDATE recitation SET base_url = 'https://audio.example.test/x/?q=1'", "recitation.base_url has a query or fragment"),
            ("UPDATE recitation SET reciter = ''", "recitation.reciter is empty"),
            ("UPDATE recitation SET style = char(65279) || 'x'", "recitation.style holds U+FEFF"),
        )
        for statement, expected in cases:
            with self.subTest(statement=statement):
                self.setUp()
                self.edit(statement)
                self.assert_problem(expected)

    def test_a_missing_ayah_at_a_quality(self):
        self.edit("DELETE FROM file WHERE path = '003004.mp3'")
        self.assert_problem("quality 8 lacks 1 of the 9 ayat, the first being 3:4")

    def test_a_quality_with_only_surah_files_still_lacks_every_ayah(self):
        self.edit("INSERT INTO file VALUES (16, 'surah', 1, NULL, 'q16/001.mp3', 5, '%s', NULL)" % ("0" * 64))
        self.assert_problem("quality 16 lacks 9 of the 9 ayat, the first being 1:1")

    def test_a_second_quality_must_cover_everything_too(self):
        self.edit("INSERT INTO file SELECT 16, part, surah, ayah, 'q16/' || path, bytes, sha256, NULL FROM file WHERE surah = 1")
        self.assert_problem("quality 16 lacks 6 of the 9 ayat, the first being 2:1")

    def test_two_basmala_files_at_one_quality(self):
        self.edit(
            "INSERT INTO file VALUES (8, 'basmala', NULL, NULL, 'b1.mp3', 5, '%s', NULL)" % ("a" * 64),
            "INSERT INTO file VALUES (8, 'basmala', NULL, NULL, 'b2.mp3', 5, '%s', NULL)" % ("a" * 64),
        )
        self.assert_problem("a second basmala file at quality 8")

    def test_a_basmala_with_an_address(self):
        self.edit("INSERT INTO file VALUES (8, 'istiadha', 1, NULL, 'i.mp3', 5, '%s', NULL)" % ("a" * 64))
        self.assert_problem("the istiadha file has a surah or ayah")

    def test_a_basmala_and_an_istiadha_are_allowed_beside_the_ayat(self):
        self.edit(
            "INSERT INTO file VALUES (8, 'basmala', NULL, NULL, 'b.mp3', 5, '%s', NULL)" % ("a" * 64),
            "INSERT INTO file VALUES (8, 'istiadha', NULL, NULL, 'i.mp3', 5, '%s', NULL)" % ("b" * 64),
        )
        self.assertEqual(self.problems(), [])

    def test_a_second_recitation_row(self):
        self.edit("INSERT INTO recitation SELECT * FROM recitation")
        self.assert_problem("the recitation table holds 2 rows, not 1")

    def test_a_schema_that_is_not_the_formats(self):
        for statements, expected in (
            (["CREATE TABLE extra (x INTEGER) STRICT"], "the tables are recitation, file, extra"),
            (["CREATE INDEX extra_index ON file (bytes)"], "holds the index extra_index"),
            (["ALTER TABLE file ADD COLUMN note TEXT"], "table file has 9 columns, not 8"),
        ):
            with self.subTest(statements=statements):
                self.setUp()
                self.edit(*statements)
                self.assert_problem(expected)

    def test_a_database_with_another_user_version(self):
        self.edit("PRAGMA user_version = 1")
        self.assertTrue(any("user_version" in p for p in self.problems()), self.problems())


class CommandCountsTest(_Case):
    def test_the_counts_file_is_read_strictly(self):
        bad = self.work.root / "bad.json"
        bad.write_bytes(self.work.counts.read_bytes().replace(b'"total": 9', b'"total": 10'))
        code, _, err = run_cli("verify", self.pack, "--ayah-counts", bad)
        self.assertEqual(code, cli.EX_DATAERR)
        self.assertIn("total is not the sum", err)
        self.assertEqual(read_ayah_counts(self.work.counts.read_bytes()), COUNTS)


if __name__ == "__main__":
    unittest.main()
