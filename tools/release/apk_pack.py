"""The parts of apk.sh that are not shell: the pin file, the downloaded Release
checked, the pack assembled, the pubspec line, the APK and OUT checked.

Standard library, plus `openssl` to check Ed25519 signatures. Reads and writes
files and checks their bytes; nothing here reads, edits or prints Quran text, and
nothing downloaded is executed.

    apk_pack.py pin PINFILE                       prints tag, id, version, hash,
                                                  APK version name, build number
    apk_pack.py download PINFILE DEST             fetches the Release's files
    apk_pack.py verify PINFILE RELEASE            checks them
    apk_pack.py assemble PINFILE RELEASE SRC PACK builds PACK: four files
    apk_pack.py pubspec-add PINFILE PUBSPEC       one line in the assets list
    apk_pack.py check-bundled PINFILE PUBSPEC PACK
    apk_pack.py check-apk PINFILE APK PACK
    apk_pack.py collect PINFILE APK SIZE OUT
    apk_pack.py check-out PINFILE OUT
"""

import base64
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import zipfile

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import fetch_sources  # noqa: E402  (this folder's own tool; python3 -I does not put it on the path)

REPOSITORY = "mohiyaldeenCS/Holy-Quran"
DOWNLOAD_BASE = "https://github.com/%s/releases/download" % REPOSITORY

PIN_KEYS = frozenset(("tag", "id", "version", "manifest_sha256", "apk_version", "apk_build_number"))
APK_VERSION = re.compile(r"^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$")
KEY_FILE = "pack-signing-public-key.b64"
SUMS_FILE = "SHA256SUMS"
FONT_SOURCE = "kfgqpc-hafs/font/uthmanic_hafs_v20.ttf"
SOURCES_MARKER = fetch_sources.MARKER

# What the app reads inside assets/packs/<id>/<version>/ (docs/CONTENT_PACKS.md,
# "The bundled base pack"; lib/data/services/base_pack_service.dart).
PACK_FILES = ("manifest.json", "manifest.json.sig", "text.sqlite", "font.ttf")
APK_ASSET_ROOT = "assets/flutter_assets/assets/packs"

TAG = re.compile(r"^[A-Za-z0-9._-]+$")
PACK_ID = re.compile(r"^[a-z0-9][a-z0-9-]*$")
HEX64 = re.compile(r"^[0-9a-f]{64}$")
SMALL_LIMIT = 8 * 1024 * 1024
COMPARISON_LIMIT = 64 * 1024 * 1024
DATABASE_LIMIT = 1024 * 1024 * 1024
ED25519_SPKI_PREFIX = bytes.fromhex("302a300506032b6570032100")


class ApkError(Exception):
    """A reason the APK build stops. Its message names files and hashes, never text."""


def fail(message):
    raise ApkError(message)


def sha256_file(path):
    digest = hashlib.sha256()
    with open(path, "rb") as handle:
        while chunk := handle.read(1024 * 1024):
            digest.update(chunk)
    return digest.hexdigest()


def plain_file(path, what):
    if os.path.islink(path) or not os.path.isfile(path):
        fail("%s is missing or not a plain file: %s" % (what, path))


# The pin file ---------------------------------------------------------------


def out_names(version):
    """The APK's file name, its checksum file's and its size file's (NF-06), for the pin's APK version name."""
    apk = "holyquran-%s.apk" % version
    return apk, apk + ".sha256", "holyquran-%s.size.json" % version


