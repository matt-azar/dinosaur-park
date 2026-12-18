"""Check that FPS comparisons keep settings, loads and camera routes paired."""
import csv
from pathlib import Path
import tempfile
import unittest

from frames import MATCH, ROUTES, load, paired


class Comparison(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name)

    def summary(self, name, keys=ROUTES, **changes):
        path = self.root / name
        fields = dict.fromkeys(MATCH, "same")
        fields.update(binary_sha256=name, fps=60, low1=40, p99_us=21000, dropped_ticks=0)
        fields.update(changes)
        with path.open("w", newline="") as stream:
            out = csv.DictWriter(stream, ["island", "route", *fields])
            out.writeheader()
            for island, route in keys:
                out.writerow(dict(fields, island=island, route=route))
        return path

    def test_each_route_uses_medians_and_reports_dropped_ticks(self):
        a = load([self.summary("old"), self.summary("repeat", binary_sha256="old", fps=40)])
        b = load([self.summary("new", fps=100, dropped_ticks=2),
                  self.summary("again", binary_sha256="new", fps=100, dropped_ticks=2)])
        rows = list(paired(a, b))
        self.assertEqual(len(rows), 4)
        self.assertEqual(rows[0][2:], (2, 50, 100, 2, 40, 40, 21, 21, 0, 4))

    def test_mismatch_on_any_run_invalidates_comparison(self):
        a = load([self.summary("old")])
        for field in MATCH:
            with self.subTest(field=field), self.assertRaisesRegex(ValueError, field):
                list(paired(a, load([self.summary("new", **{field: "different"})])))

    def test_repeated_file_is_not_an_independent_run(self):
        path = self.summary("original")
        with self.assertRaisesRegex(ValueError, "Repeated"):
            load([path, path.resolve()])

    def test_incomplete_or_invalid_run(self):
        with self.assertRaises(ValueError):
            load([self.summary("partial", keys=sorted(ROUTES)[:-1])])
        with self.assertRaises(ValueError):
            load([self.summary("invalid", fps="nan")])
        with self.assertRaises(ValueError):
            load([self.summary("unknown", gpu="Unknown")])
        with self.assertRaises(ValueError):
            load([self.summary("one"), self.summary("two")])


if __name__ == "__main__":
    unittest.main()
