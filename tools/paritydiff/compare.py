#!/usr/bin/env python3
"""Summarize and compare paritydiff TSV recordings (0.3.1 vs Zig, or A/A calibration)."""
import argparse
import csv
from dataclasses import dataclass
from pathlib import Path
import statistics
import sys

ROOT = Path(__file__).resolve().parents[2]
FIXTURES = ROOT / "tests/fixtures/paritydiff"
METRICS_PATH = Path(__file__).resolve().parent / "metrics.tsv"
NOISY_PATH = FIXTURES / "noisy.tsv"
KNOWN_PATH = FIXTURES / "known.tsv"
ACCEPTED_PATH = FIXTURES / "accepted.tsv"

SUMMARY_HEADER = "seed\tkind\tname\tstat\tvalue\tfields"


@dataclass
class MetricRule:
    rel_tol: float = 0.05
    abs_tol: float = 1e-4


def load_metrics(path: Path = METRICS_PATH) -> dict[str, MetricRule]:
    rules: dict[str, MetricRule] = {}
    if not path.is_file():
        return rules
    with path.open(encoding="utf-8") as f:
        for row in csv.DictReader(f, delimiter="\t"):
            rules[row["name"]] = MetricRule(float(row["rel_tol"]), float(row["abs_tol"]))
    return rules


def load_list(path: Path) -> dict[tuple[str, str, str], dict[str, str]]:
    """Key by (scenario, key, stat) where key is metric name or name[fields]."""
    out: dict[tuple[str, str, str], dict[str, str]] = {}
    if not path.is_file():
        return out
    lines = [l for l in path.read_text(encoding="utf-8").splitlines() if l.strip() and not l.startswith("#")]
    if not lines:
        return out
    reader = csv.DictReader(lines, delimiter="\t")
    for row in reader:
        out[(row["scenario"], row["metric"], row["stat"])] = row
    return out


def percentile(values: list[float], p: float) -> float:
    s = sorted(values)
    if len(s) == 1:
        return s[0]
    k = (len(s) - 1) * p
    lo = int(k)
    hi = min(len(s) - 1, lo + 1)
    return s[lo] + (s[hi] - s[lo]) * (k - lo)


def summarize_raw(seed: int, raw_path: Path, stats: tuple[str, ...] = ("mean", "p10", "p50", "p90", "total", "final")) -> list[tuple[int, str, str, str, str, str]]:
    samples: dict[tuple[str, str], list[float]] = {}
    rows: list[tuple[int, str, str, str, str, str]] = []
    lines = raw_path.read_text(encoding="utf-8").splitlines()
    if not lines or lines[0].split("\t")[:4] != ["t", "kind", "name", "value"]:
        raise ValueError(f"invalid raw TSV header in {raw_path}")
    for line in lines[1:]:
        if not line.strip():
            continue
        cols = line.split("\t")
        if len(cols) < 4:
            continue
        _, kind, name, val = cols[:4]
        fields = cols[4] if len(cols) > 4 else ""
        if kind == "case":
            rows.append((seed, "case", name, "exact", val, fields))
        else:
            samples.setdefault((name, fields), []).append(float(val))
    for (name, fields), vals in sorted(samples.items()):
        computed = {
            "mean": statistics.fmean(vals),
            "p10": percentile(vals, 0.10),
            "p50": percentile(vals, 0.50),
            "p90": percentile(vals, 0.90),
            "total": sum(vals),
            "final": vals[-1],
        }
        for st in stats:
            if st in computed:
                rows.append((seed, "sample", name, st, f"{computed[st]:.6g}", fields))
    return rows


def write_summary(rows: list[tuple[int, str, str, str, str, str]], out_path: Path) -> None:
    out_path.parent.mkdir(parents=True, exist_ok=True)
    with out_path.open("w", encoding="utf-8") as f:
        f.write(SUMMARY_HEADER + "\n")
        for r in sorted(rows, key=lambda x: (x[1], x[2], x[5], x[3], x[0])):
            f.write("\t".join(str(x) for x in r) + "\n")


def read_summary(path: Path) -> dict[tuple[str, str, str, str], dict[int, str]]:
    """Map (kind, name, fields, stat) -> {seed: value_str}."""
    data: dict[tuple[str, str, str, str], dict[int, str]] = {}
    lines = path.read_text(encoding="utf-8").splitlines()
    if not lines or lines[0] != SUMMARY_HEADER:
        raise ValueError(f"invalid summary header in {path}")
    for line in lines[1:]:
        if not line.strip():
            continue
        seed_s, kind, name, stat, val, fields = (line.split("\t") + [""])[:6]
        data.setdefault((kind, name, fields, stat), {})[int(seed_s)] = val
    return data


