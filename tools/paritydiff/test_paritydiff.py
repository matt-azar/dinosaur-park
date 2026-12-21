"""Unit tests for tools/paritydiff comparison, A/A calibration, report, and inventory validation."""
from pathlib import Path
import tempfile
import unittest

import check_inventory
import compare
import report


class CompareTest(unittest.TestCase):
    def test_exact_case_match_and_diff(self):
        metrics = {"terrain.brush_cost": compare.MetricRule(0.0, 0.0)}
        ref = {("case", "terrain.brush_cost", "size=0", "exact"): {101: "2"}}
        zig_ok = {("case", "terrain.brush_cost", "size=0", "exact"): {101: "2"}}
        zig_bad = {("case", "terrain.brush_cost", "size=0", "exact"): {101: "5"}}
        rows, errs = compare.compare_tables("terrain/grade", ref, zig_ok, metrics)
        self.assertEqual([], errs)
        self.assertEqual("MATCH", rows[0]["status"])
        rows, errs = compare.compare_tables("terrain/grade", ref, zig_bad, metrics)
        self.assertEqual(1, len(errs))
        self.assertEqual("DIFF", rows[0]["status"])
        self.assertAlmostEqual(150.0, rows[0]["effect_pct"])

    def test_multiseed_range_and_tolerance(self):
        metrics = {"park.guests": compare.MetricRule(0.05, 2.0)}
        ref = {("sample", "park.guests", "", "mean"): {i: str(v) for i, v in enumerate([100, 105, 110, 95, 102, 108, 101, 104], 101)}}
        inside = {("sample", "park.guests", "", "mean"): {i: str(v) for i, v in enumerate([107] * 8, 101)}}
        outside = {("sample", "park.guests", "", "mean"): {i: str(v) for i, v in enumerate([130] * 8, 101)}}
        rows, errs = compare.compare_tables("park/show", ref, inside, metrics)
        self.assertEqual([], errs)
        self.assertEqual("MATCH", rows[0]["status"])
        rows, errs = compare.compare_tables("park/show", ref, outside, metrics)
        self.assertEqual(1, len(errs))
        self.assertEqual("DIFF", rows[0]["status"])

    def test_known_fixed_stale_and_noisy(self):
        metrics = {"park.cash": compare.MetricRule(0.05, 50.0)}
        ref = {("sample", "park.cash", "", "final"): {i: "1000" for i in range(101, 109)}}
        zig_same = {("sample", "park.cash", "", "final"): {i: "1000" for i in range(101, 109)}}
        zig_diff = {("sample", "park.cash", "", "final"): {i: "500" for i in range(101, 109)}}
        known = {("p/s", "park.cash", "final"): {"note": "open bug"}}
        rows, errs = compare.compare_tables("p/s", ref, zig_diff, metrics, known=known)
        self.assertEqual([], errs)
        self.assertEqual("KNOWN", rows[0]["status"])
        rows, errs = compare.compare_tables("p/s", ref, zig_same, metrics, known=known)
        self.assertEqual(1, len(errs))
        self.assertEqual("FIXED", rows[0]["status"])
        stale = {("p/s", "park.missing", "final"): {"note": "gone"}}
        rows, errs = compare.compare_tables("p/s", ref, zig_same, metrics, known=stale)
        self.assertTrue(any(e.startswith("STALE") for e in errs))
        noisy = {("p/s", "park.cash", "final"): {"note": "self-diff"}}
        rows, errs = compare.compare_tables("p/s", ref, zig_diff, metrics, noisy=noisy)
        self.assertEqual([], errs)
        self.assertEqual("NOISY", rows[0]["status"])

    def test_summarize_and_aa_calibration(self):
        with tempfile.TemporaryDirectory() as td:
            p = Path(td)
            raws = []
            for seed in range(101, 117):
                val = 100 if seed <= 108 else 200
                r = p / f"s{seed}.tsv"
                r.write_text(f"t\tkind\tname\tvalue\tfields\n0\tsample\tpark.cash\t{val}\t\n1\tsample\tpark.cash\t{val}\t\n")
                raws.extend(compare.summarize_raw(seed, r, ("mean", "final")))
            out = p / "full.tsv"
            compare.write_summary(raws, out)
            noisy = compare.calibrate_aa("p/aa", out, set(range(101, 109)), set(range(109, 117)), {"park.cash": compare.MetricRule(0.05, 1.0)})
            self.assertEqual(2, len(noisy))

    def test_inventory_and_report(self):
        self.assertEqual([], check_inventory.check())
        summary, _, _ = report.build_report()
        self.assertGreaterEqual(summary["total_mechanics"], 1172)


if __name__ == "__main__":
    unittest.main()
