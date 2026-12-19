# Restore start menu and loading screen to 0.3.1 (item-161)

Status: open

Restore the start menu, title sub-menus, and loading screen in the shared Zig interface to frozen Godot `0.3.1` (`0ac406c5`, tag `v0.3.1`) while preserving documented `0.4.0` additions, and expand `uidiff` from 38 to 48 views (`loading`, `title`, `title.new`, `title.load`, `title.exercises`, `title.missions`, `title.settings`, `title.credits`, `inspect.dinosaur_dead`, `inspect.stock_dead`).

## Direction

- 2026-12-19, Matt: restore the start menu and loading screen to `0.3.1` and add `uidiff` views for them plus conditional carcass inspectors (`inspect.dinosaur_dead`, `inspect.stock_dead`).
- As with `item-157` ([ui-fixes.md](ui-fixes.md)), `item-142` holds a broad idle claim covering `src/ui/` and `src/view.zig`. `item-161` claims only non-overlapping paths (`tools/uidiff/`, `src/integration/uidiff/`, `src/integration/ui_diff_test.zig`, `tests/fixtures/uidiff/`, `src/godot.zig`, `docs/handoffs/ui-title-loading.md`), and limits `src/ui/` and `src/view.zig` edits to start menu/loading look, layout, wording, and title tab switching while preserving documented `0.4.0` additions in [engine-changes.md](../engine-changes.md).

## Done

- Claim `item-161` (`docs/handoffs/items/item-161.json`, `docs/handoffs/ui-title-loading.md`, risk `graphics`).

## Measured

Pending `0.3.1` baseline recording and 48-view `uidiff` run.

## Choices made

- Keep `0.4.0` documented additions on title screens: Shift-click `Showcase park` hover hint, 64-bit island seed & `Sandbox` mode option (`title.new`), `Backups` toggle & drop hint (`title.load`), `Copy section` (`title.credits`), and `Developer` practice variants.
- Keep `src/ui/management/loading_tips.zig` usable at `716×660` for existing raw-Canvas tests while matching `0.3.1` layout at `1600×900`.

## Workarounds

None yet.

## Tests

Pending.

## Left

- Record 10 new `0.3.1` views (`inspect.dinosaur_dead`, `inspect.stock_dead`, `loading`, `title`, `title.new`, `title.load`, `title.exercises`, `title.missions`, `title.settings`, `title.credits`) into `tests/fixtures/uidiff/godot-0.3.1.jsonl`.
- Restore loading screen (`src/ui/management/title.zig`, `loading_tips.zig`, `src/view.zig`, `src/godot.zig`).
- Restore start menu & title sub-menus (`title.zig`, `islands.zig`, `menu_frame.zig`, `menu.zig`, `browser.zig`, `filing.zig`, `scenario.zig`, `credits.zig`, `src/view.zig`).
- Wire all 48 views into `src/integration/ui_diff_test.zig` and `src/integration/uidiff/match.zig`, generate and inspect contact sheets, update `uidiff` fixture lists.
- Run full verification suite (`zig fmt --check`, `tools/uidiff` & `tools/standalone` Python tests, `test-core`, `test-uidiff`, `test-inputdiff`, `past_fixes.py`, `tools/run.sh test`, `tests/run_all.sh -q`, `zig build godot`, `tests/godot_host.sh --flow-only`, `viewer`, `wasm32-wasi`).
- Obtain independent `--risk graphics` review, record `work.py review` and `work.py finish`, and push.
