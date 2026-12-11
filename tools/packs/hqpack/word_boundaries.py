"""The approved exceptions of the word map and the timing re-indexing (W1a, D-221).

`word_boundaries.json` is ASCII strict JSON that holds no Quran character and no
code point, only addresses, numbers and plain reasons:

    {"format": "holyquran-word-boundaries", "version": 1, "joins": [...], "unmapped": [...]}

A join (`id` "J-n", `address`, `kfgqpc_word` from 1, `tanzil_tokens`: two or more
consecutive quran-align token indices from 0, `reason`, `approved_by`, `date`)
says that Tanzil writes one KFGQPC word as those tokens. An unmapped entry (`id`
"U-n", `address`, `problems`: the exact count of each map-problem kind,
`reason`, `approved_by`, `date`) says that the ayah has no word map and so no
word timing. `word_map.py` accepts an entry only when the files show exactly
what it says.

The dropped list given to `timing-map --dropped` is `{"<folder>": [{"address":
"hafs:S:A", "kind": "..."}]}`: the ayat whose word timing is left out for one
recitation, each with the re-indexing problem that is the reason.
"""

from __future__ import annotations

import re
from dataclasses import dataclass

from . import strict_json
from .digest import sha256_bytes
from .errors import PackError

FORMAT = "holyquran-word-boundaries"
VERSION = 1
MAP_PROBLEM_KINDS = frozenset(
    ("unmatched_word", "ambiguous", "word_in_mark", "shared_word", "unmapped_word", "presentation")
)
DROPPABLE_KINDS = frozenset(
    ("lone_mark", "past_the_ayah", "no_word_before", "ambiguous_segment", "word_overlap", "out_of_order")
)

_ADDRESS = re.compile(r"hafs:([1-9][0-9]*):([1-9][0-9]*)\Z")
_SURAHS = 114
_JOIN_ID = re.compile(r"J-[1-9][0-9]*\Z")
_UNMAPPED_ID = re.compile(r"U-[1-9][0-9]*\Z")
_FOLDER = re.compile(r"[A-Za-z0-9][A-Za-z0-9._-]{0,127}\Z")
_CODE_POINT_NAME = re.compile(r"U\+[0-9A-Fa-f]{4}")
_JOIN_KEYS = ("id", "address", "kfgqpc_word", "tanzil_tokens", "reason", "approved_by", "date")
_UNMAPPED_KEYS = ("id", "address", "problems", "reason", "approved_by", "date")


@dataclass(frozen=True)
class Join:
    id: str
    address: tuple
    word: int
    tokens: tuple


@dataclass(frozen=True)
class Unmapped:
    id: str
    address: tuple
    problems: dict


@dataclass(frozen=True)
class Boundaries:
    joins: tuple = ()
    unmapped: tuple = ()
    sha256: str = ""


def read_boundaries(data: bytes) -> Boundaries:
    """The joins and unmapped ayat of `word_boundaries.json`, refusing anything else."""
    document = strict_json.fields(
        _load(data, "word_boundaries.json"), ("format", "version", "joins", "unmapped"), "word_boundaries.json"
    )
    if document["format"] != FORMAT:
        raise PackError("word_boundaries.json: format is not %s" % FORMAT)
    if type(document["version"]) is not int or document["version"] != VERSION:
        raise PackError("word_boundaries.json: version is not %d" % VERSION)
    joins = tuple(_join(value, "joins[%d]" % i) for i, value in enumerate(_list(document["joins"], "joins")))
    unmapped = tuple(
        _unmapped(value, "unmapped[%d]" % i) for i, value in enumerate(_list(document["unmapped"], "unmapped"))
    )
    _check_order(joins, "joins")
    _check_order(unmapped, "unmapped")
    unmapped_at = {entry.address for entry in unmapped}
    if len({entry.address for entry in unmapped}) != len(unmapped):
        raise PackError("unmapped lists an address twice")
    if any(join.address in unmapped_at for join in joins):
        raise PackError("an ayah is both joined and unmapped")
    if len({(join.address, join.word) for join in joins}) != len(joins):
        raise PackError("joins lists a word twice")
    return Boundaries(joins, unmapped, sha256_bytes(data))


