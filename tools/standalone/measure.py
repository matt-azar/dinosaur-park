#!/usr/bin/env python3
"""Measure four live routes in an extracted Linux build using two test saves."""
import argparse
import csv
import fcntl
import hashlib
import os
from pathlib import Path
import re
import subprocess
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


def main():
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("game", type=Path, help="Directory containing DinosaurPark.sh")
    cli.add_argument("scenes", type=Path, help="Directory containing park.save and reserve.save")
    cli.add_argument("output", type=Path, help="New directory for logs, frames and summary.csv")
    cli.add_argument("--quality", required=True, choices=["low", "medium", "high", "ultra"])
    cli.add_argument("--size", help="Optional window size (default 1280x720). Check actual pixels in the results.")
    args = cli.parse_args()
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


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, KeyError, subprocess.SubprocessError) as err:
        raise SystemExit(f"Measurement stopped. Check the last route log. {err}") from None
