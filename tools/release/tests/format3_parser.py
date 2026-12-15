"""A Python reading of lib/data/models/catalogue_json.dart and the domain constructors behind it
(lib/domain/models/catalogue.dart, catalogue_entry.dart), for the tests of catalogue-3.sh: the same keys, types,
URL, date, hash, kind-by-format and cross-reference rules, so that a catalogue the script writes can be shown to
parse under format 3. The Dart code decides; this is a mirror that raises on the first thing it refuses."""

import datetime
import json
import re

KINDS = {"text", "tafsir", "recitation", "timing", "pages"}
PACK_KEYS = {"id", "kind", "version", "title", "manifest", "signature", "files", "source", "changes", "role"}
RECITATION_KEYS = {"id", "reciter", "riwaya", "style", "unit", "qualities", "pack", "rights_complete", "word_timing",
                   "timing_pack"}
ID = re.compile(r"^[a-z0-9][a-z0-9-]*$")
HASH = re.compile(r"^[0-9a-f]{64}$")


class Refused(Exception):
    pass


def _expect(condition, message):
    if not condition:
        raise Refused(message)


def _keys(obj, keys, path):
    _expect(isinstance(obj, dict), "%s is not an object" % path)
    _expect(set(obj) == keys, "%s has not exactly its fields" % path)


def _url(value, path):
    _expect(isinstance(value, str), "%s is not a string" % path)
    match = re.match(r"^([a-z][a-z0-9+.-]*)://([^/?#@]+)(/[^?#]*)?(\?[^#]*)?$", value)
    _expect(match is not None, "%s is not an absolute URL with a host and no user or fragment" % path)


def _file(obj, path):
    _expect(isinstance(obj.get("bytes"), int) and not isinstance(obj["bytes"], bool) and obj["bytes"] >= 1,
            "%s.bytes is not positive" % path)
    _expect(isinstance(obj.get("sha256"), str) and HASH.match(obj["sha256"]), "%s.sha256 is not hex" % path)
    _url(obj.get("url"), path + ".url")


def parse(data):
    """Raises Refused where the app's parser or the Catalogue constructor would refuse `data`."""
    _expect(not data.startswith(b"\xef\xbb\xbf"), "begins with a byte order mark")
    document = json.loads(data.decode("utf-8"))
    _expect(isinstance(document, dict) and document.get("format") == "holyquran-catalogue", "not a catalogue")
    version = document.get("format_version")
    _expect(version in (1, 2, 3), "unsupported format")
    _keys(document, {"format", "format_version", "date", "packs", "recitations"}, "catalogue")
    datetime.date.fromisoformat(document["date"])
    _expect(re.match(r"^\d{4}-\d{2}-\d{2}$", document["date"]), "date is not YYYY-MM-DD")
    timed = {}
    recitations = {}
    for item in document["recitations"]:
        _keys(item, RECITATION_KEYS - ({"timing_pack"} if version < 2 else set()), "recitation")
        _expect(item["unit"] in ("ayah", "surah") and isinstance(item["word_timing"], bool), "recitation fields")
        _expect(ID.match(item["id"]) and item["id"] not in recitations, "recitation id")
        timing = item.get("timing_pack")
        _expect(item["word_timing"] == (timing is not None) or version < 2, "word_timing")
        _expect(item["qualities"] and all(isinstance(q, int) for q in item["qualities"]), "qualities")
        recitations[item["id"]] = item
        if timing is not None:
            _expect(timing not in timed, "a timing pack is shared")
            timed[timing] = item["pack"]
    packs = {}
    roles = 0
    for pack in document["packs"]:
        _keys(pack, PACK_KEYS, "pack")
        _expect(ID.match(pack["id"]) and pack["id"] not in packs, "pack id")
        _expect(pack["kind"] in KINDS, "pack kind")
        _expect(pack["kind"] != "timing" or version >= 2, "timing is not a kind of format %d" % version)
        _expect(pack["kind"] != "pages" or version >= 3, "pages is not a kind of format %d" % version)
        _expect((pack["kind"] == "timing") == (pack["id"] in timed), "timing pack and timing_pack disagree")
        _expect(isinstance(pack["version"], int) and pack["version"] >= 1, "version")
        for field in ("title", "source", "changes"):
            _expect(isinstance(pack[field], str) and pack[field], "%s is empty" % field)
        _keys(pack["manifest"], {"url", "bytes", "sha256"}, "manifest")
        _file(pack["manifest"], "manifest")
        _expect(pack["signature"] is None or _url(pack["signature"], "signature") is None, "signature")
        _expect(pack["role"] in (None, "first-use-tafsir"), "role")
        if pack["role"] is not None:
            roles += 1
            _expect(pack["kind"] == "tafsir", "a role on a pack that is not a tafsir")
        _expect(isinstance(pack["files"], list) and pack["files"], "files")
        names = set()
        for file in pack["files"]:
            _keys(file, {"name", "url", "bytes", "sha256"}, "file")
            _file(file, "file")
            name = file["name"]
            _expect(name and not ({"/", "\\"} & set(name)) and ".." not in name and name not in names, "file name")
            names.add(name)
        packs[pack["id"]] = pack
    _expect(roles <= 1, "a role twice")
    used = set()
    for item in recitations.values():
        _expect(item["pack"] in packs and packs[item["pack"]]["kind"] == "recitation", "recitation pack")
        _expect(item["pack"] not in used, "a recitation pack is shared")
        used.add(item["pack"])
        timing = item.get("timing_pack")
        if timing is not None:
            _expect(timing in packs and packs[timing]["kind"] == "timing" and timed[timing] == item["pack"],
                    "timing_pack is not a timing pack of the catalogue for the recitation")
    for pack_id, pack in packs.items():
        _expect(pack["kind"] != "timing" or pack_id in timed, "a timing pack no recitation names")
    return document
