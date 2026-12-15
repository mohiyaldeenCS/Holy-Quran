"""catalogue3_release.py on synthetic manifests and catalogues, in-process: the pages entry's fields, the
format-3 verifier, and what a manifest, an entry or a part list that disagrees does. No Quran text."""

import copy
import hashlib
import json
import sys
import tempfile
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))
sys.path.insert(0, str(HERE))

import catalogue3_dry_support as support  # noqa: E402
import catalogue3_release as c3  # noqa: E402
import format3_parser  # noqa: E402
import pages_release as pr  # noqa: E402
import recitation_release as rr  # noqa: E402

PUBLIC = "https://github.com/mohiyaldeenCS/Holy-Quran/releases/download"


def encode(manifest):
    return (json.dumps(manifest, indent=2) + "\n").encode("ascii")


class PagesManifestTest(unittest.TestCase):
    def refused(self, manifest, message):
        with self.assertRaises(rr.ReleaseError) as caught:
            c3.check_manifest(manifest, "t")
        self.assertIn(message, str(caught.exception))

    def test_the_synthetic_manifest_is_accepted(self):
        c3.check_manifest(support.pages_manifest(), "t")

    def test_another_identity_is_refused(self):
        for replace in ({"id": "pages-other"}, {"version": 2}, {"kind": "text"}, {"format_version": 4},
                        {"format": "other"}):
            self.refused(support.pages_manifest(**replace), "is not the format 5 pages pack")

    def test_files_are_refused_because_parts_take_their_place(self):
        self.refused(support.pages_manifest(files=[]), "lists its data in parts")

    def test_a_part_list_that_is_not_thirty_files_in_order_is_refused(self):
        manifest = support.pages_manifest()
        self.refused(dict(manifest, parts=manifest["parts"][:29]), "exactly 30 parts")
        swapped = copy.deepcopy(manifest)
        swapped["parts"][0], swapped["parts"][1] = swapped["parts"][1], swapped["parts"][0]
        self.refused(swapped, "in order")
        renamed = copy.deepcopy(manifest)
        renamed["parts"][4]["file"] = "pages-5.sqlite"
        self.refused(renamed, "in order")
        extra = copy.deepcopy(manifest)
        extra["parts"][4]["extra"] = 1
        self.refused(extra, "in order")

    def test_a_part_list_that_does_not_cover_the_pages_is_refused(self):
        manifest = support.pages_manifest()
        gap = copy.deepcopy(manifest)
        gap["parts"][10]["first_page"] += 1
        self.refused(gap, "does not follow the page before it")
        short = copy.deepcopy(manifest)
        short["parts"][29]["last_page"] = 603
        self.refused(short, "do not end on page 604")

    def test_a_part_without_size_or_hash_is_refused(self):
        for key, value in (("bytes", 0), ("bytes", True), ("sha256", "AB" * 32), ("sha256", "ab")):
            manifest = support.pages_manifest()
            manifest["parts"][2][key] = value
            self.refused(manifest, "has no size or no SHA-256")

    def test_a_changelog_without_exactly_one_entry_of_the_version_is_refused(self):
        entry = {"version": 1, "date": "2026-01-02", "summary": "Synthetic"}
        for changelog in ([], [entry, entry], [dict(entry, version=2)], [dict(entry, summary="")]):
            self.refused(support.pages_manifest(changelog=changelog), "changelog")

    def test_exactly_one_pages_source_is_needed(self):
        pages = support.pages_manifest()["sources"][0]
        self.refused(support.pages_manifest(sources=[]), "D-272 needs exactly one pages source")
        self.refused(support.pages_manifest(sources=[pages, pages]), "D-272 needs exactly one pages source")

    def test_changing_any_one_fact_of_d272_stops_the_build(self):
        def source(**change):
            manifest = support.pages_manifest()
            manifest["sources"][0].update(change)
            return manifest

        cases = (
            support.pages_manifest(riwaya="warsh"),
            support.pages_manifest(edition={"id": "other-edition", "pages": 604, "lines": 15}),
            support.pages_manifest(edition=None),
            source(publisher="Another publisher"),
            source(version="1442H"),
        )
        for manifest in cases:
            self.refused(manifest, "D-272")
        missing = support.pages_manifest()
        del missing["riwaya"]
        self.refused(missing, "D-272")
        with self.assertRaises(rr.ReleaseError):
            c3.pages_entry(encode(cases[0]), cases[0])


