"""The KFGQPC text path end to end on the synthetic KFGQPC-shaped source, and
one refusal per check it adds (D-195, D-198, D-206)."""

import dataclasses
import hashlib
import json
import sqlite3
from contextlib import closing
from unittest import mock

import synthetic_source as synthetic
from hqpack import build, kfgqpc_release
from hqpack.build import build_pack
from hqpack.errors import PackError
from hqpack.kfgqpc import FONT_FILE_NAME
from hqpack.known_differences import presentation, read_table
from hqpack.profiles import PROFILES
from hqpack.verify import verify_pack

from tests.build_support import BuildCase, hafs_shaped_profiles, suras_with, synthetic_kfgqpc_font
from tests.test_font import cmap_table, format12, sfnt, windows_names

NBSP = "\u00a0"
PAUSE = "\u06d6"
QUARTER_SIGN = "\u06de"
SAJDA = "\u06e9"


def kfgqpc_entries(surahs=synthetic.SYNTHETIC_KFGQPC_SURAHS):
    return synthetic.synthetic_kfgqpc_entries(surahs)


def with_text(surah, ayah, change):
    """The synthetic KFGQPC entries, the aya_text of `surah:ayah` passed through `change`."""
    return with_field(surah, ayah, "aya_text", change)


def with_field(surah, ayah, field, change):
    """The synthetic KFGQPC entries, `field` of `surah:ayah` passed through `change`."""
    entries = kfgqpc_entries()
    for entry in entries:
        if (entry["sura_no"], entry["aya_no"]) == (surah, ayah):
            entry[field] = change(entry[field])
    return entries


def as_published():
    """Patches PROFILES so that the synthetic riwaya's KFGQPC files must be the ones KFGQPC published."""
    return mock.patch.dict(
        PROFILES, {"synthetic": dataclasses.replace(PROFILES["synthetic"], kfgqpc_as_published=True)}
    )


class KfgqpcBuildCase(BuildCase):
    def setUp(self):
        super().setUp()
        self.font = self.work / FONT_FILE_NAME
        self.font.write_bytes(synthetic_kfgqpc_font())
        self.table = self.write_table()

    def write_kfgqpc_source(self, entries=None, **overrides):
        data = None if entries is None else synthetic.synthetic_kfgqpc_json(entries)
        return synthetic.write_synthetic_kfgqpc_source(self.source, kfgqpc_json=data, **overrides)

    def build(self, config=None, **kwargs):
        kwargs.setdefault("table", self.table)
        return build_pack(config or self.write_kfgqpc_source(), self.font, self.out, **kwargs)

    def assert_refused(self, pattern, config=None, **kwargs):
        with self.assertRaises(PackError) as caught:
            self.build(config, **kwargs)
        message = str(caught.exception)
        self.assertRegex(message, pattern)
        self.assert_safe_message(message)
        self.assert_out_empty()
        return message


