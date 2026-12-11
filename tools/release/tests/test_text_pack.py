import hashlib
import json
import os
import tempfile
import unittest
from pathlib import Path

import text_pack as tp

TOOLS = Path(__file__).resolve().parents[2]
PINS = json.loads((TOOLS / "release" / "sources.json").read_text(encoding="utf-8"))
MARKS = TOOLS / "packs" / "base_marks.json"


def sha(data):
    return hashlib.sha256(data).hexdigest()


class OutFolder(unittest.TestCase):
    def setUp(self):
        self._tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self._tmp.cleanup)
        self.root = Path(self._tmp.name)
        self.out = self.root / "out"
        self.out.mkdir()
        self.packs = self.root / "packs"
        pack = self.packs / tp.PACK_ID / str(tp.PACK_VERSION)
        pack.mkdir(parents=True)
        (pack / "manifest.json").write_bytes(b'{"synthetic": "manifest"}\n')
        (pack / "text.sqlite").write_bytes(b"synthetic database")
        (pack / "font.ttf").write_bytes(b"synthetic font")
        (self.packs / tp.PACK_ID / "2.comparison.json").write_bytes(b'{"synthetic": "report"}\n')

    def collect(self):
        tp.collect(str(self.packs), str(self.out))

    def names(self):
        return sorted(p.name for p in self.out.iterdir())


