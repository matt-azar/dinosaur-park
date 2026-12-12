#!/usr/bin/env python3
"""Nature reserve balance runs: several seeds at once, then one summary.

    python3 tools/test/reserve_runs.py --days 40 --seeds 1,2,3,4
    python3 tools/test/reserve_runs.py --days 40 --seeds 1-8 -j 4 --island 7 --out /tmp/runs
    python3 tools/test/reserve_runs.py --summarize /tmp/runs          (only read logs already written)

Each run is `godot --headless -- --reserve --stock --speed=8 --reserverun=DAYS
--rng=SEED --nodraw`: the same game as one `--reserverun`, but nothing is drawn or
posed (--nodraw gives the very same lines, about a quarter faster), and the seeds run
side by side, -j at a time (default: one per CPU core). --island sets the
island (`--seed`, default 7) and anything after `--` goes to the game as it is
(e.g. `-- --livestock=20,16`).

The logs are kept in --out (default $TMPDIR/dinopark-reserve), one per seed, and
the summary is printed and written there as summary.md and days.csv: per day the
mean, lowest and highest across seeds of herbivores, carnivores, livestock and
every species; which species died out in which runs and on what day; kills by
hunter and losses by prey; and the last day of each run.
"""
import argparse
import collections
import csv
import os
import re
import statistics
import subprocess
import sys
import time
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
PAIR = re.compile(r"([a-z_]+)=(-?[0-9.]+)")


def seeds_of(text):
    out = []
    for part in text.split(","):
        if "-" in part:
            a, b = part.split("-")
            out += list(range(int(a), int(b) + 1))
        elif part:
            out.append(int(part))
    return out


def run_one(seed, args, extra, out):
    log = out / f"rng{seed}.log"
    cmd = [args.godot, "--headless", "--path", str(ROOT), "--fixed-fps", "60", "--",
           "--reserve", "--stock", f"--speed={args.speed}", f"--reserverun={args.days}",
           f"--rng={seed}", f"--seed={args.island}", "--nodraw"] + extra
    env = dict(os.environ)
    # A user data folder of its own, so no run touches the player's saves or settings.
    home = out / f".user{seed}"
    for k, sub in (("XDG_DATA_HOME", "data"), ("XDG_CONFIG_HOME", "config"), ("XDG_CACHE_HOME", "cache")):
        env[k] = str(home / sub)
    start = time.time()
    with open(log, "w") as f:
        p = subprocess.run(cmd, stdout=f, stderr=subprocess.STDOUT, env=env, timeout=args.limit)
    days = sum(1 for line in open(log) if line.startswith("RESERVE "))
    errors = sum(1 for line in open(log) if "SCRIPT ERROR" in line)
    return seed, p.returncode, days, errors, time.time() - start


def parse(log):
    """Rows by day: the RESERVE line's figures and the day's KILLS."""
    days = {}
    for line in open(log, errors="replace"):
        if line.startswith("RESERVE "):
            head = re.sub(r"\(.*?\)", "", line.rsplit("|", 1)[0])   # leave out causes and the seconds
            row = {k: float(v) for k, v in PAIR.findall(head)}
            for k, v in re.findall(r"([a-z]+)=([0-9]+)", re.search(r"\((.*?)\)", line).group(1) if "(" in line else ""):
                row["died_" + k] = float(v)
            days.setdefault(int(row["day"]), {}).update(row)
        elif line.startswith("KILLS "):
            d = int(re.search(r"day=(\d+)", line).group(1))
            days.setdefault(d, {})["kills"] = {k: int(float(v)) for k, v in PAIR.findall(line) if k != "day"}
    return days


SPECIES_KEYS = ["edmo", "dein", "thes", "tric", "steg", "allo", "anky", "croc", "quet", "brac", "spin", "tyra"]


