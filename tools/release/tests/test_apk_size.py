"""apk_size.py on synthetic files: the base download computed from a catalogue, the limits, the size
file, and the signed catalogue fetched from a local server. No network beyond this machine; no Quran text."""

import base64
import json
import sys
import tempfile
import unittest
import zipfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))
sys.path.insert(0, str(HERE))

import apk_size  # noqa: E402
import apk_support as support  # noqa: E402
import local_server  # noqa: E402

TARGETS = {"apk_bytes": 10000, "base_download_bytes": 20000}
ABI = {"arm64-v8a": 3000, "armeabi-v7a": 2000}


class Base(unittest.TestCase):
    def setUp(self):
        self._tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self._tmp.cleanup)
        self.root = Path(self._tmp.name)

    def catalogue(self, **kwargs):
        return support.make_catalogue(self.root / "catalogue.json", **kwargs)


class MeasureTest(Base):
    def test_the_base_download_is_the_apk_plus_the_default_recitation_and_its_timing_pack(self):
        report = apk_size.measure(5000, ABI, self.catalogue(), TARGETS, "0.1.0", "2026-01-02")
        self.assertEqual(report["apk"]["bytes"], 5000)
        # first: manifest 100 + 1000; first-timing: manifest 50 + 2000 + 10.
        self.assertEqual(report["base_download"]["bytes"], 5000 + 1100 + 2060)
        self.assertEqual(
            [(c["role"], c["id"], c["bytes"]) for c in report["components"]],
            [("apk", "holyquran-0.1.0.apk", 5000), ("recitation-pack", "first", 1100), ("timing-pack", "first-timing", 2060)],
        )

    def test_the_first_use_tafsir_is_reported_and_not_counted(self):
        report = apk_size.measure(5000, ABI, self.catalogue(), TARGETS, "0.1.0", "2026-01-02")
        self.assertEqual((report["first_use_tafsir"]["id"], report["first_use_tafsir"]["bytes"]), ("book", 710))
        self.assertNotIn("book", [c["id"] for c in report["components"]])

    def test_the_default_is_the_first_recitation_with_a_complete_rights_record(self):
        document = self.catalogue()
        document["recitations"][0]["rights_complete"] = False
        report = apk_size.measure(5000, ABI, document, TARGETS, "0.1.0", "2026-01-02")
        self.assertEqual(report["base_download"]["bytes"], 5000 + 4100)
        self.assertEqual([c["role"] for c in report["components"]], ["apk", "recitation-pack"])

    def test_no_first_use_tafsir_is_none(self):
        document = self.catalogue()
        document["packs"][3]["role"] = None
        self.assertIsNone(apk_size.measure(1, ABI, document, TARGETS, "0.1.0", "d")["first_use_tafsir"])

    def test_a_catalogue_that_cannot_be_read_stops(self):
        document = self.catalogue()
        for change, message in (
            (lambda d: d.update(format_version=1), "not of format 2"),
            (lambda d: d["recitations"][0].update(pack="missing"), "not among its packs"),
            (lambda d: d["recitations"][0].update(timing_pack="missing"), "not among its packs"),
            (lambda d: d["recitations"].clear(), "no recitation"),
            (lambda d: d["packs"][0].pop("manifest"), "lacks a field"),
            (lambda d: d["packs"][2].update(role="first-use-tafsir"), "more than one"),
        ):
            with self.subTest(message=message):
                broken = json.loads(json.dumps(document))
                change(broken)
                with self.assertRaisesRegex(apk_size.SizeError, message):
                    apk_size.measure(1, ABI, broken, TARGETS, "0.1.0", "d")

    def test_each_figure_records_whether_it_is_over_its_target(self):
        document = self.catalogue()
        report = apk_size.measure(10000, ABI, document, TARGETS, "0.1.0", "d")
        self.assertEqual(apk_size.warnings(report), [])
        self.assertFalse(report["apk"]["over_target"])
        over = apk_size.measure(10001, ABI, document, TARGETS, "0.1.0", "d")
        self.assertTrue(over["apk"]["over_target"])
        self.assertEqual(len(apk_size.warnings(over)), 1)
        self.assertIn("WARNING: the APK (universal) is 10001 bytes", apk_size.warnings(over)[0])
        tight = {"apk_bytes": 10000, "base_download_bytes": 8159}
        report = apk_size.measure(5000, ABI, document, tight, "0.1.0", "d")
        self.assertFalse(report["apk"]["over_target"])
        self.assertTrue(report["base_download"]["over_target"])
        self.assertIn("the base download (universal)", apk_size.warnings(report)[0])
        exact = {"apk_bytes": 10000, "base_download_bytes": 8160}
        self.assertFalse(apk_size.measure(5000, ABI, document, exact, "0.1.0", "d")["base_download"]["over_target"])

    def test_the_per_abi_figures_add_the_same_packs_and_say_they_are_estimates(self):
        report = apk_size.measure(5000, ABI, self.catalogue(), TARGETS, "0.1.0", "d")
        arm = report["per_abi_estimate"]["abis"]["arm64-v8a"]
        self.assertEqual((arm["apk"]["bytes"], arm["base_download"]["bytes"]), (3000, 3000 + 3160))
        self.assertIn("estimate", report["per_abi_estimate"]["note"])
        tight = {"apk_bytes": 2500, "base_download_bytes": 5000}
        report = apk_size.measure(5000, ABI, self.catalogue(), tight, "0.1.0", "d")
        abis = report["per_abi_estimate"]["abis"]
        self.assertTrue(abis["arm64-v8a"]["apk"]["over_target"])
        self.assertFalse(abis["armeabi-v7a"]["apk"]["over_target"])
        self.assertTrue(abis["armeabi-v7a"]["base_download"]["over_target"])

    def test_the_rendering_names_the_sizes_in_bytes_and_megabytes(self):
        text = apk_size.render(apk_size.measure(5000000, ABI, self.catalogue(), {"apk_bytes": 60000000, "base_download_bytes": 60000000}, "0.1.0", "d"))
        self.assertIn("5000000 bytes (5.00 MB)", text)
        self.assertIn("the base download (universal)", text)
        self.assertIn("5003160 bytes (5.00 MB)", text)
        self.assertIn("the base download, arm64-v8a (estimate)", text)
        self.assertIn("the first-use tafsir book", text)


