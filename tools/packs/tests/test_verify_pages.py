"""The independent verifier of a pages pack: a built synthetic pack verifies, and every change to its
rows, drawings, tables, manifest or inputs is found."""

import hashlib
import json
import re
import shutil
import sqlite3
from contextlib import closing

from hqpack import hqpath
from hqpack.verify_pages import verify_pages_pack
from tests import pages_factory as pf


class VerifyCase(pf.PagesCase):
    def setUp(self):
        super().setUp()
        self.built = self.build().directory
        self.pack = self.work / "copy" / "pages-kfgqpc-1441" / "1"
        shutil.copytree(self.built, self.pack)

    def problems(self, hafs=None):
        return verify_pages_pack(self.pack, self.text_pack, hafs or self.hafs).problems

    def manifest(self, change):
        path = self.pack / "manifest.json"
        manifest = json.loads(path.read_text(encoding="utf-8"))
        change(manifest)
        path.write_text(json.dumps(manifest, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")

    def tamper(self, number, *statements):
        """Runs SQL on a part, then lists its new size and hash, so that only the rule under test fails."""
        path = self.pack / ("pages-%02d.sqlite" % number)
        with closing(sqlite3.connect(path, isolation_level=None)) as db:
            for statement in statements:
                if isinstance(statement, tuple):
                    db.execute(*statement)
                else:
                    db.execute(statement)
            db.execute("VACUUM")
        data = path.read_bytes()

        def listed(manifest):
            manifest["parts"][number - 1].update(bytes=len(data), sha256=hashlib.sha256(data).hexdigest())

        self.manifest(listed)

    def assert_found(self, pattern):
        problems = self.problems()
        self.assertTrue(any(re.search(pattern, p) for p in problems), problems)


class VerifyPagesTest(VerifyCase):
    def test_the_built_pack_verifies(self):
        self.assertEqual(self.problems(), [])

    def test_a_part_whose_bytes_differ_from_its_entry(self):
        path = self.pack / "pages-02.sqlite"
        path.write_bytes(path.read_bytes() + b"\0")
        self.assert_found("pages-02.sqlite has .* bytes; its parts entry")

    def test_a_mark_moved_off_its_line_end(self):
        self.tamper(2, "UPDATE ayah_mark SET line = 14 WHERE surah = 3 AND ayah = 1")
        self.assert_found("3:1: no one mark on its page and line_end")
        self.assert_found("ayah_mark rows are not what the decoded pages measure")

    def test_a_mark_removed(self):
        self.tamper(2, "DELETE FROM ayah_mark WHERE surah = 2 AND ayah = 2")
        self.assert_found("2:2: no one mark")
        self.assert_found("counts.marks is 8; the parts hold 7")

    def test_an_ayah_line_changed(self):
        self.tamper(2, "UPDATE ayah_line SET line_start = 1 WHERE surah = 3 AND ayah = 1")
        self.assert_found("ayah_line is not hafsData's")

    def test_a_line_row_missing_or_empty(self):
        self.tamper(2, "DELETE FROM line WHERE page = 4 AND line = 9")
        self.assert_found("3:1: line 9 of its span has no line row")
        self.tamper(1, "UPDATE line SET right = left WHERE line = 5")
        self.assert_found("page 1 line 5: the line is out of range, empty")

    def test_a_drawing_hash_or_drawing_changed(self):
        self.tamper(2, "UPDATE page SET drawing_sha256 = '%s' WHERE number = 3" % ("0" * 64))
        self.assert_found("page 3: drawing_sha256 is not the hash")

    def test_drawings_swapped_between_pages(self):
        self.tamper(2, "UPDATE page SET drawing = (SELECT drawing FROM page WHERE number = 3), "
                       "drawing_sha256 = (SELECT drawing_sha256 FROM page WHERE number = 3) WHERE number = 4")
        self.assert_found("not what the decoded pages measure|line .* has no ink|rosettes")

    def test_a_shared_table_that_is_not_the_parts_own(self):
        self.tamper(2, ("UPDATE part SET shared = ?", (hqpath.xz_container(hqpath.encode_table([])),)))
        self.assert_found("pages-02.sqlite: a record's table index is out of range")

    def test_a_schema_or_header_change(self):
        self.tamper(1, "PRAGMA user_version = 4")
        self.assert_found("user_version is 4, not 5")
        self.tamper(2, "CREATE INDEX extra ON line(top)")
        self.assert_found("pages-02.sqlite: the schema holds an object")

    def test_parts_cut_elsewhere(self):
        self.manifest(lambda m: m["parts"][0].update(last_page=2))
        self.assert_found("parts are not cut where hafsData's juz begin")

    def test_manifest_fields(self):
        for change, pattern in (
            (lambda m: m["counts"].update(lines=41), "counts.lines is 41; the parts hold 42"),
            (lambda m: m["sources"][0].update(url="https://example.invalid/other.zip"), r"sources\[0\]\.url"),
            (lambda m: m["sources"][0]["licence"].update(allows_export=True), "allows export"),
            (lambda m: m["text_pack"]["surah_sha256"].update({"1": "0" * 64}), "text_pack is not"),
            (lambda m: m.update(drawing={"encoding": "hqpath", "version": 2, "scale": 1000}), "drawing"),
            (lambda m: m.update(files=[]), "unknown field|files"),
            (lambda m: m.update(format_version=4), "format_version is not 5"),
        ):
            with self.subTest(pattern=pattern):
                shutil.copy(self.built / "manifest.json", self.pack / "manifest.json")
                self.manifest(change)
                self.assert_found(pattern)

    def test_other_hafs_data_or_an_extra_file(self):
        other = self.inputs / "hafsData_v2-0.json"
        other.write_bytes(self.hafs.read_bytes() + b"\n")
        self.assertTrue(any("hafsData is not the file" in p for p in self.problems(hafs=other)))
        (self.pack / "pages-03.sqlite").write_bytes(b"")
        self.assert_found("unexpected entry pages-03.sqlite")
