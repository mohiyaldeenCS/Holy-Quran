"""tafsir_release.py: the committed tafsirs.json, each refusal of its reader, the pin gate, the KFGQPC-only
sources file, the manifest's identity and the OUT allow-list. Synthetic bytes only: no tafsir, no Quran text."""

import contextlib
import copy
import hashlib
import io
import json
import os
import sys
import tempfile
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))

import recitation_release as rr  # noqa: E402
import tafsir_release as tfr  # noqa: E402

BOOKS = [183, 276, 440, 471, 473, 514]
PIN = {"name": "synthetic-manifest.json", "bytes": 10, "sha256": "a" * 64}
EMPTY = {"name": None, "bytes": None, "sha256": None}


def document(**replace):
    entries = [
        {"book": book, "id": "tafsir-ziydia-%d" % book, "version": 1,
         "manifest": dict(PIN), "database": dict(PIN, name="synthetic.sqlite")}
        for book in (1, 2)
    ]
    found = {"format": 1, "source_release": "synthetic-release", "in_catalogue": True, "first_use_tafsir": None,
             "tafsirs": entries}
    found.update(replace)
    return found


class TafsirsFileTest(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)

    def write(self, found):
        path = self.root / "tafsirs.json"
        path.write_text(json.dumps(found), encoding="utf-8")
        return str(path)

    def refused(self, found, message):
        with self.assertRaises(rr.ReleaseError) as caught:
            tfr.read_tafsirs(self.write(found))
        self.assertIn(message, str(caught.exception))

    def test_the_committed_file_lists_the_six_books_of_d225(self):
        found = tfr.read_tafsirs()
        self.assertEqual([e["book"] for e in found["tafsirs"]], BOOKS)
        self.assertEqual([(e["id"], e["version"]) for e in found["tafsirs"]], [("tafsir-ziydia-%d" % b, 1) for b in BOOKS])
        self.assertEqual(found["source_release"], "tafsir-ziydia-unsigned")

    def test_the_committed_file_lists_the_books_in_the_catalogue_with_book_183_as_first_use(self):
        found = tfr.read_tafsirs()
        self.assertEqual(found["first_use_tafsir"], "tafsir-ziydia-183")
        self.assertIs(found["in_catalogue"], True)

    def test_each_committed_pin_is_whole_or_empty(self):
        for entry in tfr.read_tafsirs()["tafsirs"]:
            for key in ("manifest", "database"):
                values = list(entry[key].values())
                self.assertTrue(all(v is None for v in values) or None not in values, (entry["book"], key))

    def test_a_synthetic_file_is_read(self):
        self.assertEqual(len(tfr.read_tafsirs(self.write(document()))["tafsirs"]), 2)

    def test_refusals(self):
        cases = [
            (document(format=2), "not the description of format 1"),
            (dict(document(), extra=1), "not the description of format 1"),
            (document(source_release="a/b"), "source_release is not a tag"),
            (document(tafsirs=[]), "lists no book"),
            (document(first_use_tafsir="tafsir-ziydia-9"), "first_use_tafsir is neither null"),
            (document(in_catalogue=1), "in_catalogue is not true or false"),
            (document(in_catalogue=False, first_use_tafsir="tafsir-ziydia-1"), "set while in_catalogue is false"),
        ]
        for change, message in (
            (lambda e: e.update(book=0), "book must be a positive integer"),
            (lambda e: e.update(book="1"), "book must be a positive integer"),
            (lambda e: e.update(id="tafsir-ziydia-3"), "id is not tafsir-ziydia-1"),
            (lambda e: e.update(version=0), "version must be a positive integer"),
            (lambda e: e.update(extra=1), "does not have exactly its keys"),
            (lambda e: e["manifest"].update(name="a/b"), "manifest.name is not a bare file name"),
            (lambda e: e["manifest"].update(name=".."), "manifest.name is not a bare file name"),
            (lambda e: e["manifest"].update(bytes=0), "manifest.bytes is not a positive integer"),
            (lambda e: e["database"].update(sha256="A" * 64), "database.sha256 is not 64"),
            (lambda e: e["database"].update(sha256=None), "database.sha256 is not 64"),
            (lambda e: e["manifest"].pop("bytes"), "manifest is not {name, bytes, sha256}"),
            (lambda e: e["database"].update(name=e["manifest"]["name"]), "have one name"),
        ):
            found = document()
            change(found["tafsirs"][0])
            cases.append((found, message))
        found = document()
        found["tafsirs"][1] = copy.deepcopy(found["tafsirs"][0])
        cases.append((found, "repeats book 1"))
        for found, message in cases:
            with self.subTest(message=message):
                self.refused(found, message)

    def test_an_unknown_book_is_refused(self):
        with self.assertRaises(rr.ReleaseError) as caught:
            tfr.entry_of_book("3", self.write(document()))
        self.assertIn("3 is not a book of tafsirs.json", str(caught.exception))

    def test_a_book_whose_pins_are_empty_is_refused_by_the_pin_gate(self):
        found = document()
        found["tafsirs"][0]["database"] = dict(EMPTY)
        entry = tfr.entry_of_book("1", self.write(found))
        with self.assertRaises(rr.ReleaseError) as caught:
            tfr.pinned(entry)
        self.assertIn("the database pin is not filled in", str(caught.exception))
        self.assertIs(tfr.pinned(tfr.entry_of_book("2", self.write(found)))["book"], 2)

    def test_lookup_prints_id_and_version_or_refuses(self):
        found = document()
        found["tafsirs"][1]["manifest"] = dict(EMPTY)
        path = self.write(found)
        printed, errors = io.StringIO(), io.StringIO()
        with contextlib.redirect_stdout(printed), contextlib.redirect_stderr(errors):
            codes = [tfr.main(["x", "--tafsirs", path, "lookup", book]) for book in ("1", "2", "3")]
        self.assertEqual(codes, [0, 1, 1])
        self.assertEqual(printed.getvalue(), "tafsir-ziydia-1 1\n")
        self.assertIn("the manifest pin is not filled in", errors.getvalue())


