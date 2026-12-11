"""The timing pack build (W1b, D-221 (3)) on synthetic inputs: a sound build, and one stop at a time."""

from __future__ import annotations

import dataclasses
import hashlib
import json
import sqlite3
from contextlib import closing
from unittest import mock

from hqpack import cli, word_map
from hqpack.timing_database import read_stored_segments
from tests.test_recitation_build import run_cli
from tests.timing_factory import BOUNDARIES, DROPPED, FOLDER, PACK_ID, ROWS, SEGMENTS, TEXT_PACK_ID, TimingCase, quran_align


class SoundBuildTest(TimingCase):
    def setUp(self):
        super().setUp()
        self.result = self.build()
        self.pack = self.result.directory
        self.manifest = json.loads((self.pack / "manifest.json").read_bytes())

    def test_the_pack_holds_the_manifest_and_the_one_data_file(self):
        self.assertEqual(self.pack, self.timing_out / PACK_ID / "1")
        self.assertEqual(sorted(p.name for p in self.pack.iterdir()), ["manifest.json", "timing.sqlite"])
        self.assertEqual(self.result.report, self.timing_out / PACK_ID / "1.timing-report.json")

    def test_the_rows_are_the_reindexed_segments_with_the_defective_and_dropped_left_out(self):
        self.assertEqual(read_stored_segments(self.pack / "timing.sqlite"), ROWS)
        self.assertEqual((self.result.ayat, self.result.segments), (5, 10))

    def test_the_data_file_follows_the_file_rules(self):
        path = self.pack / "timing.sqlite"
        with closing(sqlite3.connect(path.as_uri() + "?mode=ro&immutable=1", uri=True)) as db:
            self.assertEqual(db.execute("PRAGMA user_version").fetchone(), (4,))
            self.assertEqual(db.execute("PRAGMA application_id").fetchone(), (1213288523,))
            self.assertEqual(db.execute("PRAGMA encoding").fetchone(), ("UTF-8",))
            self.assertEqual(db.execute("SELECT strict, wr FROM pragma_table_list WHERE name = 'segment'").fetchone(), (1, 1))
        header = path.read_bytes()[:100]
        self.assertEqual((header[18], header[19]), (1, 1))

    def test_the_manifest(self):
        m = self.manifest
        data = (self.pack / "timing.sqlite").read_bytes()
        self.assertEqual(
            list(m),
            ["format", "format_version", "id", "kind", "version", "changelog", "riwaya", "recitation_pack", "text_pack",
             "sources", "files", "counts", "reviews"],
        )
        self.assertEqual((m["format"], m["format_version"], m["kind"], m["riwaya"]), ("holyquran-pack", 4, "timing", "hafs"))
        self.assertEqual((m["id"], m["version"]), (PACK_ID, 1))
        self.assertEqual(m["recitation_pack"], {"id": "synthetic-recitation", "version": 1})
        text = json.loads((self.text_pack / "manifest.json").read_bytes())
        self.assertEqual(m["text_pack"], {"id": TEXT_PACK_ID, "surah_sha256": text["surah_sha256"]})
        self.assertEqual(m["files"], [{"name": "timing.sqlite", "sha256": hashlib.sha256(data).hexdigest(), "bytes": len(data)}])
        self.assertEqual(m["counts"], {"ayat": 5, "segments": 10})
        for refused in ("edition", "font", "surah_sha256"):
            self.assertNotIn(refused, m)

    def test_the_one_source_is_quran_align_as_changed(self):
        (source,) = self.manifest["sources"]
        self.assertEqual(
            {k: source[k] for k in ("role", "registry_row", "name", "version", "trust_grade", "options")},
            {"role": "timing", "registry_row": 6, "name": "quran-align", "version": "2016-11-24", "trust_grade": "C", "options": None},
        )
        self.assertEqual(source["file_sha256"], hashlib.sha256(self.paths["timing"].read_bytes()).hexdigest())
        licence = source["licence"]
        self.assertEqual((licence["text"], licence["permission_ref"], licence["allows_export"]), ("CC BY 4.0", None, False))
        for words in ("re-indexed", "KFGQPC", "dropped", "left out"):
            self.assertIn(words, licence["notice"])

    def test_the_report_is_ascii_and_holds_hashes_counts_and_kinds_only(self):
        data = self.result.report.read_bytes()
        self.assertTrue(data.isascii())
        report = json.loads(data)
        self.assertEqual((report["format"], report["version"]), ("holyquran-timing-report", 1))
        self.assertEqual(report["pack"], {"id": PACK_ID, "version": 1, "ayat": 5, "segments": 10})
        self.assertEqual(report["inputs"]["timing_sha256"], self.manifest["sources"][0]["file_sha256"])
        self.assertEqual(report["inputs"]["dropped_sha256"], hashlib.sha256(self.paths["dropped"].read_bytes()).hexdigest())
        self.assertEqual(report["dropped_ayat"], {"lone_mark": ["hafs:2:3"]})
        self.assertEqual(report["left_out_segments"], {"end_before_start": 0, "overlap": 1, "zero_length": 0})
        self.assertEqual(report["joins_applied"], [])
        self.assertEqual(report["timing_counts"]["kfgqpc_segments"], 10)
        self.assertEqual(hashlib.sha256(data).hexdigest(), self.result.report_sha256)

    def test_the_command_verifies_the_pack_and_signs_nothing(self):
        code, out, err = run_cli(*self.verify_args(self.pack))
        self.assertEqual((code, err), (0, ""))
        self.assertIn("counts ayat 5 segments 10", out)
        self.assertIn("verified", out)
        self.assertFalse((self.pack / "manifest.json.sig").exists())

    def test_the_same_inputs_give_the_same_bytes(self):
        again = self.build(out=self.work / "again")
        for name in ("timing.sqlite", "manifest.json"):
            self.assertEqual((again.directory / name).read_bytes(), (self.pack / name).read_bytes())
        self.assertEqual(again.report.read_bytes(), self.result.report.read_bytes())

    def test_a_version_is_never_rebuilt_in_place(self):
        before = (self.pack / "manifest.json").read_bytes()
        with self.assertRaisesRegex(cli.PackError, "exists; a pack version is never rebuilt in place"):
            self.build()
        self.assertEqual((self.pack / "manifest.json").read_bytes(), before)

    def test_a_report_that_exists_stops_the_build_before_anything_is_written(self):
        out = self.work / "other"
        report = out / PACK_ID / "1.timing-report.json"
        report.parent.mkdir(parents=True)
        report.write_bytes(b"x")
        with self.assertRaises(cli.PackError):
            self.build(out=out)
        self.assertEqual(sorted(p.name for p in report.parent.iterdir()), [report.name])