class EstimateTest(Base):
    def make_zip(self, entries):
        path = self.root / "u.apk"
        with zipfile.ZipFile(path, "w", zipfile.ZIP_STORED) as archive:
            for name, data in entries.items():
                archive.writestr(name, data)
        return str(path)

    def test_the_other_abis_libraries_are_left_out(self):
        path = self.make_zip({
            "classes.dex": b"d" * 100,
            "lib/arm64-v8a/libx.so": b"a" * 1000,
            "lib/armeabi-v7a/libx.so": b"b" * 700,
            "lib/x86_64/libx.so": b"c" * 5000,
        })
        overhead = lambda name: 30 + 46 + 2 * len(name)
        self.assertEqual(
            apk_size.estimate_abi_apk_bytes(path, "arm64-v8a"),
            22 + 100 + overhead("classes.dex") + 1000 + overhead("lib/arm64-v8a/libx.so"),
        )
        self.assertEqual(
            apk_size.estimate_abi_apk_bytes(path, "armeabi-v7a"),
            22 + 100 + overhead("classes.dex") + 700 + overhead("lib/armeabi-v7a/libx.so"),
        )

    def test_an_apk_that_is_not_a_zip_stops(self):
        path = self.root / "bad.apk"
        path.write_bytes(b"x" * 100)
        with self.assertRaisesRegex(apk_size.SizeError, "not a readable zip"):
            apk_size.estimate_abi_apk_bytes(str(path), "arm64-v8a")


class TargetsTest(Base):
    def write(self, text):
        path = self.root / "targets.json"
        path.write_text(text)
        return str(path)

    def test_the_committed_targets_are_the_prds_60_mb(self):
        limits = apk_size.read_targets(str(HERE.parent / "size_targets.json"))
        self.assertEqual(limits, {"apk_bytes": 60000000, "base_download_bytes": 60000000})

    def test_a_malformed_limits_file_is_refused(self):
        for text in ("", "[]", "{}", '{"apk_bytes": 1}', '{"apk_bytes": 1, "base_download_bytes": 0}',
                     '{"apk_bytes": 1, "base_download_bytes": "9"}', '{"apk_bytes": 1.5, "base_download_bytes": 2}',
                     '{"apk_bytes": true, "base_download_bytes": 2}',
                     '{"apk_bytes": 1, "base_download_bytes": 2, "other": 3}'):
            with self.subTest(text=text), self.assertRaises(apk_size.SizeError):
                apk_size.read_targets(self.write(text))
        with self.assertRaises(apk_size.SizeError):
            apk_size.read_targets(str(self.root / "missing.json"))


