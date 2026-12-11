"""The independent verifier of a timing pack: a sound pack, then one fault at a time (W1b, D-221 (3))."""

from __future__ import annotations

import hashlib
import json
import shutil
import sqlite3
import subprocess
import tempfile
import unittest
from pathlib import Path

from hqpack import cli
from hqpack.verify_timing import verify_timing_pack
from tests.test_cli import _openssl_ed25519
from tests.test_recitation_build import run_cli
from tests.timing_factory import TEXT_PACK_ID, TimingCase


class _Case(TimingCase):
    def setUp(self):
        super().setUp()
        self.pack = self.build().directory

    def verify(self):
        report = verify_timing_pack(self.pack, self.text_pack, self.recitation_pack, 3)
        for problem in report.problems:
            self.assertTrue(problem.isascii(), problem)
            self.assertNotIn("Synthetic", problem)
        return report

    def problems(self):
        return self.verify().problems

    def assert_problem(self, expected):
        problems = self.problems()
        self.assertTrue(any(expected in p for p in problems), "%r not in %r" % (expected, problems))

    def manifest(self):
        return json.loads((self.pack / "manifest.json").read_bytes())

    def write_manifest(self, manifest):
        (self.pack / "manifest.json").write_bytes((json.dumps(manifest, indent=2) + "\n").encode())

    def edit(self, *statements, **counts):
        """Runs SQL on timing.sqlite, then makes the manifest agree with the file and its rows, so that only the
        fault under test shows. `counts` overrides what the manifest says of them."""
        path = self.pack / "timing.sqlite"
        db = sqlite3.connect(path, isolation_level=None)
        for statement in statements:
            db.execute(statement)
        rows, ayat = db.execute("SELECT count(*), count(DISTINCT surah * 1000 + ayah) FROM segment").fetchone() if _has_segment(db) else (1, 1)
        db.close()
        manifest = self.manifest()
        data = path.read_bytes()
        manifest["files"][0] = {"name": "timing.sqlite", "sha256": hashlib.sha256(data).hexdigest(), "bytes": len(data)}
        manifest["counts"] = {"ayat": ayat, "segments": rows, **counts}
        self.write_manifest(manifest)

    def edit_recitation(self, *statements):
        path = self.recitation_pack / "recitation.sqlite"
        db = sqlite3.connect(path, isolation_level=None)
        for statement in statements:
            db.execute(statement)
        db.close()
        manifest = json.loads((self.recitation_pack / "manifest.json").read_bytes())
        data = path.read_bytes()
        manifest["files"][0].update(sha256=hashlib.sha256(data).hexdigest(), bytes=len(data))
        (self.recitation_pack / "manifest.json").write_bytes(json.dumps(manifest).encode())


def _has_segment(db):
    return db.execute("SELECT count(*) FROM sqlite_schema WHERE name = 'segment' AND type = 'table'").fetchone()[0] == 1


class SoundPackTest(_Case):
    def test_a_built_pack_has_no_problem(self):
        report = self.verify()
        self.assertEqual((report.problems, report.counts, report.signed), ([], {"ayat": 5, "segments": 10}, False))

    def test_the_command_verifies_it(self):
        code, out, err = run_cli(*self.verify_args(self.pack))
        self.assertEqual((code, err), (0, ""))
        self.assertIn("counts ayat 5 segments 10", out)

    def test_the_command_needs_both_packs_and_refuses_other_options(self):
        self.assertEqual(run_cli("verify", self.pack)[0], cli.EX_USAGE)
        self.assertEqual(run_cli("verify", self.pack, "--text-pack", self.text_pack)[0], cli.EX_USAGE)
        for flag in ("--font", "--mark-table", "--table", "--ayah-counts"):
            code, _, err = run_cli(*self.verify_args(self.pack, flag, self.paths["table"]))
            self.assertEqual(code, cli.EX_USAGE, flag)
            self.assertIn("not for a timing pack", err)

    def test_the_pack_options_are_refused_for_every_other_kind(self):
        code, _, err = run_cli(
            "verify", self.recitation_pack, "--ayah-counts", self.recitation.counts, "--text-pack", self.text_pack
        )
        self.assertEqual(code, cli.EX_USAGE)
        self.assertIn("is for a timing pack", err)

    def test_the_command_reports_a_problem_with_exit_65(self):
        self.edit("UPDATE segment SET end_ms = start_ms WHERE surah = 1 AND ayah = 1 AND first_word = 1")
        code, out, _ = run_cli(*self.verify_args(self.pack))
        self.assertEqual(code, cli.EX_DATAERR)
        self.assertIn("problem: segment 1:1 word 1: end_ms 0 is not after start_ms 0", out)


