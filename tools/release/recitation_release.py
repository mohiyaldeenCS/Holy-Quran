"""The parts of recitation.sh that are not shell: the committed description of the four
recitations, the download of one everyayah.com folder, and the files a release may hold.

Standard library only. Nothing downloaded is executed or interpreted: the files are audio
bytes that are checked for size and shape here and indexed by `pack.py recitation`, which
reads every frame. Nothing here reads, edits or prints Quran text.

    recitation_release.py lookup FOLDER QUALITY             prints: id version
    recitation_release.py describe FOLDER QUALITY WORK DATE writes WORK/recitation.json
    recitation_release.py download BASE COUNTS DEST [--full-edition] [--need-bytes N]
                                                            fetches every SSSAAA.mp3 of COUNTS
    recitation_release.py check-irregular FOLDER BUILD [--list FILE]
                                                            the pack build's irregular files against the list
    recitation_release.py collect PACKS OUT ID VERSION      the four release files
    recitation_release.py check-out OUT ID VERSION
"""

import hashlib
import http.client
import json
import os
import re
import shutil
import stat
import sys
import threading
import time
import urllib.error
import urllib.parse
import urllib.request
from concurrent.futures import ThreadPoolExecutor

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import fetch_sources  # noqa: E402  (this folder's own tool; python3 -I does not put it on the path)

HERE = os.path.dirname(os.path.abspath(__file__))
CATALOGUE = os.path.join(HERE, "recitations.json")
EVERYAYAH = "https://everyayah.com/data/"
SOURCE_URL = "https://everyayah.com/"
EXPECTED_FILES = 6236  # the P5 count of the KFGQPC Hafs edition; the only place it is written

# A named reciter's own recording, published with his heirs' permission: a primary work of
# known authorship (D-215); B (reviewed scholarly work) and C (machine-derived) do not fit.
TRUST_GRADE = "A"
# From the register's own words: "paper of 2026-10-30" (docs/content/RIGHTS_REGISTER.md).
PERMISSION_REF = "Permission paper dated 2026-10-30, held by the owner (docs/content/RIGHTS_REGISTER.md)"

ENTRY_KEYS = frozenset(
    ("id", "pack", "version", "folder", "quality_kbps", "riwaya", "reciter", "style", "credit",
     "rights_complete", "word_timing", "irregular_files")
)
# The three shapes the MP3 reader accepts (D-217, D-218) and what its byte count means (D-220).
SHAPES = ("lead_in", "inner_tag", "truncated_tail")
IRREGULAR_KEYS = frozenset(("file", "shape", "bytes"))
AUDIO_NAME = re.compile(r"^\d{6}\.mp3$")
# The lines `pack.py recitation` prints (hqpack/cli.py): "irregular file NAME: A, B".
LISTING_LINE = re.compile(r"^irregular file (\S+): (.+)$")
LISTING_PARTS = (
    (re.compile(r"^(\d+) leading bytes skipped$"), "lead_in"),
    (re.compile(r"^TAG block at byte (\d+) skipped$"), "inner_tag"),
    (re.compile(r"^truncated last frame of (\d+) bytes skipped$"), "truncated_tail"),
)
ID = re.compile(r"^[a-z0-9]+(-[a-z0-9]+)*$")
FOLDER = re.compile(r"^[A-Za-z0-9_]+$")
DATE = re.compile(r"^\d{4}-\d{2}-\d{2}$")
RESERVE_BYTES = 256 * 1024 * 1024
ATTEMPTS = 6
PAUSES = (5, 15, 45, 90)  # seconds before a retry after 429 or 503; the last is repeated
MAX_RETRY_AFTER = 120
WORKERS = 6
TIMEOUT_SECONDS = 60
CHUNK = 256 * 1024
LOOPBACK = ("127.0.0.1", "localhost", "::1")


class ReleaseError(Exception):
    """A description, a download or an output that is not what a release needs."""


def fail(message):
    raise ReleaseError(message)


# The committed description ----------------------------------------------------


