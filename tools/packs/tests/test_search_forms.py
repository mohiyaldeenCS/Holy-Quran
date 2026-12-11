"""The emlaey search forms (SR-03, task T4): the rule on synthetic values, the
build that stops on an ayah the rule cannot settle, and the verifier's refusals.
Every value is plainly synthetic Latin."""

import sqlite3
import unittest
from unittest import mock
from contextlib import closing

import synthetic_source as synthetic
from hqpack import build
from hqpack.errors import PackError
from hqpack.known_differences import presentation, read_table
from hqpack.search_forms import emlaey_forms
from hqpack.verify import verify_pack

from tests.test_build_kfgqpc import KfgqpcBuildCase, with_field

WHERE = "ayah 9:9"


class EmlaeyFormsTest(unittest.TestCase):
    def assert_refused(self, words, emlaey, pattern):
        with self.assertRaises(PackError) as caught:
            emlaey_forms(words, emlaey, WHERE)
        self.assertRegex(str(caught.exception), "^ayah 9:9: " + pattern)
        if emlaey:
            self.assertNotIn(emlaey, str(caught.exception))

    def test_equal_counts_give_each_word_its_token(self):
        words = ["Alpha-", "beta\u06d6", "gamma"]
        self.assertEqual(emlaey_forms(words, "alpha beta gamma", WHERE), ["alpha", "beta", "gamma"])

    def test_a_form_is_the_source_slice_unchanged(self):
        emlaey = "\u0627Lorem IPSUM \u0671dolor"
        forms = emlaey_forms(["lorem", "ipsum", "dolor"], emlaey, WHERE)
        self.assertEqual(" ".join(forms).encode("utf-8"), emlaey.encode("utf-8"))

    def test_one_word_of_two_tokens_keeps_the_source_separator(self):
        forms = emlaey_forms(["lorem", "ipsumdolor", "sit"], "lorem ipsum dolor sit", WHERE)
        self.assertEqual(forms, ["lorem", "ipsum dolor", "sit"])

    def test_the_two_token_word_may_be_first_or_last(self):
        first = emlaey_forms(["loremipsum", "dolor"], "lorem ipsum dolor", WHERE)
        self.assertEqual(first, ["lorem ipsum", "dolor"])
        last = emlaey_forms(["lorem", "ipsumdolor"], "lorem ipsum dolor", WHERE)
        self.assertEqual(last, ["lorem", "ipsum dolor"])

    def test_letters_compared_away_and_modifier_letters_do_not_decide(self):
        words = ["lorem", "\u0627ip\u02b0sum\u0671dolor", "sit"]
        self.assertEqual(emlaey_forms(words, "lorem ipsum dolor sit", WHERE), ["lorem", "ipsum dolor", "sit"])

    def test_an_ayah_no_word_settles_stops(self):
        self.assert_refused(
            ["lorem", "ipsum", "sit"],
            "lorem ipsu mx sit",
            "aya_text_emlaey has one token more than the 3 words, and 0 words",
        )

    def test_an_ayah_two_words_settle_stops(self):
        self.assert_refused(
            ["aa", "aa"], "a a a", "aya_text_emlaey has one token more than the 2 words, and 2 words"
        )

    def test_a_token_without_compared_letters_settles_nothing(self):
        self.assert_refused(
            ["lorem", "ipsum"],
            "lorem \u0627 ipsum",
            "aya_text_emlaey has one token more than the 2 words, and 0 words",
        )

    def test_a_tying_placement_that_fails_the_letter_test_does_not_stop(self):
        # Placements 1 and 4 both leave two words unequal, but only placement 1
        # has the letters of its two tokens; the build takes it.
        forms = emlaey_forms(["ab", "x", "y", "z"], "a b y y w", WHERE)
        self.assertEqual(forms, ["a b", "y", "y", "w"])

    def test_a_placement_another_fits_better_stops(self):
        # Word 1 has the letters of tokens 1 and 2, but taking word 4 as the
        # pair leaves fewer of the other words unequal to their tokens.
        self.assert_refused(
            ["ab", "x", "y", "z"],
            "a b y z w",
            r"word 1 has the letters of tokens 1 and 2, but another placement leaves fewer words unequal "
            r"to their tokens \(2, not 3\)",
        )

    def test_other_token_counts_stop(self):
        self.assert_refused(["lorem", "ipsum"], "lorem", "aya_text_emlaey has 1 tokens for 2 words")
        self.assert_refused(["lorem"], "lo re m", "aya_text_emlaey has 3 tokens for 1 words")

    def test_an_empty_value_or_run_stops(self):
        self.assert_refused(["lorem"], "", "aya_text_emlaey is empty")
        self.assert_refused(["lorem", "ipsum"], "lorem  ipsum", "aya_text_emlaey has an empty run at token 2")
        self.assert_refused(["lorem"], " lorem", "aya_text_emlaey has an empty run at token 1")
        self.assert_refused(["lorem"], "lorem ", "aya_text_emlaey has an empty run at token 2")

    def test_anything_but_letters_and_u0020_stops(self):
        for c, category in (("\u00a0", "Zs"), ("\u200b", "Cf"), ("-", "Pd"), ("\u064e", "Mn"), ("\t", "Cc")):
            self.assert_refused(["loremipsum"], "lorem" + c + "ipsum", "aya_text_emlaey holds U\\+%04X \\(category %s\\) at index 5" % (ord(c), category))


