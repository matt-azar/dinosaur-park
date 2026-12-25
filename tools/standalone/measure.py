#!/usr/bin/env python3
"""Measure four live routes in an extracted Linux build using two test saves."""
import argparse
import csv
import fcntl
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile


def digest(path):
    with path.open("rb") as src:
        return hashlib.file_digest(src, "sha256").hexdigest()


def summarize(stem, island, route, quality):
    log = stem.with_suffix(".log").read_text(errors="replace").splitlines()

    def line(prefix):
        matches = [row for row in log if row.startswith(prefix)]
        if len(matches) != 1:
            raise ValueError(f"{stem}: expected one {prefix.strip()} line")
        return matches[0][len(prefix):]

    def fields(prefix):
        return dict(re.findall(r"(\w+)=([^ ]+)", line(prefix)))

    load = fields("LOAD ")
    population = fields("LIVE load ")
    metric, target = ("guests", "1000") if island == "park" else ("animals", "1500")
    if (load["quality"].lower() != quality or load["speed"] != "4" or
            population[metric] != target or fields("MODELS ")["failed"] != "0"):
        raise ValueError(f"{stem}: unexpected settings, population or missing models")

    # Recompute the tails from every frame. FPS includes the final GPU drain.
    tag = f"BENCH {route} "
    size, mode, _ = line(tag).split(" ", 2)
    stats = fields(tag)
    times = []
    tick = int(fields("LIVE start ")["tick"])
    with stem.with_suffix(".csv").open(newline="") as src:
        for n, row in enumerate(csv.DictReader(src), 1):
            duration = int(row["interval_ns"])
            if (row["route"] != route or int(row["frame"]) != n or int(row["tick"]) < tick or
                    duration < int(row["advance_ns"]) + int(row["draw_submit_ns"])):
                raise ValueError(f"{stem}: inconsistent frame {n}")
            tick = int(row["tick"])
            times.append(duration)
    count = len(times)
    if (not count or count != int(stats["frames"]) or tick != int(fields("LIVE end ")["tick"]) or
            abs(count * 1000 / float(stats["elapsed_ms"]) - float(stats["fps"])) > 0.051 or
            tick - int(fields("LIVE start ")["tick"]) != int(stats["ticks"])):
        raise ValueError(f"{stem}: incomplete run")
    times.sort()
    tail = max(1, count // 100)
    if (abs(tail * 1e9 / sum(times[-tail:]) - float(stats["low1"])) > 0.0051 or
            sum(t > 33_000_000 for t in times) != int(stats["over33ms"]) or
            times[-1] // 1000 != int(stats["worst_us"]) or
            any(times[count * p // 100] // 1000 != int(stats[f"p{p}_us"]) for p in (50, 95, 99))):
        raise ValueError(f"{stem}: timing summary disagrees with frames")
    return dict(island=island, route=route, size=size, presentation=mode, gpu=line("GPU "),
                **load, **stats, **fields("MEMORY "), **fields(f"MEAN {route} "))


def trace_events(frames):
    """Convert benchmark rows to Chrome trace events on one CPU timeline."""
    end = 0
    yield dict(ph="M", pid=1, tid=1, name="thread_name", args={"name": "Benchmark main thread"})
    yield dict(ph="i", pid=1, tid=1, name="Benchmark frame", ts=0)
    for n, row in enumerate(frames, 1):
        interval = int(row["interval_ns"])
        advance = int(row["advance_ns"])
        draw = int(row["draw_submit_ns"])
        # checkWindow and camera or walking input precede scene.advance.
        leading = interval - advance - draw
        if interval <= 0 or min(leading, advance, draw) < 0:
            raise ValueError(f"Invalid benchmark timings in frame {n}")
        # Accumulate in integer ns. Adjacent B/E events use the same timestamp
        # even for very short stages after several seconds of playback.
        for name, duration in (("Input and camera", leading), ("Advance", advance),
                               ("Draw and submit", draw)):
            if duration:
                yield dict(ph="B", pid=1, tid=1, name=name, ts=end / 1000)
                end += duration
                yield dict(ph="E", pid=1, tid=1, ts=end / 1000)
        counters = {key: int(row[key]) for key in ("tick", "model_calls", "model_triangles", "model_visible")}
        yield dict(ph="C", pid=1, tid=1, name="Scene", ts=end / 1000, args=counters)
        yield dict(ph="i", pid=1, tid=1, name="Benchmark frame", ts=end / 1000)
    if not end:
        raise ValueError("No benchmark frames to export")


def export_tracy(csv_path, importer):
    """Convert an existing benchmark CSV to a sibling .tracy file without running the game."""
    csv_path = Path(csv_path)
    output = csv_path.with_suffix(".tracy")
    with tempfile.TemporaryDirectory(dir=output.parent) as tmp:
        chrome = Path(tmp) / csv_path.with_suffix(".json").name
        trace = Path(tmp) / output.name
        with csv_path.open(newline="") as src, chrome.open("w") as dst:
            json.dump(list(trace_events(csv.DictReader(src))), dst, separators=(",", ":"))
        subprocess.run([importer, chrome, trace], check=True, timeout=120)
        if not trace.stat().st_size:
            raise ValueError(f"Empty Tracy capture for {csv_path}")
        trace.replace(output)
    return output


def main():
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("game", type=Path, help="Directory containing DinosaurPark.sh")
    cli.add_argument("scenes", type=Path, help="Directory containing park.save and reserve.save")
    cli.add_argument("output", type=Path, help="New directory for logs, frames and summary.csv")
    cli.add_argument("--quality", required=True, choices=["low", "medium", "high", "ultra"])
    cli.add_argument("--size", help="Optional window size (default 1280x720). Check actual pixels in the results.")
    cli.add_argument("--tracy", type=Path, metavar="TRACY_IMPORT_CHROME",
                     help="Optional path to tracy-import-chrome. Export a .tracy CPU timeline "
                          "with frame markers and model counts beside each route CSV.")
    args = cli.parse_args()
    turn = Path(__file__).resolve().parents[1] / "turn.sh"
    if not os.environ.get("DINOPARK_HAS_TURN") and turn.exists():
        os.execv(turn, ["turn.sh", sys.executable, *sys.orig_argv[1:]])  # one heavy job at a time
    if args.tracy:
        args.tracy = args.tracy.resolve()
        if not args.tracy.is_file() or not os.access(args.tracy, os.X_OK):
            cli.error(f"Tracy importer is not executable: {args.tracy}")
    launcher = args.game.resolve() / "DinosaurPark.sh"
    binary = digest(launcher.with_name("DinosaurPark.x86_64"))
    inputs = {i: (args.scenes / (i + ".save")).resolve(strict=True) for i in ("park", "reserve")}
    dest = args.output.absolute()
    dest.mkdir(parents=True)
    lock = Path.home() / ".cache/dinopark-agents/gpu.lock"
    lock.parent.mkdir(exist_ok=True, parents=True)
    with tempfile.TemporaryDirectory(prefix="park-measure-") as tmp, (dest / "summary.csv").open("x", newline="") as report:
        env = {k: v for k, v in os.environ.items() if not k.startswith("PARK_") and k != "LD_LIBRARY_PATH"}
        env.update(PARK_PROFILE=tmp, XDG_CACHE_HOME=tmp, XDG_DATA_HOME=tmp, XDG_CONFIG_HOME=tmp)
        writer = None
        for island, path in inputs.items():
            save = digest(path)
            for route in ("overview", "walk"):
                stem = dest / f"{island}-{route}"
                print(f"Measuring {island} {route} on {args.quality}…", flush=True)
                with lock.open("a") as gpu, stem.with_suffix(".log").open("xb") as out:
                    if os.environ.get("DINOPARK_HAS_TURN") != "1":  # a turn holds it already
                        fcntl.flock(gpu, fcntl.LOCK_EX)
                    subprocess.run([launcher, "--benchmark", path, "--quality", args.quality,
                                    *(["--size", args.size] if args.size else []),
                                    "--threads", "4", "--speed", "4",
                                    "--route", route, "--warmup", "4", "--seconds", "12",
                                    "--output", stem.with_suffix(".csv")], cwd=tmp, env=env,
                                   stdout=out, stderr=subprocess.STDOUT, check=True, timeout=240)
                row = summarize(stem, island, route, args.quality)
                row.update(binary_sha256=binary, save_sha256=save)
                if writer is None:
                    writer = csv.DictWriter(report, fieldnames=list(row))
                    writer.writeheader()
                writer.writerow(row)
                report.flush()
                print(f"{row['size']}  {row['fps']} fps  1% low {row['low1']}  "
                      f"over 33 ms {row['over33ms']}  dropped ticks {row['dropped_ticks']}")
    print(dest / "summary.csv")
    if args.tracy:
        for path in sorted(dest.glob("*-*.csv")):
            print(export_tracy(path, args.tracy))


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, KeyError, subprocess.SubprocessError) as err:
        raise SystemExit(f"Measurement stopped. Check the last route log. {err}") from None
