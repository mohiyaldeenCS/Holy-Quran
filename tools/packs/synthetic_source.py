"""Writes a synthetic source for the pipeline's tests: a text file in Tanzil's
text XML form, a metadata file in the form of Tanzil's quran-data.xml, a mark
table and a build description. With --kfgqpc the text source is a file in the
form of KFGQPC's hafsData (D-198), its pause marks joined to their words as
KFGQPC writes them, with a read.me of KFGQPC's header form beside it, and the
Tanzil text is written beside it as its witness.

Nothing here is Quran text. The words are Latin, and the one Arabic-script
phrase is plainly synthetic; every non-ASCII character is a \\u escape so that
no editor can recompose it.

    python3 synthetic_source.py [--kfgqpc] <directory>
"""

from __future__ import annotations

import hashlib
import json
import sys
import unicodedata
from pathlib import Path

TEXT_FILE = "text.xml"
METADATA_FILE = "metadata.xml"
MARK_TABLE_FILE = "marks.json"
BUILD_FILE = "build.json"

TEXT_NOTICE = "\nSynthetic text source for tests. Not Quran text.\nVersion 1\n"
METADATA_VERSION = "1.0"

_OPENING = "Synthetic opening line"

# (name, basmala or None, ayat). Surah 1 ayah 4 is the synthetic phrase with a
# fatha, inside a leading space and two trailing spaces.
SYNTHETIC_SURAHS = (
    (
        "Synthetic surah one",
        _OPENING,
        (
            "Synthetic ayah one",
            "Synthetic \u06d6 two \u06e9",
            "\u06da Synthetic three",
            " \u0646\u064e\u0635 \u062a\u062c\u0631\u064a\u0628\u064a  ",
        ),
    ),
    (
        "Synthetic surah two",
        None,
        (
            "Synthetic  double  spaces",
            "Synthetic \u0640 \u06e5 tatweel-and-small-waw \u06d7",
            "Synthetic-pair joined \u06e9",
        ),
    ),
    (
        "Synthetic surah three",
        _OPENING,
        ("Synthetic last ayah",),
    ),
)

# (ayas, start, name, tname, ename, type, order, rukus), surah numbers by position.
SYNTHETIC_SURAS = (
    (4, 0, "Synthetic surah one", "Synthetic-One", "Synthetic One", "Meccan", 2, 1),
    (3, 4, "Synthetic surah two", "Synthetic-Two", "Synthetic Two", "Medinan", 1, 1),
    (1, 7, "Synthetic surah three", "Synthetic-Three", "Synthetic Three", "Meccan", 3, 1),
)
SYNTHETIC_JUZS = ((1, 1), (2, 1))
SYNTHETIC_QUARTERS = ((1, 1), (1, 2), (1, 3), (1, 4), (2, 1), (2, 2), (2, 3), (3, 1))
SYNTHETIC_MANZILS = ((1, 1),)
SYNTHETIC_RUKUS = ((1, 1), (2, 1), (3, 1))
SYNTHETIC_PAGES = ((1, 1), (1, 4), (2, 2), (3, 1))
SYNTHETIC_SAJDAS = ((1, 2, "recommended"), (2, 3, "obligatory"))

SYNTHETIC_MARK_CODE_POINTS = ("U+06D6", "U+06D7", "U+06DA", "U+06E9")

KFGQPC_FILE = "hafsData_v2-0.json"
KFGQPC_README_FILE = "read.me"
# The four header lines of KFGQPC's read.me in their form (kfgqpc_release.py), then a line of the rest.
KFGQPC_README = (
    b"-- Synthetic KFGQPC-shaped data, not Quran text\r\n-- Version: 2.0\r\n"
    b"-- Date: 2000-01-01 \r\n-- Update: 13.0\r\n-- Synthetic change list\r\n"
)
# The version kfgqpc.py reads, which a KFGQPC text source's description names.
KFGQPC_VERSION = "2.0 (update 13.0)"
KFGQPC_NO_BREAK_SPACE = "\u00a0"
KFGQPC_QUARTER_SIGN = "\u06de"
KFGQPC_FIRST_NUMBER_GLYPH = 0xFC00