def read_pin(path):
    """The pin of base_pack.json: the pack's tag, id, version, manifest_sha256 and the
    APK's version name and build number, all checked.

    A hash that is not 64 lowercase hex digits is the placeholder K1 replaces."""
    try:
        with open(path, "rb") as handle:
            pin = json.loads(handle.read().decode("utf-8"))
    except (OSError, ValueError) as error:
        fail("the pin file %s cannot be read: %s" % (path, type(error).__name__))
    if not isinstance(pin, dict) or set(pin) != PIN_KEYS:
        fail("the pin file must hold exactly the keys %s" % ", ".join(sorted(PIN_KEYS)))
    tag, pack_id, version, digest = (pin[k] for k in ("tag", "id", "version", "manifest_sha256"))
    if not isinstance(tag, str) or not TAG.match(tag):
        fail("the pin's tag is not a release tag")
    if not isinstance(pack_id, str) or not PACK_ID.match(pack_id) or pack_id.startswith("unapproved-"):
        fail("the pin's id is not a pack id")
    if type(version) is not int or version < 1:
        fail("the pin's version is not an integer of 1 or more")
    if tag != "text-%s-%d" % (pack_id, version):
        fail("the pin's tag %s is not text-%s-%d" % (tag, pack_id, version))
    if not isinstance(digest, str) or not HEX64.match(digest):
        fail(
            "K1 not done: manifest_sha256 in the pin file is not a SHA-256 yet. "
            "K1 pins the signed pack's manifest hash after the text-pack release is published"
        )
    apk_version, build = pin["apk_version"], pin["apk_build_number"]
    if not isinstance(apk_version, str) or not APK_VERSION.match(apk_version):
        fail("the pin's apk_version is not a version name such as 0.1.0")
    if type(build) is not int or build < 1:
        fail("the pin's apk_build_number is not an integer of 1 or more")
    return {
        "tag": tag, "id": pack_id, "version": version, "manifest_sha256": digest,
        "apk_version": apk_version, "apk_build_number": build,
    }


def asset_names(pin):
    """Release asset names of the pack, as text-pack.sh publishes them."""
    prefix = "%s-%d-" % (pin["id"], pin["version"])
    return {
        "manifest": prefix + "manifest.json",
        "manifest_sig": prefix + "manifest.json.sig",
        "database": prefix + "text.sqlite",
        "comparison": prefix + "comparison.json",
        "comparison_sig": prefix + "comparison.json.sig",
        "sums": SUMS_FILE,
        "key": KEY_FILE,
    }


def asset_line(pin):
    return "assets/packs/%s/%d/" % (pin["id"], pin["version"])


# The downloaded Release -----------------------------------------------------


def download_release(pin, dest, base=DOWNLOAD_BASE, fetch=fetch_sources.download):
    """Fetches the Release's assets into the new, empty folder DEST. Public
    download addresses only: no token. Raises ApkError (a failed fetch included)."""
    if os.path.islink(dest) or not os.path.isdir(dest) or os.listdir(dest):
        fail("%s is not an empty folder" % dest)
    for key, name in asset_names(pin).items():
        limit = {"database": DATABASE_LIMIT, "comparison": COMPARISON_LIMIT}.get(key, SMALL_LIMIT)
        try:
            fetch("%s/%s/%s" % (base, pin["tag"], name), os.path.join(dest, name), limit)
        except fetch_sources.SourceError as error:
            fail(str(error))
        except OSError as error:
            fail("%s: %s" % (name, error))


def _json(path, what):
    try:
        with open(path, "rb") as handle:
            data = json.loads(handle.read().decode("utf-8"))
    except (OSError, ValueError) as error:
        fail("%s cannot be read as JSON: %s" % (what, type(error).__name__))
    if not isinstance(data, dict):
        fail("%s is not a JSON object" % what)
    return data


def _sums(path):
    with open(path, "rb") as handle:
        text = handle.read().decode("ascii", errors="replace")
    sums = {}
    for line in text.splitlines():
        match = re.match(r"^([0-9a-f]{64})  ([A-Za-z0-9._-]+)$", line)
        if not match or match.group(2) in sums:
            fail("SHA256SUMS has a line that is not `<sha256>  <name>`, or a name twice")
        sums[match.group(2)] = match.group(1)
    return sums


def verify_signature(public_key, message, signature):
    """Checks a raw Ed25519 signature with openssl. A consistency check against
    the Release's own key; the trust anchor is the app's manifestPublicKeys, checked
    by the integrity suite."""
    with tempfile.TemporaryDirectory() as folder:
        key_path = os.path.join(folder, "key.der")
        with open(key_path, "wb") as handle:
            handle.write(ED25519_SPKI_PREFIX + public_key)
        try:
            done = subprocess.run(
                ["openssl", "pkeyutl", "-verify", "-pubin", "-keyform", "DER", "-inkey", key_path,
                 "-rawin", "-in", message, "-sigfile", signature],
                capture_output=True, timeout=60,
            )
        except (OSError, subprocess.SubprocessError) as error:
            fail("openssl cannot be run: %s" % type(error).__name__)
    return done.returncode == 0


