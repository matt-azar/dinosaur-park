#!/usr/bin/env python3
"""Compare the first seven closed days of paid --scratch --fin --simtest logs.

    python3 tools/test/starter_economy.py /tmp/starter/*.log

Exit 1 for invalid evidence. A park losing money is a measurement, not a
broken test. See docs/concepts/park.md for the run command and assumptions.
"""
import argparse
from dataclasses import dataclass
import json
from pathlib import Path
import re
import statistics
import sys


@dataclass(frozen=True)
class Day:
    day: int
    income: int
    costs: int
    profit: int
    upkeep: int
    transport: int
    investment: int
    net: int


def categories():
    # Read the categories that Game._end_of_day uses, including Staff rent.
    source = (Path(__file__).resolve().parents[2] / "scripts/game.gd").read_text()
    for name in ("INCOME_CATEGORIES", "RUNNING_CATEGORIES"):
        match = re.search(rf"^const {name}\b[^=]*=\s*(\[[^\]]*\])", source, re.M)
        if not match:
            raise ValueError(f"cannot find Game.{name}")
        yield json.loads(match[1])


def read_run(path):
    text = path.read_text()
    starters = re.findall(r"^SCRATCH starter park cost \$(\d+)$", text, re.M)
    if len(starters) != 1:
        raise ValueError("expected one paid starter run")
    ledger = re.findall(r"^LEDGER (.*)$", text, re.M)
    passed = re.fullmatch(r"PASS \((\d+) days checked\)", ledger[0]) if len(ledger) == 1 else None
    if not passed or int(passed[1]) < 7 or "SCRIPT ERROR" in text:
        raise ValueError("need a clean LEDGER PASS covering at least seven days")
    count = int(passed[1])
    recorded = []
    pending = None
    for line in text.splitlines():
        if line.startswith("DAY "):
            match = re.match(r"DAY (\d+) money=-?\d+ profit=(-?\d+)\b", line)
            if not match or pending:
                raise ValueError("missing or malformed daily report")
            pending = (int(match[1]) - 1, int(match[2]))
        elif line.startswith("FIN "):
            match = re.fullmatch(r"FIN (\d+) peak=\d+ (.+)", line)
            if not match or not pending or int(match[1]) != pending[0]:
                raise ValueError("FIN does not match the preceding DAY")
            # Category names can contain spaces, e.g. Food & drink.
            fields = re.findall(r"([^=]+)=(-?\d+)(?: |$)", match[2])
            amounts = {key: int(amount) for key, amount in fields}
            if len(amounts) != len(fields) or " ".join(f"{k}={v}" for k, v in fields) != match[2]:
                raise ValueError(f"invalid categories on day {pending[0]}")
            recorded.append((*pending, amounts))
            pending = None
    # At shutdown main.gd reports yesterday again. Cash and current guests
    # can change in the meantime, but yesterday's books must match exactly.
    if len(recorded) == count + 1 and recorded[-1] == recorded[-2]:
        recorded.pop()
    if pending or len(recorded) != count:
        raise ValueError("ledger day count disagrees with DAY/FIN records")

    revenue, running = categories()
    rows = []
    net = 0
    for expected, (day, profit, amounts) in enumerate(recorded, 1):
        income = sum(amounts.get(k, 0) for k in revenue)
        costs = -sum(amounts.get(k, 0) for k in running)
        if day != expected or profit != income - costs:
            raise ValueError(f"day {expected} out of sequence or profit disagrees with FIN")
        # The initial SCRATCH price is already part of Construction.
        if day == 1 and -amounts.get("Construction", 0) < int(starters[0]):
            raise ValueError("day one missing initial construction spending")
        investment = -sum(amounts.get(k, 0) for k in ("Construction", "Dinosaurs", "Research"))
        net += profit - investment
        rows.append(Day(day, income, costs, profit, -amounts.get("Upkeep", 0),
                        -amounts.get("Staff transport", 0), investment, net))
    return rows[:7]


def report(runs):
    print("# Paid starter, first week (dollars)\n")
    print("| Run | Day 3 income | Day 3 costs | Day 3 profit | Day 3 upkeep | Day 3 transport | Week profit | Investment | Week net |")
    print("|---|---:|---:|---:|---:|---:|---:|---:|---:|")
    for name, rows in runs.items():
        third = rows[2]
        print(f"| {name} | {third.income:,} | {third.costs:,} | {third.profit:,} | {third.upkeep:,} | {third.transport:,} | "
              f"{sum(r.profit for r in rows):,} | {sum(r.investment for r in rows):,} | {rows[-1].net:,} |")
    print("\n## Daily means across runs, rounded to dollars\n")
    print("| Day | Income | Running costs | Upkeep | Staff transport | Profit | Investment | Cumulative net |")
    print("|---:|---:|---:|---:|---:|---:|---:|---:|")
    for day, samples in enumerate(zip(*runs.values()), 1):
        means = [statistics.mean(getattr(row, key) for row in samples)
                 for key in ("income", "costs", "upkeep", "transport", "profit", "investment", "net")]
        print(f"| {day} | " + " | ".join(f"{value:,.0f}" for value in means) + " |")
    profitable = sum(rows[2].profit > 0 for rows in runs.values())
    repaid = sum(rows[-1].net >= 0 for rows in runs.values())
    print(f"\n{profitable} of {len(runs)} profitable on day three. "
          f"{repaid} of {len(runs)} recovered investment at the end of day seven.")
    still_short = sum(rows[2].profit + rows[2].transport < 0 for rows in runs.values())
    print(f"Holding everything else fixed, {still_short} of {len(runs)} would still lose money "
          "on day three without staff transport charges.")
    print("Running costs include upkeep and staff transport. Net excludes rewards and subtracts "
          "construction, dinosaurs and research from operating profit.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("logs", nargs="+", type=Path)
    args = parser.parse_args()
    runs = {}
    for path in args.logs:
        if path.stem in runs:
            parser.error(f"duplicate run name {path.stem}")
        try:
            runs[path.stem] = read_run(path)
        except (OSError, ValueError) as exc:
            sys.exit(f"{path}: {exc}")
    report(runs)


if __name__ == "__main__":
    main()