def read_catalogue(path=CATALOGUE):
    try:
        with open(path, "rb") as handle:
            document = json.loads(handle.read().decode("utf-8"))
    except (OSError, ValueError) as error:
        fail("recitations.json cannot be read: %s" % type(error).__name__)
    if not isinstance(document, dict) or set(document) != {"format", "recitations"} or document["format"] != 1:
        fail("recitations.json is not the description of format 1")
    entries = document["recitations"]
    if not isinstance(entries, list) or not entries:
        fail("recitations.json lists no recitation")
    seen = {key: set() for key in ("id", "pack", "folder")}
    for entry in entries:
        _check_entry(entry)
        for key, values in seen.items():
            if entry[key] in values:
                fail("recitations.json repeats %s %s" % (key, entry[key]))
            values.add(entry[key])
    return entries


def _check_entry(entry):
    if not isinstance(entry, dict) or set(entry) != ENTRY_KEYS:
        fail("a recitation of recitations.json does not have exactly its keys")
    name = entry.get("id")
    for key in ("id", "pack"):
        if not isinstance(entry[key], str) or not ID.match(entry[key]):
            fail("%s: %s is not a pack id" % (name, key))
    if not isinstance(entry["folder"], str) or not FOLDER.match(entry["folder"]):
        fail("%s: folder is not an everyayah.com folder name" % name)
    for key in ("version", "quality_kbps"):
        if type(entry[key]) is not int or entry[key] < 1:
            fail("%s: %s must be a positive integer" % (name, key))
    for key in ("riwaya", "reciter", "style", "credit"):
        if not isinstance(entry[key], str) or not entry[key] or entry[key] != entry[key].strip():
            fail("%s: %s must be a non-empty string without outer spaces" % (name, key))
    if entry["rights_complete"] is not True:
        fail("%s: rights_complete is not true; a pack is built only for a complete rights record" % name)
    if type(entry["word_timing"]) is not bool:
        fail("%s: word_timing must be true or false" % name)
    _check_irregular_list(name, entry["irregular_files"])


def _check_irregular_list(name, listed):
    if not isinstance(listed, list):
        fail("%s: irregular_files must be a list (empty for none)" % name)
    for item in listed:
        if not isinstance(item, dict) or set(item) != IRREGULAR_KEYS:
            fail("%s: an irregular file does not have exactly file, shape and bytes" % name)
        if not isinstance(item["file"], str) or not AUDIO_NAME.match(item["file"]):
            fail("%s: an irregular file is not named SSSAAA.mp3" % name)
        if item["shape"] not in SHAPES:
            fail("%s: %s has a shape that is none of %s" % (name, item["file"], ", ".join(SHAPES)))
        if type(item["bytes"]) is not int or item["bytes"] < 1:
            fail("%s: %s must have a positive byte count" % (name, item["file"]))
    files = [item["file"] for item in listed]
    if files != sorted(set(files)):
        fail("%s: irregular_files must name each file once, in file-name order" % name)


def entry_of_folder(folder, path=CATALOGUE):
    for entry in read_catalogue(path):
        if entry["folder"] == folder:
            return entry
    fail("%s is not a recitation of recitations.json" % folder)


def tag_of(entry):
    return "recitation-%s-%d" % (entry["pack"], entry["version"])


def base_url_of(entry):
    return EVERYAYAH + entry["folder"] + "/"


def lookup(folder, quality, path=CATALOGUE):
    for entry in read_catalogue(path):
        if entry["folder"] == folder:
            if entry["quality_kbps"] != quality:
                fail(
                    "%s: the script declares %s kbps, recitations.json %d; the quality is the lowest file rate "
                    "of the folder and is never adjusted" % (folder, quality, entry["quality_kbps"])
                )
            return entry
    fail("%s is not a recitation of recitations.json" % folder)


def description(entry, date):
    """The input of `pack.py recitation`. Only the date and the folder (kept in base_url, never shown) are not the register's."""
    if not DATE.match(date):
        fail("the date is not YYYY-MM-DD")
    base = base_url_of(entry)
    return {
        "id": entry["pack"],
        "version": entry["version"],
        "changelog": [{
            "version": entry["version"],
            "date": date,
            "summary": "First version: the index of the recitation files",
        }],
        "riwaya": entry["riwaya"],
        "reciter": entry["reciter"],
        "style": entry["style"],
        "quality_kbps": entry["quality_kbps"],
        "base_url": base,
        "audio": "audio",
        "source": {
            "name": "everyayah.com",
            "publisher": "everyayah.com",
            "url": SOURCE_URL,
            "version": "fetched %s" % date,
            "fetched_on": date,
            "trust_grade": TRUST_GRADE,
            "licence": {"text": entry["credit"], "permission_ref": PERMISSION_REF, "allows_export": False},
        },
        "rights_complete": entry["rights_complete"],
        "reviews": [],
    }


