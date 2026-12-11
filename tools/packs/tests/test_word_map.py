"""Tanzil tokens to KFGQPC words, and timing re-indexed onto them, on the synthetic source only.

Token numbers are from 0, as quran-align counts them; KFGQPC words from 1. The
synthetic ayah 1:2 has the tokens word, U+06D6, word, U+06E9.
"""

import json
import unittest

import synthetic_source as synthetic
from hqpack import word_map
from hqpack.errors import PackError
from hqpack.known_differences import read_table
from hqpack.kfgqpc import read_kfgqpc
from hqpack.quran_align import OVERLAP, ZERO_LENGTH, Segment, Timing
from hqpack.word_boundaries import Boundaries, Join, Unmapped
from hqpack.tanzil_text import read_tanzil_text
from hqpack.word_map import AyahMap, Token, WordSegment, WordTiming, _Draft

from tests.build_support import hafs_shaped_profiles, synthetic_table_document
from tests.test_cli import CliCase

NBSP = "\u00a0"
TOKENS = {(1, 1): 3, (1, 2): 4, (1, 3): 3, (1, 4): 2, (2, 1): 3, (2, 2): 5, (2, 3): 3, (3, 1): 3}


def _table(*rules):
    document = synthetic_table_document()
    document["rules"] += list(rules)
    return read_table(json.dumps(document).encode("ascii"))


def _entries(changes):
    """The synthetic KFGQPC entries with `changes` {(surah, ayah): function of aya_text}."""
    entries = synthetic.synthetic_kfgqpc_entries()
    for entry in entries:
        change = changes.get((entry["sura_no"], entry["aya_no"]))
        if change is not None:
            entry["aya_text"] = change(entry["aya_text"])
    return entries


def run_map(changes=None, table=None, boundaries=None):
    text = read_tanzil_text(synthetic.synthetic_text_xml())
    witness = read_kfgqpc(synthetic.synthetic_kfgqpc_json(_entries(changes or {})), 8)
    return word_map.map_words(text, witness, _table() if table is None else table, boundaries)


def joined(text):
    """KFGQPC writes the pause mark U+06D6 inside the word before it."""
    return text.replace(" \u06d6", "\u06d6")


def two_words_as_one(text):
    """KFGQPC writes the Tanzil words `ayah one` of 1:1 as one word."""
    return text.replace("ayah one", "ayahone")


def kinds(problems):
    return [(p["address"], p["kind"]) for p in problems]


