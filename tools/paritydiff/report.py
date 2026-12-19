#!/usr/bin/env python3
"""Coverage and ranked-difference report over tests/fixtures/paritydiff/mechanics.tsv."""
import argparse
import csv
import html
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
FIXTURES = ROOT / "tests/fixtures/paritydiff"
MECHANICS = FIXTURES / "mechanics.tsv"
KNOWN = FIXTURES / "known.tsv"
ACCEPTED = FIXTURES / "accepted.tsv"
NOISY = FIXTURES / "noisy.tsv"


def load_tsv(path: Path) -> list[dict[str, str]]:
    if not path.is_file():
        return []
    lines = [l for l in path.read_text(encoding="utf-8").splitlines() if l.strip() and not l.startswith("#")]
    if not lines:
        return []
    return list(csv.DictReader(lines, delimiter="\t"))


def build_report() -> tuple[dict, list[dict], list[dict]]:
    mechanics = load_tsv(MECHANICS)
    known = load_tsv(KNOWN)
    accepted = load_tsv(ACCEPTED)
    noisy = load_tsv(NOISY)

    covered: dict[str, list[str]] = {}
    for scen_file in sorted(FIXTURES.glob("*/scenarios/*.json")):
        scen = json.loads(scen_file.read_text(encoding="utf-8"))
        sid = scen.get("id", scen_file.stem)
        for mid in scen.get("mechanics", []):
            covered.setdefault(mid, []).append(sid)

    static_tsv = FIXTURES / "static/godot-0.3.1/constants.tsv"
    if static_tsv.is_file():
        for line in static_tsv.read_text(encoding="utf-8").splitlines()[1:]:
            if not line.strip():
                continue
            cols = line.split("\t")
            if len(cols) >= 6:
                for tok in cols[5].split(","):
                    if tok.startswith("mech="):
                        for mid in tok[5:].split("|"):
                            covered.setdefault(mid, []).append("static/constants")

    by_area: dict[str, dict[str, int]] = {}
    for row in mechanics:
        area = row["area"]
        stats = by_area.setdefault(area, {"total": 0, "covered": 0, "uncovered": 0})
        stats["total"] += 1
        if row["id"] in covered:
            stats["covered"] += 1
        else:
            stats["uncovered"] += 1

    ranked = sorted(
        known,
        key=lambda r: abs(float(r.get("effect_pct", "0") or "0")),
        reverse=True,
    )
    summary = {
        "total_mechanics": len(mechanics),
        "covered": sum(s["covered"] for s in by_area.values()),
        "uncovered": sum(s["uncovered"] for s in by_area.values()),
        "known": len(known),
        "accepted": len(accepted),
        "noisy": len(noisy),
        "areas": by_area,
    }
    return summary, ranked, accepted


def write_html(path: Path, summary: dict, ranked: list[dict], accepted: list[dict]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    area_rows = "".join(
        f"<tr><td>{html.escape(a)}</td><td>{s['total']}</td><td>{s['covered']}</td><td>{s['uncovered']}</td></tr>"
        for a, s in sorted(summary["areas"].items())
    )
    diff_rows = "".join(
        f"<tr><td>{html.escape(r.get('class',''))}</td><td>{html.escape(r.get('scenario',''))}</td>"
        f"<td>{html.escape(r.get('metric',''))}</td><td>{html.escape(r.get('stat',''))}</td>"
        f"<td>{html.escape(r.get('effect_pct',''))}%</td><td>{html.escape(r.get('note',''))}</td></tr>"
        for r in ranked
    )
    doc = f"""<!doctype html>
<meta charset="utf-8"><title>Dinosaur Park paritydiff report</title>
<style>body{{font:14px system-ui,sans-serif;margin:24px;color:#1d2420}}table{{border-collapse:collapse;margin:12px 0}}td,th{{border:1px solid #cbd2ce;padding:4px 8px;text-align:left}}th{{background:#edf2ef}}</style>
<h1>Dinosaur Park paritydiff coverage report</h1>
<p>Mechanics: {summary['total_mechanics']} total, {summary['covered']} covered, {summary['uncovered']} uncovered.
Known: {summary['known']} · Accepted: {summary['accepted']} · Noisy: {summary['noisy']}.</p>
<h2>By area</h2>
<table><tr><th>Area</th><th>Total</th><th>Covered</th><th>Uncovered</th></tr>{area_rows}</table>
<h2>Ranked known differences</h2>
<table><tr><th>Class</th><th>Scenario</th><th>Metric</th><th>Stat</th><th>Effect</th><th>Note</th></tr>{diff_rows}</table>
"""
    path.write_text(doc, encoding="utf-8")


def main() -> int:
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--html", type=Path)
    args = p.parse_args()
    summary, ranked, accepted = build_report()
    print(
        f"PARITYDIFF REPORT: {summary['covered']}/{summary['total_mechanics']} mechanics covered, "
        f"{summary['uncovered']} uncovered, {summary['known']} known, {summary['accepted']} accepted, {summary['noisy']} noisy"
    )
    for area, s in sorted(summary["areas"].items()):
        if s["covered"] > 0:
            print(f"  {area:15s} {s['covered']:3d}/{s['total']:3d} covered")
    if ranked:
        print("Top known differences:")
        for r in ranked[:15]:
            print(f"  [{r.get('class','?')}] {r.get('scenario')} {r.get('metric')} {r.get('stat')} ({r.get('effect_pct','?')}%) — {r.get('note','')}")
    if args.html:
        write_html(args.html, summary, ranked, accepted)
        print(f"wrote HTML report to {args.html}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