class EmlaeyBuildTest(KfgqpcBuildCase):
    def test_an_ayah_no_word_settles_stops_the_build(self):
        entries = with_field(2, 3, "aya_text_emlaey", lambda _: "Synthetic pai rjoined")
        self.assert_refused(
            "^ayah 2:3: aya_text_emlaey has one token more than the 2 words, and 0 words",
            self.write_kfgqpc_source(entries),
        )

    def test_an_ayah_with_two_tokens_more_stops_the_build(self):
        entries = with_field(2, 3, "aya_text_emlaey", lambda _: "Synthetic pa ir joined")
        self.assert_refused("^ayah 2:3: aya_text_emlaey has 4 tokens for 2 words", self.write_kfgqpc_source(entries))

    def test_an_ayah_with_two_candidate_words_stops_the_build(self):
        entries = with_field(3, 1, "aya_text", lambda text: text.replace("Synthetic last ayah", "aa aa"))
        for entry in entries:
            if (entry["sura_no"], entry["aya_no"]) == (3, 1):
                entry["aya_text_emlaey"] = "a a a"
        self.assert_refused(
            "^ayah 3:1: aya_text_emlaey has one token more than the 2 words, and 2 words",
            self.write_kfgqpc_source(entries),
        )

    def test_an_escape_sequence_in_the_emlaey_value_stops_the_build(self):
        data = synthetic.synthetic_kfgqpc_json().replace(
            b'"aya_text_emlaey": "Synthetic', b'"aya_text_emlaey": "\\u0053ynthetic', 1
        )
        self.assertIn(b"\\u0053ynthetic", data)
        self.assert_refused(
            r"^KFGQPC: field aya_text_emlaey near byte \d+ is written with an escape sequence",
            synthetic.write_synthetic_kfgqpc_source(self.source, kfgqpc_json=data),
        )

    def test_an_ayah_with_a_letter_less_token_stops_the_build(self):
        entries = with_field(1, 1, "aya_text_emlaey", lambda value: value + " 1")
        self.assert_refused(r"^ayah 1:1: aya_text_emlaey holds U\+0031", self.write_kfgqpc_source(entries))


class EmlaeyVerifyTest(KfgqpcBuildCase):
    def setUp(self):
        super().setUp()
        self.pack = self.build().directory
        self.rules = presentation(read_table(self.table.read_bytes()))

    def problems_after(self, *statements):
        (self.pack / "text.sqlite").chmod(0o644)
        with closing(sqlite3.connect(str(self.pack / "text.sqlite"), isolation_level=None)) as db:
            for statement in statements:
                db.execute(statement)
        return verify_pack(self.pack, presentation=self.rules).problems

    def test_the_built_pack_passes(self):
        self.assertEqual(verify_pack(self.pack, presentation=self.rules).problems, [])

    def test_a_word_without_its_form(self):
        problems = self.problems_after("DELETE FROM search_form WHERE surah = 2 AND ayah = 3 AND word = 2")
        self.assertIn("1 words have no search form of kind emlaey, the first at 2:3:2", problems)
        self.assertIn("counts.search_forms lists 1 kinds and 21 forms; the search_form table holds 1 kinds and 20 rows", problems)

    def test_a_form_of_no_word(self):
        problems = self.problems_after("INSERT INTO search_form VALUES (3, 1, 9, 'emlaey', 'Synthetic')")
        self.assertIn("1 search forms of kind emlaey belong to no word, the first at 3:1:9", problems)

    def test_a_kind_with_too_few_forms(self):
        problems = self.problems_after(
            "INSERT INTO search_form VALUES (1, 1, 1, 'other', 'Synthetic')"
        )
        self.assertIn("20 words have no search form of kind other, the first at 1:1:2", problems)

    def test_an_empty_form(self):
        problems = self.problems_after("UPDATE search_form SET form = '' WHERE surah = 1 AND ayah = 1 AND word = 1")
        self.assertIn("the search form of word 1:1:1 is empty", problems)

    def test_a_form_that_begins_with_a_bom(self):
        problems = self.problems_after(
            "UPDATE search_form SET form = char(65279) || form WHERE surah = 1 AND ayah = 1 AND word = 2"
        )
        self.assertIn("the search form of word 1:1:2 begins with U+FEFF", problems)


if __name__ == "__main__":
    unittest.main()


class EmlaeyReadBackTest(KfgqpcBuildCase):
    def assert_read_back_refused(self, change, pattern):
        real = build.database.read_search_forms

        def altered(path):
            return change(real(path))

        with mock.patch.object(build.database, "read_search_forms", altered):
            self.assert_refused(pattern)

    def test_stored_keys_that_differ_from_the_source_stop_the_build(self):
        def drop_one(stored):
            del stored[sorted(stored)[0]]
            return stored

        self.assert_read_back_refused(drop_one, "the database holds [0-9]+ search forms; the source gave")

    def test_a_stored_form_that_differs_from_the_source_stops_the_build(self):
        def flip_one(stored):
            key = sorted(stored)[0]
            stored[key] = b"X" + stored[key][1:]
            return stored

        self.assert_read_back_refused(flip_one, r"search form of word 1:1:1: the stored bytes differ")