class PagesEntryTest(unittest.TestCase):
    def test_every_field_is_the_manifests_or_the_releases(self):
        manifest = support.pages_manifest()
        data = encode(manifest)
        entry = c3.pages_entry(data, manifest)
        tag = "pages-kfgqpc-1441-1"
        self.assertEqual(list(entry), ["id", "kind", "version", "title", "manifest", "signature", "files", "source",
                                       "changes", "role"])
        self.assertEqual((entry["id"], entry["kind"], entry["version"], entry["role"]),
                         ("pages-kfgqpc-1441", "pages", 1, None))
        self.assertEqual(entry["manifest"], {"url": "%s/%s/%s-manifest.json" % (PUBLIC, tag, tag), "bytes": len(data),
                                             "sha256": hashlib.sha256(data).hexdigest()})
        self.assertEqual(entry["signature"], "%s/%s/%s-manifest.json.sig" % (PUBLIC, tag, tag))
        self.assertEqual(entry["title"], c3.PAGES_TITLE)
        self.assertEqual(entry["source"], c3.PAGES_SOURCE)
        self.assertEqual(entry["changes"], "Synthetic first version")
        self.assertEqual([f["name"] for f in entry["files"]], ["pages-%02d.sqlite" % n for n in range(1, 31)])
        for file, part in zip(entry["files"], manifest["parts"]):
            self.assertEqual(file, {"name": part["file"], "url": "%s/%s/%s-%s" % (PUBLIC, tag, tag, part["file"]),
                                    "bytes": part["bytes"], "sha256": part["sha256"]})


