"""The pipeline end to end on the synthetic source, and one refusal per build check."""

import hashlib
import json
import sqlite3
import struct
import unittest
from unittest import mock

import synthetic_source as synthetic
from hqpack import build
from hqpack.build import build_pack
from hqpack.errors import PackError
from hqpack.verify import Report, verify_pack

from tests.build_support import (
    FONT,
    HAFS_ID,
    OTHER_FONT,
    TEST_COPY_ID,
    BuildCase,
    hafs_shaped_profiles,
    suras_with,
    surahs_with_ayah,
    surahs_with_basmala,
)


class SyntheticBuildTest(BuildCase):
    def setUp(self):
        super().setUp()
        self.result = build_pack(self.write_source(), FONT, self.out)
        self.pack = self.result.directory
        self.manifest = json.loads((self.pack / "manifest.json").read_text(encoding="utf-8"))

    def test_the_pack_sits_at_id_and_version_unsigned(self):
        self.assertEqual(self.pack, self.out / "synthetic-text" / "1")
        self.assertEqual(sorted(p.name for p in self.pack.iterdir()), ["manifest.json", "text.sqlite"])
        self.assertEqual(sorted(p.name for p in self.out.iterdir()), ["synthetic-text"])

    def test_counts(self):
        self.assertEqual(
            self.result.counts,
            {
                "surahs": 3,
                "ayat": 8,
                "words": 21,
                "marks": 5,
                "divisions": {"juz": 2, "hizb": 2, "rub": 8, "page": 4},
                "sajdas": 2,
            },
        )
        self.assertEqual(self.manifest["counts"], self.result.counts)

    def test_the_independent_verifier_accepts_it(self):
        report = verify_pack(self.pack)
        self.assertEqual(report.problems, [])
        self.assertFalse(report.signed)

    def test_every_stored_text_is_the_source_text_byte_for_byte(self):
        with sqlite3.connect(self.pack.joinpath("text.sqlite").as_uri() + "?mode=ro&immutable=1", uri=True) as db:
            ayat = db.execute("SELECT surah, number, CAST(text AS BLOB) FROM ayah ORDER BY surah, number").fetchall()
            surahs = db.execute("SELECT number, CAST(basmala AS BLOB) FROM surah ORDER BY number").fetchall()
        expected = [
            (s, a, text.encode("utf-8"))
            for s, (_, _, texts) in enumerate(synthetic.SYNTHETIC_SURAHS, 1)
            for a, text in enumerate(texts, 1)
        ]
        self.assertEqual(ayat, expected)
        self.assertEqual(
            surahs,
            [
                (s, None if basmala is None else basmala.encode("utf-8"))
                for s, (_, basmala, _) in enumerate(synthetic.SYNTHETIC_SURAHS, 1)
            ],
        )

    def test_surah_digest_matches_an_independent_computation(self):
        _, basmala, ayat = synthetic.SYNTHETIC_SURAHS[0]
        h = hashlib.sha256()
        for number, text in [(0, basmala)] + list(enumerate(ayat, 1)):
            data = text.encode("utf-8")
            h.update(struct.pack(">II", number, len(data)) + data)
        self.assertEqual(self.manifest["surah_sha256"]["1"], h.hexdigest())

    def test_sources_carry_options_notice_and_hashes(self):
        text, edition_map = self.manifest["sources"]
        self.assertEqual(text["options"], {"marks": "true", "sajdah": "true", "outType": "xml"})
        self.assertEqual(list(text["options"]), ["marks", "sajdah", "outType"])
        self.assertIsNone(edition_map["options"])
        self.assertEqual(text["licence"]["notice"], synthetic.TEXT_NOTICE)
        self.assertIsNone(edition_map["licence"]["notice"])
        self.assertEqual(text["file_sha256"], hashlib.sha256(synthetic.synthetic_text_xml()).hexdigest())

    def test_font_and_file_hashes(self):
        self.assertEqual(
            self.manifest["font"],
            {"family": "Amiri Quran", "version": "1.003", "sha256": hashlib.sha256(FONT.read_bytes()).hexdigest()},
        )
        data = (self.pack / "text.sqlite").read_bytes()
        self.assertEqual(self.manifest["files"], [{"name": "text.sqlite", "sha256": hashlib.sha256(data).hexdigest(), "bytes": len(data)}])

    def test_revelation_facts_come_from_the_metadata(self):
        with sqlite3.connect(self.pack.joinpath("text.sqlite").as_uri() + "?mode=ro&immutable=1", uri=True) as db:
            rows = db.execute("SELECT number, revelation_place, revelation_order FROM surah ORDER BY number").fetchall()
        self.assertEqual(rows, [(1, "makki", 2), (2, "madani", 1), (3, "makki", 3)])

    def test_hizbs_are_every_fourth_quarter(self):
        with sqlite3.connect(self.pack.joinpath("text.sqlite").as_uri() + "?mode=ro&immutable=1", uri=True) as db:
            rows = db.execute("SELECT number, surah, ayah FROM division WHERE kind = 'hizb' ORDER BY number").fetchall()
        self.assertEqual(rows, [(1, 1, 1), (2, 2, 1)])

    def test_a_version_is_never_rebuilt(self):
        with self.assertRaisesRegex(PackError, "never rebuilt in place"):
            build_pack(self.write_source(), FONT, self.out)


