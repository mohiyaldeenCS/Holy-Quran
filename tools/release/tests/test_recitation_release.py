"""recitation_release.py on synthetic files: the committed description, the pack description,
the download and the files of a release. No network beyond a local server; no Quran text."""

import copy
import json
import os
import re
import sys
import tempfile
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))
sys.path.insert(0, str(HERE))

import local_server  # noqa: E402
import recitation_release as rr  # noqa: E402

ROOT = HERE.parents[2]
REGISTER = ROOT / "docs" / "content" / "RIGHTS_REGISTER.md"
IDS = ["abdulbasit-mujawwad", "abdulbasit-murattal", "minshawy-mujawwad", "minshawy-murattal"]
NAMES = ["001001.mp3", "001002.mp3", "002001.mp3"]
MP3 = b"\xff\xfb\x90\x00" + b"\x00" * 20


def counts(folder, surahs=None):
    path = Path(folder) / "counts.json"
    path.write_text(json.dumps({"surahs": surahs or {"1": 2, "2": 1}}), encoding="utf-8")
    return str(path)


class CatalogueTest(unittest.TestCase):
    def setUp(self):
        self.entries = rr.read_catalogue()

    def test_the_four_recitations_with_their_folders_and_qualities(self):
        self.assertEqual(sorted(e["id"] for e in self.entries), IDS)
        qualities = {e["folder"]: e["quality_kbps"] for e in self.entries}
        self.assertEqual(
            qualities,
            {"Minshawy_Murattal_128kbps": 128, "Minshawy_Mujawwad_192kbps": 128,
             "Abdul_Basit_Murattal_64kbps": 64, "Abdul_Basit_Mujawwad_128kbps": 128},
        )
        for entry in self.entries:
            self.assertEqual(entry["pack"], entry["id"])
            self.assertEqual((entry["version"], entry["riwaya"]), (1, "hafs"))
            self.assertIs(entry["rights_complete"], True)
            self.assertIs(entry["word_timing"], False)

    def test_reciter_style_and_credit_are_the_rights_registers(self):
        rows = {}
        for line in REGISTER.read_text(encoding="utf-8").splitlines():
            match = re.search(r"everyayah\.com `([^`]+)`", line)
            if line.startswith("| ") and match:
                cells = [cell.strip() for cell in line.strip().strip("|").split(" | ")]
                rows[match.group(1)] = (cells[0], re.match(r"«([^»]+)»", cells[8]).group(1))
        self.assertEqual(len(rows), 4)
        for entry in self.entries:
            reciter, credit = rows[entry["folder"]]
            self.assertEqual(entry["reciter"], reciter)
            self.assertEqual(entry["credit"], credit)
            self.assertIn("، %s —" % entry["style"], credit)

    def edited(self, change):
        document = {"format": 1, "recitations": copy.deepcopy(self.entries)}
        change(document)
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        path = Path(folder.name) / "catalogue.json"
        path.write_text(json.dumps(document, ensure_ascii=False), encoding="utf-8")
        return path

    def test_a_recitation_whose_rights_are_not_complete_is_refused(self):
        path = self.edited(lambda d: d["recitations"][0].update(rights_complete=False))
        with self.assertRaisesRegex(rr.ReleaseError, "rights_complete"):
            rr.read_catalogue(path)

    def test_an_unknown_key_a_missing_key_and_a_repeated_id_are_refused(self):
        for change in (
            lambda d: d["recitations"][0].update(extra=1),
            lambda d: d["recitations"][0].pop("credit"),
            lambda d: d["recitations"][1].update(id=d["recitations"][0]["id"], pack=d["recitations"][0]["pack"]),
            lambda d: d["recitations"][0].update(folder="../x"),
            lambda d: d["recitations"][0].update(quality_kbps=True),
            lambda d: d["recitations"][0].update(reciter=" padded"),
        ):
            with self.subTest(change=change), self.assertRaises(rr.ReleaseError):
                rr.read_catalogue(self.edited(change))

    def test_lookup_refuses_a_quality_the_description_does_not_state(self):
        self.assertEqual(rr.lookup("Minshawy_Mujawwad_192kbps", 128)["id"], "minshawy-mujawwad")
        with self.assertRaisesRegex(rr.ReleaseError, "never adjusted"):
            rr.lookup("Minshawy_Mujawwad_192kbps", 192)
        with self.assertRaisesRegex(rr.ReleaseError, "not a recitation"):
            rr.lookup("Another_Folder_64kbps", 64)

    def test_tags_and_names_follow_the_releases_contract(self):
        entry = rr.lookup("Abdul_Basit_Murattal_64kbps", 64)
        self.assertEqual(rr.tag_of(entry), "recitation-abdulbasit-murattal-1")
        self.assertEqual(
            rr.release_names("abdulbasit-murattal", 1),
            ("abdulbasit-murattal-1-manifest.json", "abdulbasit-murattal-1-recitation.sqlite"),
        )


