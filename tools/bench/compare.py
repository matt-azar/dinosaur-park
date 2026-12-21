#!/usr/bin/env python3
"""Side-by-side table of two builds' fixed benchmark runs (tools/bench/compare.sh).

    compare.py OUT_DIR

OUT_DIR holds runs.tsv (park, label, repeat, run directory) and one directory
per run with the benchmark's report.csv and report.txt. Prints, per park and
preset, every figure for build A and build B and the change, then the mean
frame time of each shot. Frames from the repeats of one build are pooled.
"spread" is the largest difference between two repeats of the same build, in
percent of their mean frame time: a change smaller than it is noise.
"""
import csv
import os
import re
import sys
from collections import OrderedDict

SHOTS = ["overview", "exhibit", "sweep", "low", "horizon", "walk"]


def load(run_dir):
    rows = []
    with open(os.path.join(run_dir, "report.csv"), newline="") as f:
        for r in csv.DictReader(f):
            rows.append(r)
    state = ""
    first = ""
    with open(os.path.join(run_dir, "report.txt")) as f:
        for line in f:
            if line.startswith("End state:"):
                state = line.split(":", 1)[1].strip()
            m = re.match(r"First time into first person.*slowest frame ([0-9.]+) ms", line)
            if m:
                first = float(m.group(1))
    return rows, state, first


def q(vals, p):
    if not vals:
        return 0.0
    s = sorted(vals)
    return s[min(len(s) - 1, int(len(s) * p))]


def stats(rows):
    ms = [float(r["ms"]) for r in rows]
    if not ms:
        return None
    n = len(ms)
    s = sorted(ms)
    worst = s[int(n * 0.99):]
    mean = sum(ms) / n

    def avg(key):
        return sum(float(r[key]) for r in rows) / n

    return OrderedDict([
        ("Frames", n),
        ("Average fps", 1000.0 / mean),
        ("1% low fps", len(worst) * 1000.0 / max(sum(worst), 1e-6)),
        ("Frame ms, mean", mean),
        ("Frame ms, median", q(ms, 0.5)),
        ("Frame ms, p95", q(ms, 0.95)),
        ("Frame ms, p99", q(ms, 0.99)),
        ("Frame ms, max", s[-1]),
        ("GPU ms", avg("gpu_ms")),
        ("Render CPU ms", avg("cpu_ms")),
        ("Zig sim ms", avg("zig_sim_ms")),
        ("Zig draw ms", avg("zig_draw_ms")),
        ("Draw calls", avg("draws")),
        ("Triangles (k)", avg("tris") / 1000.0),
    ])


# Lower is better for these; higher for fps.
HIGHER_BETTER = {"Average fps", "1% low fps"}
NO_VERDICT = {"Frames", "Draw calls", "Triangles (k)"}


def fmt(v):
    if isinstance(v, int):
        return f"{v:d}"
    return f"{v:.2f}" if abs(v) < 100 else f"{v:.1f}"


def change(name, a, b, noise=0.0):
    if a == 0:
        return ""
    pct = (b - a) / a * 100.0
    if name in NO_VERDICT or abs(pct) < 0.05:
        return f"{pct:+.1f}%"
    if abs(pct) <= noise:
        return f"{pct:+.1f}% (within noise)"
    better = (pct > 0) == (name in HIGHER_BETTER)
    return f"{pct:+.1f}% {'better' if better else 'worse'}"


def main():
    out = sys.argv[1]
    runs = []
    with open(os.path.join(out, "runs.tsv")) as f:
        for line in f:
            park, label, rep, d = line.rstrip("\n").split("\t")
            if os.path.exists(os.path.join(d, "report.csv")):
                runs.append((park, label, int(rep), d))
            else:
                print(f"missing result: {d} (see its game.log)")
    labels = []
    for _, label, _, _ in runs:
        if label not in labels:
            labels.append(label)
    if len(labels) != 2:
        print("need runs of two builds, found:", labels)
        return 1
    a_label, b_label = labels
    meta = open(os.path.join(out, "meta.txt")).read() if os.path.exists(os.path.join(out, "meta.txt")) else ""
    print(meta.rstrip())
    print(f"{a_label}\n{b_label}\n")
    parks = []
    for p, _, _, _ in runs:
        if p not in parks:
            parks.append(p)
    for park in parks:
        pooled = {a_label: [], b_label: []}
        states = {a_label: set(), b_label: set()}
        firsts = {a_label: [], b_label: []}
        per_run_mean = {a_label: [], b_label: []}
        for p, label, _, d in runs:
            if p != park:
                continue
            rows, state, first = load(d)
            pooled[label] += rows
            states[label].add(state)
            if first != "":
                firsts[label].append(first)
            presets = sorted({r["preset"] for r in rows})
            for pr in presets:
                ms = [float(r["ms"]) for r in rows if r["preset"] == pr]
                per_run_mean[label].append((pr, sum(ms) / max(len(ms), 1)))
        presets = []
        for r in pooled[a_label] + pooled[b_label]:
            if r["preset"] not in presets:
                presets.append(r["preset"])
        for pr in presets:
            ra = [r for r in pooled[a_label] if r["preset"] == pr]
            rb = [r for r in pooled[b_label] if r["preset"] == pr]
            sa, sb = stats(ra), stats(rb)
            print(f"== {park}, {pr} " + "=" * max(0, 60 - len(park) - len(pr)))
            if sa is None or sb is None:
                print("  no frames for one of the builds\n")
                continue
            spreads = {}
            for label, name in ((a_label, "A"), (b_label, "B")):
                means = [m for p2, m in per_run_mean[label] if p2 == pr]
                if len(means) > 1:
                    spreads[name] = (len(means), (max(means) - min(means)) / (sum(means) / len(means)) * 100)
            # Frame-time figures within the larger spread of one build's own runs are noise.
            noise = max([v[1] for v in spreads.values()], default=0.0)
            print(f"  {'':22} {'A':>10} {'B':>10}  change")
            for k in sa:
                nz = noise if k.startswith("Frame ms") or k.endswith("fps") else 0.0
                print(f"  {k:22} {fmt(sa[k]):>10} {fmt(sb[k]):>10}  {change(k, sa[k], sb[k], nz)}")
            print(f"\n  Frame ms by shot (mean)")
            for shot in SHOTS:
                xa = [float(r["ms"]) for r in ra if r["shot"] == shot]
                xb = [float(r["ms"]) for r in rb if r["shot"] == shot]
                if xa and xb:
                    ma, mb = sum(xa) / len(xa), sum(xb) / len(xb)
                    print(f"  {shot:22} {fmt(ma):>10} {fmt(mb):>10}  {change('Frame ms, mean', ma, mb, noise)}")
            for name, (n, spread) in spreads.items():
                print(f"  Spread between {name}'s {n} runs: {spread:.1f}%")
            print()
        if firsts[a_label] and firsts[b_label]:
            fa, fb = max(firsts[a_label]), max(firsts[b_label])
            print(f"  First time into first person, slowest frame ms: A {fa:.1f}  B {fb:.1f}")
        sa_, sb_ = states[a_label], states[b_label]
        if len(sa_) == 1 and sa_ == sb_:
            print(f"  Same simulation in every run: {next(iter(sa_))}")
        else:
            print(f"  The simulation ended differently: A {sorted(sa_)}  B {sorted(sb_)}")
            print("  (expected when B changes game behavior; otherwise the runs did not see the same frames)")
        print()
    return 0


if __name__ == "__main__":
    sys.exit(main())