class RefusalTest(BuildCase):
    def assert_refused(self, pattern, config=None, font=FONT):
        config = config or self.write_source()
        with self.assertRaises(PackError) as caught:
            build_pack(config, font, self.out)
        message = str(caught.exception)
        self.assertRegex(message, pattern)
        self.assert_safe_message(message)
        self.assert_out_empty()

    def text(self, **kwargs):
        return self.write_source(text_xml=synthetic.synthetic_text_xml(**kwargs))

    def metadata(self, **kwargs):
        return self.write_source(metadata_xml=synthetic.synthetic_metadata_xml(**kwargs))

    def test_a_source_file_with_another_hash(self):
        config = self.write_source()
        (self.source / synthetic.TEXT_FILE).write_bytes(synthetic.synthetic_text_xml() + b"\n")
        self.assert_refused(r"sources\.text: the file has SHA-256 [0-9a-f]{64}, the description expects", config)

    def test_a_hafs_pack_needs_the_kfgqpc_comparison(self):
        self.assert_refused("KFGQPC", self.write_source(riwaya="hafs", id="base-hafs-tanzil"))

    def test_a_riwaya_without_profile(self):
        self.assert_refused("riwaya warsh has no profile", self.write_source(riwaya="warsh", id="base-warsh"))

    def test_a_font_other_than_the_text_pair(self):
        self.assert_refused("not Amiri Quran", font=OTHER_FONT)

    def test_a_notice_without_the_source_version(self):
        self.assert_refused("does not name Version 1", self.text(notice="\nSynthetic notice\nVersion 2\n"))

    def test_a_text_without_its_notice_comment(self):
        config = self.write_source(text_xml=synthetic.synthetic_text_xml().split(b"\n<!--")[0] + b"\n")
        self.assert_refused("0 comments outside the root element", config)

    def test_a_metadata_notice_comment_is_kept_verbatim(self):
        notice = "\nOne metadata notice\n"
        result = build_pack(self.write_source(metadata_xml=synthetic.synthetic_metadata_xml(notice=notice)), FONT, self.out)
        manifest = json.loads((result.directory / "manifest.json").read_text(encoding="utf-8"))
        edition_map = manifest["sources"][1]
        self.assertEqual(edition_map["role"], "edition_map")
        self.assertEqual(edition_map["licence"]["notice"], notice)

    def test_a_metadata_with_two_comments(self):
        two = synthetic.synthetic_metadata_xml(notice="\nOne\n").replace(b"</quran>\n", b"</quran>\n<!-- two -->\n")
        self.assert_refused("2 comments outside the root element, not zero or one", self.write_source(metadata_xml=two))

    def test_a_metadata_version_other_than_the_description(self):
        self.assert_refused(
            r"sources\.edition_map: the file is version 2\.0, the description names version 1\.0",
            self.metadata(version="2.0"),
        )

    def test_a_metadata_without_a_root_version(self):
        bare = synthetic.synthetic_metadata_xml().replace(b'" version="1.0" copyright', b'" copyright')
        self.assert_refused(
            r"sources\.edition_map: the root element of the file has no version attribute; the description names version 1\.0",
            self.write_source(metadata_xml=bare),
        )

    def test_a_surah_count_other_than_the_profile(self):
        self.assert_refused("has 2 surahs, not 3", self.text(surahs=synthetic.SYNTHETIC_SURAHS[:2]))

    def test_metadata_ayah_count_differs(self):
        self.assert_refused("surah 1: the metadata gives 5 ayat, the text file has 4", self.metadata(suras=suras_with(1, ayas=5)))

    def test_metadata_start_differs(self):
        self.assert_refused("surah 2: the metadata starts it after 3 ayat", self.metadata(suras=suras_with(2, start=3)))

    def test_a_basmala_where_the_profile_has_none(self):
        self.assert_refused("surah 2 has a separate basmala", self.text(surahs=surahs_with_basmala(2, "Synthetic opening line")))

    def test_a_missing_basmala(self):
        self.assert_refused("surah 3 lacks a separate basmala", self.text(surahs=surahs_with_basmala(3, None)))

    def test_an_unknown_revelation_type(self):
        self.assert_refused("surah 2: the metadata type is not one of", self.metadata(suras=suras_with(2, type="Synthetic")))

    def test_revelation_orders_that_are_not_a_permutation(self):
        self.assert_refused("revelation orders", self.metadata(suras=suras_with(3, order=2)))

    def test_quarters_that_make_no_whole_hizb(self):
        self.assert_refused("7 quarters", self.metadata(quarters=synthetic.SYNTHETIC_QUARTERS[:7]))

    def test_a_division_count_other_than_the_profile(self):
        self.assert_refused("3 page units, not 4", self.metadata(pages=synthetic.SYNTHETIC_PAGES[:3]))

    def test_a_division_outside_the_text(self):
        self.assert_refused("page 4 refers to 3:2", self.metadata(pages=((1, 1), (1, 4), (2, 2), (3, 2))))

    def test_divisions_out_of_order(self):
        self.assert_refused("page 3 at 1:2 does not start after page 2", self.metadata(pages=((1, 1), (1, 4), (1, 2), (3, 1))))

    def test_a_first_unit_not_at_the_start(self):
        self.assert_refused("juz 1 does not start at 1:1", self.metadata(juzs=((1, 2), (2, 1))))

    def test_a_ruku_outside_the_text(self):
        self.assert_refused("ruku 3 refers to 4:1", self.metadata(rukus=((1, 1), (2, 1), (4, 1))))

    def test_a_sajda_outside_the_text(self):
        self.assert_refused("sajda 2 refers to 2:4", self.metadata(sajdas=((1, 2, "recommended"), (2, 4, "obligatory"))))

    def test_sajda_signs_that_disagree_with_the_metadata(self):
        config = self.metadata(sajdas=((1, 1, "recommended"), (2, 3, "obligatory")))
        self.assert_refused(r"ayat 1:2 hold U\+06E9 but are not sajdas", config)

    def test_a_sign_the_options_exclude(self):
        config = self.write_source(
            text_xml=synthetic.synthetic_text_xml(surahs=surahs_with_ayah(3, 1, "Synthetic last \u06de ayah")),
            mark_table=b'{"code_points": ["U+06D6", "U+06D7", "U+06DA", "U+06DE", "U+06E9"]}\n',
        )
        self.assert_refused(r"U\+06DE", config)

    def test_a_checkbox_option_with_a_value_other_than_true_stops_before_the_files_are_read(self):
        config = self.write_source()
        self.edit_config(
            config,
            lambda c: c["sources"]["text"].update(
                url="https://example.invalid/synthetic/text?marks=true&sajdah=true&rub=false&agree=true"
            ),
        )
        (self.source / synthetic.TEXT_FILE).unlink()
        self.assert_refused(r"rub=false would include what it names: the URL must omit rub", config)

    def test_a_sign_the_profile_excludes_whatever_the_url_says(self):
        config = self.write_source(
            text_xml=synthetic.synthetic_text_xml(surahs=surahs_with_basmala(3, "Synthetic \u06de line")),
            mark_table=b'{"code_points": ["U+06D6", "U+06D7", "U+06DA", "U+06DE", "U+06E9"]}\n',
        )
        self.edit_config(config, lambda c: c["sources"]["text"].update(url="https://example.invalid/synthetic/text"))
        self.assert_refused(r"surah 3 basmala holds U\+06DE, which the profile excludes", config)

    def test_a_sign_the_profile_requires(self):
        surahs = surahs_with_ayah(1, 2, "Synthetic \u06d6 two")
        surahs = [list(s) for s in surahs]
        surahs[1][2] = surahs[1][2][:2] + ("Synthetic-pair joined",)
        config = self.text(surahs=[tuple(s) for s in surahs])
        self.assert_refused(r"the text holds none of U\+06E9, which the profile requires", config)

    def test_a_separator_other_than_space(self):
        self.assert_refused(r"ayah 3:1 .*U\+00A0", self.text(surahs=surahs_with_ayah(3, 1, "Synthetic\u00a0last ayah")))

    def test_a_mark_outside_the_mark_table(self):
        self.assert_refused(r"ayah 3:1 mark 1 holds U\+06DB", self.text(surahs=surahs_with_ayah(3, 1, "Synthetic \u06db last")))

    def test_a_code_point_the_font_lacks(self):
        self.assert_refused(r"the font lacks U\+00E9 \(first in ayah 3:1\)", self.text(surahs=surahs_with_ayah(3, 1, "Synth\u00e9tic last")))

    def test_a_leading_byte_order_mark(self):
        self.assert_refused(r"U\+FEFF", self.text(surahs=surahs_with_ayah(3, 1, "\ufeffSynthetic last ayah")))

    def test_stored_bytes_that_differ_from_the_source(self):
        real = build.database.read_stored_texts

        def flipped(path):
            stored = real(path)
            stored.ayat[(2, 1)] = b"X" + stored.ayat[(2, 1)][1:]
            return stored

        with mock.patch.object(build.database, "read_stored_texts", flipped):
            self.assert_refused("ayah 2:1: the stored bytes differ from the source bytes")

    def test_a_pack_the_verifier_refuses_is_not_kept(self):
        refused = Report(problems=["synthetic problem"], counts=None, signed=False)
        with mock.patch.object(build, "verify_pack", return_value=refused):
            self.assert_refused("fails verification: synthetic problem")