class DescriptionTest(unittest.TestCase):
    def test_the_pack_description_carries_the_registers_words_and_the_folders_address(self):
        entry = rr.lookup("Minshawy_Murattal_128kbps", 128)
        document = rr.description(entry, "2026-12-11")
        self.assertEqual(document["base_url"], "https://everyayah.com/data/Minshawy_Murattal_128kbps/")
        self.assertEqual((document["id"], document["version"], document["quality_kbps"]), ("minshawy-murattal", 1, 128))
        for key in ("reciter", "style", "riwaya"):
            self.assertEqual(document[key], entry[key])
        self.assertEqual(document["source"]["licence"]["text"], entry["credit"])
        self.assertIs(document["rights_complete"], True)
        self.assertEqual(document["changelog"][0]["version"], 1)

    def test_the_written_file_is_the_description(self):
        entry = rr.lookup("Minshawy_Murattal_128kbps", 128)
        with tempfile.TemporaryDirectory() as work:
            rr.write_description(entry, work, "2026-12-11")
            written = json.loads((Path(work) / "recitation.json").read_text(encoding="utf-8"))
        self.assertEqual(written, rr.description(entry, "2026-12-11"))

    def test_a_bad_date_is_refused(self):
        with self.assertRaises(rr.ReleaseError):
            rr.description(rr.lookup("Minshawy_Murattal_128kbps", 128), "11/12/2026")


