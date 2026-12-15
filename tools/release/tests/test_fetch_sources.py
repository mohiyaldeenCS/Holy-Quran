import hashlib
import http.client
import io
import json
import os
import stat
import subprocess
import sys
import tempfile
import threading
import unittest
from http.server import BaseHTTPRequestHandler, HTTPServer
from unittest import mock
import urllib.error
import warnings
import zipfile

import fetch_sources as fs

HERE = os.path.dirname(os.path.abspath(__file__))
SYNTHETIC = b"synthetic member, not a source\n"
OTHER = b"synthetic other member\n"
PLAIN = b"<synthetic/>\n"


def quiet(message):
    pass


def sha(data):
    return hashlib.sha256(data).hexdigest()


def make_zip(members, links=(), encrypt=()):
    """members: list of (name, bytes); duplicates allowed."""
    buffer = io.BytesIO()
    with warnings.catch_warnings():
        warnings.simplefilter("ignore")
        with zipfile.ZipFile(buffer, "w") as archive:
            for name, data in members:
                info = zipfile.ZipInfo(name)
                if name in links:
                    info.external_attr = (stat.S_IFLNK | 0o777) << 16
                archive.writestr(info, data)
    raw = bytearray(buffer.getvalue())
    for name in encrypt:
        start = raw.find(b"PK\x01\x02")
        while start >= 0:
            length = int.from_bytes(raw[start + 28 : start + 30], "little")
            if bytes(raw[start + 46 : start + 46 + length]) == name.encode():
                raw[start + 8] |= 0x1
            start = raw.find(b"PK\x01\x02", start + 4)
    return bytes(raw)


def zip_source(archive, **changes):
    source = {
        "id": "zipped",
        "kind": "zip",
        "url": "https://example.invalid/a.zip",
        "size": len(archive),
        "md5": hashlib.md5(archive, usedforsecurity=False).hexdigest(),
        "sha1": hashlib.sha1(archive, usedforsecurity=False).hexdigest(),
        "sha256": sha(archive),
        "members": [
            {
                "path": "top dir/data/a.txt",
                "out": "data/a.txt",
                "size": len(SYNTHETIC),
                "sha256": sha(SYNTHETIC),
            }
        ],
    }
    source.update(changes)
    return source


def file_source(**changes):
    source = {
        "id": "plain",
        "kind": "file",
        "file": "plain.xml",
        "url": "https://example.invalid/plain.xml",
        "size": len(PLAIN),
        "sha256": sha(PLAIN),
    }
    source.update(changes)
    return source


def serving(bodies):
    def fetch(url, dest, limit):
        with open(dest, "wb") as handle:
            handle.write(bodies[url])

    return fetch


ARCHIVE_MEMBERS = [("pages/", b""), ("pages/001.ai", SYNTHETIC), ("pages/002.ai", OTHER)]


def archive_source(archive, **changes):
    source = {
        "id": "pages",
        "kind": "archive",
        "file": "pages.zip",
        "url": "https://example.invalid/pages.zip",
        "size": len(archive),
        "sha256": sha(archive),
        "members": [
            {"path": name, "size": len(data), "sha256": sha(data)} for name, data in ARCHIVE_MEMBERS[1:]
        ],
    }
    source.update(changes)
    return source


GOOD_MEMBERS = [("top dir/data/", b""), ("top dir/data/a.txt", SYNTHETIC), ("top dir/other.bin", OTHER)]


