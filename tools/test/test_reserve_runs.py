"""Exercise the reserve report CLI with isolated logs and a stand-in for Godot."""
import csv
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

TOOL = Path(__file__).with_name("reserve_runs.py").resolve()
DAY = (
    "KILLS day=1 kill_croc=2 lost_edmo=2\n"
    "RESERVE day=1 herb=14 carn=3 stock=7 born=1 died=2 (hunted=2) eggs=1 "
    "herds=3 prey=8d trees=0/0 (healthy) | edmo=14 dein=0 thes=0 tric=0 "
    "steg=0 allo=0 anky=0 croc=3 quet=0 brac=0 spin=0 tyra=0 | 10s\n"
)


class ReserveReports(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.out = Path(tmp.name)
        self.game = self.out / "fake-godot"
        self.game.write_text(f"""#!/usr/bin/env python3
import sys
import time
if '--rng=1' in sys.argv:
    time.sleep(30)
if '--rng=2' in sys.argv:
    print({DAY!r}, end='')
else:
    sys.exit(3)
""")
        self.game.chmod(0o700)

    def cli(self, code, *args):
        result = subprocess.run(
            [sys.executable, TOOL, "--godot", self.game, "--out", self.out,
             "--days", "1", "-j", "2", *args],
            capture_output=True, text=True, timeout=10,
        )
        self.assertNotIn("Traceback", result.stderr)
        self.assertEqual(result.returncode, code, result.stdout + result.stderr)
        return result.stdout

    def rows(self):
        with (self.out / "days.csv").open(newline="") as f:
            reader = csv.DictReader(f)
            self.assertIn("runs", reader.fieldnames)
            return list(reader)

    def test_timeout_keeps_healthy_peer(self):
        output = self.cli(1, "--seeds", "1-2", "--limit", "1")
        self.assertIn("FAIL seed 1", output)
        self.assertIn("done seed 2", output)
        self.assertIn("seed 1", (self.out / "summary.md").read_text().lower())
        herb, = [r for r in self.rows() if r["key"] == "herb"]
        self.assertEqual(herb["runs"], "1")
        self.assertEqual(float(herb["mean"]), 14)

    def test_all_failed_replaces_stale_reports(self):
        self.cli(0, "--seeds", "2")
        self.assertTrue(self.rows())
        self.cli(1, "--seeds", "3,4")
        self.assertEqual(self.rows(), [])
        self.assertIn("seed 3", (self.out / "summary.md").read_text().lower())

    def test_invalid_selection_never_launches(self):
        for seeds in ("2,2", "2-3,3-4", "4-2"):
            with self.subTest(seeds=seeds):
                self.cli(2, "--seeds", seeds)
                self.assertFalse(list(self.out.glob("rng*.log")))

    def test_partial_logs_do_not_invent_days_or_kills(self):
        for tail in ("KILLS day=bogus\n", "KILLS day=2 kill_croc=999\n", DAY):
            with self.subTest(tail=tail):
                (self.out / "rng2.log").write_text(DAY + tail)
                self.cli(1, "--summarize", self.out)
                self.assertNotIn("999", (self.out / "summary.md").read_text())
                self.assertEqual({r["day"] for r in self.rows()}, {"1"})

    def test_incomplete_seed_only_contributes_daily_counts(self):
        (self.out / "rng1.log").write_text(DAY + DAY.replace("day=1", "day=2"))
        (self.out / "rng2.log").write_text(DAY.replace("kill_croc=2", "kill_croc=92")
                                           + "RESERVE day=2 herb=99")
        summary = self.cli(1, "--summarize", self.out)
        self.assertIn("croc 4.0", summary)
        self.assertIn("seed 2", summary)
        self.assertEqual([(r["day"], r["runs"]) for r in self.rows() if r["key"] == "herb"],
                         [("1", "2"), ("2", "1")])

    def test_missing_executable_survives_offline_summary(self):
        self.game.unlink()
        self.cli(1, "--seeds", "2")
        self.assertIn("cannot launch", self.cli(1, "--summarize", self.out))
        self.assertEqual(self.rows(), [])

    def test_short_success_stays_incomplete_when_reread(self):
        self.cli(1, "--seeds", "2", "--days", "2")
        output = self.cli(1, "--summarize", self.out)
        self.assertIn("expected days 1-2", output)
        self.assertNotIn("Hunters:", output)

    def test_no_kills_and_different_run_lengths(self):
        quiet = DAY.replace(" kill_croc=2 lost_edmo=2", "")
        (self.out / "rng1.log").write_text(quiet + quiet.replace("day=1", "day=2"))
        (self.out / "rng2.log").write_text(DAY)
        output = self.cli(1, "--summarize", self.out)
        self.assertIn("ends on day 1 of 2", output)
        self.assertIn("Hunters: none", output)

    def test_incomplete_histories(self):
        for log in (DAY.split("\n", 1)[1], DAY.replace("day=1", "day=3"), DAY + "SCRIPT ERROR: failed"):
            with self.subTest(log=log):
                (self.out / "rng2.log").write_text(log)
                self.assertIn("Incomplete seed 2", self.cli(1, "--summarize", self.out))

    def test_only_numbered_logs_are_seeds(self):
        (self.out / "rng2.log").write_text(DAY)
        for name in ("rng.log", "rng3-copy.log"):
            (self.out / name).write_text(DAY.replace("herb=14", "herb=99"))
        self.cli(0, "--summarize", self.out)
        self.assertEqual({r["runs"] for r in self.rows()}, {"1"})


if __name__ == "__main__":
    unittest.main()