# SYNTHETIC_SURAHS as KFGQPC writes an ayah: a pause mark or the sajda sign
# that follows a word is joined to it, with no U+0020 between them.
SYNTHETIC_KFGQPC_SURAHS = (
    (
        "Synthetic surah one",
        None,
        (
            "Synthetic ayah one",
            "Synthetic\u06d6 two\u06e9",
            "\u06da Synthetic three",
            SYNTHETIC_SURAHS[0][2][3],
        ),
    ),
    (
        "Synthetic surah two",
        None,
        (
            "Synthetic  double  spaces",
            "Synthetic \u0640 \u06e5 tatweel-and-small-waw\u06d7",
            "Synthetic-pair joined\u06e9",
        ),
    ),
    (
        "Synthetic surah three",
        None,
        ("Synthetic last ayah",),
    ),
)

# The emlaey value of synthetic 2:3, whose first word is two tokens there
# (search_forms.py); every other synthetic emlaey value is `synthetic_emlaey`'s.
SYNTHETIC_KFGQPC_EMLAEY = {(2, 3): "Synthetic pair joined"}

_DECLARATION = '<?xml version="1.0" encoding="utf-8" ?>'
_FORBIDDEN_IN_VALUES = ("&", "<", '"', "\t", "\n", "\r")


def synthetic_text_xml(surahs=SYNTHETIC_SURAHS, notice=TEXT_NOTICE) -> bytes:
    lines = [_DECLARATION, "<quran>"]
    for number, (name, basmala, ayat) in enumerate(surahs, 1):
        lines.append("  " + _start_tag("sura", (("index", number), ("name", name))))
        for aya, text in enumerate(ayat, 1):
            attributes = [("index", aya), ("text", text)]
            if aya == 1 and basmala is not None:
                attributes.append(("bismillah", basmala))
            lines.append("    " + _empty_tag("aya", attributes))
        lines.append("  </sura>")
    lines.append("</quran>")
    lines.extend(["", _comment(notice)])
    return _encode(lines)


def synthetic_metadata_xml(
    suras=SYNTHETIC_SURAS,
    juzs=SYNTHETIC_JUZS,
    quarters=SYNTHETIC_QUARTERS,
    manzils=SYNTHETIC_MANZILS,
    rukus=SYNTHETIC_RUKUS,
    pages=SYNTHETIC_PAGES,
    sajdas=SYNTHETIC_SAJDAS,
    version=METADATA_VERSION,
    notice=None,
) -> bytes:
    """Tanzil's quran-data.xml has no comment; [notice] adds one before the root to test that form."""
    lines = [_DECLARATION]
    if notice is not None:
        lines.append(_comment(notice))
    lines.append(
        _start_tag(
            "quran",
            (("type", "metadata"), ("version", version), ("copyright", "Synthetic"),
             ("license", "synthetic")),
        )
    )
    sura_fields = ("ayas", "start", "name", "tname", "ename", "type", "order", "rukus")
    lines.extend(
        _group(
            "suras", "chapters", "sura",
            [tuple(zip(sura_fields, sura)) for sura in suras],
        )
    )
    for group, alias, element, points in (
        ("juzs", "juz", "juz", juzs),
        ("hizbs", "quarters", "quarter", quarters),
        ("manzils", "stations", "manzil", manzils),
        ("rukus", "sections", "ruku", rukus),
        ("pages", None, "page", pages),
    ):
        lines.extend(
            _group(group, alias, element, [(("sura", s), ("aya", a)) for s, a in points])
        )
    lines.extend(
        _group(
            "sajdas", None, "sajda",
            [(("sura", s), ("aya", a), ("type", t)) for s, a, t in sajdas],
        )
    )
    lines.append("</quran>")
    return _encode(lines)


def synthetic_mark_table() -> bytes:
    document = {"code_points": list(SYNTHETIC_MARK_CODE_POINTS)}
    return _json_bytes(document)


def synthetic_emlaey(text) -> str:
    """A synthetic emlaey value for the synthetic `text`: one token per token
    of `text` that holds a letter, made of its letters. For synthetic test
    data only; the pipeline never derives a form (D-037)."""
    tokens = ("".join(c for c in token if unicodedata.category(c).startswith("L")) for token in text.split(" "))
    return " ".join(token for token in tokens if token)