def metric_key(name: str, fields: str) -> str:
    return f"{name}[{fields}]" if fields else name


def effect_pct(ref_val: float, zig_val: float) -> float:
    if ref_val == 0.0:
        return 0.0 if zig_val == 0.0 else 100.0
    return ((zig_val - ref_val) / abs(ref_val)) * 100.0


def compare_tables(scenario_id: str, ref_data: dict, zig_data: dict,
                   metrics: dict[str, MetricRule],
                   noisy: dict | None = None,
                   known: dict | None = None,
                   accepted: dict | None = None) -> tuple[list[dict], list[str]]:
    noisy = noisy or {}
    known = known or {}
    accepted = accepted or {}
    results: list[dict] = []
    seen_keys: set[tuple[str, str, str]] = set()
    errors: list[str] = []

    all_keys = sorted(set(ref_data.keys()) | set(zig_data.keys()))
    for kind, name, fields, stat in all_keys:
        mkey = metric_key(name, fields)
        lookup = (scenario_id, mkey, stat)
        seen_keys.add(lookup)
        rule = metrics.get(name, MetricRule())
        r_map = ref_data.get((kind, name, fields, stat), {})
        z_map = zig_data.get((kind, name, fields, stat), {})
        if not r_map or not z_map:
            status = "DIFF"
            if lookup in known:
                status = "KNOWN"
            elif lookup in accepted:
                status = "ACCEPTED"
            results.append({
                "scenario": scenario_id, "metric": mkey, "stat": stat,
                "ref": str(next(iter(r_map.values()), "MISSING")),
                "zig": str(next(iter(z_map.values()), "MISSING")),
                "effect_pct": 100.0, "status": status,
                "note": "missing on one side",
            })
            if status == "DIFF":
                errors.append(f"DIFF {scenario_id} {mkey} {stat}: missing on one side")
            continue

        differs = False
        eff = 0.0
        ref_disp = ""
        zig_disp = ""
        if kind == "case" or (len(r_map) == 1 and len(z_map) == 1):
            # Exact per case (or single-seed deterministic run).
            for seed in sorted(set(r_map) | set(z_map)):
                rv_s = r_map.get(seed)
                zv_s = z_map.get(seed)
                if rv_s is None or zv_s is None:
                    differs = True
                    ref_disp, zig_disp = str(rv_s), str(zv_s)
                    eff = 100.0
                    break
                try:
                    rv, zv = float(rv_s), float(zv_s)
                    tol = max(rule.abs_tol, rule.rel_tol * abs(rv))
                    if abs(zv - rv) > tol:
                        differs = True
                        eff = effect_pct(rv, zv)
                    ref_disp, zig_disp = f"{rv:.6g}", f"{zv:.6g}"
                except ValueError:
                    if rv_s != zv_s:
                        differs = True
                        eff = 100.0
                    ref_disp, zig_disp = rv_s, zv_s
        else:
            r_vals = [float(v) for v in r_map.values()]
            z_vals = [float(v) for v in z_map.values()]
            r_med = statistics.median(r_vals)
            z_med = statistics.median(z_vals)
            r_lo, r_hi = min(r_vals), max(r_vals)
            tol = max(rule.abs_tol, rule.rel_tol * abs(r_med))
            outside = z_med < r_lo or z_med > r_hi
            beyond_tol = abs(z_med - r_med) > tol
            differs = outside and beyond_tol
            eff = effect_pct(r_med, z_med)
            ref_disp = f"{r_med:.6g} [{r_lo:.6g}..{r_hi:.6g}]"
            zig_disp = f"{z_med:.6g}"

        note = ""
        if lookup in noisy:
            status = "NOISY" if differs else "NOISY"
            note = noisy[lookup].get("note", "")
        elif differs:
            if lookup in accepted:
                status = "ACCEPTED"
                note = accepted[lookup].get("note", "")
            elif lookup in known:
                status = "KNOWN"
                note = known[lookup].get("note", "")
            else:
                status = "DIFF"
                errors.append(f"DIFF {scenario_id} {mkey} {stat}: ref={ref_disp} zig={zig_disp} ({eff:+.1f}%)")
        else:
            if lookup in known:
                status = "FIXED"
                errors.append(f"FIXED {scenario_id} {mkey} {stat}: known entry now matches (ref={ref_disp} zig={zig_disp})")
            elif lookup in accepted:
                status = "MATCH"
            else:
                status = "MATCH"

        results.append({
            "scenario": scenario_id, "metric": mkey, "stat": stat,
            "ref": ref_disp, "zig": zig_disp, "effect_pct": eff,
            "status": status, "note": note,
        })

    for table_name, table in (("known", known), ("accepted", accepted), ("noisy", noisy)):
        for lookup in sorted(table):
            if lookup[0] == scenario_id and lookup not in seen_keys:
                errors.append(f"STALE {table_name} {lookup[0]} {lookup[1]} {lookup[2]}")
                results.append({
                    "scenario": lookup[0], "metric": lookup[1], "stat": lookup[2],
                    "ref": "-", "zig": "-", "effect_pct": 0.0,
                    "status": "STALE", "note": f"in {table_name}.tsv but not recorded",
                })
    return results, errors


