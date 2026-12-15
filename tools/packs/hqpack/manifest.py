"""`manifest.json` of format v1 (kind `text`), of format 3 (kind `text`,
stored with its presentation, D-198 Q4, D-206), of format v2 (kinds
`tafsir` and `recitation`), of format v4 (kind `timing`, D-221) and of format 5 (kind `pages`): its fields in the format's order, and its bytes.

docs/CONTENT_PACKS.md, "Manifest". Errors name field paths only, never a
value.
"""

from __future__ import annotations

import json

from .database import FORMAT_VERSION, PRESENTED_FORMAT_VERSION
from .errors import PackError

_SOURCE_KEYS = (
    "role",
    "registry_row",
    "name",
    "publisher",
    "url",
    "version",
    "fetched_on",
    "file_sha256",
    "trust_grade",
    "options",
    "licence",
)
_LICENCE_KEYS = ("text", "permission_ref", "notice", "allows_export")
# The font of a text pack by its format version; format 3 carries the font beside the manifest.
_FONT_KEYS = {
    FORMAT_VERSION: ("family", "version", "sha256"),
    PRESENTED_FORMAT_VERSION: ("family", "version", "sha256", "copyright"),
}
_CHANGE_KEYS = ("version", "date", "summary")
_REVIEW_KEYS = ("reviewer", "date", "scope")
_COUNT_KEYS = ("surahs", "ayat", "words", "marks", "divisions", "sajdas")
# The counts of a text pack by its format version.
_TEXT_COUNT_KEYS = {
    FORMAT_VERSION: _COUNT_KEYS,
    PRESENTED_FORMAT_VERSION: (
        "surahs", "ayat", "words", "marks", "presentations", "divisions", "sajdas", "search_forms",
    ),
}
_DIVISION_KEYS = ("juz", "hizb", "rub", "page")


def source_entry(
    *,
    role,
    registry_row,
    name,
    publisher,
    url,
    version,
    fetched_on,
    file_sha256,
    trust_grade,
    options,
    licence,
) -> dict:
    if options is not None:
        if not isinstance(options, dict) or not options:
            raise PackError("manifest: source options is empty or not an object; use null")
        if "" in options:
            raise PackError("manifest: source options has an empty option name")
        options = dict(options)
    licence = _ordered(licence, _LICENCE_KEYS, "source licence")
    if licence["text"] is None and licence["permission_ref"] is None:
        raise PackError("manifest: source licence has neither text nor permission_ref")
    return {
        "role": role,
        "registry_row": registry_row,
        "name": name,
        "publisher": publisher,
        "url": url,
        "version": version,
        "fetched_on": fetched_on,
        "file_sha256": file_sha256,
        "trust_grade": trust_grade,
        "options": options,
        "licence": licence,
    }


def build_manifest(
    *,
    pack_id,
    version,
    changelog,
    riwaya,
    edition,
    font,
    sources,
    text_sha256,
    text_bytes,
    surah_sha256,
    counts,
    reviews,
    format_version=FORMAT_VERSION,
) -> dict:
    if format_version not in _TEXT_COUNT_KEYS:
        raise PackError("manifest: a text pack is format 1 or 3, not %s" % format_version)
    counts = _ordered(counts, _TEXT_COUNT_KEYS[format_version], "counts")
    counts["divisions"] = _ordered(counts["divisions"], _DIVISION_KEYS, "counts.divisions")
    if "search_forms" in counts:
        _check_search_forms(counts, sources)
    return {
        "format": "holyquran-pack",
        "format_version": format_version,
        "id": pack_id,
        "kind": "text",
        "version": version,
        "changelog": _ordered_list(changelog, _CHANGE_KEYS, "changelog"),
        "riwaya": riwaya,
        "edition": edition,
        "font": _ordered(font, _FONT_KEYS[format_version], "font"),
        "sources": [_source(s, "sources[%d]" % i) for i, s in enumerate(sources)],
        "files": [{"name": "text.sqlite", "sha256": text_sha256, "bytes": text_bytes}],
        "surah_sha256": _surah_digests(surah_sha256, counts["surahs"]),
        "counts": counts,
        "reviews": _ordered_list(reviews, _REVIEW_KEYS, "reviews"),
    }


def _check_search_forms(counts, sources):
    """Format 2's rule: one form of each kind per word, and a search_forms source exactly when there are forms."""
    for n in counts["search_forms"].values():
        if n != counts["words"]:
            raise PackError("manifest: counts.search_forms gives a kind %d forms for %d words" % (n, counts["words"]))
    named = any(source["role"] == "search_forms" for source in sources)
    if named != bool(counts["search_forms"]):
        raise PackError(
            "manifest: a search_forms source is listed exactly when counts.search_forms is not empty"
        )