def write_description(entry, work, date):
    path = os.path.join(work, "recitation.json")
    with open(path, "x", encoding="utf-8") as handle:
        json.dump(description(entry, date), handle, ensure_ascii=False, indent=2)
        handle.write("\n")


# The download -----------------------------------------------------------------


def audio_names(counts_path, expect_files=None):
    try:
        with open(counts_path, "rb") as handle:
            surahs = json.loads(handle.read().decode("utf-8"))["surahs"]
        names = ["%03d%03d.mp3" % (int(surah), ayah) for surah, count in surahs.items() for ayah in range(1, count + 1)]
    except (OSError, ValueError, KeyError, TypeError, AttributeError) as error:
        fail("the ayah counts cannot be read: %s" % type(error).__name__)
    if not names or len(set(names)) != len(names):
        fail("the ayah counts give no file names, or a name twice")
    if expect_files is not None and len(names) != expect_files:
        fail("the ayah counts give %d files, not %d" % (len(names), expect_files))
    return names


def _check_base(base):
    parts = urllib.parse.urlsplit(base)
    secure = parts.scheme == "https" or (parts.scheme == "http" and parts.hostname in LOOPBACK)
    if not secure or not parts.hostname or not base.endswith("/") or parts.query or parts.fragment:
        fail("the audio address must be https (or http on this machine), with a host, ending with /")


class Throttled(str):
    """A retryable reason from a server that asks for patience; `pause` is its Retry-After or None."""

    def __new__(cls, text, pause):
        self = super().__new__(cls, text)
        self.pause = pause
        return self


def _retry_after(headers):
    value = (headers.get("Retry-After") or "").strip() if headers else ""
    return min(int(value), MAX_RETRY_AFTER) if value.isdigit() else None


def _pause(last, attempt, backoff):
    if isinstance(last, Throttled):
        if last.pause is not None:
            return last.pause
        return PAUSES[min(attempt - 1, len(PAUSES) - 1)]
    return backoff * attempt


def _looks_like_mp3(head):
    return head[:3] == b"ID3" or (len(head) >= 2 and head[0] == 0xFF and head[1] & 0xE0 == 0xE0)


def _fetch(url, destination, opener):
    """One attempt. Returns a retryable reason, or None when the file is whole and shaped like MP3.
    Raises ReleaseError for what no retry will change."""
    request = urllib.request.Request(url, headers={"User-Agent": fetch_sources.USER_AGENT})
    total = 0
    head = b""
    try:
        with opener.open(request, timeout=TIMEOUT_SECONDS) as response, open(destination, "wb") as out:
            kind = (response.headers.get("Content-Type") or "").lower()
            if "html" in kind or "json" in kind or kind.startswith("text/"):
                fail("%s: the server sent %r instead of audio" % (url, kind))
            declared = response.headers.get("Content-Length")
            while chunk := response.read(CHUNK):
                if not head:
                    head = chunk[:4]
                total += len(chunk)
                out.write(chunk)
    except urllib.error.HTTPError as error:
        if error.code == 404:
            fail("%s: not found (HTTP 404); the folder does not hold this file" % url)
        if error.code in (429, 503):
            return Throttled("HTTP %d" % error.code, _retry_after(error.headers))
        return "HTTP %d" % error.code
    except (urllib.error.URLError, http.client.HTTPException, OSError) as error:
        return type(error).__name__
    if declared is not None and declared.isdigit() and int(declared) != total:
        return "%d bytes read, %s declared" % (total, declared)
    if total == 0:
        fail("%s: an empty file" % url)
    if not _looks_like_mp3(head):
        fail("%s: the body is not an MP3 (it begins %r): an error page or another file" % (url, head))
    return None


def _download_one(base, name, dest, opener, attempts, backoff, stop, sleep):
    if stop.is_set():
        return
    free = shutil.disk_usage(dest).free
    if free < RESERVE_BYTES:
        fail("the disk has %d bytes free, under the %d reserved: the folder does not fit" % (free, RESERVE_BYTES))
    part = os.path.join(dest, name + ".part")
    last = None
    for attempt in range(attempts):
        if stop.is_set():
            return
        if attempt:
            sleep(_pause(last, attempt, backoff))
        last = _fetch(base + name, part, opener)
        if last is None:
            os.replace(part, os.path.join(dest, name))
            return
    fail("%s: failed after %d attempts (%s)" % (base + name, attempts, last))