class CommandTest(TimingCase):
    def test_the_command_builds_and_prints_counts_hashes_and_the_unsigned_note(self):
        code, out, err = run_cli(*self.cli_args())
        self.assertEqual((code, err), (0, ""), out)
        self.assertTrue(out.isascii())
        self.assertIn("counts ayat 5 segments 10", out)
        self.assertIn("timing.sqlite sha256 ", out)
        self.assertIn("kfgqpc segments 10", out)
        self.assertIn("verified", out)
        self.assertIn("unsigned", out)
        self.assertTrue((self.timing_out / PACK_ID / "1" / "manifest.json").is_file())

    def test_the_inputs_are_all_required(self):
        for flag in ("--boundaries", "--dropped", "--text-pack", "--recitation-pack", "--table", "--config"):
            args = self.cli_args()
            at = args.index(flag)
            del args[at:at + 2]
            self.assertEqual(run_cli(*args)[0], cli.EX_USAGE, flag)

    def test_a_refusal_is_exit_65_and_leaves_nothing(self):
        self.write_json("dropped", {})
        code, _, err = run_cli(*self.cli_args())
        self.assertEqual(code, cli.EX_DATAERR)
        self.assertIn("lone_mark", err)
        self.assert_nothing_built()


class StopTest(TimingCase):
    def test_a_reindexing_problem_the_dropped_list_does_not_give_stops_the_build(self):
        message = self.assert_refused("problem lone_mark 1, first hafs:2:3", dropped=self._write_dropped({}))
        self.assertIn("cannot be put on the base pack's words", message)

    def test_a_dropped_entry_that_is_not_found_stops_the_build(self):
        dropped = {FOLDER: DROPPED[FOLDER] + [{"address": "hafs:1:1", "kind": "word_overlap"}]}
        self.assert_refused("problem dropped_not_found 1, first hafs:1:1", dropped=self._write_dropped(dropped))

    def test_a_join_that_matches_nothing_stops_the_build(self):
        join = {
            "id": "J-1", "address": "hafs:1:1", "kfgqpc_word": 2, "tanzil_tokens": [1, 2],
            "reason": "synthetic", "approved_by": "synthetic", "date": "2026-01-01",
        }
        self.write_json("boundaries", dict(BOUNDARIES, joins=[join]))
        self.assert_refused("problem join_unmatched 1, first hafs:1:1")

    def test_a_segment_past_the_ayah_stops_the_build(self):
        self.paths["timing"].write_bytes(quran_align({**SEGMENTS, (1, 4): [[0, 5, 0, 100]]}))
        self.assert_refused("problem past_the_ayah 1, first hafs:1:4")

    def test_a_timing_file_that_is_not_quran_align_stops_the_build(self):
        self.paths["timing"].write_bytes(b"[]")
        self.assert_refused("timing: the file has 0 ayat")

    def test_an_ayah_whose_words_differ_from_the_base_packs_stops_the_build(self):
        real = word_map.map_words

        def one_word_more(*args, **kwargs):
            maps, problems, counts = real(*args, **kwargs)
            maps[(1, 1)] = dataclasses.replace(maps[(1, 1)], words=maps[(1, 1)].words + 1)
            return maps, problems, counts

        with mock.patch.object(word_map, "map_words", one_word_more):
            self.assert_refused(r"hafs:1:1: the map has 4 KFGQPC words, the base pack's word table 3")

    def test_a_file_with_no_word_timing_at_all_stops_the_build(self):
        self.paths["timing"].write_bytes(quran_align({address: None for address in SEGMENTS}))
        self.write_json("dropped", {})
        self.assert_refused("no ayah has word timing")

    def test_a_text_pack_that_does_not_verify_stops_the_build(self):
        (self.text_pack / "stray.txt").write_bytes(b"x")
        self.assert_refused("the text pack .* fails verification: the pack directory holds an unexpected entry stray.txt")

    def test_a_text_pack_that_is_not_of_the_hafs_riwaya_stops_the_build(self):
        other = super(TimingCase, self).build().directory
        self.assertEqual(other.parent.name, "synthetic-kfgqpc-text")
        self.assert_refused("the text pack is not of the hafs riwaya", text_pack=other)

    def test_a_text_pack_that_is_not_format_3_stops_the_build(self):
        with mock.patch("hqpack.timing_build.verify_pack", return_value=mock.Mock(problems=[])):
            path = self.text_pack / "manifest.json"
            manifest = json.loads(path.read_bytes())
            manifest["format_version"] = 2
            path.write_bytes(json.dumps(manifest).encode())
            self.assert_refused("the text pack is not a format 3 text pack")

    def test_a_recitation_pack_that_is_not_of_the_hafs_riwaya_stops_the_build(self):
        path = self.recitation_pack / "manifest.json"
        manifest = json.loads(path.read_bytes())
        manifest["riwaya"] = "warsh"
        path.write_bytes(json.dumps(manifest).encode())
        with mock.patch("hqpack.timing_build.verify_recitation_pack", return_value=mock.Mock(problems=[])):
            self.assert_refused("the recitation pack is not of the hafs riwaya")

    def test_a_recitation_pack_that_does_not_verify_stops_the_build(self):
        data = bytearray((self.recitation_pack / "recitation.sqlite").read_bytes())
        data[-1] ^= 1
        (self.recitation_pack / "recitation.sqlite").write_bytes(bytes(data))
        self.assert_refused("the recitation pack .* fails verification")

    def test_a_recitation_pack_of_unit_surah_stops_the_build(self):
        path = self.recitation_pack / "recitation.sqlite"
        with closing(sqlite3.connect(path, isolation_level=None)) as db:
            db.execute("UPDATE recitation SET unit = 'surah'")
            db.execute("UPDATE file SET part = 'surah', ayah = NULL")
        manifest = json.loads((self.recitation_pack / "manifest.json").read_bytes())
        data = path.read_bytes()
        manifest["files"][0].update(sha256=hashlib.sha256(data).hexdigest(), bytes=len(data))
        (self.recitation_pack / "manifest.json").write_bytes(json.dumps(manifest).encode())
        self.assert_refused("the recitation pack is of unit surah")

    def test_a_description_whose_rights_are_not_complete_stops_the_build(self):
        self.write_json("config", dict(json.loads(self.paths["config"].read_bytes()), rights_complete=False))
        self.assert_refused("rights_complete must be true")

    def test_a_description_with_another_key_stops_the_build(self):
        self.write_json("config", dict(json.loads(self.paths["config"].read_bytes()), edition="x"))
        self.assert_refused("unknown key edition")

    def test_an_input_that_cannot_be_read_stops_the_build(self):
        self.assert_refused("the timing file cannot be read", timing=self.inputs / "missing.json")

    def _write_dropped(self, document):
        self.write_json("dropped", document)
        return self.paths["dropped"]
