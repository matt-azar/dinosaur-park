#!/usr/bin/env python3
"""Play two scored exercises from scratch. Repeat the paid routes across a save."""
import argparse
import json
from pathlib import Path
import re
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]


def check(condition, message):
    if not condition:
        raise SystemExit(f"Exercise comparison failed. {message}")


def construction(name, improve):
    rows = [{"tick": 0, "action": {"scenario": {"begin": {}}}}]
    if not improve:
        return rows

    def add(action):
        rows.append({"tick": 1, "action": action})

    def building(kind, x, z, rotation):
        add({"build": {"type": kind, "x": x, "z": z, "rotation": rotation}})

    if name == "transit":
        for edit in (
            {"tool": "clear", "x": 136, "z": 24, "width": 6, "depth": 72},
            {"tool": "level", "x": 136, "z": 23, "width": 6, "depth": 74, "amount": 1.8},
            {"tool": "road", "x": 137, "z": 15, "width": 4, "depth": 85},
            {"tool": "path", "x": 135, "z": 22},
            {"tool": "path", "x": 129, "z": 99, "width": 7},
            {"tool": "path", "x": 129, "z": 100},
            {"tool": "path", "x": 135, "z": 97, "depth": 2},
        ):
            add({"edit": [edit]})
        building("bus_depot", 141, 17, 3)
        building("bus_stop", 136, 21, 1)
        building("bus_stop", 136, 96, 1)
    else:
        rows.append({"tick": 0, "action": {"price": {"key": "entrance", "value": 80}}})
        building("guest_office", 97, 14, 3)
        building("drinks_stand", 95, 22, 1)
        building("drinks_stand", 97, 33, 3)
        building("viewing_platform", 95, 26, 1)
        building("viewing_platform", 97, 24, 3)
        building("viewing_platform", 97, 30, 3)
        building("picnic_area", 97, 16, 3)
        add({"edit": [{"tool": "path", "x": 96, "z": 42, "depth": 2}]})
        building("picnic_area", 97, 42, 3)
    return rows


def folder(tmp):
    """Use the form, capturing and rejecting a URL at the SDL boundary."""
    (tmp / "src").symlink_to(ROOT / "src")
    (tmp / "folder.zig").symlink_to(Path(__file__).with_name("win_retry_folder.zig").resolve())
    sdk = Path(subprocess.check_output([ROOT / "src/viewer/setup.sh"], cwd=ROOT, text=True).strip())
    exe = tmp / "folder"
    subprocess.run(["zig", "build-exe", "-j3", "-lc", "-L", sdk / "lib", "-rpath", sdk / "lib",
                    "-lSDL3", "--dep", "park", "--dep", "content", "--dep", "sdl",
                    f"-Mroot={tmp}/folder.zig", "-Mpark=src/kernels/standalone.zig",
                    "-Mcontent=data/root.zig", f"-Msdl={sdk}/sdl.zig", f"-femit-bin={exe}"],
                   cwd=ROOT, check=True)
    profile = tmp / "Café #2% park"
    profile.mkdir()
    subprocess.run([exe, profile, (profile / "designs").as_uri()], check=True)


def fields(report, kind):
    line = next(row for row in report.splitlines() if row.startswith(kind + " "))
    return dict(item.split("=", 1) for item in line.split()[1:])


def original(path, name):
    log = path.read_text()
    match = re.search(rf"^EXERCISE JOURNEY PASS {name} (won|lost) ", log, re.M)
    check(match, f"missing result from {path}")
    sample = [line for line in log.splitlines() if line.startswith("EXERCISE frame ")][-1].split()
    print("Godot", path.name, " ".join(sample[4:]))
    return match.group(1), float(sample[sample.index("rating") + 1])


