"""The reader of word_boundaries.json and of the dropped list (W1a, D-221)."""

import copy
import json
import unittest
from pathlib import Path

from hqpack.errors import PackError
from hqpack.word_boundaries import Join, Unmapped, read_boundaries, read_dropped

JOIN = {
    "id": "J-1", "address": "hafs:1:1", "kfgqpc_word": 2, "tanzil_tokens": [1, 2], "reason": "synthetic",
    "approved_by": "test", "date": "2026-12-11",
}
UNMAPPED = {
    "id": "U-1", "address": "hafs:3:1", "problems": {"ambiguous": 1, "unmapped_word": 2}, "reason": "synthetic",
    "approved_by": "test", "date": "2026-12-11",
}


def document(**changes):
    result = {"format": "holyquran-word-boundaries", "version": 1, "joins": [JOIN], "unmapped": [UNMAPPED]}
    result.update(changes)
    return result


def encode(value):
    return json.dumps(value).encode("ascii")


class ReadBoundariesTest(unittest.TestCase):
    def refused(self, value, data=None):
        with self.assertRaises(PackError):
            read_boundaries(encode(value) if data is None else data)

    def test_reads_joins_and_unmapped_entries(self):
        result = read_boundaries(encode(document()))
        self.assertEqual(result.joins, (Join("J-1", (1, 1), 2, (1, 2)),))
        self.assertEqual(result.unmapped, (Unmapped("U-1", (3, 1), {"ambiguous": 1, "unmapped_word": 2}),))
        self.assertRegex(result.sha256, r"[0-9a-f]{64}")

    def test_empty_lists_are_a_file(self):
        result = read_boundaries(encode(document(joins=[], unmapped=[])))
        self.assertEqual((result.joins, result.unmapped), ((), ()))

    def test_refuses_anything_that_is_not_ascii_strict_json_of_the_shape(self):
        self.refused(None, b"\xef\xbb\xbf" + encode(document()))
        self.refused(None, "{}".encode("utf-8") + b"\xd8\xa7")
        self.refused(document(format="other"))
        self.refused(document(version=2))
        self.refused(document(version=True))
        self.refused(document(extra=1))
        self.refused(None, b'{"format": "holyquran-word-boundaries", "version": 1, "joins": [], "joins": [], "unmapped": []}')
        self.refused(None, b'{"format": "holyquran-word-boundaries", "version": NaN, "joins": [], "unmapped": []}')

    def test_refuses_a_text_or_a_code_point_in_a_string(self):
        for reason in ("\u0627", "see U+0627", "u+06d6 is U+06D6"):
            entry = dict(JOIN, reason=reason)
            self.refused(None, json.dumps(document(joins=[entry]), ensure_ascii=False).encode("utf-8"))

    def test_refuses_a_malformed_join(self):
        for change in (
            {"id": "J-2"}, {"id": "K-1"}, {"address": "hafs:0:1"}, {"address": "hafs:115:1"}, {"address": "quran:1:1"},
            {"kfgqpc_word": 0}, {"kfgqpc_word": "2"}, {"tanzil_tokens": [1]}, {"tanzil_tokens": [1, 3]},
            {"tanzil_tokens": [-1, 0]}, {"tanzil_tokens": [2, 1]}, {"tanzil_tokens": [1.0, 2.0]},
            {"reason": ""}, {"approved_by": 1}, {"date": "2026-13-01"}, {"date": "11/12/2026"},
        ):
            self.refused(document(joins=[dict(JOIN, **change)]))
        entry = copy.deepcopy(JOIN)
        del entry["date"]
        self.refused(document(joins=[entry]))
        self.refused(document(joins=[dict(JOIN, extra=1)]))

    def test_refuses_a_malformed_unmapped_entry(self):
        for problems in ({}, {"other": 1}, {"ambiguous": 0}, {"ambiguous": 1.5}, {"ambiguous": True}, [], None):
            self.refused(document(unmapped=[dict(UNMAPPED, problems=problems)]))
        self.refused(document(unmapped=[dict(UNMAPPED, id="U-2")]))

    def test_refuses_entries_that_clash_or_are_out_of_order(self):
        second = dict(JOIN, id="J-2", address="hafs:1:1")
        self.refused(document(joins=[JOIN, second]))
        self.refused(document(joins=[JOIN, dict(second, kfgqpc_word=3, address="hafs:1:0")]))
        self.refused(document(joins=[dict(JOIN, address="hafs:2:1"), dict(second, address="hafs:1:1")]))
        self.refused(document(unmapped=[UNMAPPED, dict(UNMAPPED, id="U-2")]))
        self.refused(document(joins=[dict(JOIN, address="hafs:3:1")]))

    def test_two_joins_in_one_ayah_for_two_words_are_allowed(self):
        second = dict(JOIN, id="J-2", kfgqpc_word=4, tanzil_tokens=[5, 6])
        self.assertEqual(len(read_boundaries(encode(document(joins=[JOIN, second]))).joins), 2)


class CommittedFileTest(unittest.TestCase):
    def test_the_committed_file_is_read(self):
        path = Path(__file__).resolve().parent.parent / "word_boundaries.json"
        result = read_boundaries(path.read_bytes())
        self.assertEqual([(j.address, j.word, j.tokens) for j in result.joins][:1], [((15, 7), 1, (0, 1))])
        self.assertEqual(len(result.joins), 3)
        self.assertEqual([u.address for u in result.unmapped], [(24, 21)])


class ReadDroppedTest(unittest.TestCase):
    def test_reads_entries_by_folder(self):
        data = encode({"folder_1": [{"address": "hafs:7:29", "kind": "lone_mark"}], "folder-2": []})
        self.assertEqual(
            read_dropped(data), {"folder_1": frozenset([((7, 29), "lone_mark")]), "folder-2": frozenset()}
        )

    def test_refuses_what_is_not_the_shape(self):
        entry = {"address": "hafs:7:29", "kind": "lone_mark"}
        for value in (
            [], {"f": {}}, {"f": [dict(entry, kind="unmapped_ayah")]}, {"f": [dict(entry, kind="other")]},
            {"f": [dict(entry, address="7:29")]}, {"f": [entry, entry]}, {"f": [dict(entry, extra=1)]},
            {"f": [{"address": "hafs:7:29"}]}, {"a b": []}, {"../x": []},
        ):
            with self.assertRaises(PackError):
                read_dropped(encode(value))

    def test_refuses_non_ascii(self):
        with self.assertRaises(PackError):
            read_dropped('{"f": []}'.encode("ascii") + b"\xc3\xa9")


if __name__ == "__main__":
    unittest.main()
