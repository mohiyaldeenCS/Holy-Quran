"""The `recitation` command on synthetic folders: the pack, every refusal, and nothing left behind."""

from __future__ import annotations

import hashlib
import io
import json
import os
import shutil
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


def _frames(*rates):
    return [mp3_factory.frame(version="2", sample_rate=24000, kbps=k, mode="mono", body=b"abcd") for k in rates]


def _file(*rates, info=None):
    return (info or b"") + b"".join(_frames(*rates))


def _info(kbps, **fields):
    return mp3_factory.info_frame(version="2", sample_rate=24000, kbps=kbps, mode="mono", **fields)


class QualityTest(_Case):
    """D-213: one quality per build, the lowest average bit rate of the files, measured from the frames."""

    def write(self, index, data):
        (self.work.audio / rf.names()[index]).write_bytes(data)

    def test_two_constant_rates_are_accepted_when_the_lower_is_declared(self):
        self.write(0, _file(16, 16, 16))
        code, out, err = run_cli(*self.work.args())
        self.assertEqual((code, err), (0, ""), out)
        self.assertIn("counts files 9, audio bytes", out)
        self.assertIn("quality 8 kbps", out)
        self.assertIn("measured 8 kbps: 8 files", out)
        self.assertIn("measured 16 kbps: 1 files", out)
        self.assertNotIn("variable rate", out)

    def test_two_constant_rates_are_refused_when_the_higher_is_declared(self):
        self.write(0, _file(16, 16, 16))
        self.work.rewrite_config(quality_kbps=16)
        err = self.assert_refused("the declared quality_kbps 16 is not the lowest file rate")
        self.assertIn("the measured minimum is 8 kbit/s, in 8 of 9 files", err)
        self.assertIn("%s (8 kbit/s)" % rf.names()[1], err)

    def test_a_declared_rate_below_the_measured_minimum_is_refused(self):
        for index in range(9):
            self.write(index, _file(16, 16, 16))
        self.work.rewrite_config(quality_kbps=8)
        err = self.assert_refused("the declared quality_kbps 8 is not the lowest file rate")
        self.assertIn("the measured minimum is 16 kbit/s, in 9 of 9 files", err)

    def test_a_variable_rate_file_with_a_xing_header_is_measured_and_listed(self):
        info = _info(16, frames=4, flags=0x1)
        self.write(2, _file(8, 16, 8, 16, info=info))
        code, out, err = run_cli(*self.work.args())
        self.assertEqual((code, err), (0, ""), out)
        self.assertIn("measured 8 kbps: 8 files", out)
        self.assertIn("measured 12 kbps: 1 files", out)
        self.assertIn("variable rate %s: mean 12 kbps" % rf.names()[2], out)

    def test_an_info_frame_at_a_lower_rate_than_the_audio_is_left_out(self):
        for index in range(9):
            self.write(index, _file(16, 16, 16))
        self.write(0, _file(16, 16, 16, info=_info(8, flags=0)))
        self.work.rewrite_config(quality_kbps=16)
        code, out, err = run_cli(*self.work.args())
        self.assertEqual((code, err), (0, ""), out)
        self.assertIn("measured 16 kbps: 9 files", out)
        self.assertNotIn("variable rate", out)

    def test_a_rate_change_inside_a_file_is_averaged_rounding_down(self):
        for index in range(9):
            self.write(index, _file(16, 16, 16))
        self.write(4, _file(16, 8, 8))
        self.work.rewrite_config(quality_kbps=10)
        code, out, err = run_cli(*self.work.args())
        self.assertEqual((code, err), (0, ""), out)
        self.assertIn("measured 10 kbps: 1 files", out)
        self.assertIn("variable rate %s: mean 10 kbps" % rf.names()[4], out)
        self.work.rewrite_config(quality_kbps=11)
        shutil.rmtree(str(self.work.out))
        self.assert_refused("the measured minimum is 10 kbit/s, in 1 of 9 files")

    def test_a_declared_quality_is_never_adjusted_to_the_files(self):
        self.work.rewrite_config(quality_kbps=128)
        self.assert_refused("the declared quality_kbps 128 is not the lowest file rate")


def _mpeg1(*rates):
    """MPEG 1, 44.1 kHz, mono frames at the given rates in kbit/s."""
    return b"".join(
        mpeg_frame(rate) for rate in rates
    )


def mpeg_frame(kbps):
    return mp3_factory.frame(version="1", sample_rate=44100, kbps=kbps, mode="mono")


