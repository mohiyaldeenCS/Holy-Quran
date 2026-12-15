"""testing/packs/pages_vectors/ is exactly what the builder's encoder writes, its good vectors decode to
their dumps with the independent reader, and every refusal vector is refused."""

import hashlib
import json
import unittest

from hqpack import hqpath_decode
from hqpack.errors import PackError
from tests import pages_vectors

SPEC_DUMPS = {
    "r1": "7cfbb611b97ee1d8fd4df856d083fe9206b070e74d3ce4f64d4f077616adeefe",
    "r2": "8d59e473c73e7e6d88ffb4caa27f1c79b81dbcec020f157b9f2f96788a61c318",
    "r3": "8699f67f1c14244cbea6282062ef1f1b378781399eb291123b8c8bf2a0852495",
}
SPEC_RECORDS = {
    "r1": "02042f4d4330032f4f43080811022133331b261a06d00fa01fa09c010087a4018727a01fb81701000300000000000000020000",
    "r1-plain": "02042f4d4330032f4f430e0e2902212322161e2322161e1b261a06d00fa01fa01f0000a01f9f1f00009f1fa09c0100a01f0000"
                "a01f9f1f00009f1f87a4018727a01fb8170100030000000000000002",
    "r2": "04042f435330042f466d30042f475330042f496d300e0e0425172f1d182b232212243130320c0000010e0002000000000002010a02"
          "31010002000000000002000000000000000000c801006402000100020308010101020002000001a500030e",
    "r3": "0004040c26221e1ad00fa01fef2ec03ee807c801",
}
INK = {(b"k", ((0, 0), (0, 0), (0, 0), (1, 0))), (b"g", ((0, 0),)), (b"scn", ((1, 0),))}
WHITE = {(b"k", ((0, 0),) * 4), (b"g", ((1, 0),)), (b"scn", ((0, 0),))}


def fills(events):
    """The fill kind at each f, f* and DI: the table of docs/CONTENT_PACKS.md, "Colours, images and graphics
    state", written again here from the spec, apart from the builder's reader."""
    kind, saved, out = "ink", [], []
    for event in events:
        op = event[0]
        if event in INK or event in WHITE:
            kind = "ink" if event in INK else "white"
        elif op == b"cs":
            kind = None
        elif op in (b"q", b"BX"):
            saved.append(kind)
        elif op in (b"Q", b"EX"):
            kind = saved.pop()
        elif op in (b"f", b"f*", b"DI"):
            out.append(kind)
    return out

DIRECTORY = pages_vectors.DIRECTORY


class VectorsTest(unittest.TestCase):
    def setUp(self):
        self.index = json.loads((DIRECTORY / "vectors.json").read_text(encoding="ascii"))
        self.tables = {name: hqpath_decode.decode_table((DIRECTORY / (name + ".table")).read_bytes())
                       for name in self.index["tables"]}

    def table(self, name):
        return self.tables[name] if name else []

    def test_the_directory_is_what_the_encoder_writes(self):
        expected = pages_vectors.files()
        found = {p.name for p in DIRECTORY.iterdir()} - {"README.md", ".gitattributes"}
        self.assertEqual(found, set(expected))
        for name, data in expected.items():
            self.assertEqual((DIRECTORY / name).read_bytes(), data, name)

    def test_the_spec_vectors(self):
        for name, digest in SPEC_DUMPS.items():
            self.assertEqual(hashlib.sha256((DIRECTORY / (name + ".dump")).read_bytes()).hexdigest(), digest)
        for name, raw in SPEC_RECORDS.items():
            self.assertEqual((DIRECTORY / (name + ".record")).read_bytes().hex(), raw)
        self.assertEqual((DIRECTORY / "t.table").read_bytes().hex(), "05010322161ea01f0000a01f9f1f00009f1f")

    def test_every_good_vector_decodes_to_its_dump(self):
        for entry in self.index["records"]:
            name, table = entry["name"], self.table(entry["table"])
            raw = (DIRECTORY / (name + ".record")).read_bytes()
            self.assertEqual(hqpath_decode.unxz((DIRECTORY / (name + ".record.xz")).read_bytes()), raw)
            events = hqpath_decode.decode_record(raw, table)
            self.assertEqual(hqpath_decode.dump(events), (DIRECTORY / (name + ".dump")).read_bytes(), name)
            self.assertEqual(fills(events), entry["fills"], name)
        for entry in self.index["pages"]:
            records = hqpath_decode.decode_page((DIRECTORY / (entry["name"] + ".page")).read_bytes(), self.table(entry["table"]))
            self.assertEqual(hqpath_decode.page_dump(records), (DIRECTORY / (entry["name"] + ".dump")).read_bytes())
            self.assertEqual(fills(hqpath_decode.joined(records)), entry["fills"], entry["name"])

    def test_both_fill_kinds_of_a_separation_are_covered(self):
        kinds = {entry["name"]: entry["fills"] for entry in self.index["records"]}
        self.assertEqual(kinds["r5-white"][:2], ["white", "white"])
        self.assertEqual(kinds["r6-ink"], ["ink", "ink"])

    def test_the_vectors_use_every_allowed_operator(self):
        used = set()
        for entry in self.index["records"] + self.index["pages"]:
            for line in (DIRECTORY / (entry["name"] + ".dump")).read_bytes().splitlines():
                if not line.startswith(b"#"):
                    used.add(line.split(b" ")[0].decode("ascii"))
        record = (DIRECTORY / "r1.record").read_bytes()
        self.assertIn(51, record[11:19])
        self.assertEqual(used, set("BDC EMC q Q cm gs cs scn k g TL m l c v y h re f f* W n BX EX DI LY".split()))

    def test_every_refusal_vector_is_refused(self):
        for entry in self.index["bad"]:
            data = (DIRECTORY / entry["file"]).read_bytes()
            table = self.table(entry["table"])
            read = {
                "record": lambda: hqpath_decode.decode_record(data, table),
                "table": lambda: hqpath_decode.decode_table(data),
                "xz": lambda: hqpath_decode.unxz(data),
                "page": lambda: hqpath_decode.decode_page(data, table),
            }[entry["as"]]
            with self.subTest(file=entry["file"]), self.assertRaises(PackError):
                read()

    def test_the_readme_gives_a_reason_for_every_refusal(self):
        readme = (DIRECTORY / "README.md").read_text(encoding="utf-8")
        for entry in self.index["bad"]:
            self.assertIn("`%s`" % entry["file"], readme)


if __name__ == "__main__":
    unittest.main()