class ManifestFaultTest(_Case):
    def test_each_fault(self):
        cases = (
            (lambda m: m.update(format_version=3), "manifest.format_version is not 4"),
            (lambda m: m.update(format_version=2), "manifest.format_version is not 4"),
            (lambda m: m.update(format="other"), "manifest.format is not holyquran-pack"),
            (lambda m: m.update(kind="recitation"), "is not timing, the only kind of format 4"),
            (lambda m: m.update(kind="text"), "is not timing, the only kind of format 4"),
            (lambda m: m.update(edition="x"), "manifest has unknown field edition"),
            (lambda m: m.update(font={}), "manifest has unknown field font"),
            (lambda m: m.update(surah_sha256={}), "manifest has unknown field surah_sha256"),
            (lambda m: m.pop("counts"), "manifest lacks field counts"),
            (lambda m: m.pop("recitation_pack"), "manifest lacks field recitation_pack"),
            (lambda m: m.pop("text_pack"), "manifest lacks field text_pack"),
            (lambda m: m.update(riwaya="warsh"), "manifest.riwaya is not hafs"),
            (lambda m: m.update(riwaya=None), "riwaya of a timing pack is null"),
            (lambda m: m["files"][0].update(name="text.sqlite"), "is not exactly timing.sqlite"),
            (lambda m: m["files"].append(dict(m["files"][0])), "is not exactly timing.sqlite"),
            (lambda m: m["counts"].update(ayat=0), "manifest.counts.ayat is not positive"),
            (lambda m: m["counts"].update(segments=0), "manifest.counts.segments is not positive"),
            (lambda m: m["counts"].update(files=1), "has unknown field files"),
            (lambda m: m["counts"].pop("ayat"), "manifest.counts lacks field ayat"),
            (lambda m: m["counts"].update(ayat=4), "counts.ayat is 4; the segment table holds 5 ayat"),
            (lambda m: m["counts"].update(segments=9), "counts.segments is 9; the segment table holds 10"),
            (lambda m: m["sources"][0].update(role="recitation"), "is not timing"),
            (lambda m: m["sources"].append(dict(m["sources"][0])), "does not hold exactly one source"),
            (lambda m: m["sources"][0].update(registry_row=7), "registry_row is not 6"),
            (lambda m: m["sources"][0].update(version="2016-11-25"), "version is not 2016-11-24"),
            (lambda m: m["sources"][0].update(trust_grade="A"), "trust_grade is not C"),
            (lambda m: m["sources"][0].update(name="other"), "name is not quran-align"),
            (lambda m: m["sources"][0].update(options={"a": 1}), "options is not null"),
            (lambda m: m["sources"][0]["licence"].update(text="MIT"), "licence.text is not CC BY 4.0"),
            (lambda m: m["sources"][0]["licence"].update(notice=None), "licence.notice is not the notice"),
            (lambda m: m["sources"][0]["licence"].update(allows_export=True), "allows_export is not false"),
        )
        for change, expected in cases:
            with self.subTest(expected=expected):
                original = self.manifest()
                manifest = json.loads(json.dumps(original))
                change(manifest)
                self.write_manifest(manifest)
                self.assert_problem(expected)
                self.write_manifest(original)
        self.assertEqual(self.problems(), [])

    def test_a_file_hash_that_is_not_the_files(self):
        data = bytearray((self.pack / "timing.sqlite").read_bytes())
        data[-1] ^= 1
        (self.pack / "timing.sqlite").write_bytes(bytes(data))
        self.assert_problem("SHA-256 differs from files[0].sha256")

    def test_the_directory_names_must_be_the_id_and_version(self):
        moved = self.pack.parent.parent / "other-id"
        shutil.move(str(self.pack.parent), str(moved))
        self.pack = moved / "1"
        self.assert_problem("manifest.id is not the name of the directory")

    def test_an_unexpected_entry_in_the_directory(self):
        (self.pack / "audio.mp3").write_bytes(b"x")
        self.assert_problem("unexpected entry audio.mp3")

    def test_a_missing_data_file_or_manifest(self):
        (self.pack / "timing.sqlite").unlink()
        self.assert_problem("timing.sqlite is missing")
        (self.pack / "manifest.json").unlink()
        self.assert_problem("manifest.json is missing")

    def test_a_font_file_is_an_unexpected_entry_of_format_4(self):
        (self.pack / "font.ttf").write_bytes(b"x")
        self.assert_problem("unexpected entry font.ttf")