class BuildAndVerifyTest(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.work = Path(temporary.name)
        (self.work / "pages").mkdir()
        self.manifest = support.pages_manifest()
        (self.work / "pages" / "manifest.json").write_bytes(encode(self.manifest))
        (self.work / "catalogue-2.json").write_bytes(support.catalogue2_bytes())

    def built(self, date="2026-02-03"):
        (self.work / "catalogue.json").unlink(missing_ok=True)
        c3.build(str(self.work), date)
        return (self.work / "catalogue.json").read_bytes()

    def test_every_entry_of_catalogue_2_is_carried_over_and_one_pages_entry_is_added(self):
        before = json.loads(support.catalogue2_bytes())
        after = json.loads(self.built())
        self.assertEqual((after["format"], after["format_version"], after["date"]),
                         ("holyquran-catalogue", 3, "2026-02-03"))
        self.assertEqual(after["recitations"], before["recitations"])
        pages = [p for p in after["packs"] if p["kind"] == "pages"]
        self.assertEqual([p["id"] for p in pages], ["pages-kfgqpc-1441"])
        self.assertEqual([p for p in after["packs"] if p["kind"] != "pages"], before["packs"])
        self.assertEqual([p["id"] for p in after["packs"]], sorted(p["id"] for p in after["packs"]))

    def test_the_result_is_utf_8_without_a_mark_and_parses_under_the_format_3_rules(self):
        data = self.built()
        self.assertFalse(data.startswith(b"\xef\xbb\xbf"))
        self.assertTrue(data.endswith(b"\n"))
        self.assertIn("ünï".encode("utf-8"), data)
        document = format3_parser.parse(data)
        self.assertEqual(len(document["packs"]), len(json.loads(support.catalogue2_bytes())["packs"]) + 1)

    def test_the_same_inputs_give_the_same_bytes(self):
        first = self.built()
        self.assertEqual(first, self.built())

    def test_the_pages_kind_is_refused_by_the_rules_of_formats_1_and_2(self):
        document = json.loads(self.built())
        for version in (1, 2):
            with self.assertRaises(format3_parser.Refused):
                format3_parser.parse(json.dumps(dict(document, format_version=version)).encode("utf-8"))

    def test_a_date_that_is_not_one_is_refused(self):
        with self.assertRaises(rr.ReleaseError):
            self.built("2026-1-3")

    def test_a_catalogue_2_that_already_lists_pages_is_refused(self):
        document = support.catalogue2_document()
        document["packs"].append(support._pack("pages-kfgqpc-1441", "pages"))
        (self.work / "catalogue-2.json").write_bytes(support.catalogue2_bytes(document))
        with self.assertRaises(rr.ReleaseError):
            self.built()

    def test_a_catalogue_2_that_breaks_format_2s_rules_is_refused(self):
        document = support.catalogue2_document()
        document["recitations"][0]["word_timing"] = False
        (self.work / "catalogue-2.json").write_bytes(support.catalogue2_bytes(document))
        with self.assertRaises(rr.ReleaseError) as caught:
            self.built()
        self.assertIn("word_timing", str(caught.exception))

    def problems(self, mutate):
        document = json.loads(self.built())
        pages = next(p for p in document["packs"] if p["kind"] == "pages")
        mutate(pages, document)
        data = (json.dumps(document, ensure_ascii=False, indent=2) + "\n").encode("utf-8")
        return c3.verify(data, str(self.work))

    def test_the_unchanged_catalogue_verifies(self):
        self.assertEqual(self.problems(lambda pages, document: None), [])

    def test_a_manifest_hash_or_size_that_disagrees_is_refused(self):
        self.assertTrue(self.problems(lambda p, d: p["manifest"].update(sha256="0" * 64)))
        self.assertTrue(self.problems(lambda p, d: p["manifest"].update(bytes=p["manifest"]["bytes"] + 1)))

    def test_a_manifest_changed_after_the_catalogue_was_built_is_refused(self):
        document = self.built()
        changed = support.pages_manifest(changelog=[{"version": 1, "date": "2026-01-02", "summary": "Another"}])
        (self.work / "pages" / "manifest.json").write_bytes(encode(changed))
        self.assertTrue(c3.verify(document, str(self.work)))

    def test_a_part_list_that_disagrees_is_refused(self):
        def drop(pages, document):
            del pages["files"][-1]

        def swap(pages, document):
            pages["files"][0], pages["files"][1] = pages["files"][1], pages["files"][0]

        def rehash(pages, document):
            pages["files"][7]["sha256"] = "0" * 64

        def resize(pages, document):
            pages["files"][7]["bytes"] += 1

        def move(pages, document):
            pages["files"][7]["url"] += "x"

        for mutate in (drop, swap, rehash, resize, move):
            self.assertIn("the pages pack's files are not the manifest's parts, in its order",
                          self.problems(mutate), mutate.__name__)

    def test_other_fields_that_disagree_are_refused(self):
        for field, value in (("title", "Other"), ("source", "Other"), ("changes", "Other"), ("version", 2),
                             ("signature", None), ("role", "first-use-tafsir")):
            self.assertTrue(self.problems(lambda p, d: p.update({field: value})), field)

    def test_not_exactly_one_pages_pack_is_refused(self):
        def duplicate(pages, document):
            document["packs"].append(dict(pages, id="pages-other"))

        def remove(pages, document):
            document["packs"].remove(pages)

        for mutate in (duplicate, remove):
            self.assertIn("the catalogue does not list exactly one pages pack", self.problems(mutate))

    def test_format_2s_rules_still_hold_on_the_other_packs(self):
        def orphan(pages, document):
            document["recitations"][0]["timing_pack"] = None

        self.assertTrue(self.problems(orphan))

    def test_a_catalogue_that_is_not_format_3_is_refused(self):
        document = json.loads(self.built())
        data = json.dumps(dict(document, format_version=2)).encode("utf-8")
        self.assertEqual(c3.verify(data, str(self.work)), ["the catalogue is not holyquran-catalogue format 3"])


class OptionsTest(unittest.TestCase):
    def test_the_pack_the_task_names(self):
        self.assertEqual((pr.PACK_ID, pr.VERSION, pr.TAG, pr.PARTS), ("pages-kfgqpc-1441", 1, "pages-kfgqpc-1441-1", 30))


if __name__ == "__main__":
    unittest.main()