class DownloadTest(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        self.source = self.root / "source"
        self.source.mkdir()
        for number, name in enumerate(NAMES):
            (self.source / name).write_bytes(MP3 + bytes([number]))
        self.counts = counts(self.root)
        self.dest = self.root / "dest"
        self.dest.mkdir()
        self.server = local_server.Server(self.source)
        self.addCleanup(self.server.__exit__)
        self.server.__enter__()

    def run_download(self, **kwargs):
        kwargs.setdefault("backoff", 0)
        return rr.download(self.server.url + "/folder/", self.counts, str(self.dest), **kwargs)

    def assert_left_nothing(self):
        self.assertEqual(os.listdir(self.dest), [])

    def test_every_file_arrives_unchanged(self):
        self.assertEqual(self.run_download(expect_files=3), 3)
        for name in NAMES:
            self.assertEqual((self.dest / name).read_bytes(), (self.source / name).read_bytes())
        self.assertEqual(sorted(os.listdir(self.dest)), NAMES)

    def test_a_missing_file_stops_the_download_and_empties_the_folder(self):
        self.server.faults["001002.mp3"] = "missing"
        with self.assertRaisesRegex(rr.ReleaseError, "404"):
            self.run_download()
        self.assert_left_nothing()
        self.assertEqual(self.server.requests["001002.mp3"], 1)

    def test_an_error_page_is_refused_by_its_type_and_by_its_bytes(self):
        for fault in ("html", "html-binary"):
            with self.subTest(fault=fault):
                self.server.faults["001001.mp3"] = fault
                with self.assertRaisesRegex(rr.ReleaseError, "instead of audio|not an MP3"):
                    self.run_download()
                self.assert_left_nothing()

    def test_an_empty_file_and_a_body_that_is_not_mp3_are_refused(self):
        for fault, message in (("empty", "empty file"), ("wrong-type", "not an MP3")):
            with self.subTest(fault=fault):
                self.server.faults["001001.mp3"] = fault
                with self.assertRaisesRegex(rr.ReleaseError, message):
                    self.run_download()
                self.assert_left_nothing()

    def test_an_interrupted_download_is_tried_again(self):
        self.server.faults["002001.mp3"] = "cut-once"
        self.assertEqual(self.run_download(), 3)
        self.assertEqual(self.server.requests["002001.mp3"], 2)
        self.assertEqual((self.dest / "002001.mp3").read_bytes(), (self.source / "002001.mp3").read_bytes())
        self.assertEqual(sorted(os.listdir(self.dest)), NAMES)

    def test_a_download_that_is_always_cut_stops_after_the_attempts(self):
        self.server.faults["002001.mp3"] = "cut-always"
        with self.assertRaisesRegex(rr.ReleaseError, "failed after 3 attempts"):
            self.run_download(attempts=3)
        self.assertEqual(self.server.requests["002001.mp3"], 3)
        self.assert_left_nothing()

    def test_the_counts_decide_the_names_and_their_number(self):
        with self.assertRaisesRegex(rr.ReleaseError, "give 3 files, not 6236"):
            self.run_download(expect_files=rr.EXPECTED_FILES)

    def test_a_folder_that_is_not_empty_or_a_disk_that_is_too_small_stops_before_any_request(self):
        (self.dest / "x").write_bytes(b"")
        with self.assertRaisesRegex(rr.ReleaseError, "not an empty folder"):
            self.run_download()
        (self.dest / "x").unlink()
        with self.assertRaisesRegex(rr.ReleaseError, "bytes free"):
            self.run_download(need_bytes=1 << 62)
        self.assertEqual(self.server.requests, {})

    def test_only_https_or_this_machine_is_a_source(self):
        for base in ("http://everyayah.com/data/x/", "https://everyayah.com/data/x", "ftp://example.test/x/"):
            with self.subTest(base=base), self.assertRaisesRegex(rr.ReleaseError, "https"):
                rr.download(base, self.counts, str(self.dest))
        self.assertEqual(self.server.requests, {})

    def test_the_download_is_bounded_in_parallel_and_many_files_arrive(self):
        many = {"1": 40, "2": 40}
        for surah, count in many.items():
            for ayah in range(1, count + 1):
                (self.source / ("%03d%03d.mp3" % (int(surah), ayah))).write_bytes(MP3 + bytes([ayah]))
        path = counts(self.root, many)
        self.assertEqual(rr.download(self.server.url + "/f/", path, str(self.dest), workers=4, backoff=0), 80)
        self.assertEqual(len(os.listdir(self.dest)), 80)


class FilesOfARelease(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        folder = self.root / "packs" / "some-pack" / "1"
        folder.mkdir(parents=True)
        (folder / "manifest.json").write_bytes(b'{"synthetic": 1}\n')
        (folder / "recitation.sqlite").write_bytes(b"synthetic index")
        self.out = self.root / "out"
        self.out.mkdir()

    def collect(self):
        rr.collect(str(self.root / "packs"), str(self.out), "some-pack", 1)

    def test_the_four_files_and_what_they_say(self):
        self.collect()
        rr.check_out(str(self.out), "some-pack", 1)
        self.assertEqual(
            sorted(os.listdir(self.out)),
            ["SHA256SUMS", "some-pack-1-manifest.json", "some-pack-1-recitation.sqlite", "to-sign.txt"],
        )
        self.assertEqual((self.out / "to-sign.txt").read_text(), "some-pack-1-manifest.json\n")
        sums = (self.out / "SHA256SUMS").read_text().splitlines()
        self.assertEqual([line.split("  ")[1] for line in sums], ["some-pack-1-manifest.json", "some-pack-1-recitation.sqlite"])

    def test_the_pack_folder_must_hold_nothing_else(self):
        (self.root / "packs" / "some-pack" / "1" / "001001.mp3").write_bytes(MP3)
        with self.assertRaisesRegex(rr.ReleaseError, "not exactly"):
            self.collect()
        self.assertEqual(os.listdir(self.out), [])

    def test_check_out_refuses_audio_extra_files_a_link_and_a_changed_file(self):
        self.collect()
        (self.out / "001001.mp3").write_bytes(MP3)
        with self.assertRaisesRegex(rr.ReleaseError, "not exactly"):
            rr.check_out(str(self.out), "some-pack", 1)
        (self.out / "001001.mp3").unlink()
        (self.out / "some-pack-1-recitation.sqlite").write_bytes(b"changed")
        with self.assertRaisesRegex(rr.ReleaseError, "SHA256SUMS"):
            rr.check_out(str(self.out), "some-pack", 1)
        self.collect_again()
        (self.out / "to-sign.txt").unlink()
        (self.out / "to-sign.txt").symlink_to(self.out / "SHA256SUMS")
        with self.assertRaisesRegex(rr.ReleaseError, "not a plain file"):
            rr.check_out(str(self.out), "some-pack", 1)

    def collect_again(self):
        for entry in self.out.iterdir():
            entry.unlink()
        self.collect()


if __name__ == "__main__":
    unittest.main()