def play(park, tmp, name, improve):
    def run(*cmd):
        return subprocess.check_output([park, *map(str, cmd)], text=True)
    label = name if improve else f"{name}-base"
    at = tmp / label
    at.mkdir()
    start, plan, end = at / "start", at / "plan.json", at / "end"
    target = (2 if name == "transit" else 3) * 7200 + 20
    run("challenge", name, "--save", start)
    plan.write_text(json.dumps(construction(name, improve)))
    output = run("commands", start, plan, target, "--threads", 1, "--save", end)
    events = [json.loads(line) for line in output.splitlines()]
    check(not any(row["kind"] == "rejected" for row in events), label + " rejected construction")
    outcomes = [r for r in events if r["kind"] in ("scenario_won", "scenario_lost")]
    check(len(outcomes) == 1 and outcomes[0]["detail"] == name, label + " outcome")
    tick = outcomes[0]["tick"]
    scenario = fields(run("scenario", end), "SCENARIO")
    check(scenario["practice"] == "false", label + " was unscored")
    if improve:
        check(scenario["status"] == "won", label + " did not win")
        # Resume while the boardings/reviews are underway, then check both
        # sides of the scoring tick. No state injected into the checkpoint.
        mid = tick * 3 // 4
        first, before, score, final = (at / n for n in ("mid", "before", "score", "final"))
        replay = run("commands", start, plan, mid, "--threads", 4, "--save", first)
        replay += run("events", first, tick-1-mid, "--threads", 4, "--save", before)
        check(fields(run("scenario", before), "SCENARIO")["status"] == "running", label + " early win")
        replay += run("events", before, 1, "--threads", 4, "--save", score)
        check(fields(run("scenario", score), "SCENARIO")["status"] == "won", label + " scoring tick")
        replay += run("events", score, target-tick, "--threads", 4, "--save", final)
        check(output == replay and end.read_bytes() == final.read_bytes(), label + " replay")
        print(run("verify", final).strip())
        if name == "transit":
            line = fields(run("scenario", score), "SCENARIO")
            boarded = sum(r["value"] for r in events if r["kind"] == "boarded" and r["tick"] <= tick)
            stops = {r["value"] for r in events if r["kind"] == "bus_arrival" and r["tick"] <= tick}
            check(len(stops) == 2 and boarded >= 40 and int(line["riders"]) >= 40, "two valleys")
            print("Zig", label, "boardings", boarded, "distinct", line["riders"], "stops", sorted(stops))
        else:
            line = fields(run("visitors", score), "FEEDBACK")
            check(int(line["reviews"]) >= 30 and float(line["stars"]) >= 4, "reviews at success")
            print("Zig", label, "reviews", line["reviews"], "stars", line["stars"], "at success")
    elif name == "transit":
        check(scenario["status"] == "lost" and int(scenario["riders"]) == 0, "zero-rider deadline")
    reviews = fields(run("visitors", end), "FEEDBACK")
    print("Zig", label, "tick", tick, scenario["status"], "reviews at deadline", reviews["reviews"],
          "stars", reviews["stars"], "breakdowns", [(r["tick"], r["detail"]) for r in events
                                                    if r["kind"] == "breakdown"])
    return float(reviews["stars"])


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("park", type=Path)
    parser.add_argument("--reference", type=Path, required=True, help="Directory with win_retry_play.gd logs")
    parser.add_argument("--folder", action="store_true", help="Also test native folder URL delivery")
    args = parser.parse_args()
    with tempfile.TemporaryDirectory(prefix="exercise-pair-") as tmp:
        scratch = Path(tmp)
        if args.folder:
            folder(scratch)
        for name in ("transit", "five_star"):
            before, rating = original(args.reference / f"{name}-base.log", name)
            after, improved = original(args.reference / f"{name}.log", name)
            check(before == "lost" and after == "won", "original exercise baseline and recovery")
            start = play(args.park.resolve(), scratch, name, False)
            end = play(args.park.resolve(), scratch, name, True)
            if name == "five_star":
                check(improved > rating and end > start, "review improvements at the deadline")
                repairs = args.reference / "five_star-repairs.log"
                if repairs.exists():
                    recovered, score = original(repairs, name)
                    paid = re.findall(r"^EXERCISE paid contractors (\d+) at tick (\d+)", repairs.read_text(), re.M)
                    check(recovered == "won" and score > rating and any(int(n) > 0 for n, _ in paid),
                          "original contractor recovery")
                    print("Godot contractors", paid)
        print("EXERCISE PAIRS PASS")


if __name__ == "__main__":
    main()
