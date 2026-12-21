import unittest

from pressure import exposure


class PressureTests(unittest.TestCase):
    def test_strict_center_distance_and_split_visits(self):
        self.assertEqual(exposure([98, 92.99, 90, 93, 84, 100, 90, 80, 89]), (6, 3))

    def test_no_entry(self):
        self.assertEqual(exposure([93, 96, 95]), (0, 0))

    def test_inside_for_entire_window(self):
        self.assertEqual(exposure([82] * 30), (30, 30))
