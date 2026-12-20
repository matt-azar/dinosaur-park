# Interface comparison with Godot 0.3.1

Compares all 48 interface views of Zig `0.5.0-dev` against frozen Godot 0.3.1 (`0ac406c5`, tag `v0.3.1`) on Showcase Park, the loading screen, and the start menu (`1600×900`, `ui_scale 100%`, paused, pointer off-screen). Full results and background: [docs/handoffs/ui-diff.md](../../docs/handoffs/ui-diff.md) and [docs/handoffs/ui-title-loading.md](../../docs/handoffs/ui-title-loading.md).

## Commands

- **Run the comparison gate:** `zig build test-uidiff`
  Records all 48 views through `src/ui/record.zig`, diffs them with the single numerical matcher in `src/integration/uidiff/match.zig`, writes `.zig-cache/uidiff/zig.jsonl` and `.zig-cache/uidiff/report.jsonl`, and enforces `tests/fixtures/uidiff/{known,accepted,unstable}.tsv` (fails on `DIFF`, `FIXED`, or `STALE`).
- **Remake the stored showcase:** `touch .zig-cache/uidiff/refresh-showcase && zig build test-uidiff`
  Every view starts from `tests/fixtures/uidiff/showcase.checkpoint`, the showcase after `showcase.furnish` simulated its half day, so changes to how the park plays no longer move notices, books or advice in this test (Matt, 2026-12-20). Remake it only when the save format changes (the test then says it cannot read the file) or when the showcase is meant to change, then read the new DIFF rows and rebaseline `known.tsv`. The same seed gives the same bytes.
- **Capture headless Zig interface PNGs (`.rgba`):**
  Create `.zig-cache/uidiff/want-shots` before running `zig build test-uidiff` (optionally containing a target directory path; defaults to `.zig-cache/uidiff/zig-shots`), then remove the marker file afterward. Uses `src/integration/uidiff/raster.zig` over flat `#808080`.
- **Generate contact sheets + HTML index:**
  `python3 -B tools/uidiff/sheet.py`
  Reads `.zig-cache/uidiff/{ref-shots,zig-shots,zig.jsonl,report.jsonl}` and `tests/fixtures/uidiff/godot-0.3.1.jsonl`, writing 48 PNG sheets (side-by-side, 4× pixel diff, 0.3.1-green/Zig-magenta box overlay, 3× crops of top diffs) and `index.html` under `.zig-cache/uidiff/ui-diff/<date>/`. Does not re-implement diff logic.
- **Re-record Godot 0.3.1 baseline:**
  `python3 -B tools/uidiff/godot.py /path/to/godot031 --shots .zig-cache/uidiff/ref-shots --out tests/fixtures/uidiff/godot-0.3.1.jsonl`
  Uses `tools/uidiff/record.gd` under `xvfb-run` with OpenGL and `disable_3d` on `--showcase --speed=0`, plus conditional dead carcass popups (`inspect.dinosaur_dead`, `inspect.stock_dead`), `loading`, and the 7 start menu views (`title`, `title.new`, `title.load`, `title.exercises`, `title.missions`, `title.settings`, `title.credits`).
- **Validate against historical UI fixes:**
  `python3 -B tools/uidiff/past_fixes.py` (optional `--row N`)
  Replays 6 historical post-Clay UI commits (`commit^` vs `commit`) in a temporary detached worktree (`/tmp/uidiff-past-fixes`, removed on exit).
- **Python unit tests:** `python3 -B -m unittest discover -s tools/uidiff`

## Fixture lists (`tests/fixtures/uidiff/`)

- `showcase.checkpoint`: the park every view starts from (see above).

- `godot-0.3.1.jsonl`: 48-view baseline (7,938 elements).
- `known.tsv`: real discrepancies awaiting UI fixes (`view\telement\tfield\tnote`). Removing an item after fixing it triggers `FIXED` until cleared here.
- `accepted.tsv`: strictly documented deliberate 0.4.0/Matt-approved additions citing `docs/engine-changes.md`.
- `unstable.tsv`: timing-dependent 0.3.1 transient top-center achievement toast rows.
