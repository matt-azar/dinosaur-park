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
hunter and losses by prey; and the last day of each run. Failed seeds return a nonzero batch status.
Complete days from partial logs count toward daily figures only.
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
PAIR = re.compile(r"\b([a-z_]+)=(-?\d+(?:\.\d+)?)(?=d?\s|/|$)")


def seeds_of(text):
    out = []
    for part in text.split(","):
        match = re.fullmatch(r"(\d+)(?:-(\d+))?", part.strip())
        if not match:
            raise argparse.ArgumentTypeError("use a list of seeds or ascending ranges")
        first, last = int(match[1]), int(match[2] or match[1])
        if last < first:
            raise argparse.ArgumentTypeError("seed ranges must be ascending")
        out.extend(range(first, last + 1))
    if len(set(out)) != len(out):
        raise argparse.ArgumentTypeError("remove duplicate seeds so each run has its own log")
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
    start = time.monotonic()
    with log.open("w") as f:
        try:
            proc = subprocess.run(cmd, stdout=f, stderr=subprocess.STDOUT, env=env, timeout=args.limit)
            failure = f"exit {proc.returncode}" if proc.returncode else ""
        except subprocess.TimeoutExpired:
            failure = f"timeout after {args.limit}s"
        except OSError as exc:
            failure = f"cannot launch Godot ({exc})"
        # Keep the outcome for --summarize, even if the final line was cut short.
        if failure:
            print("\nRUN FAILED", failure, file=f)
    days, issues = parse(log)
    if not issues and len(days) != args.days:
        issue = f"expected days 1-{args.days}, got {len(days)} complete days"
        issues.append(issue)
        with log.open("a") as f:
            print("\nRUN FAILED", issue, file=f)
    return seed, days, issues, time.monotonic() - start


def parse(log):
    """Keep the first complete record for each day. KILLS precedes RESERVE."""
    days, kills, issues = {}, {}, []
    with log.open(errors="replace") as lines:
        for number, line in enumerate(lines, 1):
            if line.startswith("RUN FAILED "):
                issues.append(line[len("RUN FAILED "):].strip())
            elif "SCRIPT ERROR" in line:
                if "script error" not in issues:
                    issues.append("script error")
            elif line.startswith(("RESERVE ", "KILLS ")):
                kind = line.split()[0]
                match = re.match(r"\w+ day=([1-9]\d*)\s", line)
                if not match:
                    issues.append(f"invalid {kind} on line {number}")
                    continue
                day = int(match[1])
                records = kills if kind == "KILLS" else days
                if day in records:
                    issues.append(f"duplicate {kind} day {day}")
                    continue
                if kind == "KILLS":
                    fields = line[match.end():].split()
                    if not all(re.fullmatch(r"(kill|lost)_[a-z_]+=\d+", field) for field in fields):
                        issues.append(f"invalid KILLS on line {number}")
                        continue
                    kills[day] = {k: int(v) for k, v in PAIR.findall(line) if k != "day"}
                    continue
                head = re.sub(r"\(.*?\)", "", line.rsplit("|", 1)[0])
                row = {k: float(v) for k, v in PAIR.findall(head)}
                if not all(k in row for k in COUNTS) or not re.search(r"\| \d+s\s*$", line):
                    issues.append(f"incomplete RESERVE on line {number}")
                    continue
                days[day] = row
    for day in kills.keys() - days.keys():
        issues.append(f"KILLS without RESERVE for day {day}")
    for day, row in days.items():
        if day in kills:
            row["kills"] = kills[day]
        else:
            issues.append(f"missing KILLS for day {day}")
    if not days:
        issues.append("no complete days")
    elif len(days) != max(days):
        issues.append("missing days")
    return days, issues


COUNTS = ["herb", "carn", "stock", "born", "died", "eggs", "prey"]
SPECIES_KEYS = ["edmo", "dein", "thes", "tric", "steg", "allo", "anky", "croc", "quet", "brac", "spin", "tyra"]


def whole_run_stats(md, runs, present):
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
            total.update(r["kills"])
    kills = sorted((k for k in total if k.startswith("kill_")), key=lambda k: -total[k])
    lost = sorted((k for k in total if k.startswith("lost_")), key=lambda k: -total[k])
    md.append("Hunters: " + (", ".join(f"{k[5:]} {total[k] / len(runs):.1f}" for k in kills) or "none"))
    md.append("\nPrey: " + (", ".join(f"{k[5:]} {total[k] / len(runs):.1f}" for k in lost) or "none"))


