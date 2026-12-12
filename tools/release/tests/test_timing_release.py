"""timing_release.py, timings.json and the quran-align pins of sources.json (W1c, D-221, D-222).
Synthetic files only: no network, no Quran text."""

import hashlib
import json
import os
import sys
import tempfile
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))

import recitation_release as rr  # noqa: E402
import timing_release as tr  # noqa: E402

MINSHAWY = "Minshawy_Murattal_128kbps"
BASIT = "Abdul_Basit_Mujawwad_128kbps"

# D-222, written out here so that a change of the committed lists is a visible change of the decision.
DROPPED = {
    MINSHAWY: [
        ("hafs:10:1", "past_the_ayah"), ("hafs:28:27", "lone_mark"), ("hafs:2:182", "out_of_order"),
        ("hafs:20:135", "out_of_order"), ("hafs:22:41", "out_of_order"), ("hafs:28:79", "out_of_order"),
    ],
    BASIT: [("hafs:14:1", "past_the_ayah")] + [
        ("hafs:" + address, "lone_mark")
        for address in ("2:194", "3:51", "4:32", "4:148", "6:97", "7:29", "11:50", "11:86", "28:28", "34:23", "64:2")
    ],
}
PINS = {
    "size": 5807871,
    "sha1": "6fcd48c0f8320ed1ae5fef58184a3924ae1fd264",
    "sha256": "5eeb045d8a7895208c94d2d7ec243567f8f550728835411527c4ffa1e789c9b7",
    "members": {
        MINSHAWY + ".json": (2329090, "5fb1f51734790ce3a477c2c413897028ebf5d60a0e369c527a2c779ee0dd206d"),
        BASIT + ".json": (2351242, "44035a30a535a6b4af548603b9bc134383e18a4580952d24535a2b0340f56558"),
    },
}


def write(path, document):
    Path(path).write_text(json.dumps(document), encoding="utf-8")


class CommittedFilesTest(unittest.TestCase):
    def test_timings_json_lists_only_the_two_folders_of_d182(self):
        entries = tr.read_timings()
        self.assertEqual([e["folder"] for e in entries], [MINSHAWY, BASIT])
        self.assertEqual(
            [(e["recitation_pack"]["id"], e["recitation_pack"]["version"], e["version"]) for e in entries],
            [("minshawy-murattal", 1, 1), ("abdulbasit-mujawwad", 1, 1)],
        )

    def test_the_dropped_lists_are_those_of_d222(self):
        for entry in tr.read_timings():
            found = [(d["address"], d["kind"]) for d in entry["dropped"]]
            self.assertEqual(sorted(found), sorted(DROPPED[entry["folder"]]), entry["folder"])

    def test_the_releases_are_named_by_the_recitation_pack(self):
        entries = tr.read_timings()
        self.assertEqual([tr.tag_of(e) for e in entries], ["timing-minshawy-murattal-1", "timing-abdulbasit-mujawwad-1"])
        self.assertEqual([tr.pack_id_of(e) for e in entries], ["minshawy-murattal-timing", "abdulbasit-mujawwad-timing"])

    def test_sources_json_pins_the_zip_and_its_two_members(self):
        with open(tr.SOURCES, encoding="utf-8") as handle:
            sources = json.load(handle)["sources"]
        source = next(s for s in sources if s["id"] == "quran-align")
        self.assertEqual(
            (source["kind"], source["size"], source["sha1"], source["sha256"]),
            ("zip", PINS["size"], PINS["sha1"], PINS["sha256"]),
        )
        self.assertTrue(source["url"].startswith("https://"))
        self.assertEqual({m["path"]: (m["size"], m["sha256"]) for m in source["members"]}, PINS["members"])
        self.assertTrue(all(m["out"] == m["path"] for m in source["members"]))

    def test_the_committed_pins_load_through_fetch_sources(self):
        import fetch_sources

        self.assertIn("quran-align", [s["id"] for s in fetch_sources.load_sources(tr.SOURCES)])

    def test_each_wrapper_calls_timing_sh_with_its_folder(self):
        for name, folder in (("timing-minshawy-murattal.sh", MINSHAWY), ("timing-abdulbasit-mujawwad.sh", BASIT)):
            text = (HERE.parent / name).read_text()
            self.assertIn('timing.sh" %s "$@"' % folder, text)