def verify_release(pin, folder):
    """Checks the downloaded files and returns the manifest. Stops on the first
    difference: nothing is repaired or recomputed."""
    names = asset_names(pin)
    for name in names.values():
        plain_file(os.path.join(folder, name), name)
    path = {key: os.path.join(folder, name) for key, name in names.items()}

    if sha256_file(path["manifest"]) != pin["manifest_sha256"]:
        fail("the manifest's SHA-256 is not the pin's; the Release is not the pinned one")
    manifest = _json(path["manifest"], "the manifest")
    if (manifest.get("id"), manifest.get("version")) != (pin["id"], pin["version"]):
        fail("the manifest is not for %s %d" % (pin["id"], pin["version"]))
    if manifest.get("format_version") != 3 or manifest.get("kind") != "text":
        fail("the manifest is not a format 3 text pack")

    files = manifest.get("files")
    if not isinstance(files, list) or len(files) != 1 or not isinstance(files[0], dict) \
            or files[0].get("name") != "text.sqlite":
        fail("the manifest's files are not exactly text.sqlite")
    recorded, size = files[0].get("sha256"), files[0].get("bytes")
    if not isinstance(recorded, str) or not HEX64.match(recorded):
        fail("the manifest records no SHA-256 for text.sqlite")
    if os.path.getsize(path["database"]) != size or sha256_file(path["database"]) != recorded:
        fail("the text database is not what the manifest records")

    sums = _sums(path["sums"])
    listed = {names["manifest"], names["database"], names["comparison"]}
    if set(sums) != listed:
        fail("SHA256SUMS does not list exactly the manifest, the database and the comparison")
    for name, digest in sums.items():
        if sha256_file(os.path.join(folder, name)) != digest:
            fail("SHA256SUMS does not match %s" % name)

    witness = [s for s in manifest.get("sources") or [] if isinstance(s, dict) and s.get("role") == "witness"]
    bound = (witness[0].get("options") or {}).get("comparison_sha256") if len(witness) == 1 else None
    if bound != sums[names["comparison"]]:
        fail("the manifest does not bind the comparison report that was published")

    font = manifest.get("font")
    if not isinstance(font, dict) or not isinstance(font.get("sha256"), str) or not HEX64.match(font["sha256"]):
        fail("the manifest records no font SHA-256")

    for sig in ("manifest_sig", "comparison_sig"):
        if os.path.getsize(path[sig]) != 64:
            fail("%s is not a raw 64-byte Ed25519 signature" % names[sig])
    try:
        with open(path["key"], "rb") as handle:
            public_key = base64.b64decode(handle.read().strip(), validate=True)
    except ValueError:
        public_key = b""
    if len(public_key) != 32:
        fail("%s is not the base64 of a 32-byte key" % KEY_FILE)
    for message, signature in (("manifest", "manifest_sig"), ("comparison", "comparison_sig")):
        if not verify_signature(public_key, path[message], path[signature]):
            fail("%s is not signed by the key the Release publishes" % names[message])
    return manifest


def verify_font(manifest, src):
    """The KFGQPC font of the re-fetched source, checked against font.sha256 (D-206 (2))."""
    plain_file(os.path.join(src, SOURCES_MARKER), "the fetch marker " + SOURCES_MARKER)
    font = os.path.join(src, *FONT_SOURCE.split("/"))
    plain_file(font, "the font member")
    if sha256_file(font) != manifest["font"]["sha256"]:
        fail("the font in the KFGQPC zip is not the font the manifest names")
    return font


def assemble(pin, release, src, pack):
    """Makes PACK (a new folder) with the four files the app reads."""
    manifest = verify_release(pin, release)
    font = verify_font(manifest, src)
    names = asset_names(pin)
    if os.path.lexists(pack):
        fail("%s already exists" % pack)
    os.makedirs(pack)
    for source, name in (
        (os.path.join(release, names["manifest"]), "manifest.json"),
        (os.path.join(release, names["manifest_sig"]), "manifest.json.sig"),
        (os.path.join(release, names["database"]), "text.sqlite"),
        (font, "font.ttf"),
    ):
        shutil.copyfile(source, os.path.join(pack, name))
    check_pack(pin, pack)


