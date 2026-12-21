"""Join measured benchmark intervals, fence samples and Wayland presentation feedback."""
import argparse
from collections import defaultdict
import csv
from pathlib import Path
import re
from statistics import fmean, pstdev
import sys


def samples(path):
    return [list(map(int, line.split())) for line in path.read_text().splitlines()]


def rate(rows):
    if len(rows) < 2 or rows[-1][1] <= rows[0][1]:
        return float("nan")
    return (rows[-1][1] - rows[0][1]) / (rows[-1][0] - rows[0][0])


def load(root):
    if not (root / "frames.csv").is_file() or not (root / "trace").is_file():
        raise ValueError(f"{root}: expected a completed, traced benchmark")
    log = (root / "log").read_text()
    info = dict(re.findall(r"(\w+)=(\d+)", re.search(r"^LOAD (.*)$", log, re.M)[1]))
    pressure = re.search(r"pressure='(\w+)'", log)
    launch = int(re.search(r"^launch (\d+)", log, re.M)[1])
    gpu, reads = samples(root / "gpu"), samples(root / "reads")
    phases, results, drains = defaultdict(list), {}, {}
    clock, offset = None, "-"
    for line in (root / "trace").read_text().splitlines():
        tag, *args = line.split()
        if tag == "mode":
            driver, mode, depth, cap = args
        elif tag == "offset":
            offset = args[0]
        elif tag == "clock":
            clock = int(args[0])
        elif tag == "fields":
            fields = args
        elif tag == "frame":
            row = dict(zip(fields, map(int, args), strict=True))
            phases[row["phase"]].append(row)
        elif tag == "idle":
            phase, serial, duration = map(int, args)
            drains[phase] = serial, duration
        elif tag in ("present", "discard"):
            frame, *feedback = map(int, args)
            if frame in results:
                raise ValueError(f"{root}: duplicate presentation feedback")
            results[frame] = feedback
    with (root / "frames.csv").open() as f:
        benchmark = list(csv.DictReader(f))
    reports = re.findall(r"^BENCH (.*)$", log, re.M)
    if not reports or [text.split()[0] for text in reports] != list(dict.fromkeys(r["route"] for r in benchmark)):
        raise ValueError(f"{root}: route mismatch")
    for i, text in enumerate(reports, 1):
        route, size = text.split()[:2]
        settings = (route, size, info["speed"], driver, mode, depth, cap, offset,
                    pressure[1] if pressure else "-", info["warmup_s"], info["seconds"])
        stats = dict(re.findall(r"(\w+)=([\d.]+)", text))
        rows = phases[2 * i]
        reference = [r for r in benchmark if r["route"] == route]
        if not rows or len(rows) != int(stats["frames"]) or len(rows) != len(reference):
            raise ValueError(f"{root}: benchmark/trace mismatch for {route}")
        if (rows[-1]["id"] != drains[2 * i][0] or
                rows[0]["id"] != drains[2 * i - 1][0] + 1):
            raise ValueError(f"{root}: misplaced idle for {route}")
        previous = None
        for index, (row, ref) in enumerate(zip(rows, reference)):
            if int(ref["frame"]) != index + 1 or row["id"] != rows[0]["id"] + index:
                raise ValueError(f"{root}: missing or reordered frame in {route}")
            row.update({k: int(v) for k, v in ref.items() if k != "route"})
            row["wait"] = row["slot"] + row["image"]
            result = results.get(row["id"])
            row["missing"] = result is None
            row["discard"] = result == []
            if result:
                stamp, refresh, seq, flags = result
                if clock == 1:  # Linux CLOCK_MONOTONIC
                    row["lag"] = stamp - row["start"]
                if previous is not None:
                    row["gap"] = stamp - previous
                    if row["gap"] <= 0:
                        raise ValueError(f"{root}: presentation time did not advance")
                previous = stamp
            elif result is None:
                previous = None
        begin, end = rows[0]["end"], rows[-1]["end"]
        device = [s for s in gpu if begin <= s[0] <= end]
        yield settings, dict(rows=rows, elapsed=float(stats["elapsed_ms"]), dropped=int(stats["dropped_ticks"]),
                             drain=drains[2 * i][1], busy=rate(device),
                             mhz=average([s[2] for s in device if s[2] >= 0]),
                             temp=average([s[3] / 1000 for s in device if s[3] >= 0]),
                             idle_read=rate([s for s in reads if s[0] < launch]),
                             read=rate([s for s in reads if begin <= s[0] <= end]))


