"""apk_pack.py on synthetic files: the pin, the downloaded Release, the pubspec line,
the APK and OUT. No network beyond a local HTTP server; no Quran text."""

import functools
import http.server
import json
import os
import sys
import tempfile
import threading
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent
RELEASE = HERE.parent
sys.path.insert(0, str(RELEASE))
sys.path.insert(0, str(HERE))

import apk_pack  # noqa: E402
import apk_support as support  # noqa: E402


class Base(unittest.TestCase):
    def setUp(self):
        self._tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self._tmp.cleanup)
        self.root = Path(self._tmp.name)


class PinTest(Base):
    def write(self, **changes):
        pin = {"tag": support.TAG, "id": support.PACK_ID, "version": 1, "manifest_sha256": "a" * 64,
               "apk_version": "0.1.0", "apk_build_number": 1}
        pin.update(changes)
        path = self.root / "pin.json"
        path.write_text(json.dumps(pin))
        return path

    def test_a_good_pin(self):
        self.assertEqual(apk_pack.read_pin(self.write())["manifest_sha256"], "a" * 64)

    def test_the_placeholder_says_k1_is_not_done(self):
        for value in ("<to be pinned by K1>", "", "A" * 64, "a" * 63, "g" * 64, None, 5):
            with self.subTest(value=value), self.assertRaisesRegex(apk_pack.ApkError, "K1 not done"):
                apk_pack.read_pin(self.write(manifest_sha256=value))

    def test_malformed_pins(self):
        for changes in (
            {"version": 0}, {"version": True}, {"version": "1"}, {"id": "Bad"}, {"id": "unapproved-x"},
            {"tag": "text-hafs-kfgqpc-2"}, {"tag": "bad tag"}, {"tag": 1},
            {"apk_version": "1.0"}, {"apk_version": "v1.0.0"}, {"apk_version": "01.0.0"}, {"apk_version": 1},
            {"apk_version": "1.0.0\n--x"}, {"apk_build_number": 0}, {"apk_build_number": True},
            {"apk_build_number": "1"}, {"apk_build_number": -3},
        ):
            with self.subTest(changes=changes), self.assertRaises(apk_pack.ApkError):
                apk_pack.read_pin(self.write(**changes))

    def test_the_apk_version_and_build_number_are_read(self):
        pin = apk_pack.read_pin(self.write(apk_version="1.2.3", apk_build_number=7))
        self.assertEqual((pin["apk_version"], pin["apk_build_number"]), ("1.2.3", 7))
        self.assertEqual(
            apk_pack.out_names("1.2.3"),
            (
                "holyquran-1.2.3.apk",
                "holyquran-1.2.3.apk.sha256",
                "holyquran-1.2.3.size.json",
            ),
        )

    def test_a_missing_apk_field_is_refused(self):
        path = self.write()
        document = json.loads(path.read_text())
        del document["apk_version"]
        path.write_text(json.dumps(document))
        with self.assertRaises(apk_pack.ApkError):
            apk_pack.read_pin(path)

    def test_missing_extra_and_unreadable(self):
        path = self.write()
        document = json.loads(path.read_text())
        for edit in (lambda d: d.pop("tag"), lambda d: d.update(extra=1)):
            edit(document)
            path.write_text(json.dumps(document))
            with self.assertRaises(apk_pack.ApkError):
                apk_pack.read_pin(path)
            document = json.loads(self.write().read_text())
        path.write_text("{not json")
        with self.assertRaises(apk_pack.ApkError):
            apk_pack.read_pin(path)
        with self.assertRaises(apk_pack.ApkError):
            apk_pack.read_pin(self.root / "missing.json")

    def test_the_committed_pin_names_the_text_pack_release(self):
        document = json.loads((RELEASE / "base_pack.json").read_text())
        self.assertEqual(
            {k: document[k] for k in ("tag", "id", "version")},
            {"tag": "text-hafs-kfgqpc-2", "id": "hafs-kfgqpc", "version": 2},
        )
        pin = apk_pack.read_pin(RELEASE / "base_pack.json")
        self.assertRegex(pin["manifest_sha256"], "^[0-9a-f]{64}$")
        manifest = RELEASE.parents[1] / "testing/packs/release_text_hafs_kfgqpc_2/hafs-kfgqpc-2-manifest.json"
        self.assertEqual(pin["manifest_sha256"], support.sha(manifest.read_bytes()))

    def test_a_placeholder_pin_is_refused_as_k1_not_done(self):
        document = json.loads((RELEASE / "base_pack.json").read_text())
        document["manifest_sha256"] = "pending-K1"
        path = self.root / "placeholder.json"
        path.write_text(json.dumps(document))
        with self.assertRaisesRegex(apk_pack.ApkError, "K1 not done"):
            apk_pack.read_pin(path)