class RunTest(unittest.TestCase):
    def setUp(self):
        self.parent = tempfile.TemporaryDirectory()
        self.addCleanup(self.parent.cleanup)
        self.out = os.path.join(self.parent.name, "out")

    def run_sources(self, sources, bodies):
        fs.run(sources, self.out, fetch=serving(bodies), log=quiet)

    def assert_stops(self, sources, bodies, text):
        with self.assertRaises(fs.SourceError) as caught:
            self.run_sources(sources, bodies)
        self.assertIn(text, str(caught.exception))
        self.assertEqual(os.listdir(self.out), [])
        self.assertEqual(os.listdir(self.parent.name), ["out"])

    def test_success_extracts_only_pinned_members_and_marks_good(self):
        archive = make_zip(GOOD_MEMBERS)
        source = zip_source(archive)
        plain = file_source()
        self.run_sources(
            [source, plain],
            {source["url"]: archive, plain["url"]: PLAIN},
        )
        self.assertEqual(
            sorted(os.listdir(self.out)), [fs.MARKER, "plain", "zipped"]
        )
        with open(os.path.join(self.out, "zipped", "data", "a.txt"), "rb") as handle:
            self.assertEqual(handle.read(), SYNTHETIC)
        with open(os.path.join(self.out, "plain", "plain.xml"), "rb") as handle:
            self.assertEqual(handle.read(), PLAIN)
        self.assertEqual(os.listdir(os.path.join(self.out, "zipped")), ["data"])
        with open(os.path.join(self.out, fs.MARKER), encoding="utf-8") as handle:
            marker = json.load(handle)
        self.assertEqual(marker["sources"][0]["files"], ["data/a.txt"])
        self.assertEqual(os.listdir(self.parent.name), ["out"])

    def test_existing_empty_folder_is_accepted(self):
        os.mkdir(self.out)
        plain = file_source()
        self.run_sources([plain], {plain["url"]: PLAIN})
        self.assertIn(fs.MARKER, os.listdir(self.out))

    def test_non_empty_folder_is_refused_and_left_alone(self):
        os.mkdir(self.out)
        with open(os.path.join(self.out, "mine.txt"), "w") as handle:
            handle.write("x")
        plain = file_source()
        with self.assertRaises(fs.SourceError):
            self.run_sources([plain], {plain["url"]: PLAIN})
        self.assertEqual(os.listdir(self.out), ["mine.txt"])

    def test_symbolic_link_folder_is_refused(self):
        real = os.path.join(self.parent.name, "real")
        os.mkdir(real)
        os.symlink(real, self.out)
        plain = file_source()
        with self.assertRaises(fs.SourceError):
            self.run_sources([plain], {plain["url"]: PLAIN})
        self.assertEqual(os.listdir(real), [])

    def test_plain_file_hash_mismatch(self):
        plain = file_source()
        self.assert_stops([plain], {plain["url"]: b"<synthetic\\>\n"}, "sha256")

    def test_plain_file_longer_than_pinned(self):
        plain = file_source()
        self.assert_stops([plain], {plain["url"]: PLAIN + b"x"}, "longer than")

    def test_plain_file_shorter_than_pinned(self):
        plain = file_source()
        self.assert_stops([plain], {plain["url"]: PLAIN[:-1]}, "size is")

    def test_zip_sha256_mismatch(self):
        archive = make_zip(GOOD_MEMBERS)
        source = zip_source(archive, sha256="0" * 64)
        self.assert_stops([source], {source["url"]: archive}, "sha256")

    def test_zip_md5_mismatch(self):
        archive = make_zip(GOOD_MEMBERS)
        source = zip_source(archive, md5="0" * 32)
        self.assert_stops([source], {source["url"]: archive}, "md5")

    def test_zip_sha1_mismatch(self):
        archive = make_zip(GOOD_MEMBERS)
        source = zip_source(archive, sha1="0" * 40)
        self.assert_stops([source], {source["url"]: archive}, "sha1")

    def test_one_bad_source_empties_the_good_ones_too(self):
        good = file_source()
        bad = file_source(id="bad", sha256="0" * 64)
        self.assert_stops(
            [good, bad], {good["url"]: PLAIN, bad["url"]: PLAIN}, "sha256"
        )

    def test_not_a_zip(self):
        junk = b"not a zip at all"
        source = zip_source(junk)
        self.assert_stops([source], {source["url"]: junk}, "not a readable zip")

    def test_member_missing(self):
        archive = make_zip([("top dir/other.bin", OTHER)])
        source = zip_source(archive)
        self.assert_stops([source], {source["url"]: archive}, "missing from the zip")

    def test_member_content_differs(self):
        archive = make_zip([("top dir/data/a.txt", SYNTHETIC[:-1])])
        source = zip_source(archive)
        self.assert_stops([source], {source["url"]: archive}, "the zip says")

    def test_member_hash_differs_at_equal_length(self):
        altered = bytes([SYNTHETIC[0] ^ 1]) + SYNTHETIC[1:]
        archive = make_zip([("top dir/data/a.txt", altered)])
        source = zip_source(archive)
        self.assert_stops([source], {source["url"]: archive}, "sha256 is")

    def test_member_larger_than_pinned(self):
        archive = make_zip([("top dir/data/a.txt", SYNTHETIC + b"more")])
        source = zip_source(archive)
        self.assert_stops([source], {source["url"]: archive}, "the zip says")

    def test_absolute_member_anywhere_in_the_zip(self):
        archive = make_zip(GOOD_MEMBERS + [("/etc/synthetic", OTHER)])
        source = zip_source(archive)
        self.assert_stops([source], {source["url"]: archive}, "absolute path")

    def test_parent_component_member_anywhere_in_the_zip(self):
        archive = make_zip(GOOD_MEMBERS + [("top dir/../../escape", OTHER)])
        source = zip_source(archive)
        self.assert_stops([source], {source["url"]: archive}, "'..'")

    def test_backslash_member(self):
        archive = make_zip(GOOD_MEMBERS + [("top dir\\evil", OTHER)])
        source = zip_source(archive)
        self.assert_stops([source], {source["url"]: archive}, "backslash")

    def test_symbolic_link_member(self):
        archive = make_zip(GOOD_MEMBERS + [("link", b"/etc/passwd")], links=("link",))
        source = zip_source(archive)
        self.assert_stops([source], {source["url"]: archive}, "symbolic link")

    def test_symbolic_link_at_a_pinned_name(self):
        archive = make_zip([("top dir/data/a.txt", SYNTHETIC)], links=("top dir/data/a.txt",))
        source = zip_source(archive)
        self.assert_stops([source], {source["url"]: archive}, "symbolic link")

    def test_duplicate_member_names(self):
        archive = make_zip(GOOD_MEMBERS + [("top dir/data/a.txt", OTHER)])
        source = zip_source(archive)
        self.assert_stops([source], {source["url"]: archive}, "duplicate zip member")

    def test_encrypted_member(self):
        archive = make_zip(GOOD_MEMBERS + [("secret", OTHER)], encrypt=("secret",))
        source = zip_source(archive)
        self.assert_stops([source], {source["url"]: archive}, "encrypted")

    def test_a_failed_fetch_leaves_nothing(self):
        def broken(url, dest, limit):
            with open(dest, "wb") as handle:
                handle.write(b"partial")
            raise fs.SourceError("connection lost")

        with self.assertRaises(fs.SourceError):
            fs.run([file_source()], self.out, fetch=broken, log=quiet)
        self.assertEqual(os.listdir(self.out), [])


