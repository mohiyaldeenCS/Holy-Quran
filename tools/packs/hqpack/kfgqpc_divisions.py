"""The divisions of a KFGQPC text from the KFGQPC file (D-176 (2)).

Juz and page start at the first ayah of each `jozz` and `page` value. A
quarter starts at each ayah the file opens with the quarter sign, which the
build stores as a presentation span, and at each first ayah of a surah that
Tanzil's metadata lists as a quarter start: KFGQPC writes no sign there (P-3).
A hizb is every fourth quarter (P2). The juz starts must fall on the quarter
starts every `rub / juz` quarters, so quarter 1 starts at 1:1 with juz 1; any
disagreement stops the build, as does a number that skips, a count other
than the profile's, or a quarter sign that opens a surah.
"""

from __future__ import annotations

from .errors import PackError
from .profiles import DIVISION_KINDS

_QUARTERS_PER_HIZB = 4
_SIGNS_AND_OPENINGS = "the KFGQPC quarter signs and the metadata's surah-opening quarters"
_ORIGIN = {
    "juz": "the KFGQPC jozz values",
    "hizb": _SIGNS_AND_OPENINGS,
    "rub": _SIGNS_AND_OPENINGS,
    "page": "the KFGQPC page values",
}


def kfgqpc_divisions(profile, ayat, quarter_signed, metadata):
    """The division rows (kind, number, surah, ayah). `ayat` are the KFGQPC
    ayat in mushaf order, `quarter_signed` the addresses whose stored text
    opens with the quarter sign."""
    surah_openings = [(q.sura, q.aya) for q in metadata.quarters if q.aya == 1]
    for address in sorted(quarter_signed):
        if address[1] == 1:
            raise PackError(
                "KFGQPC: ayah %d:%d opens a surah with the quarter sign; a surah's opening quarter "
                "start is the metadata's (P-3)" % address
            )
    quarters = sorted(set(quarter_signed) | set(surah_openings))
    starts = {
        "juz": _starts(ayat, "jozz", lambda aya: aya.juz),
        "hizb": quarters[::_QUARTERS_PER_HIZB],
        "rub": quarters,
        "page": _starts(ayat, "page", lambda aya: aya.page),
    }
    for kind in DIVISION_KINDS:
        if len(starts[kind]) != profile.divisions[kind]:
            raise PackError(
                "%s give %d %s units, not %d"
                % (_ORIGIN[kind], len(starts[kind]), kind, profile.divisions[kind])
            )
    _check_juz_on_quarters(profile, starts["juz"], quarters)
    return [
        (kind, number, surah, ayah)
        for kind in DIVISION_KINDS
        for number, (surah, ayah) in enumerate(starts[kind], 1)
    ]


def _starts(ayat, field, value):
    """The address of the first ayah of each value of `field`, which runs from 1 up by 0 or 1 per ayah."""
    starts = []
    for aya in ayat:
        number = value(aya)
        if number == len(starts) + 1:
            starts.append((aya.surah, aya.number))
        elif number != len(starts):
            raise PackError(
                "KFGQPC: id %d (%d:%d) has %s %d after %s %d"
                % (aya.id, aya.surah, aya.number, field, number, field, len(starts))
            )
    return starts


def _check_juz_on_quarters(profile, juz_starts, quarters):
    per_juz = profile.divisions["rub"] // profile.divisions["juz"]
    for number, (juz, quarter) in enumerate(zip(juz_starts, quarters[::per_juz]), 1):
        if juz != quarter:
            raise PackError(
                "KFGQPC: juz %d starts at %d:%d by the jozz field, but quarter %d at %d:%d by the quarter signs"
                % ((number,) + juz + ((number - 1) * per_juz + 1,) + quarter)
            )
