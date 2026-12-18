#!/usr/bin/env python3
"""Exercise a paid park twice and trace one complete family visit.

Pass a fresh park executable and the reference.py log from open_operate.gd.
The reference measures prices and campaign costs separately. It has its own
random stream, so the event-by-event replay comparison is between Zig runs.
"""
import argparse
from collections import Counter
from pathlib import Path
import json
import re
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]
END = 86500


def check(ok, reason):
    if not ok:
        raise SystemExit(f"Comparison failed. {reason}")


def orders():
    examples = ROOT / "data/examples"
    rows = json.loads((examples / "park.json").read_text())
    rows.extend(r for r in json.loads((examples / "year.json").read_text()) if r["tick"] <= 60800)
    for tick, action in [
        (1, {"borrow": 10000}), (70, {"repay": 10000}),
        (780, {"price": {"key": "entrance", "value": 301}}),
        (2345, {"price": {"key": "souvenir_shop/plush", "value": 45}}),
        (42000, {"price": {"key": "souvenir_shop/tshirt", "value": 24}}),
        (43250, {"marketing": {"campaign": {"audience": "wealthy", "days": 3}}}),
        (49900, {"marketing": {"mascot": "edmontosaurus"}}),
        (77550, {"open": False}),
    ]:
        rows.append({"tick": tick, "action": action})
    return sorted(rows, key=lambda r: r["tick"])


def records(text, label):
    return [dict(field.split("=", 1) for field in line.split()[1:])
            for line in text.splitlines() if line.startswith(label + " ")]


def reference_visit(path):
    """Read 0.3.1 guest_trace_test.gd's actual Showcase trace, not synthetic events."""
    text = path.read_text()
    check("GUESTTRACE PASS" in text, "incomplete original family trace")
    header = next(row.split("\t") for row in text.splitlines() if row.startswith("FIELDS\t"))
    members = {}
    for line in text.splitlines():
        if not line.startswith("VISIT\t"):
            continue
        row = dict(zip(header, line.split("\t"), strict=True))
        check(row["party"] == "family" and (row["party_size"] == "3" or (row["party_size"] == "0" and row["exit"] == "true")), "original party changed")
        members.setdefault(row["id"], []).append(row)
    check(len(members) == 3, "expected three original family members")
    bills, tastes = [], []
    total_samples = 0
    for guest, rows in members.items():
        start, exit_row = rows[0], rows[-1]
        total_samples += len(rows)
        check((start["tick"], exit_row["state"], exit_row["tick"]) == ("176", "LEAVE", "14894"),
              f"original guest {guest} missed a gate")
        bill = json.loads(exit_row["spent"])
        bills.append(bill)
        tastes.append(round(float(exit_row["happiness"]), 4))
        check(json.loads(exit_row["seen"]) and json.loads(exit_row["thoughts"]),
              f"no original memories for {guest}")
        check(all(row["needs"] for row in rows), f"no original needs for {guest}")
        if guest == exit_row["leader"]:
            first, waits = None, []
            for row in rows:
                if row["state"] == "QUEUE":
                    if first is None:
                        first = int(row["tick"])
                elif first is not None:
                    waits.append(int(row["tick"]) - first)
                    first = None
            print("Godot queue durations in ticks", waits,
                  "need stops", exit_row["need_stops"], "impulse stops", exit_row["impulse_stops"])
    check(sum(b["Ticket"] for b in bills) == 750, "unexpected Showcase fares")
    check(sum(b.get("Food & drink", 0) + b.get("Resort", 0) for b in bills) == 2109 - 7,
          "original family spending does not balance")
    print("Godot", total_samples, "samples, family receipts", bills, "last happiness", tastes)