class DescriptionTest(unittest.TestCase):
    def description(self, **kw):
        return tp.build_description(PINS, "2026-12-12", **kw)

    def test_the_changelog_keeps_version_1_as_published_and_adds_version_2(self):
        log = self.description()["changelog"]
        self.assertEqual(
            log[0],
            {
                "version": 1,
                "date": "2026-12-11",
                "summary": "First release: KFGQPC Hafs 2.0 (update 13.0) as published, with its own font, built and checked automatically; no human proofreading before release (D-203 (5))",
            },
        )
        self.assertEqual(
            log[1],
            {"version": 2, "date": "2026-12-12", "summary": "أُضيفت صيغ البحث بالرسم الإملائي من ملف المجمع نفسه"},
        )
        self.assertEqual(len(log), 2)

    def test_the_ids_and_the_three_roles(self):
        d = self.description()
        self.assertEqual((d["id"], d["version"], d["riwaya"]), ("hafs-kfgqpc", 2, "hafs"))
        self.assertEqual(sorted(d["sources"]), ["edition_map", "text", "witness"])
        self.assertEqual([d["sources"][r]["registry_row"] for r in ("text", "edition_map", "witness")], [2, 4, 1])
        self.assertEqual(d["reviews"], [])

    def test_every_hash_and_url_is_a_pin(self):
        d = self.description()["sources"]
        by_id = {s["id"]: s for s in PINS["sources"]}
        hafs = [m for m in by_id["kfgqpc-hafs"]["members"] if m["out"] == "data/hafsData_v2-0.json"][0]
        self.assertEqual(d["text"]["file_sha256"], hafs["sha256"])
        self.assertEqual(d["text"]["file"], "src/kfgqpc-hafs/data/hafsData_v2-0.json")
        self.assertEqual(d["text"]["url"], tp.KFGQPC_PAGE)
        self.assertEqual(d["edition_map"]["file_sha256"], by_id["tanzil-metadata"]["sha256"])
        self.assertEqual(d["edition_map"]["file"], "src/tanzil-metadata/quran-data.xml")
        self.assertEqual(d["witness"]["file_sha256"], by_id["tanzil-text"]["sha256"])
        self.assertEqual(d["witness"]["url"], by_id["tanzil-text"]["url"])

    def test_the_kfgqpc_url_has_no_query(self):
        self.assertNotIn("?", self.description()["sources"]["text"]["url"])

    def test_the_kfgqpc_source_shows_users_its_own_page_and_plain_licence(self):
        text = self.description()["sources"]["text"]
        self.assertEqual(text["url"], "https://qurancomplex.gov.sa/techquran/dev")
        self.assertEqual(
            text["licence"]["text"],
            "Written permission of KFGQPC: embedding the text and its font, offline use, copying and sharing ayat",
        )

    def test_every_permission_row_exists_in_the_rights_register(self):
        register = (TOOLS.parent / "docs" / "content" / "RIGHTS_REGISTER.md").read_text(encoding="utf-8")
        rows = {line.split("|")[1].strip() for line in register.splitlines() if line.startswith("|")}
        for source in self.description()["sources"].values():
            ref = source["licence"]["permission_ref"]
            name = ref.split("RIGHTS_REGISTER.md: ", 1)[1].split(";")[0]
            self.assertIn(name, rows, ref)

    def test_a_date_option_without_a_value_prints_usage(self):
        self.assertEqual(tp.main(["describe", "p", "w", "m", "--date"]), 1)

    def test_the_font_is_not_a_source(self):
        self.assertNotIn("uthmanic_hafs_v20.ttf", json.dumps(self.description()))

    def test_same_input_same_bytes(self):
        self.assertEqual(self.description(), self.description())

    def test_the_versions_can_be_given(self):
        d = self.description(tanzil_text_version="9", metadata_version="8")["sources"]
        self.assertEqual((d["witness"]["version"], d["edition_map"]["version"]), ("9", "8"))

    def test_a_bad_date(self):
        with self.assertRaisesRegex(tp.TextPackError, "not YYYY-MM-DD"):
            tp.build_description(PINS, "12/12/2026")

    def test_a_source_missing_from_the_pins(self):
        pins = {"sources": [s for s in PINS["sources"] if s["id"] != "tanzil-text"]}
        with self.assertRaisesRegex(tp.TextPackError, "tanzil-text"):
            tp.build_description(pins, "2026-12-12")

    def test_a_member_missing_from_the_pins(self):
        pins = json.loads(json.dumps(PINS))
        pins["sources"][0]["members"] = [m for m in pins["sources"][0]["members"] if "hafsData" not in m["out"]]
        with self.assertRaisesRegex(tp.TextPackError, "hafsData_v2-0.json"):
            tp.build_description(pins, "2026-12-12")

    def test_it_is_written_with_a_copy_of_the_marks_and_never_over_a_file(self):
        with tempfile.TemporaryDirectory() as work:
            path = tp.write_description(TOOLS / "release" / "sources.json", work, "2026-12-12", MARKS)
            self.assertEqual(Path(path).name, "build.json")
            self.assertEqual((Path(work) / "marks.json").read_bytes(), MARKS.read_bytes())
            self.assertEqual(json.loads(Path(path).read_bytes())["mark_table"], "marks.json")
            with self.assertRaises(FileExistsError):
                tp.write_description(TOOLS / "release" / "sources.json", work, "2026-12-12", MARKS)

    def test_unreadable_pins(self):
        with tempfile.TemporaryDirectory() as work:
            with self.assertRaisesRegex(tp.TextPackError, "sources.json cannot be read"):
                tp.write_description(Path(work) / "none.json", work, "2026-12-12", MARKS)