class KfgqpcComparisonBuildTest(BuildCase):
    """A hafs pack is built only after the KFGQPC comparison (PRD 9.4, P2, D-175)."""

    def assert_refused(self, pattern, config=None, **kwargs):
        config = config or self.write_source(riwaya="hafs", id=HAFS_ID)
        with self.assertRaises(PackError) as caught:
            build_pack(config, FONT, self.out, **kwargs)
        message = str(caught.exception)
        self.assertRegex(message, pattern)
        self.assert_safe_message(message)
        self.assert_out_empty()
        return message

    def test_a_hafs_pack_needs_both_inputs(self):
        with hafs_shaped_profiles():
            for given in ({}, {"kfgqpc": self.write_kfgqpc()}, {"table": self.write_table()}):
                with self.subTest(given=sorted(given)):
                    self.assert_refused(r"KFGQPC .*--kfgqpc, --table", **given)

    def test_a_passing_comparison_still_stops_at_the_manifest(self):
        with hafs_shaped_profiles():
            message = self.assert_refused(
                "the KFGQPC comparison passes .* manifest format 1 has no place",
                kfgqpc=self.write_kfgqpc(),
                table=self.write_table(),
            )
        self.assertIn("undocumented differences 0", message)
        self.assertIn("table version 2", message)

    def test_an_undocumented_difference_stops(self):
        entries = synthetic.synthetic_kfgqpc_entries()
        entries[1]["aya_text"] = entries[1]["aya_text"].replace("\u06d6", "\u06d7")
        with hafs_shaped_profiles():
            self.assert_refused(
                "the KFGQPC comparison fails .*undocumented differences 1 in 1 patterns.*pack.py compare",
                kfgqpc=self.write_kfgqpc(entries),
                table=self.write_table(),
            )

    def test_a_page_difference_stops(self):
        entries = synthetic.synthetic_kfgqpc_entries()
        entries[0]["page"] = 2
        with hafs_shaped_profiles():
            self.assert_refused("page differences 1", kfgqpc=self.write_kfgqpc(entries), table=self.write_table())

    def test_a_quarter_difference_stops(self):
        # D-176 changes which source the build will take divisions from, not whether a disagreement stops it.
        entries = synthetic.synthetic_kfgqpc_entries()
        entries[1]["aya_text"] = entries[1]["aya_text"][2:]
        with hafs_shaped_profiles():
            message = self.assert_refused(
                "quarter differences 1", kfgqpc=self.write_kfgqpc(entries), table=self.write_table()
            )
        self.assertIn("undocumented differences 0", message)

    def test_the_other_checks_run_first(self):
        config = self.write_source(
            riwaya="hafs",
            id=HAFS_ID,
            text_xml=synthetic.synthetic_text_xml(notice="\nSynthetic notice\nVersion 2\n"),
        )
        with hafs_shaped_profiles():
            self.assert_refused("does not name Version 1", config, kfgqpc=self.write_kfgqpc(), table=self.write_table())

    def test_a_build_without_the_comparison_takes_no_kfgqpc_file(self):
        self.assert_refused(
            r"riwaya synthetic\); it takes no KFGQPC file",
            self.write_source(),
            kfgqpc=self.write_kfgqpc(),
            table=self.write_table(),
        )
        config = self.write_source(riwaya="hafs", id=TEST_COPY_ID, reviews=[])
        with hafs_shaped_profiles():
            self.assert_refused(r"unapproved test copy\); it takes no KFGQPC file", config, unapproved=True, table=self.write_table())

    def test_a_tanzil_text_takes_no_witness(self):
        config = self.edit_config(
            self.write_source(), lambda c: c["sources"].update(witness=dict(c["sources"]["text"]))
        )
        self.assert_refused("a description names a witness only for a KFGQPC text", config)


