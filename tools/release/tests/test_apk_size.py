"""apk_size.py on synthetic files: the base download computed from a catalogue, the limits, the size
file, and the signed catalogue fetched from a local server. No network beyond this machine; no Quran text."""

import base64
import json
import sys
import tempfile
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))
sys.path.insert(0, str(HERE))

import apk_size  # noqa: E402
import apk_support as support  # noqa: E402
import local_server  # noqa: E402

LIMITS = {"apk_bytes": 10000, "base_download_bytes": 20000}


class Base(unittest.TestCase):
    def setUp(self):
        self._tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self._tmp.cleanup)
        self.root = Path(self._tmp.name)

    def catalogue(self, **kwargs):
        return support.make_catalogue(self.root / "catalogue.json", **kwargs)


class MeasureTest(Base):
    def test_the_base_download_is_the_apk_plus_the_default_recitation_and_its_timing_pack(self):
        report = apk_size.measure(5000, self.catalogue(), LIMITS, "0.1.0", "2026-01-02")
        self.assertEqual(report["apk_bytes"], 5000)
        # first: manifest 100 + 1000; first-timing: manifest 50 + 2000 + 10.
        self.assertEqual(report["base_download_bytes"], 5000 + 1100 + 2060)
        self.assertEqual(
            [(c["role"], c["id"], c["bytes"]) for c in report["components"]],
            [("apk", "holyquran-0.1.0.apk", 5000), ("recitation-pack", "first", 1100), ("timing-pack", "first-timing", 2060)],
        )

    def test_the_first_use_tafsir_is_reported_and_not_counted(self):
        report = apk_size.measure(5000, self.catalogue(), LIMITS, "0.1.0", "2026-01-02")
        self.assertEqual((report["first_use_tafsir"]["id"], report["first_use_tafsir"]["bytes"]), ("book", 710))
        self.assertNotIn("book", [c["id"] for c in report["components"]])

    def test_the_default_is_the_first_recitation_with_a_complete_rights_record(self):
        document = self.catalogue()
        document["recitations"][0]["rights_complete"] = False
        report = apk_size.measure(5000, document, LIMITS, "0.1.0", "2026-01-02")
        self.assertEqual(report["base_download_bytes"], 5000 + 4100)
        self.assertEqual([c["role"] for c in report["components"]], ["apk", "recitation-pack"])

    def test_no_first_use_tafsir_is_none(self):
        document = self.catalogue()
        document["packs"][3]["role"] = None
        self.assertIsNone(apk_size.measure(1, document, LIMITS, "0.1.0", "d")["first_use_tafsir"])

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
                    apk_size.measure(1, broken, LIMITS, "0.1.0", "d")

    def test_each_limit_is_checked_on_its_own(self):
        document = self.catalogue()
        self.assertEqual(apk_size.exceeded(apk_size.measure(10000, document, LIMITS, "0.1.0", "d")), [])
        over_apk = apk_size.exceeded(apk_size.measure(10001, document, LIMITS, "0.1.0", "d"))
        self.assertEqual(len(over_apk), 1)
        self.assertIn("the APK is 10001 bytes, 1 over its limit of 10000", over_apk[0])
        tight = {"apk_bytes": 10000, "base_download_bytes": 8159}
        over_base = apk_size.exceeded(apk_size.measure(5000, document, tight, "0.1.0", "d"))
        self.assertEqual(len(over_base), 1)
        self.assertIn("the base download", over_base[0])
        exact = {"apk_bytes": 10000, "base_download_bytes": 8160}
        self.assertEqual(apk_size.exceeded(apk_size.measure(5000, document, exact, "0.1.0", "d")), [])

    def test_the_rendering_names_both_sizes_in_bytes_and_megabytes(self):
        text = apk_size.render(apk_size.measure(5000000, self.catalogue(), {"apk_bytes": 60000000, "base_download_bytes": 60000000}, "0.1.0", "d"))
        self.assertIn("the APK", text)
        self.assertIn("5000000 bytes (5.00 MB)", text)
        self.assertIn("the base download", text)
        self.assertIn("5003160 bytes (5.00 MB)", text)
        self.assertIn("the first-use tafsir book", text)


class LimitsTest(Base):
    def write(self, text):
        path = self.root / "limits.json"
        path.write_text(text)
        return str(path)

    def test_the_committed_limits_are_the_prds_60_mb(self):
        limits = apk_size.read_limits(str(HERE.parent / "size_limits.json"))
        self.assertEqual(limits, {"apk_bytes": 60000000, "base_download_bytes": 60000000})

    def test_a_malformed_limits_file_is_refused(self):
        for text in ("", "[]", "{}", '{"apk_bytes": 1}', '{"apk_bytes": 1, "base_download_bytes": 0}',
                     '{"apk_bytes": 1, "base_download_bytes": "9"}', '{"apk_bytes": 1.5, "base_download_bytes": 2}',
                     '{"apk_bytes": true, "base_download_bytes": 2}',
                     '{"apk_bytes": 1, "base_download_bytes": 2, "other": 3}'):
            with self.subTest(text=text), self.assertRaises(apk_size.SizeError):
                apk_size.read_limits(self.write(text))
        with self.assertRaises(apk_size.SizeError):
            apk_size.read_limits(str(self.root / "missing.json"))


class RunTest(Base):
    def setUp(self):
        super().setUp()
        self.catalogue()
        self.apk = self.root / "app.apk"
        self.apk.write_bytes(b"x" * 5000)
        self.limits = self.root / "limits.json"
        self.limits.write_text(json.dumps(LIMITS))
        self.out = self.root / "size.json"

    def run_measure(self):
        return apk_size.main(["measure", str(self.apk), str(self.root / "catalogue.json"), str(self.limits), "0.1.0", str(self.out)])

    def test_within_the_limits_the_size_file_is_written_deterministically(self):
        self.assertEqual(self.run_measure(), 0)
        report = json.loads(self.out.read_text())
        self.assertEqual((report["format"], report["format_version"]), ("holyquran-apk-size", 1))
        self.assertEqual((report["apk_bytes"], report["base_download_bytes"]), (5000, 8160))
        self.assertEqual(report["limits"], LIMITS)
        self.assertEqual(report["catalogue_date"], "2026-01-02")
        first = self.out.read_bytes()
        self.out.unlink()
        self.assertEqual(self.run_measure(), 0)
        self.assertEqual(self.out.read_bytes(), first)

    def test_over_a_limit_it_stops_and_writes_nothing(self):
        self.apk.write_bytes(b"x" * 10001)
        self.assertEqual(self.run_measure(), 1)
        self.assertFalse(self.out.exists())

    def test_the_real_size_of_the_file_is_what_counts(self):
        self.apk.write_bytes(b"x" * 20000)
        self.limits.write_text(json.dumps({"apk_bytes": 20000, "base_download_bytes": 23160}))
        self.assertEqual(self.run_measure(), 0)
        self.assertEqual(json.loads(self.out.read_text())["apk_bytes"], 20000)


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
