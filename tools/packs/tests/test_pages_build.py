"""`pack.py pages` on synthetic pages: the pack it writes, the same bytes twice, and every stop."""

import json
import sqlite3
import unittest
from contextlib import closing

from hqpack import cli, pages_layout
from hqpack.errors import PackError
from hqpack.pages_layout import AyahRow
from tests import pages_factory as pf
from tests import pdf_factory as f
from tests.test_recitation_build import run_cli


def query(path, sql):
    with closing(sqlite3.connect(path.as_uri() + "?mode=ro&immutable=1", uri=True)) as db:
        return db.execute(sql).fetchall()


class BuiltTest(pf.PagesCase):
    def setUp(self):
        super().setUp()
        self.result = self.build()
        self.pack = self.result.directory
        self.manifest = json.loads((self.pack / "manifest.json").read_text(encoding="utf-8"))

    def test_the_directory_and_the_manifest(self):
        self.assertEqual(sorted(p.name for p in self.pack.iterdir()), ["manifest.json", "pages-01.sqlite", "pages-02.sqlite"])
        m = self.manifest
        self.assertEqual(list(m), ["format", "format_version", "id", "kind", "version", "changelog", "riwaya", "text_pack",
                                   "edition", "page_size", "drawing", "sources", "parts", "counts", "reviews"])
        self.assertEqual((m["format_version"], m["id"], m["kind"], m["riwaya"]), (5, "pages-kfgqpc-1441", "pages", "hafs"))
        self.assertEqual(m["edition"], {"id": "kfgqpc-madinah-1441", "pages": 4, "lines": 15})
        self.assertEqual(m["page_size"], {"width": 382677, "height": 547086})
        self.assertEqual(m["drawing"], {"encoding": "hqpath", "version": 1, "scale": 1000})
        self.assertEqual(m["counts"], {"pages": 4, "ayat": 8, "lines": 42, "marks": 8})
        self.assertEqual([(p["file"], p["first_page"], p["last_page"]) for p in m["parts"]],
                         [("pages-01.sqlite", 1, 1), ("pages-02.sqlite", 2, 4)])

    def test_the_sources_and_the_binding(self):
        base = json.loads((self.text_pack / "manifest.json").read_text(encoding="utf-8"))
        text = [s for s in base["sources"] if s["role"] == "text"][0]
        pages, lines = self.manifest["sources"]
        self.assertEqual(lines, dict(text, role="page_lines"))
        self.assertEqual((pages["role"], pages["registry_row"], pages["trust_grade"], pages["options"]), ("pages", 3, "A", None))
        self.assertEqual((pages["url"], pages["file_sha256"]), (pf.pages_edition.ZIP.url, pf.pages_edition.ZIP.sha256))
        self.assertEqual(pages["licence"], dict(text["licence"], allows_export=False))
        self.assertEqual(self.manifest["text_pack"], {"id": base["id"], "surah_sha256": base["surah_sha256"]})

    def test_the_part_files(self):
        part = self.pack / "pages-02.sqlite"
        self.assertEqual(query(part, "PRAGMA user_version"), [(5,)])
        self.assertEqual(query(part, "PRAGMA application_id"), [(1213288523,)])
        self.assertEqual(query(part, "SELECT number, first_page, last_page FROM part"), [(2, 2, 4)])
        self.assertEqual([r[0] for r in query(part, "SELECT number FROM page")], [2, 3, 4])
        self.assertEqual(query(part, "SELECT surah, ayah, page, line_start, line_end FROM ayah_line"),
                         [(1, 4, 2, 2, 4), (2, 1, 2, 6, 8), (2, 2, 3, 1, 7), (2, 3, 3, 7, 15), (3, 1, 4, 2, 15)])
        self.assertEqual(query(part, "SELECT surah, ayah, line FROM ayah_mark"),
                         [(1, 4, 4), (2, 1, 8), (2, 2, 7), (2, 3, 15), (3, 1, 15)])
        marks = query(self.pack / "pages-01.sqlite", "SELECT surah, ayah, line, left, right FROM ayah_mark")
        self.assertEqual([m[:3] for m in marks], [(1, 1, 3), (1, 2, 3), (1, 3, 8)])
        self.assertGreater(marks[0][3], marks[1][4])
        lines = query(part, "SELECT page, line, top, bottom FROM line WHERE page = 3 ORDER BY line")
        self.assertEqual(len(lines), 15)
        self.assertTrue(all(a[3] == b[2] for a, b in zip(lines, lines[1:])))
        self.assertEqual(lines[0][2] - lines[0][3], 30000)

    def test_the_report_is_ascii_and_beside_the_pack(self):
        report = json.loads(self.result.report.read_bytes().decode("ascii"))
        self.assertEqual(report["format"], "holyquran-pages-report")
        self.assertEqual([p["page"] for p in report["pages_whose_bands_differ_from_their_lines"]], [1, 2])
        self.assertEqual(self.result.report.name, "1.pages-report.json")

    def test_two_builds_give_the_same_bytes(self):
        again = self.build(out=self.work / "again").directory
        for name in ("manifest.json", "pages-01.sqlite", "pages-02.sqlite"):
            self.assertEqual((self.pack / name).read_bytes(), (again / name).read_bytes(), name)

    def test_the_command_line_verifies_it(self):
        code, out, err = run_cli("verify", self.pack, "--text-pack", self.text_pack, "--hafs-data", self.hafs)
        self.assertEqual(code, 0, out + err)
        self.assertIn("counts pages 4 ayat 8 lines 42 marks 8", out)
        for args in (("--text-pack", self.text_pack), ("--text-pack", self.text_pack, "--hafs-data", self.hafs, "--font", self.hafs)):
            self.assertEqual(run_cli("verify", self.pack, *args)[0], cli.EX_USAGE)

    def test_a_version_is_never_rebuilt(self):
        with self.assertRaisesRegex(PackError, "never rebuilt"):
            self.build()


