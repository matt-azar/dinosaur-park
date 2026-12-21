#!/usr/bin/env python3
"""Drive a paid park through its first Stegosaurus and compare two timelines.

Run from any directory with a freshly built park CLI. The optional Godot log
is the output of reference.py --probe tools/comparison/research_story.gd
--marker 'RESEARCH STORY PROBE PASS'. All saves go in a temporary directory.
"""
import argparse
from collections import Counter
import json
from pathlib import Path
import re
import subprocess
import tempfile


ROOT = Path(__file__).resolve().parents[2]
STUDIES = {
    60: "survey_kestrel", 9500: "embryo_deinonychus",
    29000: "embryo_thescelosaurus", 32000: "embryo_deinosuchus",
    41000: "embryo_stegosaurus",
}
STOPS = [1100, 9419, 12001, 25120, 25767, 41001, 52519, 53449, 53455, 53501, 63000]


def check(condition, reason):
    if not condition:
        raise SystemExit(f"Comparison failed. {reason}")


def plan():
    # Use the same enclosure and viewing platforms as the normal park tests.
    examples = ROOT / "data/examples"
    starter = json.loads((examples / "research.json").read_text())
    jobs = [job for job in starter if job["tick"] == 0
            and job["action"].get("build", {}).get("type") != "rd_workshop"]
    for job in json.loads((examples / "open.json").read_text()):
        if job["action"].get("build", {}).get("type") in {"viewing_platform", "herbivore_feeder"}:
            jobs.append(job)
    for tick in (60, 3000, 6000, 9000, 12000, 16400, 20800):
        for _ in range(2):
            jobs.append(dict(tick=tick, action=dict(expedition="ashfall" if tick < 12000 else "kestrel")))
    for tick, key in STUDIES.items():
        jobs.append(dict(tick=tick, action=dict(study=key)))
    jobs.extend([
        dict(tick=53000, action=dict(incubate=dict(species="stegosaurus"))),
        dict(tick=53500, action=dict(release_hatchling=dict(species="stegosaurus", x=62, z=37))),
        dict(tick=53530, action=dict(build=dict(type="entrance", x=62, z=6))),
    ])
    return sorted(jobs, key=lambda job: job["tick"])


def compare(park, tmp, reference):
    def run(*args):
        return subprocess.check_output([park, *map(str, args)], cwd=ROOT, text=True)

    script = tmp / "orders.json"
    script.write_text(json.dumps(plan()))
    start = tmp / "start"
    run("new", 12345, 128, "--save", start)
    check("SITE id=kestrel open=false" in run("research", start), "Kestrel should be locked")
    end = tmp / "end"
    whole = run("commands", start, script, STOPS[-1], "--threads", 1, "--save", end)
    events = [json.loads(line) for line in whole.splitlines()]
    for event in events:
        check(event["kind"] not in {"rejected", "overflow"}, str(event))
    last = 0
    splits = []
    for tick in STOPS:
        args = ("events", tmp / str(last)) if last else ("commands", start, script)
        splits.append(run(*args, tick - last, "--threads", 4, "--save", tmp / str(tick)))
        last = tick
    check(whole == "".join(splits), "event stream changed after reload")
    check(end.read_bytes() == (tmp / str(last)).read_bytes(), "park changed after reload")
    dig = [e for e in events if e["kind"] == "dig_returned"]
    check(len(dig) == 14 and all(2 <= e["value"] <= 3 for e in dig), "dig returns")
    study = [(e["tick"], e["detail"]) for e in events if e["kind"] == "study_completed"]
    check(study == list(zip([9420, 15981, 31881, 40640, 52520], STUDIES.values())), study)
    rex = [(e["kind"], e["tick"]) for e in events if e["detail"] == "stegosaurus"]
    for event in [("genome_ready", 25768), ("hatchling_ready", 53450), ("hatchling_released", 53500)]:
        check(event in rex, event)
    for tick, state in [(53455, 1), (53501, 0)]:
        check(re.search(rf"^GENOME species=stegosaurus fossils=0 genome=0.500400 hatch=ready waiting={state}$",
                        run("research", tmp / str(tick)), re.M), "waiting hatchling or genome")
    book = Counter()
    for event in events:
        if event["kind"] == "transaction":
            book[event["detail"]] += event["value"]
    ledger = run("finance", end)
    cash = int(re.search(r"^FINANCE .*?cash=(-?\d+)", ledger, re.M)[1])
    check(cash == 250000 + sum(book.values()), book)
    check((book["research"], book["incubation"], book["fossil_sales"]) == (-94000, -11000, 8500), book)
    reviews = int(re.search(r"^FEEDBACK reviews=(\d+)", run("visitors", end), re.M)[1])
    check(reviews > 0, "first review")
    check("living=1 species=1" in run("goals", end), "missing exhibit")
    if reference is not None:
        log = reference.read_text()
        check("RESEARCH STORY PROBE PASS" in log, "Godot probe")
        for tick, key in study:
            check(f"STUDY {tick} {key}\n" in log, f"Godot {key}")
        net = 250000 + book["research"] + book["incubation"] + book["fossil_sales"]
        check(f"PROBE route travel=14 milestone=25768 incubation=53451 release=stegosaurus genome=0.5004 cash={net}" in log, "Godot itinerary")
    print(f"PASS 14 digs, 5 studies, genome 50.04%, {reviews} reviews, {len(STOPS) - 1} restarts")
    print(f"Cash {cash}, all transactions reconciled", dict(book))
    print(run("verify", end).strip())


def compare_questions(park, tmp, log):
    """Compare intent routing separately from park-specific facts."""
    prompts = re.findall(r'^ASK "(.*?)" -> \[(\w+) [-.\d]+[^\]]*\]', log.read_text(), re.M)
    check(len(prompts) == 62, "expected the 0.3.1 ASKTEST question list")
    script = tmp / "ask.json"
    script.write_text(json.dumps([dict(tick=i, action=dict(adviser=dict(ask=dict(text=q))))
                                  for i, (q, _) in enumerate(prompts)]))
    trace = subprocess.check_output([park, "commands", tmp / "start", script, str(len(prompts))],
                                    cwd=ROOT, text=True)
    answers = [e["detail"] for e in map(json.loads, trace.splitlines()) if e["kind"] == "adviser"]
    check(len(answers) == len(prompts), "missing reply")
    differences = [(q, want, have) for (q, want), have in zip(prompts, answers) if want != have]
    check(not differences, differences)
    print(f"PASS {len(answers)} reference prompts routed on a paid park")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("park", type=Path)
    parser.add_argument("--godot-log", type=Path)
    parser.add_argument("--ask-log", type=Path)
    args = parser.parse_args()
    with tempfile.TemporaryDirectory(prefix="research-story-") as folder:
        compare(args.park.resolve(), Path(folder), args.godot_log)
        if args.ask_log:
            compare_questions(args.park.resolve(), Path(folder), args.ask_log)
