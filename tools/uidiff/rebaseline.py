#!/usr/bin/env python3
"""Rewrite tests/fixtures/uidiff/known.tsv from the last `zig build test-uidiff`.

Drops FIXED and STALE rows and adds new DIFF rows from
.zig-cache/uidiff/report.jsonl, then prints how each field's count moved.
Use it while bringing the interface to 0.3.1 (docs/handoffs/ui-fixes.md),
after reviewing the new DIFF rows: a new row is a regression unless it is
an element that moved but still differs.
"""

import collections
import json
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
REPORT = ROOT / ".zig-cache/uidiff/report.jsonl"
KNOWN = ROOT / "tests/fixtures/uidiff/known.tsv"


def main() -> int:
    old = collections.Counter()
    for line in KNOWN.read_text().splitlines()[1:]:
        if line:
            old[line.split("\t")[2]] += 1
    rows = []
    status = collections.Counter()
    for line in REPORT.read_text().splitlines():
        d = json.loads(line)
        status[d["status"]] += 1
        if d["status"] in ("known", "diff"):
            note = f"ref={d.get('ref', '')} zig={d.get('zig', '')}".replace("\t", " ").replace("\n", " ")
            rows.append((d["view"], d["element"], d["field"], note))
    seen = set()
    out = ["view\telement\tfield\tnote"]
    new = collections.Counter()
    for r in rows:
        if r[:3] in seen:
            continue
        seen.add(r[:3])
        new[r[2]] += 1
        out.append("\t".join(r))
    KNOWN.write_text("\n".join(out) + "\n")
    print(dict(status))
    print(f"known {sum(old.values())} -> {sum(new.values())}")
    for field in sorted(set(old) | set(new), key=lambda k: -old[k]):
        print(f"  {field:14} {old[field]:6} -> {new[field]:6}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