class ArchiveTest(unittest.TestCase):
    setUp = RunTest.setUp
    run_sources = RunTest.run_sources
    assert_stops = RunTest.assert_stops

    def test_an_archive_is_kept_whole_and_its_members_checked_in_place(self):
        archive = make_zip(ARCHIVE_MEMBERS)
        source = archive_source(archive)
        self.run_sources(fs.select([source, file_source()], ["pages"]), {source["url"]: archive})
        self.assertEqual(sorted(os.listdir(self.out)), [fs.MARKER, "pages"])
        self.assertEqual(os.listdir(os.path.join(self.out, "pages")), ["pages.zip"])
        with open(os.path.join(self.out, "pages", "pages.zip"), "rb") as handle:
            self.assertEqual(handle.read(), archive)

    def test_an_archive_is_fetched_only_when_named(self):
        archive = make_zip(ARCHIVE_MEMBERS)
        self.assertEqual([s["id"] for s in fs.select([archive_source(archive), file_source()])], ["plain"])
        with self.assertRaises(fs.SourceError):
            fs.select([file_source()], ["pages"])

    def test_a_member_whose_bytes_differ_stops(self):
        archive = make_zip([ARCHIVE_MEMBERS[0], ARCHIVE_MEMBERS[1], ("pages/002.ai", OTHER[::-1])])
        source = archive_source(archive)
        self.assert_stops([source], {source["url"]: archive}, "the pin says")

    def test_members_in_another_order_or_an_extra_member_stop(self):
        for members in (
            [ARCHIVE_MEMBERS[0], ARCHIVE_MEMBERS[2], ARCHIVE_MEMBERS[1]],
            ARCHIVE_MEMBERS + [("pages/003.ai", b"x")],
        ):
            archive = make_zip(members)
            source = archive_source(archive)
            self.assert_stops([source], {source["url"]: archive}, "exactly the pinned members in order")