class MapTest(unittest.TestCase):
    def test_equal_texts_map_every_word_to_the_same_word(self):
        maps, problems, counts = run_map()
        self.assertEqual(problems, [])
        self.assertEqual(sorted(maps), sorted(TOKENS))
        self.assertEqual(
            maps[(1, 2)],
            AyahMap(words=2, tokens=(Token(1, True), Token(None, False), Token(2, True), Token(None, False))),
        )
        self.assertEqual(maps[(1, 3)].tokens, (Token(None, False), Token(1, True), Token(2, True)))
        self.assertEqual(
            dict(counts),
            {
                "ayat": 8, "tanzil_tokens": 26, "tanzil_words": 21, "tanzil_marks": 5, "marks_joined": 0,
                "marks_apart": 5, "marks_unmatched": 0, "kfgqpc_words": 21, "joined_words": 0, "unmapped_ayat": 0,
            },
        )

    def test_a_mark_kfgqpc_writes_inside_a_word_goes_to_that_word(self):
        maps, problems, counts = run_map({(1, 2): joined})
        self.assertEqual(problems, [])
        self.assertEqual(maps[(1, 2)].tokens, (Token(1, True), Token(1, False), Token(2, True), Token(None, False)))
        self.assertEqual((counts["marks_joined"], counts["marks_apart"]), (1, 4))

    def test_a_mark_kfgqpc_lacks_goes_to_no_word(self):
        maps, problems, counts = run_map({(1, 2): lambda t: t.replace(" \u06d6", "")})
        self.assertEqual(problems, [])
        self.assertEqual(maps[(1, 2)].tokens[1], Token(None, False))
        self.assertEqual(counts["marks_unmatched"], 1)

    def test_a_letter_encoded_otherwise_still_maps(self):
        maps, problems, _ = run_map({(1, 4): lambda t: t.replace("\u064e", "\u06e1")})
        self.assertEqual(problems, [])
        self.assertEqual(maps[(1, 4)].tokens, (Token(1, True), Token(2, True)))

    def test_two_tanzil_words_in_one_kfgqpc_word_stop(self):
        maps, problems, _ = run_map({(1, 1): lambda t: t.replace("ayah one", "ayahone")})
        self.assertEqual(problems, [{"address": "hafs:1:1", "kind": "shared_word", "kfgqpc_word": 2, "tanzil_tokens": [1, 2]}])
        self.assertNotIn((1, 1), maps)

    def test_a_join_that_gives_the_same_address_word_and_tokens_is_accepted(self):
        maps, problems, counts = run_map({(1, 1): two_words_as_one}, boundaries=JOIN_OF_1_1)
        self.assertEqual(problems, [])
        self.assertEqual(maps[(1, 1)].tokens[1:], (Token(2, True), Token(2, True)))
        self.assertEqual((maps[(1, 1)].words, maps[(1, 1)].joined, counts["joined_words"]), (2, (2,), 1))

    def test_a_join_over_other_tokens_or_another_word_matches_nothing(self):
        for join in (Join("J-1", (1, 1), 2, (0, 1)), Join("J-1", (1, 1), 1, (1, 2)), Join("J-1", (1, 1), 2, (1, 2, 3))):
            _, problems, _ = run_map({(1, 1): two_words_as_one}, boundaries=Boundaries(joins=(join,)))
            self.assertEqual(
                kinds(problems), [("hafs:1:1", "shared_word"), ("hafs:1:1", "join_unmatched")], join
            )

    def test_a_join_where_the_letters_differ_stops(self):
        _, problems, counts = run_map(
            {(1, 1): lambda t: t.replace("ayah one", "ayahonex")}, boundaries=JOIN_OF_1_1
        )
        self.assertEqual(kinds(problems), [("hafs:1:1", "shared_word"), ("hafs:1:1", "join_letters")])
        self.assertEqual(counts["joined_words"], 0)

    def test_a_join_for_an_ayah_that_has_no_problem_matches_nothing(self):
        _, problems, _ = run_map(boundaries=JOIN_OF_1_1)
        self.assertEqual(kinds(problems), [("hafs:1:1", "join_unmatched")])

    def test_a_join_for_an_address_the_text_lacks_matches_nothing(self):
        _, problems, _ = run_map(boundaries=Boundaries(joins=(Join("J-1", (9, 9), 1, (0, 1)),)))
        self.assertEqual(kinds(problems), [("hafs:9:9", "join_unmatched")])

    def test_a_join_does_not_excuse_another_problem_of_the_ayah(self):
        maps, problems, _ = run_map(
            {(1, 1): lambda t: two_words_as_one(t).replace("Synthetic", "Syn thetic")}, boundaries=JOIN_OF_1_1
        )
        self.assertNotIn((1, 1), maps)
        self.assertTrue(problems)

    UNMAPPED_3_1 = {"ambiguous": 1, "unmapped_word": 2}

    def test_an_ayah_whose_problems_equal_an_unmapped_entry_has_no_map_and_no_problem(self):
        boundaries = Boundaries(unmapped=(Unmapped("U-1", (3, 1), self.UNMAPPED_3_1),))
        maps, problems, counts = run_map({(3, 1): lambda t: t.replace("last", "la st")}, boundaries=boundaries)
        self.assertEqual(problems, [])
        self.assertNotIn((3, 1), maps)
        self.assertEqual(counts["unmapped_ayat"], 1)

    def test_an_unmapped_entry_whose_counts_differ_or_match_nothing_stops(self):
        change = {(3, 1): lambda t: t.replace("last", "la st")}
        for address, problems in (((3, 1), {"ambiguous": 1, "unmapped_word": 1}), ((3, 1), {"ambiguous": 1}),
                                  ((2, 1), self.UNMAPPED_3_1), ((9, 9), self.UNMAPPED_3_1)):
            boundaries = Boundaries(unmapped=(Unmapped("U-1", address, problems),))
            _, found, _ = run_map(change, boundaries=boundaries)
            self.assertIn((("hafs:%d:%d" % address), "unmapped_differs"), kinds(found), address)
        _, found, _ = run_map(change, boundaries=Boundaries(unmapped=(Unmapped("U-1", (2, 1), self.UNMAPPED_3_1),)))
        self.assertIn(("hafs:3:1", "ambiguous"), kinds(found))

    def test_a_tanzil_word_kfgqpc_splits_is_ambiguous_and_leaves_words_unmapped(self):
        _, problems, _ = run_map({(3, 1): lambda t: t.replace("last", "la st")})
        self.assertEqual(
            problems,
            [
                {"address": "hafs:3:1", "kind": "ambiguous", "tanzil_token": 1},
                {"address": "hafs:3:1", "kind": "unmapped_word", "kfgqpc_word": 2},
                {"address": "hafs:3:1", "kind": "unmapped_word", "kfgqpc_word": 3},
            ],
        )

    def test_a_tanzil_word_kfgqpc_lacks_stops(self):
        _, problems, _ = run_map({(1, 1): lambda t: t.replace("ayah ", "")})
        self.assertEqual(problems, [{"address": "hafs:1:1", "kind": "unmatched_word", "tanzil_token": 1}])

    def test_a_kfgqpc_word_tanzil_lacks_stops(self):
        _, problems, _ = run_map({(1, 1): lambda t: t.replace("ayah", "ayah extra")})
        self.assertEqual(kinds(problems), [("hafs:1:1", "unmapped_word")])

    def test_a_tanzil_word_in_a_kfgqpc_mark_stops(self):
        _, problems, _ = run_map({(1, 4): lambda t: t.replace("\u0646\u064e\u0635", "\u064e")})
        self.assertEqual(problems, [{"address": "hafs:1:4", "kind": "word_in_mark", "tanzil_token": 0}])

    def test_the_map_follows_an_equivalence_back_to_the_kfgqpc_word(self):
        rule = {
            "id": "E-1", "kind": "equivalence", "code_points": {"kfgqpc": ["U+00A0"], "tanzil": ["U+0020"]},
            "applies_to": ["hafs:1:1"], "reason": "Synthetic rule for a test",
            "approved_by": "owner and proofreader (synthetic)", "date": "2026-01-01",
        }
        _, problems, _ = run_map({(1, 1): lambda t: t.replace("ayah one", "ayah" + NBSP + "one", 1)}, _table(rule))
        self.assertEqual(problems, [{"address": "hafs:1:1", "kind": "shared_word", "kfgqpc_word": 2, "tanzil_tokens": [1, 2]}])

    def test_an_ayah_whose_presentation_the_table_cannot_remove_stops(self):
        maps, problems, _ = run_map({(1, 1): lambda t: t[:-1] + chr(0xFC05)})
        self.assertEqual(problems, [{"address": "hafs:1:1", "kind": "presentation"}])
        self.assertNotIn((1, 1), maps)

    def test_texts_that_name_other_ayat_are_refused(self):
        text = read_tanzil_text(synthetic.synthetic_text_xml())
        entries = synthetic.synthetic_kfgqpc_entries()
        entries[1]["aya_no"], entries[2]["aya_no"] = 3, 2
        with self.assertRaises(PackError):
            word_map.map_words(text, read_kfgqpc(synthetic.synthetic_kfgqpc_json(entries), 8), _table())