def check_pack(pin, pack):
    """The folder holds exactly the four files, and the manifest is the pin's."""
    if sorted(os.listdir(pack)) != sorted(PACK_FILES):
        fail("%s does not hold exactly %s" % (pack, ", ".join(PACK_FILES)))
    for name in PACK_FILES:
        plain_file(os.path.join(pack, name), name)
    if sha256_file(os.path.join(pack, "manifest.json")) != pin["manifest_sha256"]:
        fail("the bundled manifest is not the pinned one")


# The pubspec ----------------------------------------------------------------


def add_asset(path, line):
    """Adds `    - <line>` after the last entry of `flutter: assets:` in the pubspec.

    Refuses unless that is exactly one insertion: the line already present
    anywhere, no `flutter:` or `assets:` (or more than one), or an assets list
    without entries. The file is left as it was on every refusal."""
    if not re.match(r"^assets/packs/[a-z0-9][a-z0-9-]*/[1-9][0-9]*/$", line):
        fail("%r is not an asset folder of a pack" % line)
    with open(path, "rb") as handle:
        original = handle.read().decode("utf-8")
    lines = original.splitlines(keepends=True)
    bare = [l.rstrip("\r\n") for l in lines]
    stripped = line.rstrip("/")
    for text in bare:
        item = re.match(r"^\s*-\s*['\"]?([^'\"#\s]+)['\"]?\s*(#.*)?$", text)
        if item and item.group(1).rstrip("/") == stripped:
            fail("pubspec.yaml already lists %s" % line)
    tops = [i for i, text in enumerate(bare) if text.rstrip() == "flutter:"]
    if len(tops) != 1:
        fail("pubspec.yaml has %d `flutter:` keys at the top, not one" % len(tops))
    start = tops[0] + 1
    end = len(bare)
    for i in range(start, len(bare)):
        if bare[i].strip() and not bare[i].startswith((" ", "\t", "#")):
            end = i
            break
    assets = [i for i in range(start, end) if re.match(r"^  assets:\s*(#.*)?$", bare[i])]
    if len(assets) != 1:
        fail("pubspec.yaml has %d `assets:` lists under `flutter:`, not one" % len(assets))
    last = assets[0]
    indent = None
    for i in range(assets[0] + 1, end):
        text = bare[i]
        if not text.strip() or text.lstrip().startswith("#"):
            continue
        item = re.match(r"^(\s+)- ", text)
        if not item or len(item.group(1)) <= 2:
            break
        indent = indent or item.group(1)
        last = i
    if indent is None:
        fail("the `assets:` list of pubspec.yaml has no entries to follow")
    newline = lines[last][len(bare[last]):] or ("\r\n" if lines[last - 1].endswith("\r\n") else "\n")
    inserted = "%s- %s%s" % (indent, line, newline)
    before = lines[: last + 1]
    if not lines[last].endswith(("\n", "\r")):
        before[-1] = lines[last] + newline
    updated = "".join(before) + inserted + "".join(lines[last + 1:])
    if len(updated.splitlines(keepends=True)) != len(lines) + 1:
        fail("the pubspec edit is not exactly one inserted line")
    folder = os.path.dirname(os.path.abspath(path))
    handle, temp = tempfile.mkstemp(dir=folder, prefix=".pubspec-")
    try:
        with os.fdopen(handle, "wb") as out:
            out.write(updated.encode("utf-8"))
        shutil.copymode(path, temp)
        os.replace(temp, path)
    except BaseException:
        if os.path.exists(temp):
            os.unlink(temp)
        raise


def check_bundled(pin, pubspec, pack):
    """The bundle is in place: the pack folder is complete and the pubspec lists it once."""
    check_pack(pin, pack)
    with open(pubspec, "rb") as handle:
        listed = [l for l in handle.read().decode("utf-8").splitlines() if asset_line(pin) in l]
    if len(listed) != 1 or listed[0].strip() != "- " + asset_line(pin):
        fail("pubspec.yaml does not list %s exactly once" % asset_line(pin))


# The APK and OUT ------------------------------------------------------------