class SyntheticKfgqpcBuildTest(KfgqpcBuildCase):
    def setUp(self):
        super().setUp()
        self.result = self.build()
        self.pack = self.result.directory
        self.manifest = json.loads((self.pack / "manifest.json").read_text(encoding="utf-8"))

    def query(self, sql):
        uri = self.pack.joinpath("text.sqlite").as_uri() + "?mode=ro&immutable=1"
        with closing(sqlite3.connect(uri, uri=True)) as db:
            return db.execute(sql).fetchall()

    def test_the_pack_is_of_format_3(self):
        self.assertEqual(self.pack, self.out / "synthetic-kfgqpc-text" / "1")
        self.assertEqual(self.manifest["format_version"], 3)
        self.assertEqual(self.query("PRAGMA user_version"), [(3,)])

    def test_counts(self):
        self.assertEqual(
            self.result.counts,
            {
                "surahs": 3,
                "ayat": 8,
                "words": 21,
                "marks": 5,
                "presentations": 13,
                "divisions": {"juz": 2, "hizb": 2, "rub": 8, "page": 4},
                "sajdas": 2,
                "search_forms": {"emlaey": 21},
            },
        )
        self.assertEqual(self.manifest["counts"], self.result.counts)

    def test_the_verifier_accepts_it_with_the_presentation_rules_only(self):
        rules = presentation(read_table(self.table.read_bytes()))
        self.assertEqual(verify_pack(self.pack, presentation=rules).problems, [])
        self.assertEqual(len(verify_pack(self.pack).problems), 1)

    def test_every_ayah_is_stored_as_published(self):
        stored = self.query("SELECT CAST(text AS BLOB) FROM ayah ORDER BY surah, number")
        self.assertEqual(
            [bytes(text) for (text,) in stored],
            [entry["aya_text"].encode("utf-8") for entry in kfgqpc_entries()],
        )

    def test_the_basmala_is_the_first_ayah_between_its_presentation_spans(self):
        first = synthetic.SYNTHETIC_KFGQPC_SURAHS[0][2][0].encode("utf-8")
        rows = self.query("SELECT number, CAST(basmala AS BLOB) FROM surah ORDER BY number")
        self.assertEqual(
            [(n, None if b is None else bytes(b)) for n, b in rows],
            [(1, first), (2, None), (3, first)],
        )

    def test_the_presentation_rows(self):
        self.assertEqual(
            self.query("SELECT * FROM presentation WHERE surah = 1 AND ayah < 3 ORDER BY ayah, number"),
            [(1, 1, 1, 3, 18, 20), (1, 2, 1, 0, 0, 2), (1, 2, 2, 2, 17, 19)],
        )

    def test_a_joined_mark_is_cut_from_its_word(self):
        self.assertEqual(
            self.query("SELECT number, start_offset, end_offset FROM word WHERE surah = 1 AND ayah = 2"),
            [(1, 2, 11), (2, 13, 16)],
        )
        self.assertEqual(
            self.query(
                "SELECT number, after_word, start_offset, end_offset FROM mark WHERE surah = 1 AND ayah = 2"
            ),
            [(1, 1, 11, 12), (2, 2, 16, 17)],
        )

    def test_the_manifest_names_the_kfgqpc_file_as_the_text_source(self):
        text, edition_map, forms = self.manifest["sources"]
        self.assertEqual((text["role"], text["registry_row"], text["options"]), ("text", 2, None))
        self.assertEqual(
            text["file_sha256"],
            hashlib.sha256((self.source / synthetic.KFGQPC_FILE).read_bytes()).hexdigest(),
        )
        self.assertEqual((edition_map["role"], edition_map["registry_row"]), ("edition_map", 4))
        self.assertEqual(forms, dict(text, role="search_forms"))

    def test_the_credit_is_the_read_me_header_as_its_bytes_hold_it(self):
        header = synthetic.KFGQPC_README[: synthetic.KFGQPC_README.index(b"\r\n-- Synthetic change")]
        self.assertEqual(self.manifest["sources"][0]["licence"]["notice"].encode("ascii"), header)
        self.assertEqual(header.count(b"\r\n"), 3)

    def test_the_font_is_beside_the_manifest_outside_files(self):
        font = self.font.read_bytes()
        self.assertEqual((self.pack / build.FONT_FILE).read_bytes(), font)
        self.assertEqual(
            self.manifest["font"],
            {
                "family": "Synthetic KFGQPC",
                "version": "1.000",
                "sha256": hashlib.sha256(font).hexdigest(),
                "copyright": None,
            },
        )
        self.assertEqual([f["name"] for f in self.manifest["files"]], ["text.sqlite"])
        self.assertEqual(sorted(p.name for p in self.pack.iterdir()), ["font.ttf", "manifest.json", "text.sqlite"])

    def test_each_word_has_its_emlaey_token_as_its_form(self):
        rows = self.query(
            "SELECT surah, ayah, word, kind, CAST(form AS BLOB) FROM search_form ORDER BY surah, ayah, word"
        )
        tokens = {}
        for entry in kfgqpc_entries():
            address = (entry["sura_no"], entry["aya_no"])
            value = synthetic.SYNTHETIC_KFGQPC_EMLAEY.get(address, entry["aya_text_emlaey"])
            tokens[address] = value.encode("utf-8").split(b" ")
        tokens[(2, 3)][0:2] = [b" ".join(tokens[(2, 3)][0:2])]
        expected = [
            (surah, ayah, word, "emlaey", token)
            for (surah, ayah), values in sorted(tokens.items())
            for word, token in enumerate(values, 1)
        ]
        self.assertEqual([(s, a, w, k, bytes(f)) for s, a, w, k, f in rows], expected)
        self.assertEqual(
            self.query("SELECT CAST(form AS BLOB) FROM search_form WHERE surah = 2 AND ayah = 3 AND word = 1"),
            [(b"Synthetic pair",)],
        )

    def test_the_divisions_are_the_kfgqpc_file_s(self):
        self.assertEqual(
            self.query("SELECT kind, number, surah, ayah FROM division WHERE kind IN ('juz', 'rub') ORDER BY kind, number"),
            [("juz", 1, 1, 1), ("juz", 2, 2, 1)]
            + [("rub", n, s, a) for n, (s, a) in enumerate(synthetic.SYNTHETIC_QUARTERS, 1)],
        )