def _maps(changes=None, boundaries=None):
    maps, problems, _ = run_map(changes, boundaries=boundaries)
    assert not problems
    return maps


def _reindex(segments, address=(1, 2), changes=None, boundaries=None, dropped=frozenset()):
    timing = Timing(address[0], address[1], tuple(Segment(*s) for s in segments))
    return word_map.reindex({address: timing}, _maps(changes, boundaries), dropped=dropped)


JOIN_OF_1_1 = Boundaries(joins=(Join("J-1", (1, 1), 2, (1, 2)),))


class ReindexTest(unittest.TestCase):
    def test_segments_go_to_the_kfgqpc_words_of_the_tanzil_words_they_cover(self):
        result, problems, counts = _reindex([(0, 2, 100, 200), (2, 4, 300, 400)])
        self.assertEqual(problems, [])
        self.assertEqual(
            result[(1, 2)], WordTiming(1, 2, (WordSegment(1, 1, 100, 200), WordSegment(2, 2, 300, 400)))
        )
        self.assertEqual((counts["merged_joined_mark_segments"], counts["merged_wordless_mark_segments"]), (0, 0))

    def test_a_segment_over_a_joined_mark_merges_into_the_word_s_segment(self):
        result, problems, counts = _reindex(
            [(0, 1, 100, 200), (1, 2, 200, 250), (2, 3, 300, 400)], changes={(1, 2): joined}
        )
        self.assertEqual(problems, [])
        self.assertEqual(result[(1, 2)].segments, (WordSegment(1, 1, 100, 250), WordSegment(2, 2, 300, 400)))
        self.assertEqual(
            (counts["segments"], counts["merged_joined_mark_segments"], counts["kfgqpc_segments"]), (3, 1, 2)
        )

    def test_a_defective_segment_is_left_out_before_re_indexing(self):
        result, problems, counts = _reindex(
            [(0, 1, 100, 200), (1, 2, 200, 250, (ZERO_LENGTH,)), (2, 3, 150, 400, (OVERLAP,)), (2, 3, 300, 400)],
            changes={(1, 2): joined},
        )
        self.assertEqual(problems, [])
        self.assertEqual(result[(1, 2)].segments, (WordSegment(1, 1, 100, 200), WordSegment(2, 2, 300, 400)))
        self.assertEqual((counts["dropped_defective_segments"], counts["merged_joined_mark_segments"]), (2, 0))

    def test_a_word_whose_only_segment_is_defective_has_no_segment(self):
        result, problems, _ = _reindex([(0, 1, 100, 100, (ZERO_LENGTH,)), (2, 3, 300, 400)])
        self.assertEqual(problems, [])
        self.assertEqual(result[(1, 2)].segments, (WordSegment(2, 2, 300, 400),))

    def test_a_joined_mark_s_segment_with_no_segment_of_its_word_before_it_stops(self):
        result, problems, _ = _reindex([(1, 2, 200, 250), (2, 3, 300, 400)], changes={(1, 2): joined})
        self.assertEqual(problems, [{"address": "hafs:1:2", "kind": "lone_mark", "segment": 1, "kfgqpc_word": 1}])
        self.assertEqual(result, {})

    def test_a_segment_over_a_mark_that_goes_to_no_word_merges_into_the_word_before(self):
        result, problems, counts = _reindex(
            [(0, 1, 100, 200), (1, 2, 200, 260), (2, 3, 300, 400), (3, 4, 400, 450)],
            changes={(1, 2): lambda t: t.replace(" \u06d6", "")},
        )
        self.assertEqual(problems, [])
        self.assertEqual(
            result[(1, 2)].segments,
            (WordSegment(1, 1, 100, 260), WordSegment(2, 2, 300, 450)),
        )
        self.assertEqual((counts["merged_joined_mark_segments"], counts["merged_wordless_mark_segments"]), (0, 2))

    def test_a_segment_over_marks_with_no_word_before_them_stops(self):
        result, problems, _ = _reindex([(0, 1, 100, 200), (1, 3, 300, 400)], address=(1, 3))
        self.assertEqual(problems, [{"address": "hafs:1:3", "kind": "no_word_before", "segment": 1}])
        self.assertEqual(result, {})

    def test_a_segment_over_marks_joined_to_two_words_stops(self):
        ayah_map = AyahMap(words=2, tokens=(Token(1, True), Token(1, False), Token(2, False), Token(2, True)))
        timing = Timing(1, 2, (Segment(0, 1, 100, 200), Segment(1, 3, 200, 300), Segment(3, 4, 300, 400)))
        _, problems, _ = word_map.reindex({(1, 2): timing}, {(1, 2): ayah_map})
        self.assertEqual(problems, [{"address": "hafs:1:2", "kind": "ambiguous_segment", "segment": 2}])

    def test_a_segment_past_the_ayah_s_tokens_stops(self):
        _, problems, _ = _reindex([(0, 5, 100, 200)])
        self.assertEqual(
            problems,
            [{"address": "hafs:1:2", "kind": "past_the_ayah", "segment": 1, "word_end": 5, "tanzil_tokens": 4}],
        )

    def test_segments_that_overlap_only_on_a_joined_word_merge_into_one(self):
        result, problems, counts = _reindex(
            [(0, 1, 100, 200), (1, 2, 200, 300), (2, 3, 300, 450)], address=(1, 1), changes={(1, 1): two_words_as_one},
            boundaries=JOIN_OF_1_1,
        )
        self.assertEqual(problems, [])
        self.assertEqual(result[(1, 1)].segments, (WordSegment(1, 1, 100, 200), WordSegment(2, 2, 200, 450)))
        self.assertEqual((counts["merged_joined_word_segments"], counts["kfgqpc_segments"]), (1, 2))

    def test_a_merge_over_a_joined_word_keeps_the_words_the_second_segment_adds(self):
        result, problems, _ = _reindex(
            [(1, 2, 100, 200), (2, 3, 200, 450)], address=(1, 1), changes={(1, 1): two_words_as_one},
            boundaries=Boundaries(joins=(Join("J-1", (1, 1), 2, (1, 2)),)),
        )
        self.assertEqual(problems, [])
        self.assertEqual(result[(1, 1)].segments, (WordSegment(2, 2, 100, 450),))

    def test_segments_that_overlap_on_a_word_that_is_not_joined_stop(self):
        _, problems, _ = _reindex([(0, 3, 100, 200), (2, 4, 300, 400)])
        self.assertEqual(problems, [{"address": "hafs:1:2", "kind": "word_overlap", "segment": 2}])

    def test_kept_segments_that_go_back_in_words_or_in_time_stop(self):
        _, problems, _ = _reindex([(2, 3, 100, 200), (0, 1, 300, 400)])
        self.assertEqual(problems, [{"address": "hafs:1:2", "kind": "out_of_order", "segment": 2}])
        _, problems, _ = _reindex([(0, 1, 100, 200), (2, 3, 150, 400)])
        self.assertEqual(problems, [{"address": "hafs:1:2", "kind": "out_of_order", "segment": 2}])

    def test_a_mark_segment_that_goes_back_in_time_on_the_word_it_merges_into_stops(self):
        defective = (1, 2, 1200, 1100, (OVERLAP,))
        for mark in ((1, 2, 1500, 1800), (1, 2, 2100, 1900)):
            result, problems, _ = _reindex(
                [(0, 1, 1000, 2000), defective, mark], changes={(1, 2): joined}
            )
            self.assertEqual(problems, [{"address": "hafs:1:2", "kind": "out_of_order", "segment": 3}])
            self.assertEqual(result, {})

    def test_a_mark_segment_that_starts_where_the_word_s_segment_ends_merges(self):
        result, problems, _ = _reindex([(0, 1, 1000, 2000), (1, 2, 2000, 2300)], changes={(1, 2): joined})
        self.assertEqual(problems, [])
        self.assertEqual(result[(1, 2)].segments[0], WordSegment(1, 1, 1000, 2300))

    def test_a_listed_ayah_with_its_kind_loses_its_word_timing_and_is_not_a_problem(self):
        result, problems, counts = _reindex(
            [(0, 5, 100, 200)], dropped=frozenset([((1, 2), "past_the_ayah")])
        )
        self.assertEqual((problems, result), ([], {}))
        self.assertEqual(counts["ayat_dropped"], 1)

    def test_every_kind_that_can_be_listed_drops_the_ayah_when_it_is_listed_and_stops_when_not(self):
        cases = [
            ("lone_mark", (1, 2), [(1, 2, 200, 250), (2, 3, 300, 400)], {(1, 2): joined}),
            ("past_the_ayah", (1, 2), [(0, 5, 100, 200)], None),
            ("no_word_before", (1, 3), [(0, 1, 100, 200), (1, 3, 300, 400)], None),
            ("word_overlap", (1, 2), [(0, 3, 100, 200), (2, 4, 300, 400)], None),
            ("out_of_order", (1, 2), [(2, 3, 100, 200), (0, 1, 300, 400)], None),
        ]
        for kind, address, segments, changes in cases:
            with self.subTest(kind=kind):
                _, problems, _ = _reindex(segments, address=address, changes=changes)
                self.assertEqual([p["kind"] for p in problems], [kind])
                result, problems, counts = _reindex(
                    segments, address=address, changes=changes, dropped=frozenset([(address, kind)])
                )
                self.assertEqual((problems, result, counts["ayat_dropped"]), ([], {}, 1))

    def test_an_ambiguous_segment_is_dropped_when_listed(self):
        ayah_map = AyahMap(words=2, tokens=(Token(1, True), Token(1, False), Token(2, False), Token(2, True)))
        timing = Timing(1, 2, (Segment(0, 1, 100, 200), Segment(1, 3, 200, 300), Segment(3, 4, 300, 400)))
        result, problems, counts = word_map.reindex(
            {(1, 2): timing}, {(1, 2): ayah_map}, dropped=frozenset([((1, 2), "ambiguous_segment")])
        )
        self.assertEqual((problems, result, counts["ayat_dropped"]), ([], {}, 1))

    def test_an_ayah_listed_with_another_kind_stops(self):
        _, problems, _ = _reindex([(0, 5, 100, 200)], dropped=frozenset([((1, 2), "lone_mark")]))
        self.assertEqual(
            [(p["kind"], p.get("listed")) for p in problems],
            [("past_the_ayah", None), ("dropped_not_found", "lone_mark")],
        )

    def test_every_kind_of_an_ayah_must_be_listed(self):
        _, problems, counts = _reindex(
            [(0, 5, 100, 200), (3, 4, 300, 400), (4, 7, 500, 600)],
            dropped=frozenset([((1, 2), "past_the_ayah")]),
        )
        self.assertEqual(kinds(problems), [("hafs:1:2", "lone_mark")])
        self.assertEqual(counts["ayat_dropped"], 0)

    def test_a_listed_ayah_without_a_problem_is_a_problem(self):
        result, problems, _ = _reindex([(0, 4, 100, 200)], dropped=frozenset([((1, 2), "lone_mark")]))
        self.assertEqual(problems, [{"address": "hafs:1:2", "kind": "dropped_not_found", "listed": "lone_mark"}])
        self.assertIn((1, 2), result)

    def test_an_unmapped_ayah_has_no_word_timing_and_no_problem(self):
        timing = Timing(2, 1, (Segment(0, 1, 100, 200),))
        result, problems, counts = word_map.reindex({(2, 1): timing}, {}, unmapped=frozenset([(2, 1)]))
        self.assertEqual((problems, result), ([], {}))
        self.assertEqual(counts["ayat_unmapped"], 1)

    def test_an_ayah_without_timing_stays_without_timing(self):
        timing = Timing(1, 2, (), segments_field=False)
        result, problems, counts = word_map.reindex({(1, 2): timing}, {})
        self.assertEqual(problems, [])
        self.assertEqual(result[(1, 2)], WordTiming(1, 2, (), segments_field=False))
        self.assertEqual(counts["ayat_without_timing"], 1)

    def test_a_timed_ayah_without_a_map_stops(self):
        timing = Timing(1, 1, (Segment(0, 1, 100, 200),))
        result, problems, _ = word_map.reindex({(1, 1): timing}, {})
        self.assertEqual(problems, [{"address": "hafs:1:1", "kind": "unmapped_ayah"}])
        self.assertEqual(result, {})