def calibrate_aa(scenario_id: str, summary_path: Path, seeds_a: set[int], seeds_b: set[int],
                 metrics: dict[str, MetricRule]) -> list[dict]:
    full = read_summary(summary_path)
    part_a, part_b = {}, {}
    for k, smap in full.items():
        ma = {s: v for s, v in smap.items() if s in seeds_a}
        mb = {s: v for s, v in smap.items() if s in seeds_b}
        if ma:
            part_a[k] = ma
        if mb:
            part_b[k] = mb
    rows, _ = compare_tables(scenario_id, part_a, part_b, metrics)
    return [r for r in rows if r["status"] == "DIFF"]


def main() -> int:
    p = argparse.ArgumentParser(description=__doc__)
    sub = p.add_subparsers(dest="cmd", required=True)

    ps = sub.add_parser("summarize")
    ps.add_argument("--out", type=Path, required=True)
    ps.add_argument("--stats", default="mean,p10,p50,p90,total,final")
    ps.add_argument("inputs", nargs="+", help="SEED:RAW_TSV pairs")

    pc = sub.add_parser("compare")
    pc.add_argument("--scenario", required=True)
    pc.add_argument("--ref", type=Path, required=True)
    pc.add_argument("--zig", type=Path, required=True)
    pc.add_argument("--out", type=Path)

    pa = sub.add_parser("aa")
    pa.add_argument("--scenario", required=True)
    pa.add_argument("--summary", type=Path, required=True)
    pa.add_argument("--seeds-a", default="101,102,103,104,105,106,107,108")
    pa.add_argument("--seeds-b", default="109,110,111,112,113,114,115,116")

    args = p.parse_args()
    metrics = load_metrics()
    if args.cmd == "summarize":
        stats = tuple(s.strip() for s in args.stats.split(",") if s.strip())
        all_rows = []
        for spec in args.inputs:
            seed_s, raw_s = spec.split(":", 1)
            all_rows.extend(summarize_raw(int(seed_s), Path(raw_s), stats))
        write_summary(all_rows, args.out)
        print(f"wrote {len(all_rows)} summary rows to {args.out}")
        return 0
    if args.cmd == "aa":
        sa = {int(x) for x in args.seeds_a.split(",")}
        sb = {int(x) for x in args.seeds_b.split(",")}
        noisy_rows = calibrate_aa(args.scenario, args.summary, sa, sb, metrics)
        print(f"A/A {args.scenario}: {len(noisy_rows)} noisy stats")
        for r in noisy_rows:
            print(f"NOISY\t{r['scenario']}\t{r['metric']}\t{r['stat']}\tref={r['ref']} vs b={r['zig']} ({r['effect_pct']:+.1f}%)")
        return 0

    ref_data = read_summary(args.ref)
    zig_data = read_summary(args.zig)
    results, errors = compare_tables(
        args.scenario, ref_data, zig_data, metrics,
        noisy=load_list(NOISY_PATH),
        known=load_list(KNOWN_PATH),
        accepted=load_list(ACCEPTED_PATH),
    )
    if args.out:
        args.out.parent.mkdir(parents=True, exist_ok=True)
        with args.out.open("w", encoding="utf-8") as f:
            f.write("scenario\tmetric\tstat\tref\tzig\teffect_pct\tstatus\tnote\n")
            for r in results:
                f.write(f"{r['scenario']}\t{r['metric']}\t{r['stat']}\t{r['ref']}\t{r['zig']}\t{r['effect_pct']:.2f}\t{r['status']}\t{r['note']}\n")
    counts: dict[str, int] = {}
    for r in results:
        counts[r["status"]] = counts.get(r["status"], 0) + 1
    print(f"COMPARE {args.scenario}: {counts}")
    for r in results:
        if r["status"] != "MATCH":
            print(f"  {r['status']}\t{r['metric']}\t{r['stat']}\tref={r['ref']}\tzig={r['zig']}\t({r['effect_pct']:+.1f}%)\t{r['note']}")
    if errors:
        for e in errors:
            print(e, file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