class PubspecTest(Base):
    LINE = "assets/packs/hafs-kfgqpc/1/"

    def pubspec(self, text=support.PUBSPEC):
        path = self.root / "pubspec.yaml"
        path.write_bytes(text.encode("utf-8"))
        return path

    def test_one_insertion_after_the_last_entry(self):
        path = self.pubspec()
        apk_pack.add_asset(path, self.LINE)
        before = support.PUBSPEC.splitlines(keepends=True)
        after = path.read_text().splitlines(keepends=True)
        self.assertEqual(len(after), len(before) + 1)
        self.assertEqual(after[-1], "    - %s\n" % self.LINE)
        self.assertEqual(after[:-1], before)

    def test_it_goes_inside_the_list_not_after_the_next_key(self):
        text = support.PUBSPEC + "\nother:\n  - x\n"
        path = self.pubspec(text)
        apk_pack.add_asset(path, self.LINE)
        self.assertEqual(
            path.read_text(), text.replace("    - assets/licenses/\n", "    - assets/licenses/\n    - %s\n" % self.LINE)
        )

    def test_crlf_and_no_final_newline(self):
        crlf = support.PUBSPEC.replace("\n", "\r\n")
        path = self.pubspec(crlf)
        apk_pack.add_asset(path, self.LINE)
        self.assertEqual(path.read_bytes().decode(), crlf + "    - %s\r\n" % self.LINE)
        bare = support.PUBSPEC.rstrip("\n")
        path = self.pubspec(bare)
        apk_pack.add_asset(path, self.LINE)
        self.assertEqual(path.read_text(), bare + "\n    - %s\n" % self.LINE)

    def refuses(self, text, line=LINE, message=None):
        path = self.pubspec(text)
        with self.assertRaisesRegex(apk_pack.ApkError, message or ""):
            apk_pack.add_asset(path, line)
        self.assertEqual(path.read_bytes(), text.encode("utf-8"), "a refusal leaves the file as it was")

    def test_refusals(self):
        self.refuses(support.PUBSPEC + "    - assets/packs/hafs-kfgqpc/1/\n", message="already lists")
        self.refuses(support.PUBSPEC.replace("assets/licenses/", "assets/packs/hafs-kfgqpc/1"), message="already lists")
        self.refuses(support.PUBSPEC.replace("assets/licenses/", '"assets/packs/hafs-kfgqpc/1/"'), message="already lists")
        self.refuses("name: x\nflutter:\n  uses-material-design: true\n", message="`assets:`")
        self.refuses("name: x\ndependencies:\n  assets:\n    - a\n", message="`flutter:`")
        self.refuses(support.PUBSPEC + "  assets:\n    - b/\n", message="2 `assets:`")
        self.refuses(support.PUBSPEC + "flutter:\n  assets:\n    - b/\n", message="2 `flutter:`")
        self.refuses(support.PUBSPEC.replace("    - assets/licenses/\n", ""), message="no entries")
        self.refuses(support.PUBSPEC, line="assets/packs/x/", message="not an asset folder")
        self.refuses(support.PUBSPEC, line="../x/1/", message="not an asset folder")
        self.refuses(support.PUBSPEC, line="assets/packs/hafs-kfgqpc/0/", message="not an asset folder")

    def test_a_second_run_is_refused(self):
        path = self.pubspec()
        apk_pack.add_asset(path, self.LINE)
        once = path.read_bytes()
        with self.assertRaisesRegex(apk_pack.ApkError, "already lists"):
            apk_pack.add_asset(path, self.LINE)
        self.assertEqual(path.read_bytes(), once)

    def test_the_real_pubspec_takes_exactly_one_line(self):
        original = (RELEASE.parents[1] / "pubspec.yaml").read_bytes()
        path = self.root / "pubspec.yaml"
        path.write_bytes(original)
        apk_pack.add_asset(path, self.LINE)
        old, new = original.decode().splitlines(), path.read_text().splitlines()
        self.assertEqual([l for l in new if l not in old], ["    - " + self.LINE])
        self.assertEqual(len(new), len(old) + 1)