def summarize(out, seeds=None):
    logs = sorted(out.glob("rng*.log"), key=lambda p: int(re.sub(r"\D", "", p.stem) or 0))
    if seeds is not None:
        logs = [out / f"rng{s}.log" for s in seeds if (out / f"rng{s}.log").exists()]
    runs = {int(re.sub(r"\D", "", p.stem)): parse(p) for p in logs}
    runs = {s: d for s, d in runs.items() if any("herb" in r for r in d.values())}
    if not runs:
        return "No RESERVE lines in %s.\n" % out
    keys = ["herb", "carn", "stock", "born", "died", "eggs", "prey"]
    present = [k for k in SPECIES_KEYS if any(k in r for d in runs.values() for r in d.values())]
    keys += present
    last = max(max(d) for d in runs.values())
    md = [f"# Reserve runs: {len(runs)} seeds ({', '.join(map(str, runs))}), {last} days\n"]
    # Per day: mean (lowest-highest) across seeds.
    md.append("## By day (mean, lowest to highest across seeds)\n")
    md.append("| day | " + " | ".join(keys) + " |")
    md.append("|---" * (len(keys) + 1) + "|")
    rows_csv = []
    for day in range(1, last + 1):
        cells = []
        for k in keys:
            vals = [d[day][k] for d in runs.values() if day in d and k in d[day]]
            if not vals:
                cells.append("")
                continue
            m = statistics.mean(vals)
            rows_csv.append({"day": day, "key": k, "mean": round(m, 2), "low": min(vals), "high": max(vals), "runs": len(vals)})
            cells.append(f"{m:.0f}" if min(vals) == max(vals) else f"{m:.0f} ({min(vals):.0f}-{max(vals):.0f})")
        md.append(f"| {day} | " + " | ".join(cells) + " |")
    # Extinctions: the first day a species that was there is at 0.
    md.append("\n## Died out\n")
    gone = collections.defaultdict(list)
    for s, d in runs.items():
        for k in present:
            had = False
            for day in sorted(d):
                v = d[day].get(k)
                if v is None:
                    continue
                if v > 0:
                    had = True
                elif had:
                    gone[k].append(f"seed {s} day {day}")
                    break
    md += [f"- {k}: in {len(v)} of {len(runs)} runs ({', '.join(v)})" for k, v in sorted(gone.items())] or ["- none"]
    # Kills and losses over the whole run.
    md.append("\n## Kills by hunter and losses by prey (all days, mean a run)\n")
    total = collections.Counter()
    for d in runs.values():
        for r in d.values():
            total.update(r.get("kills", {}))
    kills = sorted((k for k in total if k.startswith("kill_")), key=lambda k: -total[k])
    lost = sorted((k for k in total if k.startswith("lost_")), key=lambda k: -total[k])
    md.append("Hunters: " + (", ".join(f"{k[5:]} {total[k] / len(runs):.1f}" for k in kills) or "none"))
    md.append("\nPrey: " + (", ".join(f"{k[5:]} {total[k] / len(runs):.1f}" for k in lost) or "none"))
    # Each run's last day.
    md.append("\n## Last day of each run\n")
    md.append("| seed | day | " + " | ".join(keys) + " |")
    md.append("|---" * (len(keys) + 2) + "|")
    for s, d in runs.items():
        day = max(k for k in d if "herb" in d[k])
        md.append(f"| {s} | {day} | " + " | ".join(f"{d[day].get(k, 0):.0f}" for k in keys) + " |")
    text = "\n".join(md) + "\n"
    (out / "summary.md").write_text(text)
    with open(out / "days.csv", "w", newline="") as f:
        w = csv.DictWriter(f, ["day", "key", "mean", "low", "high", "runs"])
        w.writeheader()
        w.writerows(rows_csv)
    return text


def main():
    argv = sys.argv[1:]
    extra = []
    if "--" in argv:
        i = argv.index("--")
        argv, extra = argv[:i], argv[i + 1:]
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--days", type=int, default=40)
    ap.add_argument("--seeds", default="1-4", help="random seeds (--rng), e.g. 1,2,3 or 1-8")
    ap.add_argument("--island", type=int, default=7, help="island seed (--seed)")
    ap.add_argument("--speed", type=int, default=8)
    ap.add_argument("-j", "--jobs", type=int, default=os.cpu_count() or 4)
    ap.add_argument("--out", type=Path, default=Path(os.environ.get("TMPDIR", "/tmp")) / "dinopark-reserve")
    ap.add_argument("--godot", default="godot")
    ap.add_argument("--limit", type=int, default=6 * 3600, help="seconds before a run is stopped")
    ap.add_argument("--summarize", type=Path, help="only summarize the logs in this folder")
    args = ap.parse_args(argv)
    if args.summarize:
        print(summarize(args.summarize))
        return 0
    seeds = seeds_of(args.seeds)
    args.out.mkdir(parents=True, exist_ok=True)
    print(f"{len(seeds)} runs of {args.days} days, {args.jobs} at a time. Logs: {args.out}", flush=True)
    t0 = time.time()
    bad = 0
    with ThreadPoolExecutor(args.jobs) as ex:
        for seed, code, days, errors, secs in ex.map(lambda s: run_one(s, args, extra, args.out), seeds):
            ok = code == 0 and days >= args.days and errors == 0
            bad += not ok
            print(f"{'done' if ok else 'FAIL'} seed {seed}: {days} days in {secs / 60:.1f} min"
                  + (f", exit {code}" if code else "") + (f", {errors} script errors" if errors else ""), flush=True)
    print(f"All runs in {(time.time() - t0) / 60:.1f} min.\n")
    print(summarize(args.out, seeds))
    print(f"Written: {args.out / 'summary.md'}, {args.out / 'days.csv'}")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