def _timing_json(segments_of):
    return json.dumps(
        [
            {
                "surah": s, "ayah": a, "segments": segments_of(s, a, n),
                "stats": {"insertions": 0, "deletions": 0, "transpositions": 0},
            }
            for (s, a), n in sorted(TOKENS.items())
        ]
    ).encode("ascii")


class TimingMapCliTest(CliCase):
    def run_timing_map(self, *timings, entries=None, extra=()):
        self.write_source()
        paths = []
        for number, data in enumerate(timings, 1):
            path = self.work / ("timing-%d.json" % number)
            path.write_bytes(data)
            paths.extend(["--timing", path])
        with hafs_shaped_profiles():
            return self.run_cli(
                "timing-map",
                "--text", self.source / synthetic.TEXT_FILE,
                "--metadata", self.source / synthetic.METADATA_FILE,
                "--kfgqpc", self.write_kfgqpc(entries),
                "--table", self.write_table(),
                *paths,
                *extra,
            )

    def test_counts_and_a_pass_on_equal_texts_and_whole_ayah_segments(self):
        code, out, _ = self.run_timing_map(_timing_json(lambda s, a, n: [[0, n, 0, 1000]]))
        self.assertEqual(code, 0, out)
        self.assertIn(
            "word map: ayat 8, tanzil tokens 26, tanzil words 21, tanzil marks 5, marks joined 0, marks apart 5, "
            "marks unmatched 0, kfgqpc words 21, joined words 0, unmapped ayat 0",
            out,
        )
        self.assertRegex(
            out,
            r"timing 1 folder timing-1 sha256 [0-9a-f]{64}: ayat 8, ayat without timing 0, ayat unmapped 0, "
            r"ayat dropped 0, segments 8, dropped defective segments 0, merged joined mark segments 0, "
            r"merged wordless mark segments 0, merged joined word segments 0, kfgqpc segments 8",
        )
        self.assertRegex(out, r"kfgqpc sha256 [0-9a-f]{64}")
        self.assertEqual(out.splitlines()[-1], "passed")

    def test_a_timing_problem_exits_65_with_its_kind_and_address(self):
        code, out, _ = self.run_timing_map(
            _timing_json(lambda s, a, n: [[3, 4, 0, 1000]] if (s, a) == (1, 2) else [[0, n, 0, 1000]])
        )
        self.assertEqual(code, 65, out)
        self.assertIn("problem lone_mark 1, first hafs:1:2", out)
        self.assertEqual(out.splitlines()[-1], "problems found: the timing cannot be put on KFGQPC words")

    def test_a_map_problem_exits_65_without_any_timing(self):
        code, out, _ = self.run_timing_map(entries=_entries({(1, 1): lambda t: t.replace("ayah one", "ayahone")}))
        self.assertEqual(code, 65, out)
        self.assertIn("problem shared_word 1, first hafs:1:1", out)
        self.assertNotIn("timing 1", out)

    def _write(self, name, document):
        path = self.work / name
        path.write_bytes(json.dumps(document).encode("ascii"))
        return path

    def _boundaries(self, **entry):
        join = {
            "id": "J-1", "address": "hafs:1:1", "kfgqpc_word": 2, "tanzil_tokens": [1, 2], "reason": "synthetic",
            "approved_by": "test", "date": "2026-12-11",
        }
        join.update(entry)
        return self._write("boundaries.json", {"format": "holyquran-word-boundaries", "version": 1, "joins": [join], "unmapped": []})

    def test_boundaries_and_a_dropped_list_let_the_run_pass(self):
        dropped = self._write("dropped.json", {"timing-1": [{"address": "hafs:1:2", "kind": "lone_mark"}]})
        code, out, _ = self.run_timing_map(
            _timing_json(lambda s, a, n: [[3, 4, 0, 1000]] if (s, a) == (1, 2) else [[0, n, 0, 1000]]),
            entries=_entries({(1, 1): two_words_as_one}),
            extra=("--boundaries", self._boundaries(), "--dropped", dropped),
        )
        self.assertEqual(code, 0, out)
        self.assertRegex(out, r"boundaries sha256 [0-9a-f]{64}")
        self.assertRegex(out, r"dropped sha256 [0-9a-f]{64}")
        self.assertIn("joined words 1", out)
        self.assertIn("ayat dropped 1", out)

    def test_a_join_the_files_do_not_show_exits_65(self):
        code, out, _ = self.run_timing_map(
            _timing_json(lambda s, a, n: [[0, n, 0, 1000]]), extra=("--boundaries", self._boundaries())
        )
        self.assertEqual(code, 65, out)
        self.assertIn("problem join_unmatched 1, first hafs:1:1", out)

    def test_a_dropped_list_for_a_file_that_is_not_given_exits_65(self):
        dropped = self._write("dropped.json", {"other": [{"address": "hafs:1:2", "kind": "lone_mark"}]})
        code, _, err = self.run_timing_map(
            _timing_json(lambda s, a, n: [[0, n, 0, 1000]]), extra=("--dropped", dropped)
        )
        self.assertEqual(code, 65, err)


if __name__ == "__main__":
    unittest.main()