class KfgqpcDivisionsTest(KfgqpcBuildCase):
    """Juz and pages by the file's fields, quarters by its signs (D-176 (2))."""

    def test_a_page_the_file_starts_elsewhere_than_the_metadata(self):
        entries = with_field(2, 2, "page", lambda page: page - 1)
        result = self.build(self.write_kfgqpc_source(entries))
        uri = (result.directory / "text.sqlite").as_uri() + "?mode=ro&immutable=1"
        with closing(sqlite3.connect(uri, uri=True)) as db:
            pages = db.execute("SELECT surah, ayah FROM division WHERE kind = 'page' ORDER BY number").fetchall()
        self.assertEqual(pages, [(1, 1), (1, 4), (2, 3), (3, 1)])

    def test_a_jozz_that_is_not_the_recorded_juz(self):
        config = self.write_kfgqpc_source(with_field(3, 1, "jozz", lambda juz: juz + 2))
        self.assert_refused(
            r"KFGQPC: id 8 \(3:1\) has jozz 4, but its juz by the quarter signs is 2", config
        )

    def test_a_count_other_than_the_profile_s(self):
        config = self.write_kfgqpc_source(with_field(3, 1, "page", lambda page: page - 1))
        self.assert_refused("the KFGQPC page values give 3 page units, not 4", config)

    def test_a_jozz_that_starts_a_juz_early_outside_d_207(self):
        config = self.write_kfgqpc_source(with_field(1, 4, "jozz", lambda juz: juz + 1))
        self.assert_refused(
            r"KFGQPC: id 4 \(1:4\) has jozz 2, but its juz by the quarter signs is 1", config
        )

    def test_a_quarter_sign_that_opens_a_surah(self):
        config = self.write_kfgqpc_source(with_text(2, 1, lambda text: synthetic.KFGQPC_QUARTER_SIGN + "\u00a0" + text))
        self.assert_refused(r"KFGQPC: ayah 2:1 opens a surah with the quarter sign", config)


