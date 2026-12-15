"""The manifest of a pages pack, checked strictly (docs/CONTENT_PACKS.md, "Format version 5",
"Manifest"). Part of the independent verifier: it shares no code with the writer. Problems
name field paths only.
"""

from __future__ import annotations

import re

from . import pages_edition
from .profiles import PROFILES
from .verify_manifest import BAD, Fields, changelog_problems, review_problems, safe_name, sources_problems

FORMAT_VERSION = 5
_KEYS = (
    "format", "format_version", "id", "kind", "version", "changelog", "riwaya", "text_pack", "edition",
    "page_size", "drawing", "sources", "parts", "counts", "reviews",
)
_PACK_ID = re.compile(r"[a-z0-9]+(-[a-z0-9]+)*")
_SURAH_KEY = re.compile(r"[1-9][0-9]*")
DRAWING = {"encoding": "hqpath", "version": 1, "scale": 1000}


def part_file(number):
    return "pages-%02d.sqlite" % number


def manifest_problems(manifest, problems):
    if not isinstance(manifest, dict):
        problems.append("manifest.json is not a JSON object")
        return
    if manifest.get("format") != "holyquran-pack":
        problems.append("manifest.format is not holyquran-pack")
    if type(manifest.get("format_version")) is not int or manifest["format_version"] != FORMAT_VERSION:
        problems.append("manifest.format_version is not 5, the format of a pages pack")
        return
    root = Fields(manifest, "manifest", problems)
    root.expect_keys(_KEYS)
    if root.string("kind") not in (BAD, "pages"):
        root.field_problem("kind", "is not pages, the only kind of format 5")
    if root.string("id") not in (BAD, pages_edition.PACK_ID):
        root.field_problem("id", "is not %s" % pages_edition.PACK_ID)
    root.positive("version")
    changelog_problems(root)
    if root.string("riwaya") not in (BAD, "hafs"):
        root.field_problem("riwaya", "is not hafs")
    _text_pack_problems(root.object("text_pack"))
    edition = pages_edition.EDITION
    for key, expected in (
            ("edition", {"id": edition.id, "pages": edition.pages, "lines": edition.lines}),
            ("page_size", {"width": edition.width, "height": edition.height}),
            ("drawing", DRAWING)):
        value = manifest.get(key)
        if not isinstance(value, dict) or list(value.items()) != list(expected.items()):
            root.field_problem(key, "is not exactly the format's value")
    sources_problems(root, "pages", ("pages", "page_lines"))
    _pages_source_problems(root)
    _parts_problems(root)
    counts = root.object("counts")
    if counts is not None:
        counts.expect_keys(("pages", "ayat", "lines", "marks"))
        for key in ("ayat", "lines", "marks"):
            counts.positive(key)
        if counts.value.get("pages") != edition.pages:
            counts.field_problem("pages", "is not %d" % edition.pages)
    review_problems(root)


def _text_pack_problems(binding):
    if binding is None:
        return
    binding.expect_keys(("id", "surah_sha256"))
    name = binding.string("id")
    if isinstance(name, str) and not _PACK_ID.fullmatch(name):
        binding.field_problem("id", "is not a pack id")
    digests = binding.object("surah_sha256")
    if digests is None:
        return
    surahs = PROFILES["hafs"].surahs
    numbers = set()
    for key in digests.value:
        if not _SURAH_KEY.fullmatch(key) or int(key) > surahs:
            digests.problem("has unknown field %s" % safe_name(key))
            continue
        digests.hash(key)
        numbers.add(int(key))
    if len(numbers) != surahs:
        digests.problem("has %d of the keys 1 to %d" % (len(numbers), surahs))


def _pages_source_problems(root):
    sources = root.value.get("sources")
    if not isinstance(sources, list) or not all(isinstance(s, dict) for s in sources):
        return
    if [s.get("role") for s in sources] != ["pages", "page_lines"]:
        root.field_problem("sources", "is not the pages source, then the page_lines source")
        return
    pages, lines = (Fields(s, "manifest.sources[%d]" % i, root.problems) for i, s in enumerate(sources))
    zip_source = pages_edition.ZIP
    for key, expected in (("registry_row", 3), ("url", zip_source.url), ("file_sha256", zip_source.sha256),
                          ("trust_grade", "A"), ("options", None)):
        if pages.value.get(key) != expected:
            pages.field_problem(key, "is not the value of D-260 and the format")
    licence = pages.value.get("licence")
    if isinstance(licence, dict):
        for key in ("text", "permission_ref", "notice"):
            if not isinstance(licence.get(key), str) or not licence[key]:
                pages.field_problem("licence", "lacks the %s of the KFGQPC credit" % key)
        if licence.get("allows_export") is not False:
            pages.field_problem("licence", "allows export")
    if lines.value.get("registry_row") != 2:
        lines.field_problem("registry_row", "is not 2")


def _parts_problems(root):
    parts = root.objects("parts")
    if parts is None:
        return
    if len(parts) != pages_edition.EDITION.parts:
        root.field_problem("parts", "does not hold %d parts" % pages_edition.EDITION.parts)
    for number, part in enumerate(parts, 1):
        part.expect_keys(("file", "first_page", "last_page", "bytes", "sha256"))
        if part.value.get("file") != part_file(number):
            part.field_problem("file", "is not %s" % part_file(number))
        part.positive("first_page")
        part.positive("last_page")
        part.positive("bytes")
        part.hash("sha256")