def download(base, counts_path, dest, expect_files=None, need_bytes=0, workers=WORKERS, attempts=ATTEMPTS, backoff=1.0,
             sleep=time.sleep):
    """Fetches every SSSAAA.mp3 of the counts into the new, empty folder DEST. All or nothing:
    on the first failure DEST is emptied again."""
    _check_base(base)
    names = audio_names(counts_path, expect_files)
    if os.path.islink(dest) or not os.path.isdir(dest) or os.listdir(dest):
        fail("%s is not an empty folder" % dest)
    free = shutil.disk_usage(dest).free
    if free < need_bytes:
        fail("the disk has %d bytes free and the folder needs up to %d" % (free, need_bytes))
    opener = urllib.request.build_opener(fetch_sources._HttpsOnly)
    stop = threading.Event()
    done = 0
    try:
        with ThreadPoolExecutor(max_workers=workers) as pool:
            futures = [pool.submit(_download_one, base, name, dest, opener, attempts, backoff, stop, sleep) for name in names]
            for future in futures:
                try:
                    future.result()
                except BaseException:
                    stop.set()
                    raise
                done += 1
                if done % 500 == 0:
                    print("recitation: %d of %d files" % (done, len(names)), flush=True)
        found = sorted(os.listdir(dest))
        if found != sorted(names):
            fail("the folder does not hold exactly the %d files of the counts" % len(names))
        for name in names:
            if not os.path.getsize(os.path.join(dest, name)):
                fail("%s is empty" % name)
    except BaseException:
        for entry in os.listdir(dest):
            os.remove(os.path.join(dest, entry))
        raise
    return len(names)


# The irregular files of a folder (D-220) --------------------------------------


def parse_listing(text):
    """The irregular files the pack build printed, as {file: (shape, bytes)}. A line that does not
    parse, a file named twice, or a file with two shapes stops the release: the reader accepts at
    most one irregularity in a file."""
    found = {}
    for line in text.splitlines():
        if not line.startswith("irregular file"):
            continue
        match = LISTING_LINE.match(line)
        if not match:
            fail("the pack build printed an irregular-file line this tool does not know: %r" % line)
        name, parts = match.groups()
        shapes = []
        for part in parts.split(", "):
            for pattern, shape in LISTING_PARTS:
                hit = pattern.match(part)
                if hit:
                    shapes.append((shape, int(hit.group(1))))
                    break
            else:
                fail("the pack build printed an irregularity this tool does not know: %r" % line)
        if len(shapes) != 1 or name in found:
            fail("the pack build lists %s with %d irregularities, or lists it twice" % (name, len(shapes)))
        found[name] = shapes[0]
    return found


def compare_irregular(entry_id, listed, built):
    """Stops on any difference between the committed list and the pack build's, missing or extra."""
    expected = {item["file"]: (item["shape"], item["bytes"]) for item in listed}
    problems = []
    for name in sorted(set(built) - set(expected)):
        problems.append("%s is irregular (%s, %d) and is not in the list" % ((name,) + built[name]))
    for name in sorted(set(expected) - set(built)):
        problems.append("%s is in the list (%s, %d) and the folder's file is regular" % ((name,) + expected[name]))
    for name in sorted(set(built) & set(expected)):
        if built[name] != expected[name]:
            problems.append(
                "%s is %s, %d in the folder and %s, %d in the list" % ((name,) + built[name] + expected[name])
            )
    if problems:
        fail(
            "%s: the folder's irregular MP3 files are not the committed list (tools/release/recitations.json): %s"
            % (entry_id, "; ".join(problems))
        )
    return len(expected)


def read_list_file(path):
    try:
        with open(path, "rb") as handle:
            listed = json.loads(handle.read().decode("utf-8"))
    except (OSError, ValueError) as error:
        fail("the irregular-file list cannot be read: %s" % type(error).__name__)
    _check_irregular_list(path, listed)
    return listed


def check_irregular(entry, build_output, listed=None):
    try:
        with open(build_output, "rb") as handle:
            text = handle.read().decode("utf-8")
    except (OSError, ValueError) as error:
        fail("the pack build's output cannot be read: %s" % type(error).__name__)
    return compare_irregular(
        entry["id"], entry["irregular_files"] if listed is None else listed, parse_listing(text)
    )


