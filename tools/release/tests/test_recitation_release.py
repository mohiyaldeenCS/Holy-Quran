"""recitation_release.py on synthetic files: the committed description, the pack description,
the download and the files of a release. No network beyond a local server; no Quran text."""

import copy
import json
import os
import re
import ssl
import sys
import threading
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
        path = Path(folder.name) / "recitations.json"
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

    def test_no_shown_field_carries_the_folder_or_a_bit_rate(self):
        for entry in self.entries_all():
            document = rr.description(entry, "2026-12-11")
            source = document["source"]
            shown = [
                source["name"], source["publisher"], source["version"], source["url"],
                source["licence"]["text"], source["licence"]["permission_ref"],
                document["changelog"][0]["summary"], document["reciter"], document["style"],
            ]
            for text in shown:
                self.assertNotIn(entry["folder"], text)
                self.assertNotRegex(text, r"192|128|64\s*kbps|kbps")
            self.assertEqual((source["name"], source["url"]), ("everyayah.com", "https://everyayah.com/"))
            self.assertEqual(source["trust_grade"], "A")
            self.assertIn(entry["folder"], document["base_url"])

    def entries_all(self):
        return rr.read_catalogue()

    def test_the_written_file_is_the_description(self):
        entry = rr.lookup("Minshawy_Murattal_128kbps", 128)
        with tempfile.TemporaryDirectory() as work:
            rr.write_description(entry, work, "2026-12-11")
            written = json.loads((Path(work) / "recitation.json").read_text(encoding="utf-8"))
        self.assertEqual(written, rr.description(entry, "2026-12-11"))

    def test_a_bad_date_is_refused(self):
        with self.assertRaises(rr.ReleaseError):
            rr.description(rr.lookup("Minshawy_Murattal_128kbps", 128), "11/12/2026")


class PatienceTest(unittest.TestCase):
    def run_with(self, reasons, attempts=6):
        script = list(reasons)
        slept = []
        original = rr._fetch
        self.addCleanup(setattr, rr, "_fetch", original)
        with tempfile.TemporaryDirectory() as dest:
            def fetch_ok(url, destination, opener):
                reason = script.pop(0)
                if reason is None:
                    Path(destination).write_bytes(MP3)
                return reason
            rr._fetch = fetch_ok
            try:
                rr._download_one("https://x/", "001001.mp3", dest, None, attempts, 1.0, threading.Event(), slept.append)
            except rr.ReleaseError as error:
                return slept, str(error)
        return slept, None

    def test_a_connection_level_oserror_is_retried(self):
        error = ssl.SSLError("read failed")

        class Opener:
            calls = 0

            def open(self, request, timeout):
                Opener.calls += 1
                raise error

        with tempfile.TemporaryDirectory() as dest:
            self.assertEqual(rr._fetch("https://x/a.mp3", str(Path(dest) / "a"), Opener()), "SSLError")

    def test_an_oserror_during_the_read_is_retried(self):
        class Response:
            headers = {"Content-Type": "audio/mpeg"}

            def read(self, size):
                raise ssl.SSLError("bad record")

            def __enter__(self):
                return self

            def __exit__(self, *exc):
                return False

        class Opener:
            def open(self, request, timeout):
                return Response()

        with tempfile.TemporaryDirectory() as dest:
            self.assertEqual(rr._fetch("https://x/a.mp3", str(Path(dest) / "a"), Opener()), "SSLError")

    def test_a_throttled_server_gets_longer_growing_pauses(self):
        throttled = rr.Throttled("HTTP 429", None)
        slept, error = self.run_with([throttled] * 4 + [None])
        self.assertEqual((slept, error), ([5, 15, 45, 90], None))

    def test_retry_after_is_honoured_and_capped(self):
        slept, error = self.run_with([rr.Throttled("HTTP 503", 7), rr.Throttled("HTTP 503", 120), None])
        self.assertEqual((slept, error), ([7, 120], None))
        self.assertEqual(rr._retry_after({"Retry-After": "9999"}), 120)
        self.assertEqual(rr._retry_after({"Retry-After": "30"}), 30)
        self.assertIsNone(rr._retry_after({"Retry-After": "Wed, 21 Oct 2026 07:28:00 GMT"}))
        self.assertIsNone(rr._retry_after({}))

    def test_at_least_six_attempts_and_other_errors_keep_the_short_pause(self):
        self.assertGreaterEqual(rr.ATTEMPTS, 6)
        slept, error = self.run_with(["URLError"] * 6)
        self.assertEqual(slept, [1.0, 2.0, 3.0, 4.0, 5.0])
        self.assertIn("failed after 6 attempts", error)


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


class ThrottledAnswers(unittest.TestCase):
    def answer(self, code, headers):
        import http.server
        import urllib.request

        class Handler(http.server.BaseHTTPRequestHandler):
            def do_GET(self):
                self.send_response(code)
                for key, value in headers.items():
                    self.send_header(key, value)
                self.send_header("Content-Length", "0")
                self.end_headers()

            def log_message(self, *args):
                pass

        server = http.server.HTTPServer(("127.0.0.1", 0), Handler)
        thread = threading.Thread(target=server.serve_forever, daemon=True)
        thread.start()
        self.addCleanup(thread.join)
        self.addCleanup(server.server_close)
        self.addCleanup(server.shutdown)
        with tempfile.TemporaryDirectory() as folder:
            url = "http://127.0.0.1:%d/001001.mp3" % server.server_port
            return rr._fetch(url, os.path.join(folder, "x.part"), urllib.request.build_opener())

    def test_429_with_retry_after(self):
        result = self.answer(429, {"Retry-After": "7"})
        self.assertIsInstance(result, rr.Throttled)
        self.assertEqual(result.pause, 7)
        self.assertEqual(rr._pause(result, 1, 1), 7)

    def test_503_without_retry_after(self):
        result = self.answer(503, {})
        self.assertIsInstance(result, rr.Throttled)
        self.assertIsNone(result.pause)
        self.assertEqual(rr._pause(result, 1, 1), rr.PAUSES[0])


if __name__ == "__main__":
    unittest.main()