def compare(args, tmp):
    def run(*cmd):
        return subprocess.check_output([str(args.park), *map(str, cmd)], text=True)
    if args.guest_trace:
        reference_visit(args.guest_trace)
    reference = args.godot_log.read_text()
    check("OPEN OPERATE PROBE PASS" in reference, "missing reference probe result")
    tariffs = {"adult": 301}
    for age, share in [("Child", "0.5"), ("Senior", "0.75")]:
        match = re.search(rf"^OPEN ticket {age} {re.escape(share)} (\d+)$", reference, re.M)
        check(match, f"missing {age} reference price")
        tariffs[age.lower()] = int(match[1])
    costs = dict(re.findall(r"^OPEN launch (\w+) (\d+)$", reference, re.M))
    plan = tmp / "plan.json"
    plan.write_text(json.dumps(orders()))
    start, final = tmp / "start", tmp / "final"
    run("new", 12345, 128, "--mode", "park", "--save", start)
    uninterrupted = run("commands", start, plan, END, "--threads", 1, "--save", final)
    events = list(map(json.loads, uninterrupted.splitlines()))
    for event in events:
        check(event["kind"] not in {"rejected", "overflow", "hatch_failed"}, event)
    first = next(r for r in events if r["kind"] == "admitted" and r["detail"] == "family")
    family = [r for r in events if r["subject"] == first["subject"] and
              r["kind"] in {"admitted", "sighting", "queue_entered", "queue_left", "service", "departed"}]
    check(family[-1]["kind"] == "departed" and family[-1]["value"] == first["value"], "family exit")
    stops = {2, 71, 781, 2346, 42001, 43201, 43251, 49901, 57001, 60001, 77551, END}
    stops.update(range(7200, END, 7200))
    stops.update(r["tick"] for r in family)
    stops.update(r["tick"] - 1 for r in family if r["kind"] == "departed")
    previous, last, streams = start, 0, []
    members = set()
    tabs, waits, queued = [], [], {}
    for row in family:
        key = (row["value"], row["detail"])
        if row["kind"] == "queue_entered":
            queued[key] = row["tick"]
        if row["kind"] in {"queue_left", "service"} and key in queued:
            waits.append(row["tick"] - queued.pop(key))
    seen = set()
    high_water = 0
    busiest = 0
    prior_reviews = 0
    for tick in sorted(stops):
        save = tmp / str(tick)
        cmd = ("commands", previous, plan) if not last else ("events", previous)
        streams.append(run(*cmd, tick-last, "--threads", 4, "--save", save))
        if last:
            previous.unlink()
        previous, last = save, tick
        visitors = run("visitors", save)
        people = records(visitors, "GUEST")
        reviews = [r for r in records(visitors, "REVIEW") if r["safety_weight"] == "false"]
        total = records(visitors, "TOTAL")[0]
        market = records(visitors, "MARKETING")[0]
        book = run("finance", save)
        balance = records(book, "FINANCE")[0]
        ledger = records(book, "LIFETIME")[0]
        check(int(balance["cash"]) == 250000 + int(ledger["net"]), f"cash at {tick}")
        check(int(total["admissions"]) == len(people) + int(total["departures"]), f"turnover at {tick}")
        live_mix = Counter(person["taste"] for person in people)
        past_mix = Counter(review["taste"] for review in reviews)
        tastes = records(visitors, "TASTE")
        check(len(tastes) == 4, "missing taste breakdown")
        for row in tastes:
            taste = row["name"]
            check(int(row["present"]) == live_mix[taste], f"live count for {taste} at {tick}")
            percent = live_mix[taste] * 100 / max(1, len(people))
            check(abs(float(row["percent"]) - percent) <= 0.5000001, f"live share for {taste} at {tick}")
            check(int(row["guests"]) == past_mix[taste], f"exit count for {taste} at {tick}")
        for row in records(visitors, "CAMPAIGN"):
            check(row["cost"] == costs[row["audience"]], f"campaign at {tick}")
        if tick == 2:
            check(int(balance["debt"]) == 10000, "loan failed")
        if tick == 71:
            check(int(balance["debt"]) == 0, "repayment failed")
        if tick in {57001, 77551}:
            check(records(visitors, "VISITORS")[0]["open"] == "false", f"closure at {tick}")
        if tick == 60001:
            check(records(visitors, "VISITORS")[0]["open"] == "true", "reopening")
        if first["tick"] <= tick < family[-1]["tick"]:
            leader = next(r for r in people if int(r["slot"]) == first["subject"]["index"]
                          and int(r["generation"]) == first["subject"]["generation"])
            party = next(p for p in records(visitors, "PARTY") if p["id"] == leader["party"])
            group = [r for r in people if r["party"] == leader["party"]]
            current = {(r["slot"], r["generation"]) for r in group}
            check(not members or current == members, f"membership at {tick}")
            members = current
            check(len(group) == first["value"], f"family size at {tick}")
            tabs = sorted((r["age"], r["taste"], int(r["ticket"]), int(r["spent"])) for r in group)
            for person in group:
                check(int(person["ticket"]) == tariffs[person["age"]], f"ticket at {tick}")
                for need in ("hunger", "thirst", "energy", "bladder", "rating"):
                    check(0 <= float(person[need]) <= 1, f"{need} at {tick}")
                if int(person["shows"]):
                    seen.add(person["slot"])
            check(sum(t[3] for t in tabs) == int(party["budget"])-int(party["purse"]), f"purse at {tick}")
            if args.trace:
                print(tick, party, group)
        if tick == family[-1]["tick"]:
            last_reviews = reviews[-len(tabs):]
            check(sorted((r["age"], r["taste"], int(r["ticket"]), int(r["spent"]))
                         for r in last_reviews) == tabs, "individual review receipts")
            print("Family receipts", tabs, "last reviews", [(r["rating"], r["primary"]) for r in last_reviews])
        summary = records(visitors, "VISITORS")[0]
        high_water = max(high_water, int(summary["litter"]))
        busiest = max(busiest, len(people))
        if args.trace or tick % 7200 == 0:
            print("Tick", tick, "cash", balance["cash"], "visiting", len(people), "reputation",
                  market["reputation"], "litter", summary["litter"], "rating", summary["rating"])
        if tick % 7200 == 0:
            print("Day", tick // 7200, "new reviews", len(reviews) - prior_reviews,
                  "live", Counter(p["taste"] for p in people),
                  "departed", Counter(p["taste"] for p in reviews[prior_reviews:]))
            prior_reviews = len(reviews)
    check("".join(streams) == uninterrupted and final.read_bytes() == previous.read_bytes(), "replay mismatch")
    check(seen and waits, "family show or queue absent")
    check(not people and int(total["departures"]) == len(reviews), "unsettled visits")
    check(sum(int(r["ticket"]) for r in reviews) == int(ledger["tickets"]), "ticket receipts")
    staff = int(records(run("operations", final), "SERVICES")[0]["outing_sales"])
    spending = sum(int(r["spent"]) for r in reviews)
    check(spending + staff == int(total["spent"]), "counter revenue")
    for key in ("food", "souvenirs", "tours"):
        check(int(ledger.get(key, 0)) > 0, key)
    print("Guest spending", spending, "employee spending", staff, "tickets", ledger["tickets"])
    print("Family stops", Counter(r["kind"] for r in family), "wait ticks", waits, "saw shows", len(seen))
    print("Peak sampled visits", busiest, "peak sampled litter", high_water, "recorded drops", total["littered"])
    print("Review mix", Counter(r["taste"] for r in reviews))
    print(run("verify", final).strip())
    print(f"PASS {len(reviews)} reviews, {len(stops)-1} restarts and 12 closes")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("park", type=Path)
    parser.add_argument("--godot-log", type=Path, required=True)
    parser.add_argument("--trace", action="store_true")
    parser.add_argument("--guest-trace", type=Path,
                        help="Godot --showcase --deterministic --nodraw --guesttrace=2896,2897,2898 output")
    with tempfile.TemporaryDirectory() as directory:
        compare(parser.parse_args(), Path(directory))