class ReadTimingsTest(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.dir = Path(temporary.name)
        self.path = self.dir / "timings.json"
        self.document = json.loads(Path(tr.TIMINGS).read_text(encoding="utf-8"))

    def read(self):
        write(self.path, self.document)
        return tr.read_timings(self.path)

    def refused(self, pattern):
        with self.assertRaisesRegex(rr.ReleaseError, pattern):
            self.read()

    def test_the_committed_file_reads(self):
        self.assertEqual(len(self.read()), 2)

    def test_a_folder_of_recitations_json_that_is_not_one_of_d182(self):
        self.document["timings"][0]["folder"] = "Minshawy_Mujawwad_192kbps"
        self.document["timings"][0]["member"] = "Minshawy_Mujawwad_192kbps.json"
        self.refused("recitation_pack is not the pack and version")

    def test_a_folder_that_recitations_json_does_not_have(self):
        self.document["timings"][0]["folder"] = "No_Such_Folder"
        self.refused("names a folder that recitations.json does not")

    def test_a_member_that_is_not_the_folders_json(self):
        self.document["timings"][0]["member"] = "Other.json"
        self.refused("member is not <folder>.json")

    def test_a_recitation_pack_that_is_not_the_recitations(self):
        self.document["timings"][0]["recitation_pack"]["id"] = "abdulbasit-murattal"
        self.refused("recitation_pack is not the pack and version")
        self.document["timings"][0]["recitation_pack"] = {"id": "minshawy-murattal", "version": 2}
        self.refused("recitation_pack is not the pack and version")

    def test_a_folder_listed_twice(self):
        self.document["timings"].append(dict(self.document["timings"][0]))
        self.refused("repeats folder")

    def test_a_key_that_is_missing_or_added(self):
        del self.document["timings"][0]["dropped"]
        self.refused("exactly its keys")
        self.document = json.loads(Path(tr.TIMINGS).read_text(encoding="utf-8"))
        self.document["timings"][0]["note"] = "x"
        self.refused("exactly its keys")

    def test_a_version_that_is_not_a_positive_integer(self):
        for bad in (0, "1", True, 1.5):
            self.document["timings"][0]["version"] = bad
            self.refused("version must be")

    def test_a_dropped_ayah_with_a_bad_address_or_kind(self):
        for bad in ({"address": "hafs:0:1", "kind": "lone_mark"}, {"address": "hafs:1:1", "kind": "guess"},
                    {"address": "tanzil:1:1", "kind": "lone_mark"}, {"address": "hafs:1:1"}):
            self.document["timings"][0]["dropped"] = [bad]
            self.refused("dropped ayah")

    def test_a_dropped_ayah_listed_twice(self):
        item = {"address": "hafs:1:1", "kind": "lone_mark"}
        self.document["timings"][0]["dropped"] = [item, dict(item)]
        self.refused("listed twice")

    def test_a_file_that_is_not_the_format(self):
        self.document["format"] = 2
        self.refused("format 1")
        write(self.path, ["x"])
        with self.assertRaises(rr.ReleaseError):
            tr.read_timings(self.path)
        self.path.write_bytes(b"{")
        with self.assertRaisesRegex(rr.ReleaseError, "cannot be read"):
            tr.read_timings(self.path)

    def test_an_empty_list(self):
        self.document["timings"] = []
        self.refused("lists no recitation")


class CheckSourceTest(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.dir = Path(temporary.name)
        self.data = b'[{"synthetic": 1}]\n'
        self.entry = {"folder": "F", "member": "F.json"}
        self.sources = self.dir / "sources.json"
        write(self.sources, {"format": 1, "sources": [{
            "id": "quran-align", "kind": "zip", "url": "https://example.invalid/z.zip", "size": 1, "sha256": "0" * 64,
            "members": [{"path": "F.json", "out": "F.json", "size": len(self.data),
                         "sha256": hashlib.sha256(self.data).hexdigest()}],
        }]})
        (self.dir / "src" / "quran-align").mkdir(parents=True)
        self.member = self.dir / "src" / "quran-align" / "F.json"
        self.member.write_bytes(self.data)

    def check(self):
        tr.check_source(self.entry, str(self.dir / "src"), str(self.sources))

    def test_the_pinned_file_passes(self):
        self.check()

    def test_another_size(self):
        self.member.write_bytes(self.data + b" ")
        with self.assertRaisesRegex(rr.ReleaseError, "size is not the pin's"):
            self.check()

    def test_the_same_size_and_another_hash(self):
        self.member.write_bytes(self.data.replace(b"1", b"2"))
        with self.assertRaisesRegex(rr.ReleaseError, "SHA-256 is not the pin's"):
            self.check()

    def test_a_missing_file_and_a_link(self):
        self.member.unlink()
        with self.assertRaises(rr.ReleaseError):
            self.check()
        other = self.dir / "other"
        other.write_bytes(self.data)
        os.symlink(other, self.member)
        with self.assertRaises(rr.ReleaseError):
            self.check()

    def test_a_member_that_is_not_pinned(self):
        self.entry = {"folder": "G", "member": "G.json"}
        with self.assertRaisesRegex(rr.ReleaseError, "not a pinned member"):
            self.check()


class DescribeAndOutTest(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.dir = Path(temporary.name)
        self.entry = tr.entry_of_folder(MINSHAWY)

    def test_the_description_and_the_dropped_list(self):
        tr.describe(self.entry, str(self.dir), "2026-01-03")
        config = json.loads((self.dir / "timing.json").read_text(encoding="utf-8"))
        self.assertEqual((config["version"], config["rights_complete"], config["reviews"]), (1, True, []))
        self.assertEqual(config["source"]["fetched_on"], "2026-01-03")
        self.assertTrue(config["source"]["url"].endswith("quran-align-data-2016-11-24.zip"))
        dropped = json.loads((self.dir / "dropped.json").read_text(encoding="utf-8"))
        self.assertEqual(dropped, {MINSHAWY: self.entry["dropped"]})

    def test_a_date_that_is_not_a_date(self):
        with self.assertRaisesRegex(rr.ReleaseError, "date"):
            tr.describe(self.entry, str(self.dir), "yesterday")

    def test_check_out_refuses_what_a_release_may_not_hold(self):
        built, out = self.dir / "built", self.dir / "out"
        pack = built / "p-timing" / "1"
        pack.mkdir(parents=True)
        out.mkdir()
        (pack / "manifest.json").write_bytes(b"{}\n")
        (pack / "timing.sqlite").write_bytes(b"db")
        (built / "p-timing" / "1.timing-report.json").write_bytes(b"{}\n")
        tr.collect(str(built), str(out), "p-timing", 1)
        tr.check_out(str(out), "p-timing", 1)
        self.assertEqual((out / "to-sign.txt").read_text(), "p-timing-1-manifest.json\np-timing-1-timing-report.json\n")
        (out / "extra.ttf").write_bytes(b"")
        with self.assertRaisesRegex(rr.ReleaseError, "not exactly"):
            tr.check_out(str(out), "p-timing", 1)
        (out / "extra.ttf").unlink()
        (out / "p-timing-1-timing.sqlite").write_bytes(b"changed")
        with self.assertRaisesRegex(rr.ReleaseError, "SHA256SUMS does not match"):
            tr.check_out(str(out), "p-timing", 1)

    def test_collect_refuses_a_pack_with_another_file(self):
        built, out = self.dir / "built", self.dir / "out"
        pack = built / "p-timing" / "1"
        pack.mkdir(parents=True)
        out.mkdir()
        for name in ("manifest.json", "timing.sqlite", "font.ttf"):
            (pack / name).write_bytes(b"x")
        with self.assertRaisesRegex(rr.ReleaseError, "not exactly manifest.json and timing.sqlite"):
            tr.collect(str(built), str(out), "p-timing", 1)


if __name__ == "__main__":
    unittest.main()