class KfgqpcRefusalTest(KfgqpcBuildCase):
    def test_without_the_table(self):
        self.assert_refused(r"give the table \(--table\)", table=None)

    def test_with_a_kfgqpc_witness(self):
        self.assert_refused(
            r"it takes no KFGQPC witness \(--kfgqpc\)", kfgqpc=self.work / synthetic.KFGQPC_FILE
        )

    def test_with_a_tanzil_witness_where_nothing_is_compared(self):
        self.assert_refused(
            r"does not run the comparison \(riwaya synthetic\); its description names no witness",
            self.write_kfgqpc_source(witness=True),
        )

    def test_without_the_read_me(self):
        config = self.write_kfgqpc_source()
        (self.source / synthetic.KFGQPC_README_FILE).unlink()
        self.assert_refused(r"KFGQPC's read.me, published beside hafsData_v2-0.json, cannot be read", config)

    def test_a_read_me_without_its_header(self):
        config = self.write_kfgqpc_source(readme=synthetic.KFGQPC_README.replace(b"Version: 2.0", b"Version: 2.1"))
        self.assert_refused("read.me: line 2 is not the header line -- Version: 2.0, ended by CR LF", config)

    def test_a_kfgqpc_file_other_than_the_published_one(self):
        with as_published():
            self.assert_refused(
                "KFGQPC: hafsData_v2-0.json has SHA-256 [0-9a-f]{64}, not %s, the file published"
                % kfgqpc_release.PUBLISHED_SHA256["hafsData_v2-0.json"]
            )

    def published_as_written(self, *names):
        """Patches the published SHA-256 of `names` to those of the synthetic files."""
        return mock.patch.dict(
            kfgqpc_release.PUBLISHED_SHA256,
            {name: hashlib.sha256((self.source / name).read_bytes()).hexdigest() for name in names},
        )

    def test_a_read_me_other_than_the_published_one(self):
        config = self.write_kfgqpc_source()
        with as_published(), self.published_as_written(synthetic.KFGQPC_FILE):
            self.assert_refused(
                "KFGQPC: read.me has SHA-256 [0-9a-f]{64}, not %s" % kfgqpc_release.PUBLISHED_SHA256["read.me"],
                config,
            )

    def write_font(self, family, version):
        self.font.write_bytes(
            sfnt(
                [
                    (b"cmap", cmap_table([(3, 10, format12([(0x20, 0xFFFF, 1)]))])),
                    (b"name", windows_names(id1=family, id5=version)),
                ]
            )
        )

    def test_a_font_other_than_kfgqpc_s(self):
        self.write_font("Other font", "Version 2.0")
        config = self.write_kfgqpc_source()
        with as_published(), self.published_as_written(synthetic.KFGQPC_FILE, synthetic.KFGQPC_README_FILE):
            self.assert_refused(
                "the font is Other font version 2.0, not KFGQPC's kfgqpc_hafs_uthmanic _script version 2.0", config
            )

    def test_a_font_with_kfgqpc_s_names_but_other_bytes(self):
        self.write_font("kfgqpc_hafs_uthmanic _script", "Version 2.0")
        config = self.write_kfgqpc_source()
        with as_published(), self.published_as_written(synthetic.KFGQPC_FILE, synthetic.KFGQPC_README_FILE):
            self.assert_refused(
                "KFGQPC: uthmanic_hafs_v20.ttf has SHA-256 [0-9a-f]{64}, not %s"
                % kfgqpc_release.PUBLISHED_SHA256["uthmanic_hafs_v20.ttf"],
                config,
            )

    def test_as_an_unapproved_test_copy(self):
        config = self.write_kfgqpc_source(id="unapproved-hafs-kfgqpc", riwaya="hafs", reviews=[])
        self.assert_refused(
            "an unapproved test copy is built from the Tanzil text; the KFGQPC text "
            r"\(registry row 2\) is stored in format 3",
            config,
            unapproved=True,
        )

    def test_a_font_of_another_name(self):
        other = self.work / "other.ttf"
        other.write_bytes(synthetic_kfgqpc_font())
        with self.assertRaises(PackError) as caught:
            build_pack(self.write_kfgqpc_source(), other, self.out, table=self.table)
        self.assertEqual(
            str(caught.exception),
            "the font of a KFGQPC text is KFGQPC's own uthmanic_hafs_v20.ttf (D-198 Q2), not other.ttf",
        )
        self.assert_out_empty()

    def test_a_kfgqpc_file_of_another_name(self):
        config = self.edit_config(
            self.write_kfgqpc_source(), lambda c: c["sources"]["text"].update(file="hafsData.json")
        )
        self.assert_refused("the KFGQPC file is named hafsData.json, not hafsData_v2-0.json as published", config)

    def test_another_kfgqpc_version(self):
        config = self.edit_config(
            self.write_kfgqpc_source(), lambda c: c["sources"]["text"].update(version="1.0")
        )
        self.assert_refused(
            r"the KFGQPC file is read as version 2.0 \(update 13.0\); the description names version 1.0", config
        )

    def test_a_kfgqpc_url_with_a_query(self):
        config = self.edit_config(
            self.write_kfgqpc_source(),
            lambda c: c["sources"]["text"].update(url="https://example.invalid/synthetic/kfgqpc.zip?type=json"),
        )
        self.assert_refused("published with no download options; its URL has a query", config)

    def test_a_file_that_is_not_the_one_recorded(self):
        config = self.edit_config(
            self.write_kfgqpc_source(), lambda c: c["sources"]["text"].update(file_sha256="0" * 64)
        )
        self.assert_refused("sources.text: the file has SHA-256 [0-9a-f]{64}, the description expects 0{64}", config)

    def test_an_ayah_without_its_ending(self):
        config = self.write_kfgqpc_source(with_text(2, 1, lambda text: text[:-1]))
        self.assert_refused(r"ayah 2:1 does not end with U\+00A0 U\+FC00", config)

    def test_a_pause_mark_joined_inside_a_word(self):
        config = self.write_kfgqpc_source(with_text(3, 1, lambda text: text.replace("last", "la" + PAUSE + "st")))
        self.assert_refused(r"ayah 3:1 word 2 holds U\+06D6 before the end of its token", config)

    def test_a_quarter_sign_outside_the_opening(self):
        config = self.write_kfgqpc_source(
            with_text(3, 1, lambda text: text.replace("last", "la" + QUARTER_SIGN + "st"))
        )
        self.assert_refused(r"ayah 3:1 holds U\+06DE, which the profile excludes", config)

    def test_a_no_break_space_inside_the_text(self):
        config = self.write_kfgqpc_source(with_text(3, 1, lambda text: text.replace(" last", NBSP + "last")))
        self.assert_refused(r"ayah 3:1 holds U\+00A0 \(category Zs\) at offset 9", config)

    def test_a_sajda_sign_the_metadata_does_not_list(self):
        config = self.write_kfgqpc_source(with_text(3, 1, lambda text: text.replace("ayah", "ayah" + SAJDA)))
        self.assert_refused(r"ayat 3:1 hold U\+06E9 but are not sajdas of the metadata", config)

    def test_ayah_counts_the_metadata_does_not_give(self):
        config = self.write_kfgqpc_source(metadata_xml=synthetic.synthetic_metadata_xml(suras=suras_with(1, ayas=5)))
        self.assert_refused("surah 1: the metadata gives 5 ayat, the KFGQPC file has 4", config)

    def test_a_code_point_the_font_lacks(self):
        self.font.write_bytes(synthetic_kfgqpc_font(last=0x06FF))
        self.assert_refused(r"the font lacks U\+FC00 \(first in ayah 1:1\)")

    def test_stored_bytes_that_differ_from_the_source(self):
        real = build.database.read_stored_texts

        def flipped(path):
            stored = real(path)
            stored.basmalas[3] = b"X" + stored.basmalas[3][1:]
            return stored

        with mock.patch.object(build.database, "read_stored_texts", flipped):
            self.assert_refused("surah 3 basmala: the stored bytes differ from the source bytes")


