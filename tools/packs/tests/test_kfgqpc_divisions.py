"""Juz starts from the quarter signs, `jozz` as a witness with D-207's two exceptions."""

import unittest
from types import SimpleNamespace

from hqpack.errors import PackError
from hqpack.kfgqpc_divisions import JOZZ_EXCEPTIONS, _check_jozz, kfgqpc_divisions

PROFILE = SimpleNamespace(divisions={"juz": 4, "hizb": 8, "rub": 32, "page": 1})
SURAH_LENGTHS = {1: 30, 2: 5, 3: 100, 4: 10}
# Quarter 25 starts juz 4 at 3:93; quarters 2 to 24 sit in surah 1, 26 to 32 in surah 4.
QUARTER_SIGNED = [(1, n) for n in range(2, 25)] + [(3, 93)] + [(4, n) for n in range(2, 9)]
OPENINGS = [SimpleNamespace(sura=1, aya=1)]
METADATA = SimpleNamespace(quarters=OPENINGS)


def ayat(jozz_of=None):
    """Synthetic KFGQPC ayat whose `jozz` is the recorded juz, `jozz_of` changing it."""
    starts = [(1, 1), (1, 9), (1, 17), (3, 93)]
    result = []
    for surah, length in SURAH_LENGTHS.items():
        for number in range(1, length + 1):
            juz = sum(1 for start in starts if start <= (surah, number))
            juz = (jozz_of or {}).get((surah, number), juz)
            result.append(
                SimpleNamespace(id=len(result) + 1, surah=surah, number=number, juz=juz, page=1)
            )
    return result


class JuzFromQuartersTest(unittest.TestCase):
    def test_juz_n_starts_with_quarter_8n_minus_7(self):
        rows = kfgqpc_divisions(PROFILE, ayat(), QUARTER_SIGNED, METADATA)
        juz = [(surah, ayah) for kind, _, surah, ayah in rows if kind == "juz"]
        self.assertEqual(juz, [(1, 1), (1, 9), (1, 17), (3, 93)])
        hizb = [(surah, ayah) for kind, _, surah, ayah in rows if kind == "hizb"]
        self.assertTrue(set(juz) <= set(hizb))

    def test_the_first_reviewed_exception_passes(self):
        rows = kfgqpc_divisions(PROFILE, ayat({(3, 92): 4}), QUARTER_SIGNED, METADATA)
        self.assertIn(("juz", 4, 3, 93), rows)

    def test_the_second_reviewed_exception_passes(self):
        starts = [(1, n) for n in range(1, 11)] + [(9, 93)]
        witness = [
            SimpleNamespace(id=n, surah=9, number=n, juz=10 if n == 93 else 11 if n > 93 else 10, page=1)
            for n in range(80, 96)
        ]
        witness[0].juz = 10
        _check_jozz(witness, starts)

    def test_the_exceptions_are_those_of_d_207(self):
        self.assertEqual(JOZZ_EXCEPTIONS, {(3, 92): (4, 3), (9, 93): (10, 11)})

    def test_a_third_difference_stops(self):
        with self.assertRaisesRegex(
            PackError, r"KFGQPC: id 10 \(1:10\) has jozz 3, but its juz by the quarter signs is 2"
        ):
            kfgqpc_divisions(PROFILE, ayat({(1, 10): 3}), QUARTER_SIGNED, METADATA)

    def test_an_exception_address_with_other_values_stops(self):
        with self.assertRaisesRegex(PackError, r"\(3:92\) has jozz 2, but its juz by the quarter signs is 3"):
            kfgqpc_divisions(PROFILE, ayat({(3, 92): 2}), QUARTER_SIGNED, METADATA)

    def test_the_exception_does_not_extend_to_the_next_ayah(self):
        with self.assertRaisesRegex(PackError, r"\(3:93\) has jozz 3, but its juz by the quarter signs is 4"):
            kfgqpc_divisions(PROFILE, ayat({(3, 93): 3}), QUARTER_SIGNED, METADATA)

    def test_a_juz_start_not_on_a_hizb_stops(self):
        profile = SimpleNamespace(divisions={"juz": 2, "hizb": 4, "rub": 18, "page": 1})
        with self.assertRaisesRegex(PackError, "do not make 2 juz of whole hizbs"):
            kfgqpc_divisions(profile, ayat(), QUARTER_SIGNED, METADATA)
        profile = SimpleNamespace(divisions={"juz": 6, "hizb": 8, "rub": 30, "page": 1})
        with self.assertRaisesRegex(PackError, "do not make 6 juz of whole hizbs"):
            kfgqpc_divisions(profile, ayat(), QUARTER_SIGNED, METADATA)


if __name__ == "__main__":
    unittest.main()