class CommandLineTest(pf.PagesCase):
    def test_pages_builds_and_prints_sizes(self):
        code, out, err = run_cli(*self.cli_args())
        self.assertEqual(code, 0, out + err)
        self.assertIn("pages-02.sqlite pages 2-4 bytes", out)
        self.assertIn("verified", out)


class StopTest(pf.PagesCase):
    def assert_stops(self, pattern, **replace):
        with self.assertRaisesRegex(PackError, pattern):
            self.build(**replace)
        self.assert_nothing_built()

    def with_page(self, page, data):
        files = list(self.files)
        files[page - 1] = data
        self.write_zip(files, pinned=files)

    def test_a_rosette_more_or_less(self):
        self.with_page(3, pf.page_file(3, marks=pf.marks_of(3) + [(10, 250)]))
        self.assert_stops("page 3: 3 rosettes, but hafsData ends 2 ayat")
        self.with_page(3, pf.page_file(3, marks=pf.marks_of(3)[:1]))
        self.assert_stops("page 3: 1 rosettes")

    def test_a_rosette_on_another_line_than_line_end(self):
        self.with_page(4, pf.page_file(4, marks=[(14, 200)]))
        self.assert_stops("page 4: the mark of 3:1 is on line 14, hafsData's line_end is 15")

    def test_marks_in_another_order(self):
        self.with_page(1, pf.page_file(1, marks=[(3, 150), (3, 300), (8, 200)]))
        self.assertTrue(self.build(out=self.work / "first"))
        self.with_page(1, pf.page_file(1, marks=[(3, 300), (8, 200), (2, 200)]))
        self.assert_stops("page 1: the mark of 1:1 is on line 2")

    def test_a_rosette_between_lines(self):
        stream = f.page_stream([(15, 120)], 15).replace("EMC\n/OC /MC3", f.rosette(200, f.centre(15, 7) - 12) + "\nEMC\n/OC /MC3", 1)
        self.with_page(3, pf.page_file(3, stream=stream))
        self.assert_stops("page 3: a rosette lies on no line")

    def test_an_operator_outside_hqpath_1_stops_with_the_page(self):
        self.with_page(2, pf.page_file(2, text=f.text_form(pf.BANDS[2], 8) + "0 0 m 1 1 l S\n"))
        self.assert_stops("page 2: form object 12 uses an operator hqpath 1 does not allow")

    def test_a_page_whose_ink_leaves_the_media_box(self):
        stream = f.page_stream(pf.marks_of(4), 15, extra="390 10 m 395 10 l 395 20 l h f\n")
        self.with_page(4, pf.page_file(4, stream=stream))
        self.assert_stops("page 4 paints outside its MediaBox")

    def test_the_zip_and_its_pins(self):
        self.write_zip(pinned=[self.files[0], self.files[1], self.files[0], self.files[3]])
        self.assert_stops("page 3|003___Hafs39__DM.ai: the size or SHA-256 is not the pin's|the zip's size")
        self.write_zip(names=[pf._member(n) for n in (1, 2, 4, 3)])
        self.assert_stops("exactly the pinned page files in order")
        self.write_zip(files=self.files[:3])
        self.assert_stops("exactly the pinned page files in order")

    def test_a_zip_other_than_d260(self):
        self.write_zip()
        other = self.inputs / "other.zip"
        other.write_bytes(self.zip.read_bytes() + b"\0")
        self.assert_stops("differs from D-260", zip=other)

    def test_hafs_data_other_than_its_pin_or_the_base_packs(self):
        other = self.inputs / "hafsData_v2-0.json"
        other.write_bytes(self.hafs.read_bytes() + b"\n")
        self.assert_stops("not its pin", hafs=other)

    def test_a_description_without_complete_rights(self):
        self.config.write_text(json.dumps(dict(pf.DESCRIPTION, rights_complete=False)), encoding="ascii")
        self.assert_stops("rights_complete")