def synthetic_kfgqpc_entries(
    surahs=SYNTHETIC_SURAHS,
    juzs=SYNTHETIC_JUZS,
    quarters=SYNTHETIC_QUARTERS,
    pages=SYNTHETIC_PAGES,
    emlaey=None,
) -> list:
    """The objects of a KFGQPC-shaped hafsData file for [surahs], in the
    published presentation: a quarter sign and a no-break space open each
    quarter except where a quarter opens a surah, and every ayah ends with a
    no-break space and the glyph of its number. The emlaey value of an
    address in `emlaey` is given there, any other is `synthetic_emlaey`'s."""
    emlaey = emlaey or {}
    entries = []
    for surah, (name, _, ayat) in enumerate(surahs, 1):
        for number, text in enumerate(ayat, 1):
            opening = ""
            if (surah, number) in quarters and number > 1:
                opening = KFGQPC_QUARTER_SIGN + KFGQPC_NO_BREAK_SPACE
            glyph = chr(KFGQPC_FIRST_NUMBER_GLYPH + number - 1)
            entries.append(
                {
                    "id": len(entries) + 1,
                    "jozz": _unit(juzs, surah, number),
                    "page": _unit(pages, surah, number),
                    "sura_no": surah,
                    "sura_name_en": name,
                    "sura_name_ar": name,
                    "line_start": 1,
                    "line_end": 2,
                    "aya_no": number,
                    "aya_text": opening + text + KFGQPC_NO_BREAK_SPACE + glyph,
                    "aya_text_emlaey": emlaey.get((surah, number), synthetic_emlaey(text)),
                }
            )
    return entries


def synthetic_kfgqpc_json(entries=None) -> bytes:
    """UTF-8 without a BOM and indented with tabs, as published."""
    entries = synthetic_kfgqpc_entries() if entries is None else entries
    return json.dumps(entries, ensure_ascii=False, indent="\t").encode("utf-8")


def _unit(starts, surah, number) -> int:
    return sum(1 for start in starts if start <= (surah, number))


def synthetic_build_config(text_sha256: str, metadata_sha256: str) -> dict:
    return {
        "id": "synthetic-text",
        "version": 1,
        "changelog": [
            {
                "version": 1,
                "date": "2026-01-01",
                "summary": "Synthetic pack built from the synthetic source; not Quran text",
            }
        ],
        "riwaya": "synthetic",
        "edition": "synthetic-edition",
        "sources": {
            "text": _source(
                TEXT_FILE, text_sha256, 1, "Synthetic text source",
                "https://example.invalid/synthetic/text"
                "?marks=true&sajdah=true&outType=xml&agree=true",
            ),
            "edition_map": _source(
                METADATA_FILE, metadata_sha256, 4, "Synthetic metadata source",
                "https://example.invalid/synthetic/metadata",
                METADATA_VERSION,
            ),
        },
        "mark_table": MARK_TABLE_FILE,
        "reviews": [
            {
                "reviewer": "synthetic reviewer",
                "date": "2026-01-01",
                "scope": "synthetic test data",
            }
        ],
    }


def synthetic_kfgqpc_build_config(kfgqpc_sha256: str, metadata_sha256: str, witness_sha256=None) -> dict:
    """The build description of a KFGQPC text: its text source is registry
    row 2, and with `witness_sha256` the Tanzil text is its witness."""
    config = synthetic_build_config(kfgqpc_sha256, metadata_sha256)
    config["id"] = "synthetic-kfgqpc-text"
    config["sources"]["text"] = _source(
        KFGQPC_FILE, kfgqpc_sha256, 2, "Synthetic KFGQPC text source",
        "https://example.invalid/synthetic/kfgqpc.zip", KFGQPC_VERSION,
    )
    if witness_sha256 is not None:
        config["sources"]["witness"] = _source(
            TEXT_FILE, witness_sha256, 1, "Synthetic witness source",
            "https://example.invalid/synthetic/text"
            "?marks=true&sajdah=true&outType=xml&agree=true",
        )
    return config