class KfgqpcOffsetsTest(KfgqpcBuildCase):
    def test_a_count_of_located_texts_that_differs_from_the_ayat(self):
        with mock.patch.object(build.kfgqpc_file, "text_offsets", return_value=[]):
            self.assert_refused("KFGQPC: 0 aya_text literals were located for [0-9]+ ayat")


class KfgqpcComparisonTest(KfgqpcBuildCase):
    """A hafs build of the KFGQPC text is compared with its Tanzil witness; the
    report is written beside the pack and does not stop the build (D-203 (5))."""

    def hafs_source(self, entries, witness=True):
        return self.write_kfgqpc_source(entries, witness=witness, id="base-hafs-kfgqpc", riwaya="hafs")

    def build_hafs(self, entries, out=None, config=None):
        config = config or self.hafs_source(entries)
        with hafs_shaped_profiles():
            return build_pack(config, self.font, out or self.out, table=self.table)

    def edit_witness(self, change, config=None):
        return self.edit_config(config or self.hafs_source(kfgqpc_entries()), lambda c: change(c["sources"]["witness"]))

    def report_of(self, result):
        path = result.directory.parent / (result.directory.name + build.COMPARISON_SUFFIX)
        self.assertEqual(result.comparison_report, path)
        data = path.read_bytes()
        self.assertTrue(data.isascii())
        return data, json.loads(data.decode("ascii"))

    def test_it_needs_the_tanzil_witness(self):
        config = self.hafs_source(kfgqpc_entries(), witness=False)
        with hafs_shaped_profiles():
            self.assert_refused(r"the description names it as sources.witness", config)

    def test_the_manifest_names_the_witness_and_binds_the_report(self):
        result = self.build_hafs(kfgqpc_entries())
        data, _ = self.report_of(result)
        manifest = json.loads((result.directory / "manifest.json").read_text(encoding="utf-8"))
        witness = manifest["sources"][2]
        self.assertEqual((witness["role"], witness["registry_row"]), ("witness", 1))
        self.assertEqual(
            witness["file_sha256"], hashlib.sha256((self.source / synthetic.TEXT_FILE).read_bytes()).hexdigest()
        )
        self.assertEqual(
            witness["options"],
            {"marks": "true", "sajdah": "true", "outType": "xml", "comparison_sha256": hashlib.sha256(data).hexdigest()},
        )
        self.assertEqual(witness["licence"]["notice"], synthetic.TEXT_NOTICE)

    def test_a_witness_that_is_not_the_one_recorded(self):
        config = self.edit_witness(lambda w: w.update(file_sha256="0" * 64))
        with hafs_shaped_profiles():
            self.assert_refused("sources.witness: the file has SHA-256 [0-9a-f]{64}, the description expects 0{64}", config)

    def test_a_witness_of_another_registry_row(self):
        config = self.edit_witness(lambda w: w.update(registry_row=7))
        with hafs_shaped_profiles():
            self.assert_refused("sources.witness is registry row 7; the witness is Tanzil's text, row 1", config)

    def test_a_witness_of_another_version(self):
        config = self.edit_witness(lambda w: w.update(version="2"))
        with hafs_shaped_profiles():
            self.assert_refused("sources.witness: the notice of the file does not name Version 2", config)

    def test_a_witness_that_does_not_match_its_options(self):
        config = self.edit_witness(lambda w: w.update(url=w["url"] + "&rub=true"))
        with hafs_shaped_profiles():
            self.assert_refused(
                r"sources.witness: the text does not match its options: option rub=true, but no text holds", config
            )

    def test_a_witness_url_with_the_option_the_build_records(self):
        config = self.edit_witness(lambda w: w.update(url=w["url"] + "&comparison_sha256=0"))
        with hafs_shaped_profiles():
            self.assert_refused("sources.witness: its URL has the option comparison_sha256", config)

    def test_a_passing_comparison_builds_the_pack_with_its_report(self):
        # The Tanzil text's own bodies, its pause marks standing alone.
        result = self.build_hafs(synthetic.synthetic_kfgqpc_entries())
        _, report = self.report_of(result)
        self.assertTrue(report["passed"])
        self.assertEqual(report["format"], "holyquran-kfgqpc-comparison")
        kfgqpc_bytes = (self.source / synthetic.KFGQPC_FILE).read_bytes()
        self.assertEqual(report["kfgqpc"]["sha256"], hashlib.sha256(kfgqpc_bytes).hexdigest())
        witness_bytes = (self.source / synthetic.TEXT_FILE).read_bytes()
        self.assertEqual(report["tanzil"]["text_sha256"], hashlib.sha256(witness_bytes).hexdigest())
        self.assertIn("undocumented differences 0", result.comparison)
        self.assertEqual(
            sorted(p.name for p in result.directory.iterdir()), ["font.ttf", "manifest.json", "text.sqlite"]
        )

    def test_differences_from_the_witness_are_reported_and_the_pack_is_built(self):
        # KFGQPC joins its pause marks to the word before; the witness does not.
        result = self.build_hafs(kfgqpc_entries())
        _, report = self.report_of(result)
        self.assertFalse(report["passed"])
        self.assertTrue(report["differences"])
        self.assertEqual(report["presentation_problems"], [])
        rules = presentation(read_table(self.table.read_bytes()))
        self.assertEqual(verify_pack(result.directory, presentation=rules).problems, [])

    def test_the_report_is_the_same_bytes_on_every_build(self):
        first, _ = self.report_of(self.build_hafs(kfgqpc_entries()))
        second, _ = self.report_of(self.build_hafs(kfgqpc_entries(), out=self.work / "again"))
        self.assertEqual(first, second)

    def test_a_presentation_problem_in_the_comparison_stops_the_build(self):
        run = build.compare.run_comparison

        def with_a_problem(*args, **kwargs):
            report = run(*args, **kwargs)
            report["presentation_problems"].append({"address": "hafs:1:1", "rule": "P-1", "problem": "synthetic"})
            return report

        config = self.hafs_source(kfgqpc_entries())
        with hafs_shaped_profiles(), mock.patch.object(build.compare, "run_comparison", with_a_problem):
            self.assert_refused(
                r"the KFGQPC text has presentation problems in the comparison .*presentation problems 1", config
            )

    def test_a_witness_the_comparison_refuses_stops_the_build(self):
        witness = self.source / synthetic.TEXT_FILE
        config = self.hafs_source(kfgqpc_entries())
        witness.write_bytes(b"\xef\xbb\xbf" + witness.read_bytes())
        config = self.edit_witness(lambda w: w.update(file_sha256=hashlib.sha256(witness.read_bytes()).hexdigest()), config)
        with hafs_shaped_profiles():
            self.assert_refused("Tanzil text: XML: a byte order mark", config)

    def test_an_existing_report_is_refused_and_kept(self):
        config = self.hafs_source(kfgqpc_entries())
        stale = self.out / "base-hafs-kfgqpc" / ("1" + build.COMPARISON_SUFFIX)
        stale.parent.mkdir(parents=True)
        stale.write_bytes(b"stale")
        with hafs_shaped_profiles(), self.assertRaises(PackError) as caught:
            build_pack(config, self.font, self.out, table=self.table)
        self.assertIn("exists; a pack version is never rebuilt in place", str(caught.exception))
        self.assertEqual(sorted(p.name for p in stale.parent.iterdir()), [stale.name])
        self.assertEqual(stale.read_bytes(), b"stale")

    def test_a_pack_that_cannot_be_moved_into_place_leaves_no_report(self):
        rename = build.os.rename

        def refuse_the_pack(source, target):
            if target.endswith("base-hafs-kfgqpc/1"):
                raise OSError("synthetic: the pack cannot be moved")
            return rename(source, target)

        with mock.patch.object(build.os, "rename", refuse_the_pack), self.assertRaises(OSError):
            self.build_hafs(kfgqpc_entries())
        self.assertEqual([p.name for p in (self.out / "base-hafs-kfgqpc").iterdir()], [])

    def test_a_report_that_appears_during_the_build_is_kept(self):
        stale = self.out / "base-hafs-kfgqpc" / ("1" + build.COMPARISON_SUFFIX)
        move = build._move_into_place

        def after_a_rival(*args):
            stale.write_bytes(b"rival")
            return move(*args)

        with mock.patch.object(build, "_move_into_place", after_a_rival), self.assertRaises(PackError) as caught:
            self.build_hafs(kfgqpc_entries())
        self.assertIn("exists; a pack version is never rebuilt in place", str(caught.exception))
        self.assertEqual([p.name for p in stale.parent.iterdir()], [stale.name])
        self.assertEqual(stale.read_bytes(), b"rival")

    def test_a_kfgqpc_file_that_changes_during_the_build_stops_it(self):
        run = build.compare.run_comparison

        def changed(*args, **kwargs):
            report = run(*args, **kwargs)
            report["kfgqpc"]["sha256"] = "0" * 64
            return report

        config = self.hafs_source(kfgqpc_entries())
        with hafs_shaped_profiles(), mock.patch.object(build.compare, "run_comparison", changed):
            self.assert_refused(
                "the comparison read a KFGQPC file with SHA-256 0{64}, the build [0-9a-f]{64}; a file changed",
                config,
            )

    def test_a_table_that_changes_during_the_build_stops_it(self):
        run = build.compare.run_comparison

        def changed(*args, **kwargs):
            report = run(*args, **kwargs)
            report["table"]["sha256"] = "0" * 64
            return report

        config = self.hafs_source(kfgqpc_entries())
        with hafs_shaped_profiles(), mock.patch.object(build.compare, "run_comparison", changed):
            self.assert_refused(
                "the comparison read a table with SHA-256 0{64}, the build [0-9a-f]{64}; a file changed",
                config,
            )