def average(values):
    return fmean(values) if values else float("nan")


def summary(runs):
    rows = [row for run in runs for row in run["rows"]]
    slow = sorted(rows, key=lambda r: r["interval_ns"], reverse=True)[:max(1, len(rows) // 100)]
    gaps = sorted(row["gap"] / 1e6 for row in rows if "gap" in row)
    intervals = sorted(r["interval_ns"] / 1e6 for r in rows)

    def ms(key, group=rows):
        return average([r[key] / 1e6 for r in group if key in r])

    def avg(key):
        return fmean(run[key] for run in runs)

    def pct(values, p):
        return values[len(values) * p // 100] if values else float("nan")

    n = len(rows)
    result = dict(frames=n, fps=1000 * n / sum(run["elapsed"] for run in runs),
                  low1=1000 / ms("interval_ns", slow), p95=pct(intervals, 95), p99=pct(intervals, 99),
                  worst=max(intervals), dropped=sum(run["dropped"] for run in runs),
                  busy_pct=100 * avg("busy"), gpu_ms=average(intervals) * avg("busy"),
                  mhz=avg("mhz"), temp=avg("temp"), drain=avg("drain") / 1e6,
                  idle_GBs=avg("idle_read"), reader_GBs=avg("read"),
                  gaps=len(gaps), discarded=sum(r["discard"] for r in rows),
                  missing=sum(r["missing"] for r in rows), shown_fps=1000 / average(gaps),
                  gap_sd=pstdev(gaps) if gaps else float("nan"), gap95=pct(gaps, 95),
                  gap99=pct(gaps, 99), gap_max=max(gaps, default=float("nan")),
                  near30_pct=100 * average([25 <= g < 125 / 3 for g in gaps]),
                  late_pct=100 * average([g >= 125 / 3 for g in gaps]), lag=ms("lag"),
                  lag95=pct(sorted(r["lag"] / 1e6 for r in rows if "lag" in r), 95),
                  tail_textures=sum(r["texels"] > 0 for r in slow),
                  bytes=average([r["bytes"] for r in rows]), max_bytes=max(r["bytes"] for r in rows),
                  textures=sum(r["texels"] > 0 for r in rows), map_max=max(r["map"] for r in rows) / 1e6)
    for key in ("aux", "allocs", "texels"):
        result[key] = sum(r[key] for r in rows)
    for key in ("before", "after", "at_submit"):
        result[key] = average([r[key] for r in rows])
    for key in ("interval_ns", "cpu", "advance_ns", "slot", "image", "encode", "submit",
                "sleep", "map", "creates", "waits"):
        result[key.removesuffix("_ns") + "_ms"] = ms(key)
        result["tail_" + key.removesuffix("_ns") + "_ms"] = ms(key, slow)
    return result


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("paths", type=Path, nargs="+")
    parser.add_argument("--pool", action="store_true", help="group matching modes across runs")
    options = parser.parse_args()
    groups = defaultdict(list)
    for path in options.paths:
        for settings, data in load(path):
            key = ("pooled" if options.pool else path.name, *settings)
            groups[key].append(data)
    writer = csv.writer(sys.stdout, lineterminator="\n")
    for i, (key, group) in enumerate(groups.items()):
        stats = summary(group)
        if not i:
            writer.writerow(["run", "route", "size", "speed", "driver", "mode", "depth", "cap", "phase_ms",
                             "pressure", "warmup_s", "seconds", *stats])
        writer.writerow([*key, *(round(x, 4) for x in stats.values())])