def write_synthetic_kfgqpc_source(
    directory, kfgqpc_json=None, metadata_xml=None, mark_table=None, witness=False, readme=KFGQPC_README,
    **config_overrides
) -> Path:
    """Writes the KFGQPC-shaped text and its read.me, its Tanzil witness, the
    metadata, the mark table and the build description into [directory], the
    description naming the witness when `witness`; returns its path."""
    directory = Path(directory)
    directory.mkdir(parents=True, exist_ok=True)
    if kfgqpc_json is None:
        kfgqpc_json = synthetic_kfgqpc_json(
            synthetic_kfgqpc_entries(SYNTHETIC_KFGQPC_SURAHS, emlaey=SYNTHETIC_KFGQPC_EMLAEY)
        )
    metadata_xml = synthetic_metadata_xml() if metadata_xml is None else metadata_xml
    mark_table = synthetic_mark_table() if mark_table is None else mark_table
    text_xml = synthetic_text_xml()
    (directory / KFGQPC_FILE).write_bytes(kfgqpc_json)
    (directory / KFGQPC_README_FILE).write_bytes(readme)
    (directory / TEXT_FILE).write_bytes(text_xml)
    (directory / METADATA_FILE).write_bytes(metadata_xml)
    (directory / MARK_TABLE_FILE).write_bytes(mark_table)
    config = synthetic_kfgqpc_build_config(
        hashlib.sha256(kfgqpc_json).hexdigest(),
        hashlib.sha256(metadata_xml).hexdigest(),
        hashlib.sha256(text_xml).hexdigest() if witness else None,
    )
    config.update(config_overrides)
    build = directory / BUILD_FILE
    build.write_bytes(_json_bytes(config))
    return build


def write_synthetic_source(
    directory, text_xml=None, metadata_xml=None, mark_table=None, **config_overrides
) -> Path:
    """Writes the four files into [directory] and returns the build description's path."""
    directory = Path(directory)
    directory.mkdir(parents=True, exist_ok=True)
    text_xml = synthetic_text_xml() if text_xml is None else text_xml
    metadata_xml = synthetic_metadata_xml() if metadata_xml is None else metadata_xml
    mark_table = synthetic_mark_table() if mark_table is None else mark_table
    (directory / TEXT_FILE).write_bytes(text_xml)
    (directory / METADATA_FILE).write_bytes(metadata_xml)
    (directory / MARK_TABLE_FILE).write_bytes(mark_table)
    config = synthetic_build_config(
        hashlib.sha256(text_xml).hexdigest(), hashlib.sha256(metadata_xml).hexdigest()
    )
    config.update(config_overrides)
    build = directory / BUILD_FILE
    build.write_bytes(_json_bytes(config))
    return build


def _source(file, sha256, registry_row, name, url, version="1") -> dict:
    return {
        "file": file,
        "file_sha256": sha256,
        "registry_row": registry_row,
        "name": name,
        "publisher": "Synthetic publisher",
        "url": url,
        "version": version,
        "fetched_on": "2026-01-01",
        "trust_grade": "A",
        "licence": {
            "text": None,
            "permission_ref": "Synthetic permission %d" % registry_row,
            "allows_export": True,
        },
    }


def _group(name, alias, element, rows) -> list:
    attributes = (("alias", alias),) if alias is not None else ()
    lines = ["  " + _start_tag(name, attributes)]
    for index, row in enumerate(rows, 1):
        lines.append("    " + _empty_tag(element, (("index", index),) + tuple(row)))
    lines.append("  </%s>" % name)
    return lines


def _start_tag(name, attributes) -> str:
    return "<%s%s>" % (name, _attributes(attributes))


def _empty_tag(name, attributes) -> str:
    return "<%s%s />" % (name, _attributes(attributes))


def _attributes(attributes) -> str:
    parts = []
    for key, value in attributes:
        value = str(value)
        if any(c in value for c in _FORBIDDEN_IN_VALUES):
            raise ValueError("attribute %s holds a character the form forbids" % key)
        parts.append(' %s="%s"' % (key, value))
    return "".join(parts)


def _comment(notice: str) -> str:
    if "--" in notice or notice.endswith("-"):
        raise ValueError("a comment cannot hold -- or end with -")
    return "<!--%s-->" % notice


def _encode(lines) -> bytes:
    return ("\n".join(lines) + "\n").encode("utf-8")


def _json_bytes(document) -> bytes:
    return (json.dumps(document, ensure_ascii=False, indent=2) + "\n").encode("utf-8")


_USAGE = "usage: synthetic_source.py [--kfgqpc] <directory>"


def _main(argv) -> int:
    if argv[1:] in (["--help"], ["-h"]):
        print(_USAGE)
        return 0
    if len(argv) == 3 and argv[1] == "--kfgqpc":
        print(write_synthetic_kfgqpc_source(argv[2]))
        return 0
    if len(argv) != 2:
        print(_USAGE, file=sys.stderr)
        return 2
    print(write_synthetic_source(argv[1]))
    return 0


if __name__ == "__main__":
    sys.exit(_main(sys.argv))