class QuietHandler(http.server.SimpleHTTPRequestHandler):
    def log_message(self, *args):
        pass


class ReleaseTest(Base):
    def setUp(self):
        super().setUp()
        self.release = self.root / "release"
        self.pin = support.make_release(self.release, self.root)

    def check(self, edit=None):
        if edit:
            edit()
        return apk_pack.verify_release(self.pin, str(self.release))

    def path(self, suffix):
        return self.release / (support.PREFIX + suffix)

    def test_a_good_release(self):
        self.assertEqual(self.check()["id"], support.PACK_ID)

    def test_the_manifest_must_be_the_pinned_one(self):
        self.pin["manifest_sha256"] = "0" * 64
        with self.assertRaisesRegex(apk_pack.ApkError, "not the pin's"):
            self.check()

    def test_the_database_must_be_the_one_the_manifest_records(self):
        with self.assertRaisesRegex(apk_pack.ApkError, "text database"):
            self.check(lambda: self.path("text.sqlite").write_bytes(support.DATABASE + b" "))

    def test_sha256sums_must_match(self):
        sums = self.release / "SHA256SUMS"
        sums.write_bytes(sums.read_bytes().replace(b"a", b"b", 1) if b"a" in sums.read_bytes() else b"x")
        with self.assertRaises(apk_pack.ApkError):
            self.check()

    def test_sha256sums_must_list_exactly_the_three(self):
        sums = self.release / "SHA256SUMS"
        sums.write_bytes(sums.read_bytes() + ("%s  extra.txt\n" % ("0" * 64)).encode())
        with self.assertRaisesRegex(apk_pack.ApkError, "does not list exactly"):
            self.check()

    def test_the_comparison_must_be_the_bound_one(self):
        def swap():
            self.path("comparison.json").write_bytes(b"another report\n")
            sums = self.release / "SHA256SUMS"
            lines = []
            for line in sums.read_text().splitlines():
                name = line.split("  ")[1]
                lines.append("%s  %s" % (support.sha((self.release / name).read_bytes()), name))
            sums.write_text("\n".join(lines) + "\n")

        with self.assertRaisesRegex(apk_pack.ApkError, "does not bind"):
            self.check(swap)

    def test_a_signature_of_another_key_is_refused(self):
        other = self.root / "other"
        other.mkdir()
        key, _ = support.make_key(other)
        support.sign(key, self.path("manifest.json"), self.path("manifest.json.sig"))
        with self.assertRaisesRegex(apk_pack.ApkError, "not signed by the key"):
            self.check()

    def test_a_signature_of_another_length_is_refused(self):
        self.path("manifest.json.sig").write_bytes(b"x" * 63)
        with self.assertRaisesRegex(apk_pack.ApkError, "64-byte"):
            self.check()

    def test_the_key_must_be_32_bytes_of_base64(self):
        (self.release / "pack-signing-public-key.b64").write_bytes(b"AAAA")
        with self.assertRaisesRegex(apk_pack.ApkError, "32-byte key"):
            self.check()

    def test_a_missing_file(self):
        self.path("comparison.json.sig").unlink()
        with self.assertRaisesRegex(apk_pack.ApkError, "comparison.json.sig"):
            self.check()

    def test_not_a_format_3_text_pack(self):
        manifest = json.loads(self.path("manifest.json").read_text())
        manifest["format_version"] = 2
        data = (json.dumps(manifest) + "\n").encode()
        self.path("manifest.json").write_bytes(data)
        self.pin["manifest_sha256"] = support.sha(data)
        with self.assertRaisesRegex(apk_pack.ApkError, "format 3"):
            self.check()

    def test_download_from_a_local_server(self):
        handler = functools.partial(QuietHandler, directory=str(self.root))
        server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), handler)
        self.addCleanup(server.server_close)
        threading.Thread(target=server.serve_forever, daemon=True).start()
        self.addCleanup(server.shutdown)
        (self.root / self.pin["tag"]).mkdir()
        for item in self.release.iterdir():
            (self.root / self.pin["tag"] / item.name).write_bytes(item.read_bytes())
        base = "http://127.0.0.1:%d" % server.server_port
        dest = self.root / "got"
        dest.mkdir()
        apk_pack.download_release(self.pin, str(dest), base=base)
        self.assertEqual(sorted(p.name for p in dest.iterdir()), sorted(p.name for p in self.release.iterdir()))
        apk_pack.verify_release(self.pin, str(dest))
        later = self.root / "later"
        later.mkdir()
        (self.root / self.pin["tag"] / "SHA256SUMS").unlink()
        with self.assertRaisesRegex(apk_pack.ApkError, "404"):
            apk_pack.download_release(self.pin, str(later), base=base)

    def test_the_comparison_report_has_its_own_larger_cap(self):
        limits = {}

        def fetch(url, path, limit):
            limits[url.rsplit("/", 1)[1]] = limit
            open(path, "wb").close()

        dest = self.root / "caps"
        dest.mkdir()
        apk_pack.download_release(self.pin, str(dest), base="http://x", fetch=fetch)
        names = apk_pack.asset_names(self.pin)
        self.assertGreater(limits[names["comparison"]], 15_556_377)
        self.assertGreater(limits[names["comparison"]], 8 * 1024 * 1024)
        self.assertEqual(limits[names["manifest"]], apk_pack.SMALL_LIMIT)

    def test_download_into_a_folder_that_is_not_empty(self):
        with self.assertRaisesRegex(apk_pack.ApkError, "not an empty folder"):
            apk_pack.download_release(self.pin, str(self.release), base="http://127.0.0.1:1")

    def test_the_download_address_is_the_public_one(self):
        self.assertEqual(
            apk_pack.DOWNLOAD_BASE, "https://github.com/mohiyaldeenCS/Holy-Quran/releases/download"
        )