def build_tafsir_manifest(
    *,
    pack_id,
    version,
    changelog,
    riwaya,
    sources,
    tafsir_sha256,
    tafsir_bytes,
    passages,
    reviews,
) -> dict:
    """Format 2, kind `tafsir`: no edition, font or surah digests, and only
    `tafsir` sources (docs/CONTENT_PACKS.md, "Manifest by kind")."""
    if riwaya is None:
        raise PackError("manifest: riwaya of a tafsir pack is null")
    if riwaya != "hafs":
        raise PackError("manifest: riwaya of a tafsir pack is not hafs, the riwaya of the only ayah counts (P5)")
    if type(passages) is not int or passages < 1:
        raise PackError("manifest: counts.passages is not a positive integer")
    sources = [_source(s, "sources[%d]" % i) for i, s in enumerate(sources)]
    if not sources:
        raise PackError("manifest: a tafsir pack has no tafsir source")
    for index, source in enumerate(sources):
        if source["role"] != "tafsir":
            raise PackError("manifest: sources[%d].role of a tafsir pack is not tafsir" % index)
    return {
        "format": "holyquran-pack",
        "format_version": 2,
        "id": pack_id,
        "kind": "tafsir",
        "version": version,
        "changelog": _ordered_list(changelog, _CHANGE_KEYS, "changelog"),
        "riwaya": riwaya,
        "sources": sources,
        "files": [{"name": "tafsir.sqlite", "sha256": tafsir_sha256, "bytes": tafsir_bytes}],
        "counts": {"passages": passages},
        "reviews": _ordered_list(reviews, _REVIEW_KEYS, "reviews"),
    }


def build_recitation_manifest(
    *,
    pack_id,
    version,
    changelog,
    riwaya,
    sources,
    recitation_sha256,
    recitation_bytes,
    files,
    reviews,
) -> dict:
    """Format 2, kind `recitation`: no edition, font or surah digests, and only
    `recitation` sources (docs/CONTENT_PACKS.md, "Manifest by kind")."""
    if riwaya is None:
        raise PackError("manifest: riwaya of a recitation pack is null")
    if type(files) is not int or files < 1:
        raise PackError("manifest: counts.files is not a positive integer")
    sources = [_source(s, "sources[%d]" % i) for i, s in enumerate(sources)]
    if not sources:
        raise PackError("manifest: a recitation pack has no recitation source")
    for index, source in enumerate(sources):
        if source["role"] != "recitation":
            raise PackError("manifest: sources[%d].role of a recitation pack is not recitation" % index)
    return {
        "format": "holyquran-pack",
        "format_version": 2,
        "id": pack_id,
        "kind": "recitation",
        "version": version,
        "changelog": _ordered_list(changelog, _CHANGE_KEYS, "changelog"),
        "riwaya": riwaya,
        "sources": sources,
        "files": [{"name": "recitation.sqlite", "sha256": recitation_sha256, "bytes": recitation_bytes}],
        "counts": {"files": files},
        "reviews": _ordered_list(reviews, _REVIEW_KEYS, "reviews"),
    }


TIMING_FORMAT_VERSION = 4
_PACK_ID_KEYS = ("id", "version")


def build_timing_manifest(
    *,
    pack_id,
    version,
    changelog,
    riwaya,
    recitation_pack,
    text_pack,
    sources,
    timing_sha256,
    timing_bytes,
    ayat,
    segments,
    surahs,
    reviews,
) -> dict:
    """Format 4, kind `timing`, the only kind of its format (D-221 (3)): the common keys of format 2,
    the recitation pack and the text pack it is bound to, no edition, font or surah digests of its
    own, and only `timing` sources (docs/CONTENT_PACKS.md, "Format version 4")."""
    if riwaya != "hafs":
        raise PackError("manifest: riwaya of a timing pack is not hafs, the riwaya of the KFGQPC words")
    for name, value in (("counts.ayat", ayat), ("counts.segments", segments)):
        if type(value) is not int or value < 1:
            raise PackError("manifest: %s is not a positive integer" % name)
    sources = [_source(s, "sources[%d]" % i) for i, s in enumerate(sources)]
    if not sources:
        raise PackError("manifest: a timing pack has no timing source")
    for index, source in enumerate(sources):
        if source["role"] != "timing":
            raise PackError("manifest: sources[%d].role of a timing pack is not timing" % index)
    text_pack = _ordered(text_pack, ("id", "surah_sha256"), "text_pack")
    text_pack["surah_sha256"] = _surah_digests(text_pack["surah_sha256"], surahs)
    return {
        "format": "holyquran-pack",
        "format_version": TIMING_FORMAT_VERSION,
        "id": pack_id,
        "kind": "timing",
        "version": version,
        "changelog": _ordered_list(changelog, _CHANGE_KEYS, "changelog"),
        "riwaya": riwaya,
        "recitation_pack": _ordered(recitation_pack, _PACK_ID_KEYS, "recitation_pack"),
        "text_pack": text_pack,
        "sources": sources,
        "files": [{"name": "timing.sqlite", "sha256": timing_sha256, "bytes": timing_bytes}],
        "counts": {"ayat": ayat, "segments": segments},
        "reviews": _ordered_list(reviews, _REVIEW_KEYS, "reviews"),
    }


