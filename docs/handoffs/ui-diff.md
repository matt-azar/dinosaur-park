# Interface comparison with 0.3.1 (item-153)

Status: done

Matt (2026-12-18 23:01 UTC): the Zig interface looks close to 0.3.1 but many
details are slightly off, and agents kept missing them. This item built the
numerical element matcher, headless Zig HUD rasterizer, contact sheets,
historical fix replay validator, and baseline fixture lists comparing all 38
Showcase Park views (`1600×900`, `ui_scale 100%`) against frozen Godot 0.3.1
(`0ac406c5`, tag `v0.3.1`). Plan:
[godot-return.md, Interface comparison](godot-return.md#interface-comparison).

## Done

- **Earlier commits:** `607da2f9` (`record.gd`, `godot.py`, `src/ui/record.zig`,
  `ui_record.zig`, initial `ui_diff_test.zig`), `7ea00b8b`
  (`docs/handoffs/ui-diff-past-fixes.md`), `87a5a2e8` (claim `item-153`, pause
  `item-155`).
- **0.3.1 Showcase Park baseline (this commit):**
  - Switched `tools/uidiff/godot.py` from `--demo` to `--showcase --speed=0`.
  - Removed `Game.research.unlock_all()` and `Game.money = 10_000_000` from
    `tools/uidiff/record.gd` and made `_pick(kind)` deterministic across both
    engines (dinosaur min `number`, guest min `_n` not hidden, building min
    `origin.y * 10000 + origin.x` non-broken `"restaurant"`, fence first
    `fence_h > 0`, stock min `number` preferring `"goat"`).
  - Recorded `tests/fixtures/uidiff/godot-0.3.1.jsonl` (`7,124` elements,
    `38/38` views, 0 failed) plus 38 gray-background PNGs in
    `.zig-cache/uidiff/ref-shots/`, checked stability against a second run
    (`7,089` elements; only synthetic `z=-100` shot backdrops, clock ticks,
    cash/guest counts, and transient achievement toasts differed), and deleted
    `tests/fixtures/uidiff/godot-0.3.1.partial.jsonl`.
  - Added `jsonl` to `SOURCE_EXT` in `tools/standalone/release.py` and an
    assertion in `tools/standalone/test_release.py`.
- **Zig views & deterministic matching (this commit):**
  - Added `scene.ui.range.update(scene.world, &scene.orbit);` in
    `drawInterface()` and implemented all 5 deterministic `inspect.*` picks in
    `src/integration/ui_diff_test.zig` (`38/38` views open, `0` unopened).
  - Added single numerical matcher/diff `src/integration/uidiff/match.zig`
    (JSONL parser, Zig text-run merging, `rule` attachment, concentric
    border+fill `box` merging, `z < 0` backdrop filter, `isChrome()` minimap
    exclusion, `in_win` container isolation, texture-name icon matching within
    `140 px`, Pass 1c edit-distance text matching within `120 px`, CIELAB CIE76
    `ΔE`, digit masking, sanitized single-line TSV element labels, unique
    deterministic IDs, `report.jsonl` writer, and `DIFF`/`FIXED`/`STALE` list
    enforcement).
  - Wired `match.zig` and optional headless shot capture
    (`.zig-cache/uidiff/want-shots`) into `src/integration/ui_diff_test.zig`.
- **Contact sheets & past-fix validation (this commit):**
  - Added pure-Zig HUD triangle rasterizer `src/integration/uidiff/raster.zig`
    decoding `atlas.rgba` + `office.rgba` + `minimap.Texture.prepare` over flat
    `#808080`.
  - Added `tools/uidiff/sheet.py` (reads `report.jsonl` without duplicating diff
    logic; produces 38 PNG contact sheets + `index.html` with side-by-side, 4×
    diff, green/magenta box overlay, and 3× crops of top diffs) and
    `tools/uidiff/test_uidiff.py`.
  - Added `tools/uidiff/past_fixes.py` replaying 6 historical post-Clay UI
    commits in detached `/tmp/uidiff-past-fixes`.
- **Fixture lists & docs (this commit):**
  - Populated `tests/fixtures/uidiff/{known,accepted,unstable}.tsv` (`13,282`
    known, `80` accepted, `67` unstable = `13,429` total; `0` bad keys, `0`
    duplicates). `zig build test-uidiff` exits `0`.
  - Updated `tools/uidiff/README.md` and removed `/home/antigravity/ref031`.

## Measured

- **Totals (`zig build test-uidiff`):** `38 views (0 unopened): diff=0
  known=13282 accepted=80 fixed=0 stale=0 unstable=67`.
  - `accepted.tsv` (`80`): `item-126` 13-day rating trend graph across 38 views
    (`76` rows: `button:feedback` + backing `box` at `500.2,18.8 83.7x33.5`),
    `item-88` terrain brush shape toggle & live price strip (`4` rows on
    `build.terrain`).
  - `unstable.tsv` (`67`): transient 4 s 0.3.1 top-center `"Achievement:  ..."`
    toast and its backing plate (`674.5,10.0 251.0x42.0`) across 37 views.
  - `known.tsv` (`13,282`) by field: `rect` 3,405 · `extra` 1,848 · `missing`
    1,426 · `fill` 1,085 · `em` 1,081 · `pos` 1,077 · `radius` 960 ·
    `border_color` 711 · `color` 686 · `border_width` 486 · `alpha` 334 ·
    `text` 182 · `font` 1.
  - Highest-count views: `window.staff` (572), `menu.sound` (496),
    `window.dinosaurs` (492), `menu.controls` (481), `window.paleontology.digs`
    (456), `window.notices` (432), `window.paleontology.species` (426),
    `build.amenities` (416), `window.goals.objectives` (415), `menu.graphics`
    (389), `window.finances` (387), `menu.achievements` (356). Lowest: `hud`
    (236).
- **Systemic findings (0.3.1 vs Zig `0.5.0-dev`):**
  1. Global `Ui.scale = 1.0465` at `1600×900` (`+4.65%`), shifting chrome and
     dimensions (`10,10` → `10.5,10.5`, minimap `224×224` → `234×234`).
  2. Default button text `em = 15.00` vs `17.82` (`+18.8%`: `11 px cap /
     (31/48) * 1.0465`). Cash text `17.00` (`#2b231d`) vs `17.82` (`#173e38`).
  3. Button style: `#f3e7cb` fill / `#1e4a48` `1 px` border / `3.0 px` radius /
     `#1e4a48` text vs `#fff9e9`–`#fff5df` / `#bda477`–`#b79c65` /
     `4.2–5.2 px` / `#173e38`.
  4. Plate style: `#f3e7cb` at `alpha 0.920` with `1 px` `#c68a2e` border vs
     `#f8efd9` at `alpha 0.975`. (`record.zig` suppresses nested `rule` calls
     inside `Canvas.plate`, recording `border_width` as `0.0`.)
  5. Esc menu: `656×593` at `(472,153)`, `#f3e7cb` frame, `#000000@0.45` dim,
     `"Dinosaur Park"` title header vs `843.5×615.4` at `(378.3,142.3)`, dark
     green `#183e35` + `#cda966` gold border, `#071811@0.58` dim, no header.
  6. Status strip (`"Day 13, dry season  18:46  Clear"`, 1 line `500×49` vs
     `"Day 13   Dry   14:30"` / `"Cloudy"`, 2 lines `581.9×50.2`) and build bar
     (`Inspect` `x=409.9` vs `483.0`).
  7. Window rects and copy: `window.finances` `715×490` vs `602.8×512.8`,
     `window.staff` `576×490` vs `603×649`, `inspect.building` `336×307` vs
     `418.6×445.8`, `inspect.guest` `336×333` vs `351.6×489.8`,
     `build.terrain` `795×120` vs `881.2×125.6` with missing brush hotkeys
     (`"Raise (U)"` vs `"Raise"`, etc.), ALL-CAPS vs sentence-case headers.
  8. Font names match identically (`Fraunces-Italic-600`, `SourceSans3-500`);
     only 1 `font` diff across all 38 views (`menu.game` `"Save and load"`).
- **Historical fix replay (`python3 -B tools/uidiff/past_fixes.py`, 6/6 `CAUGHT`):**
  - Row 17 (`b76714f4`, `build.terrain`): `CAUGHT` (58 removed / 58 added)
  - Row 18 (`6fd2c436`, `hud`): `CAUGHT` (`Better views of dinosaur #4` / `Tree cover in exhibit 1` → `Open up the view` / `Adjust tree cover`)
  - Row 19 (`30795ff5`, `hud`): `CAUGHT` (38 removed / 38 added across `Amenities`, `Attractions`, `Bulldoze`, `Inspect`)
  - Row 22 (`87292ab7`, `menu.graphics`): `CAUGHT` (`Grass and water` + missing `Surface detail`/`Effects` → `Surface detail` + `Water` + `Effects (dust, birds, cloud shadows)`)
  - Row 28 (`a7a2273b`, `inspect.building`): `CAUGHT` (`window` `1237.9,67.0 351.6x445.8` → `1170.9,67.0 418.6x445.8`, `Takings`, `Remove +$3,500…`)
  - Row 31 (`c0bb8cd2`, `build.terrain`): `CAUGHT` (`Round  (5)` `button:brush_shape` added beside shifted price plate)
  - Rows 20 (`41cafd75`, closed-park `"  (closed)"` suffix), 25 (`2b35b218`,
    secret award below fold), and 29 (`055caad9`, short-display guest inspector)
    do not activate in default `1600×900` open Showcase Park.

## Choices made

- Single diff implementation in `src/integration/uidiff/match.zig`;
  `tools/uidiff/sheet.py` only reads `.zig-cache/uidiff/report.jsonl`.
- Keep Esc menu frame/dim, `Ui.scale`, font sizes, button/plate styling,
  headers, and missing brush hotkeys in `known.tsv` (not `accepted.tsv`) so
  Matt and the UI pass decide each change.
- Sanitize `\n`, `\r`, `\t` to spaces in `elemLabel` so every TSV key stays on
  one line (`0` bad keys).
- Guard all matching passes by `in_win` container membership so window-relative
  children cannot collide with screen-absolute HUD chrome.

## Workarounds

- `src/unit.zig` builds without libc, so `ui_diff_test.zig` checks the
  optional `.zig-cache/uidiff/want-shots` marker file instead of `getenv`.
- `past_fixes.py` applies lightweight shims for pre-`607da2f9`
  `showcase.furnish`, pre-`8e0354e0` `island.start`, `updateAwards`,
  `resumePark`, `SDL_SetWindowRelativeMouseMode`, and `audio.zig` `is_test`.
- Headless `drawInterface` does not execute `Scene.draw`'s GPU minimap upload,
  so the minimap quad draws cream in the Zig half of contact sheets.
- In `menu.graphics.png`, `button:"Normal"` paired against the full-screen
  modal-dismiss button (`-378.3,-142.3 1600.0x900.0`) inside the top-8 crop.

## Tests

All checks passed (isolated `XDG_*` / `PARK_PROFILE` / `TMPDIR`):

- `zig fmt --check build.zig src/integration/ui_diff_test.zig src/integration/ui_record.zig src/integration/uidiff/` — exit `0`
- `python3 -B -m unittest discover -s tools/uidiff` — `Ran 1 test in 0.284s OK`
- `python3 -B -m unittest discover -s tools/paritydiff` — `Ran 5 tests in 0.706s OK`
- `python3 -B -m unittest discover -s tools/agents` — `Ran 41 tests in 32.260s OK`
- `PYTHONPATH=tools/standalone python3 -B -m unittest discover -s tools/standalone -p 'test_release.py'` — `Ran 2 tests in 0.007s OK`
- `zig build test-core` — exit `0`
- `zig build test-uidiff` — exit `0` (`UIDIFF 38 views (0 unopened): diff=0 known=13282 accepted=80 fixed=0 stale=0 unstable=67`)
- `zig build test-inputdiff` — exit `0` (`INPUTDIFF 1380 cases, 0 unexplained differences, 25 wording differences`)
- `zig build test-paritydiff` — exit `0`
- `tests/run_all.sh -q` — exit `0` (`ENGINE PASS`)
- `python3 -B tools/uidiff/past_fixes.py` — `6/6` default-`1600×900` commits `CAUGHT` (`b76714f4`, `6fd2c436`, `30795ff5`, `87292ab7`, `a7a2273b`, `c0bb8cd2`)

## Left

- Fix the `13,282` cataloged discrepancies in `tests/fixtures/uidiff/known.tsv`
  during the GU / Godot 0.5.0 interface parity pass (starting with the
  systemic items 1–7 above: `Ui.scale`, button `em`, button/plate colors and
  radii, Esc menu, status strip/build bar, window rects and copy).
- Optionally add GPU/offscreen minimap rendering in `raster.zig` and exclude
  full-screen modal-dismiss buttons from `match.zig` button matching.
- Resume `item-155` (Parity Program Wave 0) when ready.