# The files a release may hold --------------------------------------------------


def _plain(path, what):
    try:
        mode = os.lstat(path).st_mode
    except OSError:
        fail("%s is missing" % what)
    if not stat.S_ISREG(mode):
        fail("%s is not a plain file" % what)


def _sha256(path):
    digest = hashlib.sha256()
    with open(path, "rb") as handle:
        while chunk := handle.read(1024 * 1024):
            digest.update(chunk)
    return digest.hexdigest()


def release_names(pack_id, version):
    prefix = "%s-%d-" % (pack_id, version)
    return prefix + "manifest.json", prefix + "recitation.sqlite"


def collect(packs, out, pack_id, version):
    """Copies the pack's manifest and index into OUT under their release names, with SHA256SUMS
    and to-sign.txt. The audio is not in the pack folder and never reaches OUT."""
    folder = os.path.join(packs, pack_id, str(version))
    if sorted(os.listdir(folder)) != ["manifest.json", "recitation.sqlite"]:
        fail("the built pack holds %s, not exactly manifest.json and recitation.sqlite" % sorted(os.listdir(folder)))
    manifest, database = release_names(pack_id, version)
    for source, name in (("manifest.json", manifest), ("recitation.sqlite", database)):
        _plain(os.path.join(folder, source), source)
        shutil.copyfile(os.path.join(folder, source), os.path.join(out, name))
    with open(os.path.join(out, "SHA256SUMS"), "x", encoding="ascii", newline="\n") as handle:
        for name in sorted((manifest, database)):
            handle.write("%s  %s\n" % (_sha256(os.path.join(out, name)), name))
    with open(os.path.join(out, "to-sign.txt"), "x", encoding="ascii", newline="\n") as handle:
        handle.write(manifest + "\n")


def check_out(out, pack_id, version):
    manifest, database = release_names(pack_id, version)
    expected = sorted((manifest, database, "SHA256SUMS", "to-sign.txt"))
    found = sorted(os.listdir(out))
    if found != expected:
        fail("OUT holds %s, not exactly %s" % (found, expected))
    for name in found:
        _plain(os.path.join(out, name), name)
    with open(os.path.join(out, "to-sign.txt"), "rb") as handle:
        if handle.read() != (manifest + "\n").encode("ascii"):
            fail("to-sign.txt does not name exactly the manifest")
    with open(os.path.join(out, "SHA256SUMS"), "rb") as handle:
        sums = handle.read().decode("ascii", errors="replace")
    for name in (manifest, database):
        if "%s  %s\n" % (_sha256(os.path.join(out, name)), name) not in sums:
            fail("SHA256SUMS does not match %s" % name)


def main(argv):
    command = argv[1] if len(argv) > 1 else ""
    args = argv[2:]
    try:
        if command == "lookup" and len(args) == 2:
            entry = lookup(args[0], int(args[1]))
            print(entry["pack"], entry["version"])
        elif command == "describe" and len(args) == 4:
            write_description(lookup(args[0], int(args[1])), args[2], args[3])
        elif command == "download" and len(args) >= 3:
            full = "--full-edition" in args
            rest = [a for a in args[3:] if a != "--full-edition"]
            options = dict(zip(rest[0::2], rest[1::2]))
            if len(rest) % 2 or not set(options) <= {"--need-bytes"}:
                sys.exit(__doc__)
            count = download(
                args[0], args[1], args[2],
                expect_files=EXPECTED_FILES if full else None,
                need_bytes=int(options.get("--need-bytes", 0)),
                backoff=float(os.environ.get("RECITATION_BACKOFF", "1")),
            )
            print("recitation: %d files downloaded" % count)
        elif command == "check-irregular" and len(args) in (2, 4) and args[2:3] in ([], ["--list"]):
            listed = read_list_file(args[3]) if len(args) == 4 else None
            count = check_irregular(entry_of_folder(args[0]), args[1], listed)
            print("recitation: the %d irregular files are the committed list" % count)
        elif command == "collect" and len(args) == 4:
            collect(args[0], args[1], args[2], int(args[3]))
        elif command == "check-out" and len(args) == 3:
            check_out(args[0], args[1], int(args[2]))
        else:
            sys.exit(__doc__)
    except (ReleaseError, fetch_sources.SourceError, OSError, ValueError) as error:
        print("recitation_release: %s" % error, file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