def rows(juz_pages):
    return [AyahRow(i, 1, i, juz, page, 1, 1) for i, (juz, page) in enumerate(juz_pages, 1)]


class LayoutTest(unittest.TestCase):
    def setUp(self):
        patch = pf.mock.patch.object(pf.pages_edition, "EDITION", pf.EDITION)
        patch.start()
        self.addCleanup(patch.stop)

    def test_parts_are_cut_where_each_juz_begins(self):
        self.assertEqual(pages_layout.parts(rows([(1, 1), (1, 2), (2, 2), (2, 4)])), [(1, 1), (2, 4)])

    def test_parts_with_a_gap_an_overlap_or_a_late_start_stop(self):
        for juz_pages in ([(1, 1), (1, 3)], [(1, 1), (2, 1)], [(1, 2), (2, 3)], [(1, 1), (3, 2)]):
            with self.subTest(juz_pages=juz_pages), self.assertRaises(PackError):
                pages_layout.parts(rows(juz_pages))

    def test_rows_must_cover_every_page_on_the_base_packs_page(self):
        good = rows([(1, 1), (1, 2), (2, 3), (2, 4)])
        base = {(1, i): page for i, page in enumerate((1, 2, 3, 4), 1)}
        self.assertEqual(sorted(pages_layout.check_rows(good, base)), [1, 2, 3, 4])
        with self.assertRaisesRegex(PackError, "not the base pack's page"):
            pages_layout.check_rows(good, dict(base) | {(1, 2): 3})
        with self.assertRaisesRegex(PackError, "every page"):
            pages_layout.check_rows(rows([(1, 1), (1, 2), (2, 3)]), base)
        with self.assertRaisesRegex(PackError, "lines"):
            pages_layout.check_rows([AyahRow(1, 1, 1, 1, 1, 3, 9)], base)

    def test_base_pages_are_the_last_division_at_or_before_the_ayah(self):
        found = pages_layout.base_pages([(1, 1, 1), (2, 1, 3), (3, 2, 1)], [(1, 1), (1, 2), (1, 3), (2, 1), (2, 2)])
        self.assertEqual(found, {(1, 1): 1, (1, 2): 1, (1, 3): 2, (2, 1): 3, (2, 2): 3})

    def test_line_bounds_touch_and_round_half_to_even(self):
        bounds = pages_layout.line_bounds([100.0, 70.0, 40.0])
        self.assertEqual(bounds, [(115000, 85000), (85000, 55000), (55000, 25000)])
        self.assertEqual(pages_layout.line_bounds([0.0005, -0.0005])[0][1], 0)

    def test_bands_join_runs_closer_than_three_points(self):
        boxes = [(0, 10, 100, 12), (0, 13, 100, 15), (0, 30, 100, 32)]
        self.assertEqual(len(pages_layout.bands(boxes)), 2)

    def test_the_opening_grid_drops_a_surah_name_band(self):
        bands = [(495, 505), (395, 405), (365, 375), (335, 345)]
        self.assertEqual(pages_layout.opening_grid(1, bands)[:3], [430.0, 400.0, 370.0])


if __name__ == "__main__":
    unittest.main()