class LoadSourcesTest(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.TemporaryDirectory()
        self.addCleanup(self.dir.cleanup)

    def load(self, document):
        path = os.path.join(self.dir.name, "sources.json")
        with open(path, "w", encoding="utf-8") as handle:
            handle.write(document if isinstance(document, str) else json.dumps(document))
        return fs.load_sources(path)

    def document(self, **changes):
        archive = make_zip(GOOD_MEMBERS)
        source = zip_source(archive)
        source.update(changes)
        return {"format": 1, "sources": [source, file_source()]}

    def refuses(self, document, text):
        with self.assertRaises(fs.SourceError) as caught:
            self.load(document)
        self.assertIn(text, str(caught.exception))

    def test_a_valid_document_loads(self):
        self.assertEqual(len(self.load(self.document())), 2)

    def test_not_json(self):
        self.refuses("{", "cannot read")

    def test_wrong_format(self):
        document = self.document()
        document["format"] = 2
        self.refuses(document, "format")

    def test_plain_http_url(self):
        self.refuses(self.document(url="http://example.invalid/a.zip"), "https")

    def test_uppercase_or_short_hash(self):
        self.refuses(self.document(sha256="A" * 64), "sha256")
        self.refuses(self.document(md5="ab"), "md5")

    def test_missing_size(self):
        document = self.document()
        del document["sources"][0]["size"]
        self.refuses(document, "size")

    def test_unknown_kind(self):
        self.refuses(self.document(kind="tar"), "kind")

    def test_repeated_id(self):
        document = self.document()
        document["sources"][1]["id"] = document["sources"][0]["id"]
        self.refuses(document, "repeated id")

    def test_pinned_path_that_climbs_or_is_absolute(self):
        for bad in ("../x", "/x", "a/../x", "a//x"):
            document = self.document()
            document["sources"][0]["members"][0]["path"] = bad
            self.refuses(document, "component" if "." in bad or "//" in bad else "absolute")

    def test_out_name_that_climbs_or_repeats(self):
        document = self.document()
        document["sources"][0]["members"][0]["out"] = "../x"
        self.refuses(document, "out")
        document = self.document()
        member = document["sources"][0]["members"][0]
        document["sources"][0]["members"].append(dict(member, path="top dir/other.bin"))
        self.refuses(document, "out must be a new file name")

    def test_plain_file_name_with_a_folder(self):
        document = self.document()
        document["sources"][1]["file"] = "a/b.xml"
        self.refuses(document, "plain name")

    def test_the_real_pins_load(self):
        sources = fs.load_sources(os.path.join(os.path.dirname(HERE), "sources.json"))
        self.assertEqual(
            [s["id"] for s in sources],
            ["kfgqpc-hafs", "tanzil-text", "tanzil-metadata", "quran-align", "kfgqpc-pages-1441"],
        )
        self.assertEqual([s["id"] for s in fs.select(sources)], ["kfgqpc-hafs", "tanzil-text", "tanzil-metadata", "quran-align"])

    def test_the_real_page_pins_are_the_604_pages_of_d260(self):
        sources = fs.load_sources(os.path.join(os.path.dirname(HERE), "sources.json"))
        pages = fs.select(sources, ["kfgqpc-pages-1441"])[0]
        self.assertEqual((pages["kind"], pages["size"], pages["sha256"]), (
            "archive", 443825492, "c2fa8d93a7c4f689b58eb32756e1ae56cd1b7ce4826f63e09723be8b092224fb"))
        self.assertEqual(pages["url"], "https://qurancomplex.gov.sa/files/downloads/1441-mushaf-hafs-ai.zip")
        self.assertEqual(
            [m["path"] for m in pages["members"]],
            ["1441-mushaf-hafs-ai/%03d___Hafs39__DM.ai" % n for n in range(1, 605)],
        )

    def test_an_archive_pin_has_no_out_and_no_repeat(self):
        archive = make_zip(ARCHIVE_MEMBERS)
        document = {"format": 1, "sources": [archive_source(archive)]}
        document["sources"][0]["members"][0]["out"] = "x"
        self.refuses(document, "a field other than")
        document = {"format": 1, "sources": [archive_source(archive)]}
        document["sources"][0]["members"].append(dict(document["sources"][0]["members"][0]))
        self.refuses(document, "a repeated pin")


class MainTest(unittest.TestCase):
    def test_usage_and_a_bad_pins_file(self):
        self.assertEqual(fs.main([]), 2)
        self.assertEqual(fs.main(["out", "--only"]), 2)
        self.assertEqual(fs.main(["out", "--sources", "a", "--sources", "b"]), 2)
        self.assertEqual(fs.main(["--only", "x"]), 2)
        with tempfile.TemporaryDirectory() as parent:
            pins = os.path.join(parent, "bad.json")
            with open(pins, "w") as handle:
                handle.write("[]")
            out = os.path.join(parent, "out")
            self.assertEqual(fs.main([out, "--sources", pins]), 1)
            self.assertEqual(os.listdir(parent), ["bad.json"])

    def test_help_prints_usage_and_writes_nothing(self):
        with tempfile.TemporaryDirectory() as folder:
            result = subprocess.run(
                [sys.executable, "-I", fs.__file__, "--help"],
                cwd=folder, capture_output=True, text=True, check=False,
            )
            self.assertEqual(result.returncode, 0)
            self.assertIn("usage: fetch_sources.py", result.stdout)
            self.assertEqual(os.listdir(folder), [])

    def test_missing_parent_is_a_clean_stop(self):
        with tempfile.TemporaryDirectory() as parent:
            pins = os.path.join(parent, "pins.json")
            entry = {
                "id": "a", "url": "https://example.invalid/a", "size": 1,
                "sha256": "0" * 64, "kind": "file", "file": "a.bin",
            }
            with open(pins, "w") as handle:
                json.dump({"format": 1, "sources": [entry]}, handle)
            out = os.path.join(parent, "missing", "out")
            self.assertEqual(fs.main([out, "--sources", pins]), 1)

    def test_incomplete_read_is_a_clean_stop(self):
        with mock.patch.object(fs, "load_sources", return_value=[]), mock.patch.object(
            fs, "run", side_effect=http.client.IncompleteRead(b"x")
        ):
            self.assertEqual(fs.main(["out"]), 1)


class _Handler(BaseHTTPRequestHandler):
    hits = {}

    def log_message(self, *args):
        pass

    def do_GET(self):
        _Handler.hits[self.path] = _Handler.hits.get(self.path, 0) + 1
        if self.path == "/ok":
            self.send_response(200)
            self.send_header("Content-Length", str(len(SYNTHETIC)))
            self.end_headers()
            self.wfile.write(SYNTHETIC)
        elif self.path == "/short":
            self.send_response(200)
            self.send_header("Transfer-Encoding", "chunked")
            self.end_headers()
            self.wfile.write(b"64\r\n" + SYNTHETIC)
            self.close_connection = True
        else:
            self.send_response(404)
            self.send_header("Content-Length", "0")
            self.end_headers()


class DownloadTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.server = HTTPServer(("127.0.0.1", 0), _Handler)
        cls.base = f"http://127.0.0.1:{cls.server.server_port}"
        threading.Thread(target=cls.server.serve_forever, daemon=True).start()

    @classmethod
    def tearDownClass(cls):
        cls.server.shutdown()
        cls.server.server_close()

    def setUp(self):
        _Handler.hits = {}
        patch = mock.patch.object(fs.time, "sleep")
        patch.start()
        self.addCleanup(patch.stop)

    def fetch(self, path, limit):
        with tempfile.TemporaryDirectory() as folder:
            dest = os.path.join(folder, "f")
            fs.download(self.base + path, dest, limit)
            with open(dest, "rb") as handle:
                return handle.read()

    def test_success(self):
        self.assertEqual(self.fetch("/ok", 1000), SYNTHETIC)

    def test_size_limit_exceeded(self):
        with self.assertRaises(fs.SourceError):
            self.fetch("/ok", len(SYNTHETIC) - 1)

    def test_404_is_not_retried(self):
        with self.assertRaises(fs.SourceError):
            self.fetch("/missing", 1000)
        self.assertEqual(_Handler.hits["/missing"], 1)

    def test_incomplete_read_is_retried(self):
        with self.assertRaises(fs.SourceError):
            self.fetch("/short", 1000)
        self.assertEqual(_Handler.hits["/short"], fs.ATTEMPTS)


class RedirectTest(unittest.TestCase):
    def test_redirect_to_plain_http_is_refused(self):
        handler = fs._HttpsOnly()
        with self.assertRaises(urllib.error.URLError):
            handler.redirect_request(None, None, 302, "Found", {}, "http://example.invalid/")


if __name__ == "__main__":
    unittest.main()