class BindingTest(_Case):
    def change(self, change):
        manifest = self.manifest()
        change(manifest)
        self.write_manifest(manifest)

    def test_the_text_pack_id(self):
        self.change(lambda m: m["text_pack"].update(id="other-pack"))
        self.assert_problem("text_pack.id is not the id of the text pack")

    def test_a_surah_digest_that_is_not_the_text_packs(self):
        self.change(lambda m: m["text_pack"]["surah_sha256"].update({"2": "0" * 64}))
        self.assert_problem("text_pack.surah_sha256 is not the text pack's surah_sha256")

    def test_a_missing_or_extra_surah_digest(self):
        self.change(lambda m: m["text_pack"]["surah_sha256"].pop("3"))
        self.assert_problem("has 2 of the keys 1 to 3")
        self.change(lambda m: m["text_pack"]["surah_sha256"].update({"4": "0" * 64}))
        self.assert_problem("has unknown field 4")

    def test_a_digest_that_is_not_a_hash(self):
        self.change(lambda m: m["text_pack"]["surah_sha256"].update({"1": "ABC"}))
        self.assert_problem("is not lowercase hex SHA-256")

    def test_the_recitation_pack_id_and_version(self):
        self.change(lambda m: m["recitation_pack"].update(id="other-recitation"))
        self.assert_problem("manifest.id is not recitation_pack.id and -timing")
        self.change(lambda m: m.update(id="other-recitation-timing"))
        self.assert_problem("recitation_pack.id is not the id of the recitation pack")
        self.change(lambda m: m.update(id="synthetic-recitation-timing"))
        self.change(lambda m: m["recitation_pack"].update(id="synthetic-recitation", version=2))
        self.assert_problem("recitation_pack.version is not the version of the recitation pack")

    def test_a_riwaya_that_is_not_the_other_packs(self):
        self.edit_recitation()
        manifest = json.loads((self.recitation_pack / "manifest.json").read_bytes())
        manifest["riwaya"] = "warsh"
        (self.recitation_pack / "manifest.json").write_bytes(json.dumps(manifest).encode())
        self.assert_problem("the riwaya is not the recitation pack's")

    def test_a_text_pack_that_is_not_one(self):
        self.text_pack = self.recitation_pack
        self.assert_problem("the text pack's manifest.kind is not text")

    def test_a_text_pack_that_is_not_format_3(self):
        path = self.text_pack / "manifest.json"
        manifest = json.loads(path.read_bytes())
        manifest["format_version"] = 2
        path.write_bytes(json.dumps(manifest).encode())
        self.assert_problem("the text pack's manifest.format_version is not 3")

    def test_a_recitation_pack_that_is_not_one(self):
        self.recitation_pack = self.text_pack
        self.assert_problem("the recitation pack's manifest.kind is not recitation")

    def test_a_text_pack_whose_data_file_is_not_its_manifests(self):
        data = bytearray((self.text_pack / "text.sqlite").read_bytes())
        data[-1] ^= 1
        (self.text_pack / "text.sqlite").write_bytes(bytes(data))
        self.assert_problem("the text pack's data file differs from the hash of its manifest")

    def test_a_pack_directory_with_no_manifest(self):
        shutil.rmtree(str(self.recitation_pack))
        self.recitation_pack.mkdir()
        self.assert_problem("the recitation pack's manifest.json cannot be read")

    def test_a_recitation_pack_that_is_not_of_unit_ayah(self):
        self.edit_recitation("UPDATE recitation SET unit = 'surah'")
        self.assert_problem("the recitation pack is not of unit ayah")

    def test_an_ayah_with_no_file_in_the_recitation_pack(self):
        self.edit_recitation("DELETE FROM file WHERE surah = 3 AND ayah = 1")
        self.assert_problem("segment 3:1 word 1: the recitation pack has no file for the ayah")


