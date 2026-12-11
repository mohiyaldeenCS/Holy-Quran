"""The divisions of a KFGQPC text from the KFGQPC file (D-176 (2)).

Page starts at the first ayah of each `page` value. A quarter starts at each
ayah the file opens with the quarter sign, which the build stores as a
presentation span, and at each first ayah of a surah that Tanzil's metadata
lists as a quarter start: KFGQPC writes no sign there (P-3). A hizb is every
fourth quarter (P2), and juz n starts with quarter 8n-7, i.e. every
`rub / juz` quarters (D-207); that number must be a whole number of hizbs, so a
juz start is always a hizb start.

The file's `jozz` is a witness, not a source: every ayah's `jozz` must equal
its recorded juz, except at the two reviewed addresses of D-207, where KFGQPC
starts juz 4 and juz 11 one ayah earlier than its own quarter signs do. Any
other difference stops the build, as does a page number that skips, a count
other than the profile's, or a quarter sign that opens a surah.
"""

from __future__ import annotations

from .errors import PackError
from .profiles import DIVISION_KINDS

_QUARTERS_PER_HIZB = 4
_SIGNS_AND_OPENINGS = "the KFGQPC quarter signs and the metadata's surah-opening quarters"
# D-207: address -> (the file's jozz, the recorded juz), reviewed one by one.
JOZZ_EXCEPTIONS = {(3, 92): (4, 3), (9, 93): (10, 11)}
REVIEWED_JOZZ = "D-207"
_ORIGIN = {
    "juz": _SIGNS_AND_OPENINGS,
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
        "juz": quarters[:: _quarters_per_juz(profile)],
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
    _check_jozz(ayat, starts["juz"])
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


def _quarters_per_juz(profile):
    per_juz = profile.divisions["rub"] // profile.divisions["juz"]
    if per_juz % _QUARTERS_PER_HIZB or per_juz * profile.divisions["juz"] != profile.divisions["rub"]:
        raise PackError(
            "the profile's %d quarters do not make %d juz of whole hizbs"
            % (profile.divisions["rub"], profile.divisions["juz"])
        )
    return per_juz


def _check_jozz(ayat, juz_starts):
    """Every ayah's `jozz` against its recorded juz, D-207's two exceptions aside."""
    recorded = 0
    for aya in ayat:
        address = (aya.surah, aya.number)
        while recorded < len(juz_starts) and juz_starts[recorded] <= address:
            recorded += 1
        if aya.juz != recorded and JOZZ_EXCEPTIONS.get(address) != (aya.juz, recorded):
            raise PackError(
                "KFGQPC: id %d (%d:%d) has jozz %d, but its juz by the quarter signs is %d"
                % (aya.id, aya.surah, aya.number, aya.juz, recorded)
            )
