# Interface comparison with 0.3.1 (item-153)

Status: open

Matt (2026-12-18 23:01 UTC): the Zig interface looks close to 0.3.1 but many
details are slightly off, and agents kept missing them. He found some by eye
and fed them to agents one at a time. This item builds the tool that finds
them all, as numbers. Plan: [godot-return.md, Interface comparison](godot-return.md#interface-comparison).
Paused at Matt's request (23:33 UTC, out of tokens). Both recorders work; the
diff, the pictures and the past-fix check are not built yet.

## Done (this commit)

- **0.3.1 recorder** `tools/uidiff/record.gd` + runner `tools/uidiff/godot.py`.
  Walks every visible Control and prints one JSON line per element in window
  pixels: `plate` (hud.gd's Plate style), `box` (StyleBoxFlat fill, border,
  radius, margins), `text` (one line per drawn line: pen x, baseline, em size,
  font file and weight, color), `icon`, `button`, `range`, `custom` (controls
  that draw themselves: minimap, charts, meters, IconButton). Label lines come
  from `Label.get_character_bounds`, so they are exact. Button, RichTextLabel and
  LineEdit text positions are computed from the theme and marked `approx`.
  Headless Godot lays out a 64 x 64 window, so the runner always uses xvfb-run
  with OpenGL and `disable_3d`. `--shots DIR` saves each view's interface over
  flat gray. 9 views take 36 s.
- **Zig recorder.** `src/ui/record.zig` (hook sink, null outside the test) with
  hooks in `Canvas.rect/box/shade/rule/plate/area` (`src/ui/hud/hud.zig`) and
  `font.draw` / `font.symbol` (`src/ui/font.zig`). Only the outermost call of a
  nest is kept (a plate is one record, not its shades and rules).
  `src/integration/ui_record.zig` writes the same JSON lines: text in em with
  the atlas's cap ratios (Source Sans 3 31/48, Fraunces 34/48), positions times
  `Ui.scale`. These are small independent edits inside item-142's `src/ui/`
  scope (rule 13).
- **Zig views.** `src/integration/ui_diff_test.zig` builds Showcase Park in
  place (`showcase.furnish`, split out of the recipe in
  `src/game/openings/showcase.zig`), opens each of 38 views through the same
  actions the buttons send, pauses, moves the pointer off, draws only the HUD
  (`drawInterface`, needs `Scene.hudInfo`, now `pub`) and writes
  `.zig-cache/uidiff/zig.jsonl`. `zig build test-uidiff` (15 s), also inside
  `zig build test`. It records only: it does not compare or fail yet.
- `docs/handoffs/ui-diff-past-fixes.md`: 30 interface fixes on dev since the
  Zig interface began (12-17 07:32 to 12-18 16:34), each with its parent
  revision to test against, the view, what differed and who reported it. Only
  row 6 (FPS readout, 4fc6c25c) is surely Matt's; rows 15, 16, 18, 19, 20 are
  probably his. Rows 1-5 predate the move to `src/ui/` (engine/viewer/ layout).
- `tests/fixtures/uidiff/godot-0.3.1.partial.jsonl`: a first 0.3.1 recording of
  9 views on `--demo` (not the final fixture: record again on `--showcase`).

## Measured

- Zig: 35 of 38 views open, 6,961 elements. `inspect.guest`, `inspect.fence`,
  `inspect.stock` do not open yet.
- 0.3.1 on `--demo`: 1,380 elements in 9 views; `inspect.guest` and
  `inspect.stock` failed (no guests at frame 20 of the demo park).

## Choices made (unconfirmed by Matt)

- Compare in window pixels at 1600 x 900, interface scale 100%. 0.3.1 has no
  stretch mode, so Control coordinates are window pixels. The Zig interface
  scales by `Ui.scale` = min(settings.scale x height/860, width/900, height/580),
  1.0465 at 900 high, so it is about 4.7% larger than 0.3.1 at this size
  before any other difference. That alone is a finding to show Matt.
- Text is compared by pen x and baseline, not ink, so both sides need no glyph
  boxes. Zig `font.draw` puts the cap top at y, baseline at y + size.
- The diff lives in the Zig test only (one implementation); `sheet.py` should
  read the test's report, not diff again.

## Left (in order)

1. **0.3.1 run on the showcase.** Change the runner to `--showcase` (not the
   key comparison's `--demo`), record all 38 views with `--shots`, commit
   `tests/fixtures/uidiff/godot-0.3.1.jsonl`, delete the partial file. Check a
   few label baselines against the pictures. Fix the `inspect.*` picks.
2. **Same entities on both sides.** Pick the dinosaur and the restaurant by a
   stable rule both games share (for example the first by name or by cell),
   open the guest, fence and livestock inspectors in Zig.
3. **Diff in `ui_diff_test.zig`** as planned: windows paired by title text,
   then everything in window coordinates; texts by string with digits masked,
   then leftovers by position as wording differences; merge Zig text runs that
   continue each other (ellipsis, colored parts); boxes by overlap; tolerances
   1 px position, 0.25 px em, ΔE 2 color, 0.5 px radius. Report lines to
   `.zig-cache/uidiff/report.jsonl`, `known.tsv` / `accepted.tsv` like the key
   comparison, fail on DIFF / FIXED / STALE.
4. **Pictures.** `tools/uidiff/sheet.py`: rasterize the Zig HUD mesh (dump
   `scene.mesh` vertices from `hud_start`; NDC positions, color, normal =
   (u, v, 2) glyph / (u, v, 1) art / (alpha, 0, -1) translucent; the atlas
   `src/viewer/atlas.rgba` is a PNG, text coverage = clamp(1.16 a - 0.055))
   beside the 0.3.1 shot, boxes outlined, crops per DIFF line. Pages to project
   files `ui-diff/<date>/`.
5. **Past-fix check.** For each row of ui-diff-past-fixes.md from row 6 on,
   apply the hooks and test to the parent revision (they touch few lines),
   check the fix shows as DIFF there and is gone after. Then run on current
   dev, sort, send Matt the count and a few pages.

## Tests

`zig build test-uidiff` (records, 15 s). `python3 tools/uidiff/godot.py
../godot031 --view hud,window.staff --shots /tmp/shots --out /tmp/g.jsonl`
after `git worktree add ../godot031 0ac406c5 && (cd ../godot031 && tools/setup.sh)`.
In a cloud thread set `ZIG_GLOBAL_CACHE_DIR` off `/mnt/project-files`: the
tool cache there is mounted without exec, so `tools/setup.sh`'s last step
(`zig build test-core --cache-dir` on it) fails with AccessDenied; Zig itself
installs fine.