class UnapprovedTestCopyTest(BuildCase):
    """D-165: the mode skips the KFGQPC refusal and nothing else."""

    def source_config(self, text_xml=None, **overrides):
        overrides.setdefault("riwaya", "hafs")
        overrides.setdefault("id", TEST_COPY_ID)
        overrides.setdefault("reviews", [])
        return self.write_source(text_xml=text_xml, **overrides)

    def assert_refused(self, pattern, config, out=None, **kwargs):
        out = out or self.out
        with self.assertRaises(PackError) as caught:
            build_pack(config, FONT, out, **kwargs)
        self.assertRegex(str(caught.exception), pattern)
        self.assert_safe_message(str(caught.exception))
        self.assertEqual(sorted(out.iterdir()) if out.exists() else [], [])

    def test_a_hafs_shaped_build_succeeds_outside_a_git_tree(self):
        with hafs_shaped_profiles():
            result = build_pack(self.source_config(), FONT, self.out, unapproved=True)
        self.assertEqual(result.directory, self.out / TEST_COPY_ID / "1")
        manifest = json.loads((result.directory / "manifest.json").read_text(encoding="utf-8"))
        self.assertEqual((manifest["id"], manifest["riwaya"], manifest["reviews"]), (TEST_COPY_ID, "hafs", []))
        self.assertEqual(verify_pack(result.directory).problems, [])
        self.assertEqual(sorted(p.name for p in result.directory.iterdir()), ["manifest.json", "text.sqlite"])

    def test_the_text_is_stored_byte_for_byte(self):
        with hafs_shaped_profiles():
            pack = build_pack(self.source_config(), FONT, self.out, unapproved=True).directory
        with sqlite3.connect(pack.joinpath("text.sqlite").as_uri() + "?mode=ro&immutable=1", uri=True) as db:
            ayat = db.execute("SELECT surah, number, CAST(text AS BLOB) FROM ayah ORDER BY surah, number").fetchall()
        expected = [
            (s, a, text.encode("utf-8"))
            for s, (_, _, texts) in enumerate(synthetic.SYNTHETIC_SURAHS, 1)
            for a, text in enumerate(texts, 1)
        ]
        self.assertEqual(ayat, expected)

    def test_without_the_flag_the_same_pack_is_still_refused(self):
        with hafs_shaped_profiles():
            self.assert_refused("exactly when it is built as an unapproved test copy", self.source_config())
            self.assert_refused("KFGQPC", self.source_config(id="base-hafs-tanzil"))

    def test_the_flag_without_the_prefix(self):
        with hafs_shaped_profiles():
            self.assert_refused(
                "exactly when it is built as an unapproved test copy",
                self.source_config(id="base-hafs-tanzil"),
                unapproved=True,
            )

    def test_the_flag_for_a_riwaya_other_than_hafs(self):
        self.assert_refused(
            "hafs only, not synthetic",
            self.write_source(id="synthetic-text"),
            unapproved=True,
        )
        self.assert_refused(
            "riwaya warsh has no profile",
            self.source_config(riwaya="warsh", id="unapproved-warsh"),
            unapproved=True,
        )

    def test_reviews_must_be_empty(self):
        review = [{"reviewer": "synthetic reviewer", "date": "2026-01-01", "scope": "synthetic"}]
        with hafs_shaped_profiles():
            self.assert_refused("no reviews", self.source_config(reviews=review), unapproved=True)

    def test_an_output_inside_a_git_working_tree(self):
        for kind in ("folder", "file"):
            with self.subTest(kind=kind):
                tree = self.work / ("tree-" + kind)
                tree.mkdir()
                if kind == "folder":
                    (tree / ".git").mkdir()
                else:
                    (tree / ".git").write_bytes(b"gitdir: elsewhere\n")
                with hafs_shaped_profiles():
                    self.assert_refused(
                        "inside a Git working tree",
                        self.source_config(),
                        out=tree / "deep" / "out",
                        unapproved=True,
                    )
                self.assertFalse((tree / "deep").exists())

    def test_the_git_check_follows_symbolic_links(self):
        tree = self.work / "tree"
        (tree / ".git").mkdir(parents=True)
        (tree / "sub").mkdir()
        link = self.work / "link"
        try:
            link.symlink_to(tree / "sub", target_is_directory=True)
        except OSError:
            self.skipTest("symbolic links are not available")
        with hafs_shaped_profiles():
            self.assert_refused("inside a Git working tree", self.source_config(), out=link / "out", unapproved=True)

    def test_every_other_check_still_runs_on_the_real_hafs_profile(self):
        self.assert_refused("the text file has 3 surahs, not 114", self.source_config(), unapproved=True)

    def test_every_other_check_still_runs_on_a_hafs_shaped_profile(self):
        config = self.source_config(
            text_xml=synthetic.synthetic_text_xml(notice="\nSynthetic notice\nVersion 2\n")
        )
        with hafs_shaped_profiles():
            self.assert_refused("does not name Version 1", config, unapproved=True)


if __name__ == "__main__":
    unittest.main()