def summarize(out, results):
    runs = {seed: days for seed, (days, _) in results.items() if days}
    last = max((max(days) for days in runs.values()), default=0)
    md = [f"# Reserve runs through day {last}" if last else "# Reserve runs", ""]
    target = max((len(days) for days, issues in results.values() if not issues), default=0)
    complete = {}
    for seed, (days, issues) in results.items():
        if not issues and len(days) < target:
            issues = [f"ends on day {len(days)} of {target}"]
        if issues:
            md.append(f"- Incomplete seed {seed}: " + ", ".join(issues))
        else:
            complete[seed] = days
    if not runs:
        md.append("No complete RESERVE days found.")
    if md[-1]:
        md.append("")
    md.append(f"Daily figures use available days. {len(complete)} of {len(results)} runs qualified for whole-run figures.\n")
    keys = COUNTS.copy()
    present = [k for k in SPECIES_KEYS if any(k in r for d in runs.values() for r in d.values())]
    keys += present
    # Per day: mean (lowest-highest) across seeds.
    md.append("## By day (mean, lowest to highest across seeds)\n")
    md.append("| day | runs | " + " | ".join(keys) + " |")
    md.append("|---" * (len(keys) + 2) + "|")
    rows_csv = []
    for day in sorted({day for d in runs.values() for day in d}):
        cells = []
        for k in keys:
            vals = [d[day][k] for d in runs.values() if day in d and k in d[day]]
            if not vals:
                cells.append("")
                continue
            m = statistics.mean(vals)
            rows_csv.append({"day": day, "key": k, "mean": round(m, 2), "low": min(vals), "high": max(vals), "runs": len(vals)})
            cells.append(f"{m:.0f}" if min(vals) == max(vals) else f"{m:.0f} ({min(vals):.0f}-{max(vals):.0f})")
        md.append(f"| {day} | {sum(day in d for d in runs.values())} | " + " | ".join(cells) + " |")
    if complete:
        whole_run_stats(md, complete, present)
    # Each run's last day.
    md.append("\n## Last day of each run\n")
    md.append("| seed | day | " + " | ".join(keys) + " |")
    md.append("|---" * (len(keys) + 2) + "|")
    for s, d in runs.items():
        day = max(d)
        md.append(f"| {s} | {day} | " + " | ".join(f"{d[day][k]:.0f}" if k in d[day] else "" for k in keys) + " |")
    text = "\n".join(md) + "\n"
    (out / "summary.md").write_text(text)
    with open(out / "days.csv", "w", newline="") as f:
        w = csv.DictWriter(f, ["day", "key", "mean", "low", "high", "runs"])
        w.writeheader()
        w.writerows(rows_csv)
    print(text)
    return int(not complete or len(complete) != len(results))


def main():
    argv = sys.argv[1:]
    extra = []
    if "--" in argv:
        i = argv.index("--")
        argv, extra = argv[:i], argv[i + 1:]
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--days", type=int, default=40)
    ap.add_argument("--seeds", type=seeds_of, default="1-4", help="random seeds (--rng), e.g. 1,2,3 or 1-8")
    ap.add_argument("--island", type=int, default=7, help="island seed (--seed)")
    ap.add_argument("--speed", type=int, default=8)
    ap.add_argument("-j", "--jobs", type=int, default=os.cpu_count() or 4)
    ap.add_argument("--out", type=Path, default=Path(os.environ.get("TMPDIR", "/tmp")) / "dinopark-reserve")
    ap.add_argument("--godot", default="godot")
    ap.add_argument("--limit", type=int, default=6 * 3600, help="seconds before a run is stopped")
    ap.add_argument("--summarize", type=Path, help="only summarize the logs in this folder")
    args = ap.parse_args(argv)
    if args.summarize:
        if not args.summarize.is_dir():
            ap.error("--summarize needs an existing directory")
        logs = {int(p.stem[3:]): p for p in args.summarize.glob("rng*.log")
                if re.fullmatch(r"rng(0|[1-9]\d*)", p.stem) and p.is_file()}
        return summarize(args.summarize, {s: parse(logs[s]) for s in sorted(logs)})
    if min(args.days, args.jobs, args.limit) < 1:
        ap.error("--days, --jobs and --limit must be positive")
    seeds = args.seeds
    args.out = args.out.resolve()
    args.out.mkdir(parents=True, exist_ok=True)
    print(f"Seeds: {len(seeds)}. Days: {args.days}. Parallel jobs: {min(args.jobs, len(seeds))}. Logs: {args.out}", flush=True)
    t0 = time.monotonic()
    results = {}
    with ThreadPoolExecutor(args.jobs) as ex:
        for seed, days, issues, secs in ex.map(lambda s: run_one(s, args, extra, args.out), seeds):
            results[seed] = days, issues
            elapsed = f"{secs:.1f} s" if secs < 60 else f"{secs / 60:.1f} min"
            print(f"{'FAIL' if issues else 'done'} seed {seed}: {len(days)} day{'s' if len(days) != 1 else ''} in {elapsed}"
                  + (", " + ", ".join(issues) if issues else ""), flush=True)
    print(f"All runs in {(time.monotonic() - t0) / 60:.1f} min.\n")
    status = summarize(args.out, results)
    print(f"Written: {args.out / 'summary.md'}, {args.out / 'days.csv'}")
    return status


if __name__ == "__main__":
    sys.exit(main())