class RunTest(Base):
    def setUp(self):
        super().setUp()
        self.catalogue()
        self.apk = self.root / "app.apk"
        self.write_apk(5000)
        self.targets = self.root / "targets.json"
        self.targets.write_text(json.dumps(TARGETS))
        self.out = self.root / "size.json"

    def write_apk(self, size):
        with zipfile.ZipFile(self.apk, "w", zipfile.ZIP_STORED) as archive:
            archive.writestr("classes.dex", b"x" * size)

    def run_measure(self):
        return apk_size.main(["measure", str(self.apk), str(self.root / "catalogue.json"), str(self.targets), "0.1.0", str(self.out)])

    def test_within_the_targets_the_size_file_is_written_deterministically(self):
        self.assertEqual(self.run_measure(), 0)
        report = json.loads(self.out.read_text())
        self.assertEqual((report["format"], report["format_version"]), ("holyquran-apk-size", 2))
        size = self.apk.stat().st_size
        self.assertEqual((report["apk"]["bytes"], report["base_download"]["bytes"]), (size, size + 3160))
        self.assertEqual(report["apk"], {"bytes": size, "target_bytes": 10000, "over_target": False})
        self.assertEqual(report["catalogue_date"], "2026-01-02")
        self.assertEqual(sorted(report["per_abi_estimate"]["abis"]), ["arm64-v8a", "armeabi-v7a"])
        first = self.out.read_bytes()
        self.out.unlink()
        self.assertEqual(self.run_measure(), 0)
        self.assertEqual(self.out.read_bytes(), first)

    def test_over_a_target_it_warns_and_still_writes_the_file(self):
        self.write_apk(10001)
        self.assertEqual(self.run_measure(), 0)
        report = json.loads(self.out.read_text())
        self.assertTrue(report["apk"]["over_target"])
        self.assertTrue(report["base_download"]["over_target"] is False)

    def test_the_real_size_of_the_file_is_what_counts(self):
        self.write_apk(20000)
        self.assertEqual(self.run_measure(), 0)
        self.assertEqual(json.loads(self.out.read_text())["apk"]["bytes"], self.apk.stat().st_size)

    def test_a_catalogue_that_cannot_be_read_gives_null_base_downloads(self):
        (self.root / "catalogue.json").write_text("{}")
        self.assertEqual(self.run_measure(), 0)
        report = json.loads(self.out.read_text())
        self.assertEqual(report["apk"]["bytes"], self.apk.stat().st_size)
        self.assertIsNone(report["base_download"])
        self.assertTrue(report["base_download_error"])
        for figures in report["per_abi_estimate"]["abis"].values():
            self.assertIsNone(figures["base_download"])

    def test_the_apk_only_command_records_the_cause(self):
        code = apk_size.main(["measure-apk-only", str(self.apk), str(self.targets), "0.1.0", str(self.out), "404 on catalogue.json"])
        self.assertEqual(code, 0)
        report = json.loads(self.out.read_text())
        self.assertEqual((report["base_download"], report["base_download_error"]), (None, "404 on catalogue.json"))
        self.assertEqual(report["components"][0]["role"], "apk")


class FetchTest(Base):
    def setUp(self):
        super().setUp()
        self.release = self.root / "serve" / "catalogue-2"
        self.release.mkdir(parents=True)
        key, self.public = support.make_key(self.root)
        self.key = key
        document = self.catalogue()
        (self.release / "catalogue.json").write_text(json.dumps(document))
        support.sign(key, self.release / "catalogue.json", self.release / "catalogue.json.sig")
        (self.release / "pack-signing-public-key.b64").write_bytes(base64.b64encode(self.public))
        self.keys = self.root / "signing_keys.dart"
        self.write_keys(self.public)
        self.work = self.root / "work"
        self.work.mkdir()

    def write_keys(self, raw):
        self.keys.write_text("const manifestPublicKeys = <List<int>>[\n  [%s],\n];\n" % ", ".join(str(b) for b in raw))

    def fetch(self):
        with local_server.Server(self.root / "serve") as server:
            return apk_size.fetch_catalogue(str(self.work), str(self.keys), base=server.url)

    def test_a_signed_catalogue_is_fetched(self):
        path = self.fetch()
        self.assertEqual(Path(path).read_bytes(), (self.release / "catalogue.json").read_bytes())

    def test_a_changed_catalogue_is_refused(self):
        (self.release / "catalogue.json").write_text(json.dumps(dict(self.catalogue(), date="2030-01-01")))
        with self.assertRaisesRegex(apk_size.SizeError, "signature does not verify"):
            self.fetch()

    def test_a_key_the_app_does_not_hold_is_refused(self):
        _, other = support.make_key(self.root / "serve")
        self.write_keys(other)
        with self.assertRaises(Exception) as caught:
            self.fetch()
        self.assertIn("not one the app holds", str(caught.exception))

    def test_a_missing_catalogue_is_refused(self):
        (self.release / "catalogue.json").unlink()
        with self.assertRaisesRegex(apk_size.SizeError, "404"):
            self.fetch()


if __name__ == "__main__":
    unittest.main()