def check_apk(pin, apk, pack):
    """The APK is a zip that holds the pack's four files, byte for byte, and
    nothing else under assets/packs."""
    plain_file(apk, "the APK")
    prefix = "%s/%s/%d/" % (APK_ASSET_ROOT, pin["id"], pin["version"])
    try:
        with zipfile.ZipFile(apk) as archive:
            names = [i.filename for i in archive.infolist()]
            found = sorted(n for n in names if n.startswith(APK_ASSET_ROOT + "/"))
            if found != sorted(prefix + n for n in PACK_FILES):
                fail("the APK's pack assets are not exactly %s" % ", ".join(PACK_FILES))
            for name in PACK_FILES:
                with archive.open(prefix + name) as member:
                    digest = hashlib.sha256()
                    while chunk := member.read(1024 * 1024):
                        digest.update(chunk)
                if digest.hexdigest() != sha256_file(os.path.join(pack, name)):
                    fail("%s in the APK is not the verified file" % name)
    except zipfile.BadZipFile:
        fail("the APK is not a readable zip")


def check_out(out, version):
    """OUT holds exactly the APK, its checksum and its size file, as plain files."""
    apk_name, sum_name, size_name = out_names(version)
    out_set = frozenset((apk_name, sum_name, size_name))
    if os.path.islink(out) or not os.path.isdir(out):
        fail("OUT %s is not a folder" % out)
    names = set(os.listdir(out))
    for name in sorted(names):
        if name.lower().endswith((".ttf", ".zip", ".sqlite")) or name == "manifest.json":
            fail("OUT holds %s: the font, the zip and the pack are never published (D-206 (2))" % name)
    for name in sorted(names - out_set):
        fail("OUT holds %s, which is not one of the three files" % name)
    for name in sorted(out_set - names):
        fail("OUT lacks %s" % name)
    for name in sorted(names):
        plain_file(os.path.join(out, name), name)
    apk = os.path.join(out, apk_name)
    if os.path.getsize(apk) == 0:
        fail("the APK is empty")
    with open(os.path.join(out, sum_name), "rb") as handle:
        if handle.read() != ("%s  %s\n" % (sha256_file(apk), apk_name)).encode("ascii"):
            fail("%s does not match the APK" % sum_name)


def collect(apk, size, out, version):
    apk_name, sum_name, size_name = out_names(version)
    plain_file(apk, "the built APK")
    plain_file(size, "the size file")
    if os.path.islink(out) or not os.path.isdir(out) or os.listdir(out):
        fail("OUT %s is not an empty folder" % out)
    shutil.copyfile(apk, os.path.join(out, apk_name))
    shutil.copyfile(size, os.path.join(out, size_name))
    with open(os.path.join(out, sum_name), "xb") as handle:
        handle.write(("%s  %s\n" % (sha256_file(apk), apk_name)).encode("ascii"))
    check_out(out, version)


def main(argv):
    try:
        command, args = (argv[0], argv[1:]) if argv else ("", [])
        if command == "pin" and len(args) == 1:
            pin = read_pin(args[0])
            print("\n".join(str(pin[k]) for k in ("tag", "id", "version", "manifest_sha256", "apk_version", "apk_build_number")))
        elif command == "download" and len(args) == 2:
            download_release(read_pin(args[0]), args[1])
        elif command == "verify" and len(args) == 2:
            verify_release(read_pin(args[0]), args[1])
        elif command == "assemble" and len(args) == 4:
            assemble(read_pin(args[0]), *args[1:])
        elif command == "pubspec-add" and len(args) == 2:
            add_asset(args[1], asset_line(read_pin(args[0])))
        elif command == "check-bundled" and len(args) == 3:
            check_bundled(read_pin(args[0]), args[1], args[2])
        elif command == "check-apk" and len(args) == 3:
            check_apk(read_pin(args[0]), args[1], args[2])
        elif command == "collect" and len(args) == 4:
            collect(args[1], args[2], args[3], read_pin(args[0])["apk_version"])
        elif command == "check-out" and len(args) == 2:
            check_out(args[1], read_pin(args[0])["apk_version"])
        else:
            fail("usage: pin | download | verify | assemble | pubspec-add | check-bundled | check-apk | collect | check-out; see the module's docstring")
    except ApkError as error:
        print("apk: %s" % error, file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
