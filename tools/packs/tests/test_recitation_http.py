"""End to end over HTTP: a synthetic folder and a built pack and catalogue are served from 127.0.0.1,
and every indexed URL resolves to bytes with the recorded size and SHA-256."""

from __future__ import annotations

import functools
import hashlib
import http.server
import json
import sqlite3
import tempfile
import threading
import unittest
import urllib.request
from pathlib import Path
from urllib.parse import urlsplit

from tests import recitation_factory as rf
from tests.test_catalogue import HOST, listing
from tests.test_recitation_build import run_cli


class _Quiet(http.server.SimpleHTTPRequestHandler):
    def log_message(self, *args):
        pass


def fetch(url):
    with urllib.request.urlopen(url, timeout=10) as response:
        assert response.status == 200
        return response.read()


class HttpTest(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        self.work = rf.Work(self.root / "work")
        self.assertEqual(run_cli(*self.work.args())[0], 0)
        # One served tree: <served>/audio/ is the folder, <served>/release/ holds the pack's files and the catalogue.
        self.served = self.root / "served"
        (self.served / "audio").mkdir(parents=True)
        for path in self.work.audio.iterdir():
            (self.served / "audio" / path.name).write_bytes(path.read_bytes())
        (self.served / "release").mkdir()
        for name in ("manifest.json", "recitation.sqlite"):
            (self.served / "release" / ("pack-" + name)).write_bytes((self.work.pack / name).read_bytes())
        handler = functools.partial(_Quiet, directory=str(self.served))
        self.server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), handler)
        self.addCleanup(self.server.server_close)
        threading.Thread(target=self.server.serve_forever, daemon=True).start()
        self.addCleanup(self.server.shutdown)
        self.local = "http://127.0.0.1:%d/" % self.server.server_address[1]

    def test_every_indexed_url_resolves_to_the_recorded_size_and_hash(self):
        db = sqlite3.connect((self.work.pack / "recitation.sqlite").as_uri() + "?mode=ro", uri=True)
        (base_url,) = db.execute("SELECT base_url FROM recitation").fetchone()
        self.assertEqual(base_url, rf.BASE_URL)
        rows = db.execute("SELECT path, bytes, sha256 FROM file ORDER BY path").fetchall()
        self.assertEqual(len(rows), 9)
        for path, size, sha256 in rows:
            # The pack's https base is the folder's address; the test serves the same folder from the local server.
            data = fetch(self.local + "audio/" + path)
            self.assertEqual((len(data), hashlib.sha256(data).hexdigest()), (size, sha256), path)

    def test_a_file_that_changed_after_indexing_is_caught_by_the_recorded_hash(self):
        row = sqlite3.connect((self.work.pack / "recitation.sqlite").as_uri() + "?mode=ro", uri=True).execute(
            "SELECT path, bytes, sha256 FROM file ORDER BY path LIMIT 1"
        ).fetchone()
        (self.served / "audio" / row[0]).write_bytes(rf.mp3(1000))
        data = fetch(self.local + "audio/" + row[0])
        self.assertNotEqual(hashlib.sha256(data).hexdigest(), row[2])

    def test_the_catalogue_urls_resolve_to_the_listed_manifest_and_files(self):
        description = {
            "date": "2026-03-04",
            "packs": [
                dict(
                    listing("pack", self.work.pack, ["recitation.sqlite"]),
                    manifest_url=HOST + "pack-manifest.json",
                    file_urls={"recitation.sqlite": HOST + "pack-recitation.sqlite"},
                )
            ],
            "recitations": [{"id": "synthetic-reciter-style", "pack": rf.PACK_ID, "rights_complete": True, "word_timing": False}],
        }
        config = self.root / "catalogue-description.json"
        config.write_text(json.dumps(description), encoding="utf-8")
        out = self.root / "catalogue.json"
        code, text, err = run_cli("catalogue", "--config", config, "--out", out)
        self.assertEqual((code, err), (0, ""), text)
        catalogue = json.loads(out.read_bytes())
        (pack,) = catalogue["packs"]
        for listed in [pack["manifest"]] + pack["files"]:
            # The release host is a placeholder; the test fetches the same path from the local server.
            data = fetch(self.local + urlsplit(listed["url"]).path.lstrip("/"))
            self.assertEqual((len(data), hashlib.sha256(data).hexdigest()), (listed["bytes"], listed["sha256"]), listed["url"])


if __name__ == "__main__":
    unittest.main()