PAGES_FORMAT_VERSION = 5
_PART_KEYS = ("file", "first_page", "last_page", "bytes", "sha256")
_PAGES_COUNT_KEYS = ("pages", "ayat", "lines", "marks")


def build_pages_manifest(
    *, pack_id, version, changelog, text_pack, edition, page_size, drawing, sources, parts, counts, surahs, reviews
) -> dict:
    """Format 5, kind `pages`, the only kind of its format (docs/CONTENT_PACKS.md, "Format version 5"):
    the common keys of format 2, the base pack it is bound to, the drawing's edition, page size and
    encoding, and `parts` in place of `files`."""
    sources = [_source(s, "sources[%d]" % i) for i, s in enumerate(sources)]
    if [s["role"] for s in sources] != ["pages", "page_lines"]:
        raise PackError("manifest: the sources of a pages pack are not pages and page_lines, in that order")
    text_pack = _ordered(text_pack, ("id", "surah_sha256"), "text_pack")
    text_pack["surah_sha256"] = _surah_digests(text_pack["surah_sha256"], surahs)
    return {
        "format": "holyquran-pack",
        "format_version": PAGES_FORMAT_VERSION,
        "id": pack_id,
        "kind": "pages",
        "version": version,
        "changelog": _ordered_list(changelog, _CHANGE_KEYS, "changelog"),
        "riwaya": "hafs",
        "text_pack": text_pack,
        "edition": _ordered(edition, ("id", "pages", "lines"), "edition"),
        "page_size": _ordered(page_size, ("width", "height"), "page_size"),
        "drawing": _ordered(drawing, ("encoding", "version", "scale"), "drawing"),
        "sources": sources,
        "parts": _ordered_list(parts, _PART_KEYS, "parts"),
        "counts": _ordered(counts, _PAGES_COUNT_KEYS, "counts"),
        "reviews": _ordered_list(reviews, _REVIEW_KEYS, "reviews"),
    }


def encode_manifest(manifest: dict) -> bytes:
    """UTF-8 without BOM, two-space indent, non-ASCII unescaped, final line break."""
    _check_value(manifest, "manifest")
    try:
        text = json.dumps(manifest, ensure_ascii=False, indent=2, allow_nan=False)
        return (text + "\n").encode("utf-8", "strict")
    except (TypeError, ValueError) as e:
        raise PackError("manifest: encoding failed (%s)" % type(e).__name__) from None


def _source(source, where: str) -> dict:
    source = _ordered(source, _SOURCE_KEYS, where)
    source["licence"] = _ordered(source["licence"], _LICENCE_KEYS, where + ".licence")
    return source


def _ordered(obj, keys, where: str) -> dict:
    if not isinstance(obj, dict):
        raise PackError("manifest: %s is not an object" % where)
    for key in keys:
        if key not in obj:
            raise PackError("manifest: %s lacks field %s" % (where, key))
    if len(obj) != len(keys):
        raise PackError("manifest: %s has an unknown field" % where)
    return {key: obj[key] for key in keys}


def _ordered_list(items, keys, where: str) -> list:
    return [_ordered(item, keys, "%s[%d]" % (where, i)) for i, item in enumerate(items)]


def _surah_digests(digests, surahs) -> dict:
    by_number = {}
    for key, value in digests.items():
        number = _surah_number(key)
        if number is None or number in by_number:
            raise PackError("manifest: surah_sha256 has a key that is not a surah number")
        by_number[number] = value
    if sorted(by_number) != list(range(1, surahs + 1)):
        raise PackError("manifest: surah_sha256 does not hold exactly surahs 1 to %s" % surahs)
    return {str(n): by_number[n] for n in sorted(by_number)}


def _surah_number(key):
    """`key` as an int when it is one, or the decimal string of one."""
    if isinstance(key, bool):
        return None
    if isinstance(key, int):
        return key
    if isinstance(key, str) and key.isascii() and key.isdigit() and str(int(key)) == key:
        return int(key)
    return None


def _check_value(value, where: str) -> None:
    if isinstance(value, dict):
        for index, (key, item) in enumerate(value.items()):
            if not isinstance(key, str):
                raise PackError("manifest: %s has a key that is not a string" % where)
            name = key if key.isascii() and key.isprintable() else "<key %d>" % index
            _check_string(key, "a key of " + where)
            _check_value(item, "%s.%s" % (where, name))
    elif isinstance(value, list):
        for index, item in enumerate(value):
            _check_value(item, "%s[%d]" % (where, index))
    elif isinstance(value, str):
        _check_string(value, where)
    elif isinstance(value, float):
        raise PackError("manifest: %s is a float" % where)
    elif value is not None and not isinstance(value, int):
        raise PackError("manifest: %s is not a JSON value" % where)


def _check_string(value: str, where: str) -> None:
    if value.startswith("\ufeff"):
        raise PackError("manifest: %s begins with U+FEFF" % where)
    try:
        value.encode("utf-8", "strict")
    except UnicodeEncodeError as e:
        raise PackError(
            "manifest: %s holds a lone surrogate at index %d" % (where, e.start)
        ) from None