class CollectTest(OutFolder):
    def test_exactly_the_five_files(self):
        self.collect()
        self.assertEqual(
            self.names(),
            [
                "SHA256SUMS",
                "hafs-kfgqpc-2-comparison.json",
                "hafs-kfgqpc-2-manifest.json",
                "hafs-kfgqpc-2-text.sqlite",
                "to-sign.txt",
            ],
        )

    def test_the_files_are_the_built_bytes(self):
        self.collect()
        self.assertEqual((self.out / tp.MANIFEST_NAME).read_bytes(), b'{"synthetic": "manifest"}\n')
        self.assertEqual((self.out / tp.DATABASE_NAME).read_bytes(), b"synthetic database")

    def test_sha256sums_lists_the_three_files_and_only_them(self):
        self.collect()
        lines = (self.out / "SHA256SUMS").read_text(encoding="ascii").splitlines()
        self.assertEqual(
            lines,
            [
                "%s  %s" % (sha((self.out / n).read_bytes()), n)
                for n in (tp.MANIFEST_NAME, tp.DATABASE_NAME, tp.COMPARISON_NAME)
            ],
        )

    def test_to_sign_lists_the_manifest_and_the_report(self):
        self.collect()
        self.assertEqual(
            (self.out / "to-sign.txt").read_text(encoding="ascii"),
            "hafs-kfgqpc-2-manifest.json\nhafs-kfgqpc-2-comparison.json\n",
        )

    def test_the_font_stays_out(self):
        self.collect()
        self.assertNotIn("font.ttf", self.names())

    def test_a_missing_report(self):
        (self.packs / tp.PACK_ID / "2.comparison.json").unlink()
        with self.assertRaisesRegex(tp.TextPackError, "did not make"):
            self.collect()
        self.assertEqual(self.names(), [])

    def test_an_out_that_is_not_empty(self):
        (self.out / "left-over").write_bytes(b"")
        with self.assertRaisesRegex(tp.TextPackError, "not empty"):
            self.collect()


class CheckOutTest(OutFolder):
    def setUp(self):
        super().setUp()
        self.collect()

    def refuse(self, pattern):
        with self.assertRaisesRegex(tp.TextPackError, pattern):
            tp.check_out(str(self.out))

    def test_a_clean_out_passes(self):
        tp.check_out(str(self.out))

    def test_a_font_by_extension(self):
        (self.out / "uthmanic_hafs_v20.ttf").write_bytes(b"x")
        self.refuse(r"holds uthmanic_hafs_v20\.ttf: the KFGQPC font and zip are never published loose")

    def test_a_font_in_capitals(self):
        (self.out / "FONT.TTF").write_bytes(b"x")
        self.refuse(r"FONT\.TTF")

    def test_the_font_under_its_pack_name(self):
        (self.out / "font.ttf").write_bytes(b"x")
        self.refuse(r"font\.ttf")

    def test_the_zip(self):
        (self.out / "UthmanicHafs_v2-0.zip").write_bytes(b"x")
        self.refuse(r"UthmanicHafs_v2-0\.zip")

    def test_another_file(self):
        (self.out / "notes.txt").write_bytes(b"x")
        self.refuse(r"notes\.txt, which is not one of the five")

    def test_a_missing_file(self):
        (self.out / tp.DATABASE_NAME).unlink()
        self.refuse(r"lacks hafs-kfgqpc-2-text\.sqlite")

    def test_a_folder_in_out(self):
        (self.out / "folder").mkdir()
        self.refuse(r"folder, which is not one of the five")

    def test_a_link_in_place_of_a_file(self):
        target = self.root / "elsewhere"
        target.write_bytes(b"x")
        (self.out / tp.DATABASE_NAME).unlink()
        os.symlink(target, self.out / tp.DATABASE_NAME)
        self.refuse("not a plain file")

    def test_a_changed_file_breaks_the_sums(self):
        (self.out / tp.DATABASE_NAME).write_bytes(b"changed")
        self.refuse("SHA256SUMS does not match")

    def test_a_changed_to_sign(self):
        (self.out / "to-sign.txt").write_bytes(b"hafs-kfgqpc-2-manifest.json\n")
        self.refuse("to-sign.txt is not")

    def test_out_is_not_a_folder(self):
        with self.assertRaisesRegex(tp.TextPackError, "not a folder"):
            tp.check_out(str(self.root / "none"))

    def test_the_cli_exits_non_zero_with_a_reason(self):
        (self.out / "x.ttf").write_bytes(b"x")
        self.assertEqual(tp.main(["check-out", str(self.out)]), 1)


if __name__ == "__main__":
    unittest.main()