class DatabaseFaultTest(_Case):
    def test_rows_that_break_a_rule(self):
        one = "surah = 1 AND ayah = 1 AND first_word = %d"
        cases = (
            ("UPDATE segment SET last_word = 2 WHERE " + one % 1, "starts at word 2, not after the previous segment's last word 2"),
            ("UPDATE segment SET start_ms = 100 WHERE " + one % 2, "start_ms 100 is before the previous segment's end_ms 500"),
            ("UPDATE segment SET start_ms = 100, end_ms = 200 WHERE " + one % 3, "is before the previous segment's end_ms"),
            ("UPDATE segment SET end_ms = start_ms WHERE " + one % 1, "end_ms 0 is not after start_ms 0"),
            ("UPDATE segment SET end_ms = 0, start_ms = 400 WHERE " + one % 1, "end_ms 0 is not after start_ms 400"),
            ("UPDATE segment SET start_ms = -1 WHERE " + one % 1, "start_ms -1 is negative"),
            ("UPDATE segment SET first_word = 0 WHERE " + one % 1, "first_word is not positive"),
            ("UPDATE segment SET first_word = 3, last_word = 2 WHERE surah = 2 AND ayah = 1", "last_word 2 is before first_word"),
            ("UPDATE segment SET last_word = 4 WHERE surah = 2 AND ayah = 1", "words 1 to 4 are not all words of the text pack"),
            ("UPDATE segment SET first_word = 9, last_word = 9 WHERE surah = 2 AND ayah = 1", "words 9 to 9 are not all words of the text pack"),
            ("UPDATE segment SET ayah = 9 WHERE surah = 3", "segment 3:9 word 1: the text pack has no such ayah"),
            ("UPDATE segment SET surah = 9 WHERE surah = 3", "segment 9:1 word 1: the text pack has no such ayah"),
        )
        for statement, expected in cases:
            with self.subTest(statement=statement):
                self.setUp()
                self.edit(statement)
                self.assert_problem(expected)

    def test_an_edit_that_breaks_no_rule_leaves_a_sound_pack(self):
        self.edit("UPDATE segment SET end_ms = end_ms + 1 WHERE surah = 3 AND ayah = 1 AND first_word = 3")
        self.assertEqual(self.problems(), [])

    def test_a_database_with_another_user_version(self):
        self.edit("PRAGMA user_version = 3")
        self.assert_problem("timing.sqlite: user_version is 3, not 4")

    def test_a_database_with_another_application_id(self):
        self.edit("PRAGMA application_id = 1")
        self.assert_problem("application_id is 1")

    def test_a_schema_that_is_not_the_formats(self):
        plain = (
            "(surah INTEGER NOT NULL, ayah INTEGER NOT NULL, first_word INTEGER NOT NULL, last_word INTEGER NOT NULL, "
            "start_ms INTEGER NOT NULL, end_ms INTEGER NOT NULL, PRIMARY KEY (surah, ayah, first_word))"
        )
        for statements, expected in (
            (["CREATE TABLE extra (x INTEGER) STRICT"], "the tables are segment, extra, not segment"),
            (["CREATE INDEX extra_index ON segment (end_ms)"], "holds the index extra_index"),
            (["ALTER TABLE segment ADD COLUMN note INTEGER"], "the columns of segment are not those of format 4"),
            (["DROP TABLE segment", "CREATE TABLE segment " + plain + " WITHOUT ROWID"], "table segment is not STRICT"),
            (["DROP TABLE segment", "CREATE TABLE segment " + plain + " STRICT"], "table segment is not WITHOUT ROWID"),
            (
                ["DROP TABLE segment", "CREATE TABLE segment " + plain[:-1] + ", CHECK (end_ms > start_ms)) STRICT, WITHOUT ROWID"],
                "table segment is not created as format 4 gives it",
            ),
            (["DROP TABLE segment", "CREATE TABLE other " + plain + " STRICT, WITHOUT ROWID"], "the tables are other, not segment"),
        ):
            with self.subTest(statements=statements):
                self.setUp()
                self.edit(*statements, ayat=1, segments=1)
                self.assert_problem(expected)


@unittest.skipUnless(_openssl_ed25519(), "needs OpenSSL with Ed25519")
class SignTest(_Case):
    def keys(self):
        private, public = self.work / "k.pem", self.work / "k.pub.pem"
        for argv in (
            ["openssl", "genpkey", "-algorithm", "ed25519", "-out", str(private)],
            ["openssl", "pkey", "-in", str(private), "-pubout", "-out", str(public)],
        ):
            subprocess.run(argv, check=True, capture_output=True)
        return private, public

    def test_sign_then_verify_signature(self):
        private, public = self.keys()
        code, out, _ = run_cli(
            "sign", self.pack, "--key", private, "--text-pack", self.text_pack, "--recitation-pack", self.recitation_pack
        )
        self.assertEqual(code, 0, out)
        self.assertEqual(len((self.pack / "manifest.json.sig").read_bytes()), 64)
        self.assertEqual(run_cli("verify-signature", self.pack, "--public-key", public)[0], 0)
        self.assertEqual(self.problems(), [])

    def test_sign_needs_both_packs(self):
        private, _ = self.keys()
        self.assertEqual(run_cli("sign", self.pack, "--key", private)[0], cli.EX_USAGE)
        self.assertFalse((self.pack / "manifest.json.sig").exists())

    def test_a_pack_that_does_not_verify_is_not_signed(self):
        self.edit("UPDATE segment SET end_ms = start_ms WHERE surah = 1 AND ayah = 1 AND first_word = 1")
        private, _ = self.keys()
        code, _, err = run_cli("sign", self.pack, "--key", private, "--text-pack", self.text_pack, "--recitation-pack", self.recitation_pack)
        self.assertEqual(code, cli.EX_DATAERR)
        self.assertIn("not signed", err)
        self.assertFalse((self.pack / "manifest.json.sig").exists())


if __name__ == "__main__":
    unittest.main()
