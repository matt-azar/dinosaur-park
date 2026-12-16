"""Check the starter report against synthetic --scratch --fin logs."""
from contextlib import redirect_stdout
import io
from pathlib import Path
import tempfile
import unittest

import starter_economy as economy


def game_log(days=7):
    lines = ["SCRATCH starter park cost $500"]
    money = 250000
    for day in range(1, days + 1):
        extra = {1: " Construction=-500 Research=-40 Dinosaurs=-60 Rewards=5000", 3: " Construction=-75"}.get(day, "")
        money += 100 + {1: 4400, 3: -75}.get(day, 0)
        lines.append(f"DAY {day + 1} money={money} profit=100 guests=5/10 rating=4.00")
        lines.append(f"FIN {day} peak=8 Tickets=130 Food & drink=40 Staff rent=10 "
                     f"Upkeep=-45 Staff transport=-20 Staff work=-15{extra}")
    lines.append(f"LEDGER PASS ({days} days checked)")
    return "\n".join(lines) + "\n"


class StarterEconomyTests(unittest.TestCase):
    def read(self, text):
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / "1.log"
            path.write_text(text)
            return economy.read_run(path)

    def test_rewards_do_not_repay_the_starter(self):
        rows = self.read(game_log())
        self.assertEqual([r.day for r in rows], list(range(1, 8)))
        first = rows[0]
        self.assertEqual((first.income, first.costs, first.profit), (180, 80, 100))
        self.assertEqual((first.upkeep, first.transport), (45, 20))
        self.assertEqual([r.investment for r in rows], [600, 0, 75, 0, 0, 0, 0])
        self.assertEqual([r.net for r in rows], [-500, -400, -375, -275, -175, -75, 25])

    def test_quit_repeats_the_last_closed_day(self):
        lines = game_log().splitlines()
        day, fin, ledger = lines[-3:]
        repeated = day.replace("money=255025", "money=255045")
        final = fin.replace("peak=8", "peak=2")
        lines[-1:] = [repeated, final, ledger]
        rows = self.read("\n".join(lines))
        self.assertEqual(len(rows), 7)
        self.assertEqual(rows[-1].net, 25)
        lines[-2] = final.replace("Tickets=130", "Tickets=120").replace("drink=40", "drink=50")
        with self.assertRaises(ValueError):
            self.read("\n".join(lines))

    def test_week_summary_counts_each_run_once(self):
        good = self.read(game_log(8))
        bad = self.read(game_log().replace("Tickets=130", "Tickets=0").replace("profit=100", "profit=-30"))
        output = io.StringIO()
        with redirect_stdout(output):
            economy.report({"good": good, "bad": bad})
        self.assertEqual(len(good), 7)
        self.assertIn("1 of 2 profitable on day three", output.getvalue())
        self.assertIn("1 of 2 recovered investment", output.getvalue())
        self.assertIn("1 of 2 would still lose money", output.getvalue())

    def test_incomplete_or_inconsistent_logs(self):
        log = game_log()
        cases = {
            "missing purchase": log.replace(" Construction=-500", ""),
            "repeated field": log.replace("Tickets=130", "Tickets=130 Tickets=130"),
            "script error": log + "SCRIPT ERROR: failed",
            "missing starter": log.split("\n", 1)[1],
            "missing day": log.replace("DAY 4 ", "OTHER 4 "),
            "missing finances": log.replace("FIN 3 ", "OTHER 3 "),
            "duplicate day": log.replace("DAY 4 ", "DAY 3 "),
            "duplicate finances": log.replace("FIN 3 ", "FIN 2 "),
            "wrong profit": log.replace("profit=100", "profit=101", 1),
            "missing ledger": log.split("LEDGER")[0],
            "failed ledger": log.replace("LEDGER PASS", "LEDGER FAIL"),
            "wrong count": log.replace("7 days checked", "6 days checked"),
            "short run": game_log(6),
        }
        for case, text in cases.items():
            with self.subTest(case=case), self.assertRaises(ValueError):
                self.read(text)


if __name__ == "__main__":
    unittest.main()