def read_dropped(data: bytes) -> dict:
    """{folder: frozenset of ((surah, ayah), kind)} from the dropped list."""
    document = _load(data, "the dropped list")
    if not isinstance(document, dict):
        raise PackError("the dropped list is not an object")
    result = {}
    for folder, entries in document.items():
        if not isinstance(folder, str) or not _FOLDER.match(folder):
            raise PackError("the dropped list names a folder that is not a plain name")
        found = set()
        for i, entry in enumerate(_list(entries, folder)):
            where = "%s[%d]" % (folder, i)
            strict_json.fields(entry, ("address", "kind"), where)
            item = (_address(entry["address"], where + ".address"), entry["kind"])
            if entry["kind"] not in DROPPABLE_KINDS:
                raise PackError("%s.kind is not a re-indexing problem kind" % where)
            if item in found:
                raise PackError("%s lists an address and kind twice" % folder)
            found.add(item)
        result[folder] = frozenset(found)
    return result


def _load(data, what):
    value = strict_json.load(data, ascii_only=True)
    if isinstance(value, dict) and _holds_code_point_name(value):
        raise PackError("%s names a code point; it holds addresses and numbers only" % what)
    return value


def _holds_code_point_name(value):
    if isinstance(value, str):
        return bool(_CODE_POINT_NAME.search(value))
    if isinstance(value, dict):
        return any(_holds_code_point_name(v) for v in value.values())
    if isinstance(value, list):
        return any(_holds_code_point_name(v) for v in value)
    return False


def _list(value, where):
    if not isinstance(value, list):
        raise PackError("%s is not a list" % where)
    return value


def _address(value, where):
    match = _ADDRESS.match(value) if isinstance(value, str) else None
    if match is None or int(match.group(1)) > _SURAHS:
        raise PackError("%s must be an address hafs:S:A" % where)
    return int(match.group(1)), int(match.group(2))


def _common(entry, keys, pattern, where):
    strict_json.fields(entry, keys, where)
    if not isinstance(entry["id"], str) or not pattern.match(entry["id"]):
        raise PackError("%s.id is not of the form %s" % (where, pattern.pattern[0] + "-n"))
    address = _address(entry["address"], where + ".address")
    for key in ("reason", "approved_by"):
        strict_json.string(entry[key], "%s.%s" % (where, key))
    strict_json.date(entry["date"], where + ".date")
    return address


def _join(entry, where):
    address = _common(entry, _JOIN_KEYS, _JOIN_ID, where)
    word = strict_json.positive_int(entry["kfgqpc_word"], where + ".kfgqpc_word")
    tokens = entry["tanzil_tokens"]
    if (
        not isinstance(tokens, list)
        or len(tokens) < 2
        or any(type(t) is not int or t < 0 for t in tokens)
        or any(b != a + 1 for a, b in zip(tokens, tokens[1:]))
    ):
        raise PackError("%s.tanzil_tokens must be two or more consecutive indices from 0" % where)
    return Join(entry["id"], address, word, tuple(tokens))


def _unmapped(entry, where):
    address = _common(entry, _UNMAPPED_KEYS, _UNMAPPED_ID, where)
    problems = entry["problems"]
    if not isinstance(problems, dict) or not problems:
        raise PackError("%s.problems must be an object of counts" % where)
    for kind, count in problems.items():
        if kind not in MAP_PROBLEM_KINDS:
            raise PackError("%s.problems names a kind that is not a map problem" % where)
        strict_json.positive_int(count, "%s.problems.%s" % (where, kind))
    return Unmapped(entry["id"], address, dict(problems))


def _check_order(entries, what):
    """Ids run from 1 in the order of the list, and addresses do not go back."""
    prefix = "J" if what == "joins" else "U"
    for number, entry in enumerate(entries, 1):
        if entry.id != "%s-%d" % (prefix, number):
            raise PackError("%s: ids must be %s-1, %s-2, ... in order" % (what, prefix, prefix))
    if [e.address for e in entries] != sorted(e.address for e in entries):
        raise PackError("%s must be in address order" % what)
