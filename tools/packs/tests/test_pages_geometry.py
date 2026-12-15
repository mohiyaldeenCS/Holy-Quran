"""pages_geometry on synthetic operator lists: clips from `W n` and from `BX`'s BBox, their restore
at `Q` and `EX`, ink outside the MediaBox under and outside a clip, `re` then `l`, and the
unbalanced restores it refuses."""

import unittest

from hqpack import pages_layout
from hqpack.errors import PackError
from hqpack.pages_edition import EDITION
from hqpack.pages_geometry import measure

ONE, ZERO = (1, 0), (0, 0)
IDENTITY = (ONE, ZERO, ZERO, ONE, ZERO, ZERO)


def rect(x, y, w, h, op=b"f"):
    return [(b"re", (x, y, w, h)), (op, ())]


def clip(x, y, w, h):
    return [(b"re", (x, y, w, h)), (b"W", ()), (b"n", ())]


def form(matrix, box, inner):
    return [(b"BX", (b"/Fm0",) + matrix + box)] + inner + [(b"EX", ())]


def ink(events):
    return measure(events).ink


class ClipTest(unittest.TestCase):
    def test_a_fill_with_no_clip_is_its_own_box(self):
        self.assertEqual(ink(rect(-5000, -5000, 30000, 30000)), (-5.0, -5.0, 25.0, 25.0))

    def test_w_n_cuts_what_is_painted_after_it(self):
        events = clip(0, 0, 10000, 10000) + rect(-5000, -5000, 30000, 30000)
        self.assertEqual(ink(events), (0.0, 0.0, 10.0, 10.0))

    def test_w_n_paints_nothing_itself(self):
        self.assertIsNone(ink(clip(0, 0, 10000, 10000)))

    def test_a_second_clip_intersects_the_first(self):
        events = clip(0, 0, 10000, 10000) + clip(5000, 5000, 10000, 10000) + rect(-5000, -5000, 30000, 30000)
        self.assertEqual(ink(events), (5.0, 5.0, 10.0, 10.0))

    def test_a_clip_that_leaves_nothing_paints_nothing(self):
        events = clip(0, 0, 1000, 1000) + clip(5000, 5000, 1000, 1000) + rect(0, 0, 9000, 9000)
        self.assertIsNone(ink(events))

    def test_q_and_q_restore_the_clip(self):
        events = [(b"q", ())] + clip(0, 0, 10000, 10000) + [(b"Q", ())] + rect(-5000, -5000, 30000, 30000)
        self.assertEqual(ink(events), (-5.0, -5.0, 25.0, 25.0))

    def test_bx_clips_to_its_bbox_in_its_matrix(self):
        box = (ZERO, ZERO, (5, 0), (5, 0))
        self.assertEqual(ink(form(IDENTITY, box, rect(-5000, -5000, 30000, 30000))), (0.0, 0.0, 5.0, 5.0))
        moved = (ONE, ZERO, ZERO, ONE, (100, 0), (2005, 1))
        self.assertEqual(ink(form(moved, box, rect(-5000, -5000, 30000, 30000))), (100.0, 200.5, 105.0, 205.5))

    def test_ex_restores_the_matrix_and_the_clip(self):
        moved = (ONE, ZERO, ZERO, ONE, (100, 0), (100, 0))
        events = form(moved, (ZERO, ZERO, (5, 0), (5, 0)), []) + rect(-5000, -5000, 30000, 30000)
        self.assertEqual(ink(events), (-5.0, -5.0, 25.0, 25.0))

    def test_a_clip_inside_a_form_ends_with_it(self):
        inner = clip(0, 0, 1000, 1000) + rect(0, 0, 3000, 3000)
        events = form(IDENTITY, (ZERO, ZERO, (10, 0), (10, 0)), inner) + rect(20000, 20000, 1000, 1000)
        self.assertEqual(ink(events), (0.0, 0.0, 21.0, 21.0))

    def test_an_image_mask_is_its_unit_square_cut_to_the_clip(self):
        events = [(b"q", ())] + clip(10200, 10000, 1000, 1000) + [
            (b"cm", ((5, 1), ZERO, ZERO, (5, 1), (10, 0), (10, 0))), (b"DI", (b"/Im0", 8, 1, 1, 1, (), b"\x00")), (b"Q", ())]
        self.assertEqual(ink(events), (10.2, 10.0, 10.5, 10.5))


class MediaBoxTest(unittest.TestCase):
    def check(self, events):
        pages_layout.check_ink(7, measure(events), EDITION)

    def test_ink_outside_the_mediabox_is_refused(self):
        with self.assertRaisesRegex(PackError, "outside its MediaBox"):
            self.check(rect(-1, 1000, 1000, 1000))
        with self.assertRaisesRegex(PackError, "outside its MediaBox"):
            self.check(rect(1000, 1000, EDITION.width, 1000))

    def test_ink_outside_the_mediabox_under_a_clip_inside_it_is_accepted(self):
        self.check(clip(0, 0, 10000, 10000) + rect(-200, -200, 5000, 5000))

    def test_a_clip_that_reaches_outside_does_not_hide_the_ink_there(self):
        with self.assertRaisesRegex(PackError, "outside its MediaBox"):
            self.check(clip(-1000, -1000, 10000, 10000) + rect(-200, -200, 5000, 5000))

    def test_ink_cut_away_by_a_restored_clip_counts_again(self):
        with self.assertRaisesRegex(PackError, "outside its MediaBox"):
            self.check([(b"q", ())] + clip(0, 0, 10000, 10000) + [(b"Q", ())] + rect(-200, -200, 5000, 5000))

    def test_a_page_that_paints_nothing_is_refused(self):
        with self.assertRaisesRegex(PackError, "paints nothing"):
            self.check(clip(0, 0, 10000, 10000))


class PathTest(unittest.TestCase):
    def test_l_after_re_starts_at_re_x_y(self):
        events = [(b"re", (1000, 2000, -3000, 4000)), (b"l", (1500, 2100)), (b"h", ()), (b"f", ())]
        self.assertEqual(ink(events), (-2.0, 2.0, 1.5, 6.0))

    def test_l_after_re_in_the_text_layer_is_its_own_subpath(self):
        events = [(b"BDC", (b"/OC", b"/MC3", 3)), (b"re", (1000, 2000, -3000, 4000)), (b"l", (1500, 2100)),
                  (b"f", ()), (b"EMC", ())]
        self.assertEqual(measure(events).text_boxes, [(-2.0, 2.0, 1.0, 6.0), (1.0, 2.0, 1.5, 2.1)])

    def test_bezier_control_points_count(self):
        events = [(b"m", (0, 0)), (b"c", (0, 9000, 1000, 9000, 1000, 0)), (b"f", ())]
        self.assertEqual(ink(events), (0.0, 0.0, 1.0, 9.0))

    def test_a_segment_with_no_current_point_is_refused(self):
        with self.assertRaisesRegex(PackError, "no current point"):
            measure([(b"l", (1, 1)), (b"f", ())])


class UnbalancedTest(unittest.TestCase):
    def test_a_restore_with_nothing_saved_is_a_pack_error(self):
        for events in ([(b"Q", ())], [(b"EX", ())], [(b"q", ()), (b"Q", ()), (b"Q", ())],
                       form(IDENTITY, (ZERO, ZERO, ONE, ONE), []) + [(b"EX", ())], [(b"EMC", ())]):
            with self.subTest(events=events), self.assertRaises(PackError):
                measure(events)


if __name__ == "__main__":
    unittest.main()