class MixedRateTest(_Case):
    """D-217: Abdul Basit's 64 kbit/s folder holds a few files copied from the 192 one."""

    def write(self, index, data):
        (self.work.audio / rf.names()[index]).write_bytes(data)

    def folder(self, kbps):
        for index in range(9):
            self.write(index, _mpeg1(kbps, kbps, kbps))
        self.work.rewrite_config(quality_kbps=kbps)

    def test_a_declared_64_builds_with_a_few_192_files_one_of_them_with_a_lead_in(self):
        self.folder(64)
        self.write(1, _mpeg1(192, 192, 192))
        self.write(3, mp3_factory.frame(layer_bits=0b11)[:4] + bytes(200) + _mpeg1(192, 192, 192) + mp3_factory.id3v1())
        code, out, err = run_cli(*self.work.args())
        self.assertEqual((code, err), (0, ""), out)
        self.assertIn("quality 64 kbps", out)
        self.assertIn("measured 64 kbps: 7 files", out)
        self.assertIn("measured 192 kbps: 2 files", out)
        self.assertIn("irregular file %s: 204 leading bytes skipped" % rf.names()[3], out)
        self.assertNotIn(rf.names()[1] + ":", out)

    def test_a_declared_192_is_refused(self):
        self.folder(64)
        self.write(1, _mpeg1(192, 192, 192))
        self.work.rewrite_config(quality_kbps=192)
        err = self.assert_refused("the declared quality_kbps 192 is not the lowest file rate")
        self.assertIn("the measured minimum is 64 kbit/s, in 8 of 9 files", err)

    def test_a_vbr_file_with_one_32_kbit_frame_keeps_a_mean_above_it(self):
        self.folder(64)
        self.write(2, _mpeg1(192, 192, 192, 32))
        code, out, err = run_cli(*self.work.args())
        self.assertEqual((code, err), (0, ""), out)
        self.assertIn("measured 64 kbps: 8 files", out)
        self.assertIn("measured 152 kbps: 1 files", out)
        self.assertIn("variable rate %s: mean 152 kbps" % rf.names()[2], out)

    def test_a_mid_file_tag_is_listed_with_its_offset(self):
        self.folder(64)
        frames = _mpeg1(64, 64, 64)
        cut = len(mpeg_frame(64))
        self.write(5, frames[:cut] + mp3_factory.id3v1() + frames[cut:] + mp3_factory.id3v1())
        code, out, err = run_cli(*self.work.args())
        self.assertEqual((code, err), (0, ""), out)
        self.assertIn("irregular file %s: TAG block at byte %d skipped" % (rf.names()[5], cut), out)
        self.assertEqual(out.count("irregular file"), 1)

    def test_a_truncated_last_frame_is_listed_with_its_bytes(self):
        self.folder(64)
        self.write(6, _mpeg1(64, 64, 64) + mpeg_frame(64)[:100])
        code, out, err = run_cli(*self.work.args())
        self.assertEqual((code, err), (0, ""), out)
        self.assertIn("irregular file %s: truncated last frame of 100 bytes skipped" % rf.names()[6], out)
        self.assertEqual(out.count("irregular file"), 1)

    def test_a_truncated_last_frame_before_an_end_tag_stops_the_build(self):
        self.folder(64)
        self.write(6, _mpeg1(64, 64, 64) + mpeg_frame(64)[:100] + mp3_factory.id3v1())
        self.assert_refused("%s is not an MP3 file" % rf.names()[6])

    def test_a_truncated_last_frame_with_a_lead_in_stops_the_build(self):
        self.folder(64)
        self.write(6, bytes(100) + _mpeg1(64, 64, 64) + mpeg_frame(64)[:100])
        self.assert_refused("%s is not an MP3 file" % rf.names()[6])

    def test_a_regular_folder_lists_no_irregular_file(self):
        code, out, err = run_cli(*self.work.args())
        self.assertEqual((code, err), (0, ""), out)
        self.assertNotIn("irregular", out)

    def test_both_irregularities_in_one_file_stop_the_build(self):
        self.folder(64)
        frames = _mpeg1(64, 64, 64)
        cut = len(mpeg_frame(64))
        self.write(5, bytes(100) + frames[:cut] + mp3_factory.id3v1() + frames[cut:])
        self.assert_refused("%s is not an MP3 file" % rf.names()[5])


class RefusalTest(_Case):
    def test_a_missing_file(self):
        (self.work.audio / rf.names()[4]).unlink()
        err = self.assert_refused("1 of 9 ayat have no file")
        self.assertIn(rf.names()[4], err)

    def test_an_empty_file(self):
        (self.work.audio / rf.names()[2]).write_bytes(b"")
        self.assert_refused("%s is empty" % rf.names()[2])

    def test_a_file_that_is_not_mp3_whatever_its_extension(self):
        for data in (b"RIFF\x00\x00\x00\x00WAVEfmt ", b"not audio at all", b"\xff\xfb", rf.mp3(1)[:-5] + mp3_factory.id3v1(), rf.mp3(1)[:30] + rf.mp3(1)[31:]):
            with self.subTest(data=data[:8]):
                (self.work.audio / rf.names()[0]).write_bytes(data)
                self.assert_refused("%s is not an MP3 file" % rf.names()[0])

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
