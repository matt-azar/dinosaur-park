"""Compare matched hardware runs from tools/standalone/measure.py."""
import argparse
import csv
import math
import sys
from pathlib import Path
from statistics import median

MATCH = ("gpu", "quality", "size", "presentation", "speed", "threads", "warmup_s", "seconds", "save_sha256")
ROUTES = {(island, route) for island in ("reserve", "park") for route in ("overview", "walk")}


def load(paths):
    """Require complete repeats of one build per side. Retain individual routes."""
    runs = {key: [] for key in ROUTES}
    binary = None
    files = set()
    for path in paths:
        source = path.resolve()
        if source in files:
            raise ValueError(f"Repeated results file {source}")
        files.add(source)
        seen = set()
        with path.open(newline="") as stream:
            for row in csv.DictReader(stream):
                key = row["island"], row["route"]
                if key not in runs or key in seen:
                    raise ValueError(f"{path} has a duplicate or unknown route {key}")
                seen.add(key)
                if binary is None:
                    binary = row["binary_sha256"]
                if binary != row["binary_sha256"] or not binary:
                    raise ValueError(f"{path} has inconsistent executable hashes")
                if any(not row[field] for field in MATCH):
                    raise ValueError(f"{path} lacks settings for {key}")
                if row["gpu"].strip().lower() in ("", "unknown"):
                    raise ValueError(f"{path} lacks a GPU name")
                if int(row["dropped_ticks"]) < 0:
                    raise ValueError(f"{path} has a negative dropped tick count")
                for field in ("fps", "low1", "p99_us"):
                    value = float(row[field])
                    if not math.isfinite(value) or value <= 0:
                        raise ValueError(f"{path} has invalid {field} for {key}")
                runs[key].append(row)
        if seen != ROUTES:
            raise ValueError(f"{path} is missing {ROUTES - seen}")
    return runs


def paired(before, after):
    for key in sorted(ROUTES):
        left, right = before[key], after[key]
        if len(left) != len(right) or not left:
            raise ValueError(f"Unequal or empty repeat counts for {key}")
        for field in MATCH:
            if any(row[field] != left[0][field] for row in left + right):
                raise ValueError(f"{key} has mismatched {field}")

        def med(rows, field):
            return median(float(row[field]) for row in rows)

        def drops(rows):
            return sum(int(row["dropped_ticks"]) for row in rows)

        a, b = med(left, "fps"), med(right, "fps")
        yield (*key, len(left), a, b, round(b / a, 3), med(left, "low1"), med(right, "low1"),
               med(left, "p99_us") / 1000, med(right, "p99_us") / 1000, drops(left), drops(right))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--before", type=Path, nargs="+", required=True, metavar="SUMMARY.csv")
    parser.add_argument("--after", type=Path, nargs="+", required=True, metavar="SUMMARY.csv")
    args = parser.parse_args()
    try:
        if set(p.resolve() for p in args.before).intersection(p.resolve() for p in args.after):
            parser.error("Both sides include the same results file")
        rows = list(paired(load(args.before), load(args.after)))
    except (OSError, ValueError, KeyError, TypeError) as err:
        parser.error(str(err))
    if any(row[-2] or row[-1] for row in rows):
        print("Warning: dropped ticks can make frame rates incomparable.", file=sys.stderr)
    writer = csv.writer(sys.stdout)
    writer.writerow(("island", "route", "pairs", "fps_before", "fps_after", "speedup",
                     "low1_before", "low1_after", "p99_ms_before", "p99_ms_after",
                     "dropped_ticks_before", "dropped_ticks_after"))
    writer.writerows(rows)


if __name__ == "__main__":
    main()
