"""The `recitation` command on synthetic folders: the pack, every refusal, and nothing left behind."""

from __future__ import annotations

import hashlib
import io
import json
import os
import sqlite3
import tempfile
import unittest
from pathlib import Path

from hqpack import cli
from tests import mp3_factory
from tests import recitation_factory as rf

REAL_COUNTS = Path(__file__).resolve().parents[3] / "testing" / "reference" / "kfgqpc-hafs-counts.json"
MANIFEST_KEYS = [
    "format", "format_version", "id", "kind", "version", "changelog", "riwaya", "sources", "files", "counts", "reviews",
]


def run_cli(*argv):
    out, err = io.StringIO(), io.StringIO()
    code = cli.main([str(a) for a in argv], out=out, err=err)
    return code, out.getvalue(), err.getvalue()


class _Case(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.work = rf.Work(Path(temporary.name))

    def assert_refused(self, expected, *, out_existed=False):
        code, out, err = run_cli(*self.work.args())
        self.assertEqual(code, cli.EX_DATAERR, out + err)
        self.assertIn(expected, err)
        self.assertTrue((out + err).isascii())
        self.assertNotIn(rf.RECITER, out + err)
        self.assert_nothing_left(out_existed)
        return err

    def assert_nothing_left(self, out_existed=False):
        if out_existed:
            self.assertEqual(list(self.work.out.iterdir()), [])
        else:
            self.assertFalse(self.work.out.exists())


class BuildTest(_Case):
    def test_builds_a_verified_pack_with_the_documented_manifest(self):
        code, out, err = run_cli(*self.work.args())
        self.assertEqual((code, err), (0, ""), out)
        self.assertIn("counts files 9", out)
        self.assertIn("verified", out)
        self.assertEqual(sorted(p.name for p in self.work.pack.iterdir()), ["manifest.json", "recitation.sqlite"])
        manifest = json.loads((self.work.pack / "manifest.json").read_bytes())
        self.assertEqual(list(manifest), MANIFEST_KEYS)
        self.assertEqual((manifest["format_version"], manifest["kind"], manifest["riwaya"]), (2, "recitation", "hafs"))
        self.assertEqual(manifest["counts"], {"files": 9})
        source = manifest["sources"][0]
        self.assertEqual((source["role"], source["registry_row"], source["options"]), ("recitation", 7, None))
        listing = "".join(
            "%s\t%d\t%s\n" % (name, len(data), hashlib.sha256(data).hexdigest())
            for name in rf.names()
            for data in [(self.work.audio / name).read_bytes()]
        )
        self.assertEqual(source["file_sha256"], hashlib.sha256(listing.encode()).hexdigest())
        data = (self.work.pack / "recitation.sqlite").read_bytes()
        self.assertEqual(manifest["files"], [{"name": "recitation.sqlite", "sha256": hashlib.sha256(data).hexdigest(), "bytes": len(data)}])

    def test_the_index_holds_name_size_and_hash_of_every_file(self):
        run_cli(*self.work.args())
        db = sqlite3.connect((self.work.pack / "recitation.sqlite").as_uri() + "?mode=ro", uri=True)
        self.assertEqual(
            db.execute("SELECT reciter, style, unit, base_url FROM recitation").fetchall(),
            [(rf.RECITER, rf.STYLE, "ayah", rf.BASE_URL)],
        )
        self.assertEqual(db.execute("PRAGMA user_version").fetchone(), (2,))
        self.assertEqual(db.execute("PRAGMA application_id").fetchone(), (0x48 << 24 | 0x51 << 16 | 0x50 << 8 | 0x4B,))
        rows = db.execute("SELECT quality_kbps, part, surah, ayah, path, bytes, sha256, duration_ms FROM file ORDER BY path").fetchall()
        self.assertEqual(len(rows), 9)
        for (quality, part, surah, ayah, path, size, sha256, duration), name in zip(rows, rf.names()):
            data = (self.work.audio / name).read_bytes()
            self.assertEqual(path, name)
            self.assertEqual((surah, ayah), (int(name[:3]), int(name[3:6])))
            self.assertEqual((quality, part, size, sha256, duration), (8, "ayah", len(data), hashlib.sha256(data).hexdigest(), None))

    def test_the_same_folder_gives_the_same_bytes(self):
        run_cli(*self.work.args())
        other = self.work.root / "again"
        code, _, err = run_cli("recitation", "--config", self.work.config, "--ayah-counts", self.work.counts, "--out", other)
        self.assertEqual((code, err), (0, ""))
        for name in ("manifest.json", "recitation.sqlite"):
            self.assertEqual((self.work.pack / name).read_bytes(), (other / rf.PACK_ID / "1" / name).read_bytes())

    def test_audio_files_are_not_touched(self):
        before = {n: (self.work.audio / n).read_bytes() for n in rf.names()}
        run_cli(*self.work.args())
        self.assertEqual(before, {n: (self.work.audio / n).read_bytes() for n in rf.names()})

    def test_an_id3_tag_and_an_end_tag_do_not_stop_the_build(self):
        name = rf.names()[0]
        (self.work.audio / name).write_bytes(mp3_factory.id3v2() + rf.mp3(1) + mp3_factory.id3v1())
        code, out, err = run_cli(*self.work.args())
        self.assertEqual((code, err), (0, ""), out)

    def test_the_real_counts_file_asks_for_6236_files(self):
        work = rf.Work(self.work.root / "real", surahs={"1": 1})
        code, _, err = run_cli("recitation", "--config", work.config, "--ayah-counts", REAL_COUNTS, "--out", work.out)
        self.assertEqual(code, cli.EX_DATAERR)
        self.assertIn("of 6236 ayat have no file", err)
        self.assertFalse(work.out.exists())

    def test_a_whole_edition_of_6236_files_is_indexed(self):
        counts = json.loads(REAL_COUNTS.read_bytes())["surahs"]
        work = rf.Work(self.work.root / "full", surahs={"1": 1})
        for name in os.listdir(work.audio):
            (work.audio / name).unlink()
        for number, name in enumerate(rf.names(counts), 1):
            (work.audio / name).write_bytes(rf.mp3(number, frames=1))
        code, out, err = run_cli("recitation", "--config", work.config, "--ayah-counts", REAL_COUNTS, "--out", work.out)
        self.assertEqual((code, err), (0, ""), out)
        self.assertIn("counts files 6236", out)
        code, out, err = run_cli("verify", work.pack, "--ayah-counts", REAL_COUNTS)
        self.assertEqual((code, err), (0, ""), out)


class RefusalTest(_Case):
    def test_a_missing_file(self):
        (self.work.audio / rf.names()[4]).unlink()
        err = self.assert_refused("1 of 9 ayat have no file")
        self.assertIn(rf.names()[4], err)

    def test_an_empty_file(self):
        (self.work.audio / rf.names()[2]).write_bytes(b"")
        self.assert_refused("%s is empty" % rf.names()[2])

    def test_a_file_that_is_not_mp3_whatever_its_extension(self):
        for data in (b"RIFF\x00\x00\x00\x00WAVEfmt ", b"not audio at all", b"\xff\xfb", rf.mp3(1)[:-5], rf.mp3(1)[1:]):
            with self.subTest(data=data[:8]):
                (self.work.audio / rf.names()[0]).write_bytes(data)
                self.assert_refused("%s is not an MP3 file" % rf.names()[0])

    def test_a_declared_quality_that_the_frames_do_not_have(self):
        self.work.rewrite_config(quality_kbps=128)
        err = self.assert_refused("%d of %d files are not at the declared 128 kbit/s" % (len(rf.names()), len(rf.names())))
        self.assertIn("%s (8 kbit/s)" % rf.names()[0], err)
        self.assertIn("003004.mp3 (8 kbit/s)", err)

    def test_a_file_whose_frames_are_at_another_rate_than_declared(self):
        data = b"".join(
            mp3_factory.frame(version="2", sample_rate=24000, kbps=kbps, mode="mono", body=b"abcd") for kbps in (8, 16)
        )
        (self.work.audio / rf.names()[0]).write_bytes(data)
        self.assert_refused("1 of 9 files are not at the declared 8 kbit/s: %s (16 kbit/s)" % rf.names()[0])

    def test_an_id3_tag_with_no_audio(self):
        (self.work.audio / rf.names()[0]).write_bytes(mp3_factory.id3v2())
        self.assert_refused("is not an MP3 file")

    def test_an_extra_file(self):
        for extra in ("notes.txt", "009001.mp3", "001001.MP3", "001001.mp3.bak", "bismillah.mp3"):
            with self.subTest(extra=extra):
                (self.work.audio / extra).write_bytes(rf.mp3(99))
                self.assert_refused("1 unexpected entries in the audio folder: %s" % extra)
                (self.work.audio / extra).unlink()

    def test_an_extra_folder(self):
        (self.work.audio / "sub").mkdir()
        self.assert_refused("unexpected entries in the audio folder: sub")

    def test_a_symbolic_link_in_place_of_a_file(self):
        name = rf.names()[1]
        target = self.work.root / "elsewhere.mp3"
        target.write_bytes(rf.mp3(50))
        (self.work.audio / name).unlink()
        os.symlink(target, self.work.audio / name)
        self.assert_refused("%s is not a regular file" % name)

    def test_a_wrong_total_in_the_counts(self):
        counts = json.loads(self.work.counts.read_bytes())
        counts["total"] += 1
        self.work.counts.write_bytes((json.dumps(counts, indent=2) + "\n").encode())
        code, out, err = run_cli(*self.work.args())
        self.assertEqual(code, cli.EX_DATAERR)
        self.assertIn("total is not the sum", err)
        self.assertFalse(self.work.out.exists())

    def test_a_folder_with_more_files_than_the_counts_ask_for(self):
        self.work.counts.write_bytes(rf.counts_bytes({"1": 3, "2": 2}))
        self.assert_refused("%d unexpected entries" % 4)

    def test_a_folder_that_does_not_exist(self):
        self.work.rewrite_config(audio="nowhere")
        self.assert_refused("the audio folder does not exist")

    def test_rights_that_are_not_complete(self):
        self.work.rewrite_config(rights_complete=False)
        self.assert_refused("rights_complete must be true")

    def test_a_base_url_that_is_not_a_base_url(self):
        for url, why in (
            ("http://audio.example.test/x/", "is not an https URL with a host"),
            ("https://audio.example.test/x", "does not end with /"),
            ("https://user@audio.example.test/x/", "has a user"),
            ("https://audio.example.test/x/?a=b", "has a query or fragment"),
            ("https://audio.example.test/x/#f", "has a query or fragment"),
            ("https:///x/", "is not an https URL with a host"),
            ("audio.example.test/x/", "is not an https URL with a host"),
        ):
            with self.subTest(url=url):
                self.work.rewrite_config(base_url=url)
                self.assert_refused("base_url " + why)

    def test_a_description_with_an_unknown_or_missing_key(self):
        document = rf.description(extra=1)
        self.work.config.write_text(json.dumps(document), encoding="utf-8")
        self.assert_refused("recitation description: the description has an unknown key extra")
        del document["extra"], document["reciter"]
        self.work.config.write_text(json.dumps(document), encoding="utf-8")
        self.assert_refused("the description.reciter is missing")

    def test_a_pack_version_is_never_rebuilt_in_place(self):
        self.assertEqual(run_cli(*self.work.args())[0], 0)
        code, _, err = run_cli(*self.work.args())
        self.assertEqual(code, cli.EX_DATAERR)
        self.assertIn("exists; a pack version is never rebuilt in place", err)
        self.assertEqual(sorted(p.name for p in self.work.out.iterdir()), [rf.PACK_ID])

    def test_an_output_folder_that_already_exists_keeps_what_it_held(self):
        self.work.out.mkdir()
        (self.work.out / "other").write_bytes(b"x")
        (self.work.audio / rf.names()[0]).unlink()
        code, _, err = run_cli(*self.work.args())
        self.assertEqual(code, cli.EX_DATAERR)
        self.assertEqual([p.name for p in self.work.out.iterdir()], ["other"])

    def test_nothing_is_left_when_the_independent_verifier_stops_the_build(self):
        from unittest import mock

        from hqpack import recitation_build
        from hqpack.verify import Report

        with mock.patch.object(recitation_build, "verify_recitation_pack", return_value=Report(["synthetic problem"], None, False)):
            self.assert_refused("the built pack fails verification: synthetic problem")


if __name__ == "__main__":
    unittest.main()
