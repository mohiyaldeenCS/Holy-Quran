"""Synthetic inputs for the timing pack tests: the synthetic KFGQPC base pack, a synthetic
recitation pack of the same eight ayat, a quran-align file with one case per kind of ayah, the
approved-exceptions files and a description. No Quran text and no real timing.

Token numbers are from 0 as quran-align counts them (see test_word_map): 1:1 has three words;
1:2 has word, mark, word, mark; 1:3 has mark, word, word; 2:3 has word, word, mark.
"""

from __future__ import annotations

import json
import shutil
import tempfile
from pathlib import Path

import synthetic_source as synthetic
from hqpack import cli
from hqpack.timing_build import build_timing_pack
from tests import recitation_factory as rf
from tests.build_support import hafs_shaped_profiles
from tests.test_build_kfgqpc import KfgqpcBuildCase
from tests.test_recitation_build import run_cli

SURAHS = {"1": 4, "2": 3, "3": 1}  # the synthetic KFGQPC text's ayat per surah
FOLDER = "Synthetic_Folder"
PACK_ID = "synthetic-recitation-timing"
TEXT_PACK_ID = "base-hafs-kfgqpc"
STATS = {"insertions": 0, "deletions": 0, "transpositions": 0}

# {(surah, ayah): segments, or None for an entry without the field}
SEGMENTS = {
    (1, 1): [[0, 1, 0, 500], [1, 2, 500, 1000], [2, 3, 1000, 1500]],
    (1, 2): [[0, 2, 0, 400], [2, 3, 400, 900], [3, 4, 900, 1000]],
    (1, 3): [[0, 2, 0, 300], [2, 3, 300, 700]],
    (1, 4): None,
    (2, 1): [[0, 3, 0, 900]],
    (2, 2): [],
    (2, 3): [[2, 3, 0, 100]],
    (3, 1): [[0, 1, 0, 500], [1, 2, 400, 600], [2, 3, 600, 900]],
}
DROPPED = {FOLDER: [{"address": "hafs:2:3", "kind": "lone_mark"}]}
# What the segments above become on KFGQPC words: 2:3 is dropped, and 3:1's overlapping segment is left out.
ROWS = [
    (1, 1, 1, 1, 0, 500), (1, 1, 2, 2, 500, 1000), (1, 1, 3, 3, 1000, 1500),
    (1, 2, 1, 1, 0, 400), (1, 2, 2, 2, 400, 1000),
    (1, 3, 1, 1, 0, 300), (1, 3, 2, 2, 300, 700),
    (2, 1, 1, 3, 0, 900),
    (3, 1, 1, 1, 0, 500), (3, 1, 3, 3, 600, 900),
]
BOUNDARIES = {"format": "holyquran-word-boundaries", "version": 1, "joins": [], "unmapped": []}


def description(**replace) -> dict:
    document = {
        "version": 1,
        "changelog": [{"version": 1, "date": "2026-01-02", "summary": "Synthetic first version"}],
        "source": {
            "publisher": "Synthetic publisher",
            "url": "https://timing.example.test/",
            "fetched_on": "2026-01-01",
        },
        "rights_complete": True,
        "reviews": [],
    }
    document.update(replace)
    return document


def quran_align(segments=None) -> bytes:
    entries = []
    for (surah, ayah), found in (SEGMENTS if segments is None else segments).items():
        entry = {"surah": surah, "ayah": ayah, "stats": dict(STATS)}
        if found is not None:
            entry["segments"] = found
        entries.append(entry)
    return json.dumps(entries).encode("ascii")


class TimingCase(KfgqpcBuildCase):
    """The base pack and the recitation pack are built once per test; the timing is built by `build`."""

    def setUp(self):
        super().setUp()
        profiles = hafs_shaped_profiles()
        profiles.start()
        self.addCleanup(profiles.stop)
        self.text_pack = super().build(self.write_kfgqpc_source(riwaya="hafs", id=TEXT_PACK_ID, witness=True)).directory
        recitation_root = Path(tempfile.mkdtemp(prefix="hqpack recitation "))
        self.addCleanup(shutil.rmtree, str(recitation_root), True)
        self.recitation = rf.Work(recitation_root, SURAHS)
        code, out, err = run_cli(*self.recitation.args())
        self.assertEqual(code, 0, out + err)
        self.recitation_pack = self.recitation.pack
        self.timing_out = self.work / "timing out"
        self.inputs = self.work / "inputs"
        self.inputs.mkdir()
        self.paths = {
            "config": self.inputs / "timing.json",
            "timing": self.inputs / (FOLDER + ".json"),
            "text": self.inputs / "quran-uthmani.xml",
            "metadata": self.inputs / "quran-data.xml",
            "table": self.table,
            "boundaries": self.inputs / "word_boundaries.json",
            "dropped": self.inputs / "dropped.json",
        }
        self.write_json("config", description())
        self.paths["timing"].write_bytes(quran_align())
        self.paths["text"].write_bytes(synthetic.synthetic_text_xml())
        self.paths["metadata"].write_bytes(synthetic.synthetic_metadata_xml())
        self.write_json("boundaries", BOUNDARIES)
        self.write_json("dropped", DROPPED)

    def write_json(self, name, document):
        self.paths[name].write_bytes(json.dumps(document).encode("ascii"))

    def build(self, **replace):
        paths = dict(self.paths, text_pack=self.text_pack, recitation_pack=self.recitation_pack, out=self.timing_out)
        paths.update(replace)
        return build_timing_pack(
            paths["config"], paths["timing"], paths["text"], paths["metadata"], paths["text_pack"], paths["table"],
            paths["boundaries"], paths["dropped"], paths["recitation_pack"], paths["out"],
        )

    def cli_args(self):
        p = self.paths
        return [
            "timing", "--config", p["config"], "--timing", p["timing"], "--text", p["text"], "--metadata", p["metadata"],
            "--text-pack", self.text_pack, "--table", p["table"], "--boundaries", p["boundaries"],
            "--dropped", p["dropped"], "--recitation-pack", self.recitation_pack, "--out", self.timing_out,
        ]

    def verify_args(self, pack, *more):
        return ["verify", pack, "--text-pack", self.text_pack, "--recitation-pack", self.recitation_pack, *more]

    def assert_nothing_built(self):
        left = sorted(p.name for p in self.timing_out.iterdir()) if self.timing_out.exists() else []
        self.assertEqual(left, [], "the failed build left %s behind" % left)

    def assert_refused(self, pattern, **replace):
        with self.assertRaises(cli.PackError) as caught:
            self.build(**replace)
        message = str(caught.exception)
        self.assertRegex(message, pattern)
        self.assertTrue(message.isascii(), message)
        self.assert_nothing_built()
        return message