class SourcesTest(unittest.TestCase):
    def test_only_the_kfgqpc_pin_is_kept(self):
        with tempfile.TemporaryDirectory() as folder:
            dest = os.path.join(folder, "sources.json")
            tfr.kfgqpc_sources(dest)
            kept = json.loads(Path(dest).read_text(encoding="utf-8"))["sources"]
            committed = json.loads(Path(tfr.SOURCES).read_text(encoding="utf-8"))["sources"]
        self.assertEqual(kept, [s for s in committed if s["id"] == "kfgqpc-hafs"])

    def test_a_sources_file_without_that_pin_is_refused(self):
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / "in.json"
            path.write_text(json.dumps({"format": 1, "sources": []}), encoding="utf-8")
            with self.assertRaises(rr.ReleaseError):
                tfr.kfgqpc_sources(os.path.join(folder, "out.json"), str(path))


class IdentityAndOutTest(unittest.TestCase):
    DATA = b"synthetic database bytes"

    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        self.database = self.root / "tafsir.sqlite"
        self.database.write_bytes(self.DATA)

    def manifest(self, **replace):
        found = {
            "id": "tafsir-ziydia-1", "version": 1, "kind": "tafsir", "format_version": 2,
            "files": [{"name": "tafsir.sqlite", "bytes": len(self.DATA), "sha256": hashlib.sha256(self.DATA).hexdigest()}],
        }
        found.update(replace)
        return found

    def test_the_manifest_of_the_book(self):
        tfr.check_identity(self.manifest(), "tafsir-ziydia-1", 1, str(self.database), "w")

    def test_a_manifest_of_another_pack_or_file_is_refused(self):
        file = self.manifest()["files"][0]
        for replace, message in (
            ({"id": "tafsir-ziydia-2"}, "is not the format 2 tafsir pack"),
            ({"version": 2}, "is not the format 2 tafsir pack"),
            ({"kind": "text"}, "is not the format 2 tafsir pack"),
            ({"format_version": 3}, "is not the format 2 tafsir pack"),
            ({"files": [dict(file, name="text.sqlite")]}, "files are not exactly tafsir.sqlite"),
            ({"files": [file, file]}, "files are not exactly tafsir.sqlite"),
            ({"files": [dict(file, bytes=1)]}, "is not what the manifest records"),
            ({"files": [dict(file, sha256="0" * 64)]}, "is not what the manifest records"),
        ):
            with self.subTest(replace=replace), self.assertRaises(rr.ReleaseError) as caught:
                tfr.check_identity(self.manifest(**replace), "tafsir-ziydia-1", 1, str(self.database), "w")
            self.assertIn(message, str(caught.exception))

    def collected(self):
        pack = self.root / "packs" / "tafsir-ziydia-1" / "1"
        pack.mkdir(parents=True)
        (pack / "manifest.json").write_bytes(b"{}\n")
        (pack / "tafsir.sqlite").write_bytes(self.DATA)
        out = self.root / "out"
        out.mkdir()
        tfr.collect(str(self.root / "packs"), str(out), "tafsir-ziydia-1", 1)
        return out

    def test_collect_writes_the_four_files(self):
        out = self.collected()
        names = ["tafsir-ziydia-1-1-manifest.json", "tafsir-ziydia-1-1-tafsir.sqlite"]
        self.assertEqual(sorted(p.name for p in out.iterdir()), sorted(names + ["SHA256SUMS", "to-sign.txt"]))
        self.assertEqual((out / "to-sign.txt").read_bytes(), b"tafsir-ziydia-1-1-manifest.json\n")
        self.assertEqual((out / names[1]).read_bytes(), self.DATA)
        tfr.check_out(str(out), "tafsir-ziydia-1", 1)

    def test_check_out_refuses_anything_else(self):
        for change in (
            lambda out: (out / "font.ttf").write_bytes(b"x"),
            lambda out: (out / "SHA256SUMS").unlink(),
            lambda out: (out / "to-sign.txt").write_bytes(b"SHA256SUMS\n"),
            lambda out: (out / "tafsir-ziydia-1-1-tafsir.sqlite").write_bytes(b"changed"),
            lambda out: os.replace(out / "tafsir-ziydia-1-1-manifest.json", out / "manifest.json"),
        ):
            out = self.collected()
            change(out)
            with self.assertRaises(rr.ReleaseError):
                tfr.check_out(str(out), "tafsir-ziydia-1", 1)
            for path in (self.root / "packs", out):
                for child in sorted(path.rglob("*"), reverse=True):
                    child.rmdir() if child.is_dir() else child.unlink()
                path.rmdir()

    def test_collect_refuses_a_pack_with_another_file(self):
        pack = self.root / "packs" / "tafsir-ziydia-1" / "1"
        pack.mkdir(parents=True)
        (pack / "manifest.json").write_bytes(b"{}\n")
        (pack / "tafsir.sqlite").write_bytes(self.DATA)
        (pack / "manifest.json.sig").write_bytes(bytes(64))
        with self.assertRaises(rr.ReleaseError):
            tfr.collect(str(self.root / "packs"), str(self.root), "tafsir-ziydia-1", 1)


if __name__ == "__main__":
    unittest.main()