class AssembleTest(Base):
    def setUp(self):
        super().setUp()
        self.release = self.root / "release"
        self.pin = support.make_release(self.release, self.root)
        self.src = self.root / "src"
        support.make_font_source(self.src)
        self.pack = self.root / "pack"

    def test_the_four_files_the_app_reads(self):
        apk_pack.assemble(self.pin, str(self.release), str(self.src), str(self.pack))
        self.assertEqual(sorted(p.name for p in self.pack.iterdir()), sorted(apk_pack.PACK_FILES))
        self.assertEqual((self.pack / "font.ttf").read_bytes(), support.FONT)
        self.assertEqual(
            (self.pack / "manifest.json").read_bytes(), (self.release / (support.PREFIX + "manifest.json")).read_bytes()
        )

    def test_a_font_that_is_not_the_manifests_is_refused(self):
        (self.src / "kfgqpc-hafs" / "font" / "uthmanic_hafs_v20.ttf").write_bytes(b"another font")
        with self.assertRaisesRegex(apk_pack.ApkError, "font in the KFGQPC zip"):
            apk_pack.assemble(self.pin, str(self.release), str(self.src), str(self.pack))
        self.assertFalse(self.pack.exists())

    def test_sources_that_were_not_verified_are_refused(self):
        (self.src / "SOURCES-VERIFIED.json").unlink()
        with self.assertRaisesRegex(apk_pack.ApkError, "fetch marker"):
            apk_pack.assemble(self.pin, str(self.release), str(self.src), str(self.pack))

    def test_an_existing_pack_folder_is_refused(self):
        self.pack.mkdir()
        with self.assertRaisesRegex(apk_pack.ApkError, "already exists"):
            apk_pack.assemble(self.pin, str(self.release), str(self.src), str(self.pack))


class ApkAndOutTest(Base):
    def setUp(self):
        super().setUp()
        self.release = self.root / "release"
        self.pin = support.make_release(self.release, self.root)
        self.src = self.root / "src"
        support.make_font_source(self.src)
        self.pack = self.root / "pack"
        apk_pack.assemble(self.pin, str(self.release), str(self.src), str(self.pack))
        self.apk = self.root / "app.apk"
        support.make_apk(self.apk, self.release)
        self.size = self.root / "size.json"
        self.size.write_text('{"synthetic": "size file"}\n')

    def collect(self, out, version):
        apk_pack.collect(str(self.apk), str(self.size), str(out), version)

    def test_the_apk_holds_the_pack(self):
        apk_pack.check_apk(self.pin, str(self.apk), str(self.pack))

    def test_a_changed_font_in_the_apk(self):
        support.make_apk(self.apk, self.release, font=b"another font")
        with self.assertRaisesRegex(apk_pack.ApkError, "font.ttf in the APK"):
            apk_pack.check_apk(self.pin, str(self.apk), str(self.pack))

    def test_a_pack_asset_that_should_not_be_there(self):
        support.make_apk(
            self.apk, self.release, extra={"assets/flutter_assets/assets/packs/other/1/text.sqlite": b"x"}
        )
        with self.assertRaisesRegex(apk_pack.ApkError, "not exactly"):
            apk_pack.check_apk(self.pin, str(self.apk), str(self.pack))

    def test_an_apk_without_the_pack_and_one_that_is_not_a_zip(self):
        self.apk.write_bytes(b"not a zip")
        with self.assertRaisesRegex(apk_pack.ApkError, "readable zip"):
            apk_pack.check_apk(self.pin, str(self.apk), str(self.pack))
        import zipfile

        with zipfile.ZipFile(self.apk, "w") as archive:
            archive.writestr("classes.dex", b"x")
        with self.assertRaisesRegex(apk_pack.ApkError, "not exactly"):
            apk_pack.check_apk(self.pin, str(self.apk), str(self.pack))

    def test_collect_writes_exactly_the_apk_its_checksum_and_its_size_file(self):
        out = self.root / "out"
        out.mkdir()
        self.collect(out, "0.1.0")
        self.assertEqual(
            sorted(p.name for p in out.iterdir()),
            ["holyquran-0.1.0.apk", "holyquran-0.1.0.apk.sha256", "holyquran-0.1.0.size.json"],
        )
        self.assertEqual((out / "holyquran-0.1.0.size.json").read_bytes(), self.size.read_bytes())
        self.assertEqual(
            (out / "holyquran-0.1.0.apk.sha256").read_text(),
            "%s  holyquran-0.1.0.apk\n" % support.sha(self.apk.read_bytes()),
        )

    def test_the_outputs_are_named_after_the_version(self):
        out = self.root / "out2"
        out.mkdir()
        self.collect(out, "2.0.1")
        self.assertEqual(
            sorted(p.name for p in out.iterdir()),
            ["holyquran-2.0.1.apk", "holyquran-2.0.1.apk.sha256", "holyquran-2.0.1.size.json"],
        )
        with self.assertRaises(apk_pack.ApkError):
            apk_pack.check_out(str(out), "0.1.0")

    def test_collect_refuses_a_folder_that_is_not_empty(self):
        out = self.root / "out"
        out.mkdir()
        (out / "x").write_bytes(b"")
        with self.assertRaisesRegex(apk_pack.ApkError, "not an empty folder"):
            self.collect(out, "0.1.0")

    def test_check_out_allow_list(self):
        out = self.root / "out"
        out.mkdir()
        self.collect(out, "0.1.0")
        apk_pack.check_out(str(out), "0.1.0")
        for name, message in (
            ("font.ttf", "never published"),
            ("uthmanic.ttf", "never published"),
            ("UthmanicHafs.ZIP", "never published"),
            ("text.sqlite", "never published"),
            ("manifest.json", "never published"),
            ("notes.txt", "not one of the three"),
            ("to-sign.txt", "not one of the three"),
        ):
            with self.subTest(name=name):
                (out / name).write_bytes(b"x")
                with self.assertRaisesRegex(apk_pack.ApkError, message):
                    apk_pack.check_out(str(out), "0.1.0")
                (out / name).unlink()

    def test_check_out_refuses_a_missing_file_a_link_and_a_changed_apk(self):
        out = self.root / "out"
        out.mkdir()
        self.collect(out, "0.1.0")
        (out / "holyquran-0.1.0.apk").write_bytes(b"changed")
        with self.assertRaisesRegex(apk_pack.ApkError, "does not match"):
            apk_pack.check_out(str(out), "0.1.0")
        (out / "holyquran-0.1.0.apk").unlink()
        with self.assertRaisesRegex(apk_pack.ApkError, "lacks"):
            apk_pack.check_out(str(out), "0.1.0")
        os.symlink(str(self.apk), str(out / "holyquran-0.1.0.apk"))
        with self.assertRaisesRegex(apk_pack.ApkError, "not a plain file"):
            apk_pack.check_out(str(out), "0.1.0")


if __name__ == "__main__":
    unittest.main()
