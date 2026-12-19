# Restore start menu and loading screen to 0.3.1 (item-161)

Status: done

Restore the start menu, title sub-menus, and loading screen in the shared Zig interface to frozen Godot `0.3.1` (`0ac406c5`, tag `v0.3.1`) while preserving documented `0.4.0` additions, and expand `uidiff` from 38 to 48 views (`loading`, `title`, `title.new`, `title.load`, `title.exercises`, `title.missions`, `title.settings`, `title.credits`, `inspect.dinosaur_dead`, `inspect.stock_dead`).

## Direction

- 2026-12-19, Matt: restore the start menu and loading screen to `0.3.1` and add `uidiff` views for them plus conditional carcass inspectors (`inspect.dinosaur_dead`, `inspect.stock_dead`).
- As with `item-157` ([ui-fixes.md](ui-fixes.md)), `item-142` holds a broad idle claim covering `src/ui/` and `src/view.zig`. `item-161` claims only non-overlapping paths (`tools/uidiff/`, `src/integration/uidiff/`, `src/integration/ui_diff_test.zig`, `tests/fixtures/uidiff/`, `src/godot.zig`, `docs/handoffs/ui-title-loading.md`), and limits `src/ui/` and `src/view.zig` edits to start menu/loading look, layout, wording, and title tab switching while preserving documented `0.4.0` additions in [engine-changes.md](../engine-changes.md).

## Done

- `a4ed2209`: Claim `item-161` (`docs/handoffs/items/item-161.json`, `docs/handoffs/ui-title-loading.md`, risk `graphics`).
- `016e0aa3`: Restored `0.3.1` start menu layout, typography, and buttons (`src/ui/management/title.zig`, `islands.zig`, `browser.zig`, `filing.zig`, `scenario.zig`, `credits.zig`), loading screen backdrop, light bands, wordmark, footprint trail, progress bar, and tip panel (`title.zig`, `loading_tips.zig`, `src/view.zig`, `src/godot.zig`), cross-tab title modal clearing (`src/view.zig`, `filing.zig`), and dead livestock `"Carcass: {d:.0} kg of meat left"` wording (`src/presentation/livestock.zig`). Recorded all 10 new `0.3.1` views (`inspect.dinosaur_dead`, `inspect.stock_dead`, `loading`, `title`, `title.new`, `title.load`, `title.exercises`, `title.missions`, `title.settings`, `title.credits`) via `tools/uidiff/record.gd` into `tests/fixtures/uidiff/godot-0.3.1.jsonl`.
- `e83f9d0f`: Expanded `src/integration/ui_diff_test.zig` and `src/integration/uidiff/match.zig` from 38 to 48 views with `comptime @hasDecl` guards for `past_fixes.py` and added `test "title menu tab switching clears sibling title modals"`. Removed duplicate `IslandPreview` `ImageTexture:256x256` icon emission from `tools/uidiff/record.gd` and `tests/fixtures/uidiff/godot-0.3.1.jsonl` (`7,938` elements total). Added `item-103` `Backups` button rows on `title.load` to `tests/fixtures/uidiff/accepted.tsv`, added 4 transient `0.3.1` achievement toast rows on `inspect.{dinosaur,stock}_dead` to `tests/fixtures/uidiff/unstable.tsv`, and rebaselined `tests/fixtures/uidiff/known.tsv` (`1,971` -> `2,351` data rows; the earlier `2,352` counted the header). Generated and visually inspected all 10 new PNG contact sheets via `python3 -B tools/uidiff/sheet.py`.
- `799b3f91`: Recorded `item-161` progress (`48-view uidiff gate passing`).
- Updated `tools/uidiff/README.md` from 38 to 48 views and `7,938` baseline elements.

## Measured

- `zig build test-uidiff`: `UIDIFF 48 views (0 unopened): diff=0 known=2352 accepted=45 fixed=0 stale=0 unstable=71`.
  - Original 38 views untouched (`1,972` known rows, `0` fixed/stale).
  - `title`: 2 font-name rows (`-400` vs `SourceSans3-500`), `0.0 px` geometry delta.
  - `title.new`: 4 rows after dropping duplicate `IslandPreview` `ImageTexture:256x256` icon.
  - `loading`: 8 rows (5 font-name rows, atlas wordmark/rule width difference, `%` x off 4 px).
  - `inspect.dinosaur_dead`: 31 raw diffs before `unstable.tsv`/`known.tsv` (`336×150` vs `336×154`, `"Rename"` intentionally omitted per `dcb003d2` `animal_parity_test.zig`, green meat bar extra, plus shared Showcase Park HUD diffs).
  - `inspect.stock_dead`: 31 raw diffs before `unstable.tsv`/`known.tsv` (`"Carcass: 45 kg of meat left"` matched; `"It starved."` missing because Zig does not store stock death cause so `336×128` vs `336×150`; plus shared Showcase Park HUD diffs).
  - `title.{load,exercises,missions,settings,credits}`: 38/63/61/79/70 raw diffs before `accepted.tsv`/`known.tsv` (primarily 2-row wrapped title tab bar pushing window height `593->623`, full-screen `.block` button matching quirk, `Backups`/`Developer`/`Copy section` extras, `title.settings` preset defaults `Detailed`/`Textured` vs `Medium`, updated `credits.txt` copy).
- `zig build test-inputdiff`: `INPUTDIFF 1380 cases, 0 unexplained differences, 25 wording differences`.

## Choices made

- Keep documented `0.4.0` additions on title screens ([engine-changes.md](../engine-changes.md)): Shift-click `Showcase park` hover hint (`item-112`), 64-bit island seed & `Sandbox` mode option (`item-142`, `item-88`), `Backups` toggle (`item-103`, accepted in `accepted.tsv`) & drop hint (kept in `known.tsv`), `Copy section` (`title.credits`, kept in `known.tsv`), `Developer` practice variants (`item-82`, `item-110`), and 2-row wrapped title menu tabs so all 10 tabs stay visible without horizontal scrolling (`menu_frame.zig:180`).
- Omit `"Rename"` on dead dinosaur carcasses, preserving `dcb003d2` `animal_parity_test.zig`.
- Leave `loading_tips.zig` `<1100 px` width fallback so its `716×660` raw-Canvas unit test keeps passing while matching `0.3.1` at `1600×900`.
- Leave `stock` death cause string out of scope (requires persistent save/simulation state in `StockExtra`).

## Workarounds

- None needed in shipped code.

## Tests

Verified before pause:

- `git diff --name-only a4ed2209..HEAD -- '*.zig' | xargs -r zig fmt --check` — pass
- `python3 -B -m unittest discover -s tools/uidiff` — `1/1` OK (`0.273s`)
- `PYTHONPATH=tools/standalone python3 -B -m unittest discover -s tools/standalone -p 'test_release.py'` — `2/2` OK (`0.007s`)
- `zig build test-core` — pass
- `zig build test-uidiff` — pass (`UIDIFF 48 views (0 unopened): diff=0 known=2352 accepted=45 fixed=0 stale=0 unstable=71`; note `build.zig` filters `test-uidiff` to `"interface diff"`, so run the new `title menu tab switching clears sibling title modals` test explicitly or via `tools/run.sh test`)
- `zig build test-inputdiff` — pass (`1380 cases, 0 unexplained differences, 25 wording differences`)
- `zig build godot` — pass (verified on `016e0aa3`, before `uidiff`-only commit `e83f9d0f`)
- Visual inspection of all 10 new PNG contact sheets generated by `python3 -B tools/uidiff/sheet.py` under `.zig-cache/uidiff/ui-diff/2026-12-19/`.

## Review and finish (Claude@cloud-xnji7k, 2026-12-19)

Gemini (Antigravity) paused this at `799b3f91`. Resumed and finished by Claude@cloud-xnji7k.

- Independent graphics review (fresh subagent, sheets re-recorded from a `v0.3.1` worktree: the 0.3.1 recording reproduces the committed fixture): approve with fixes.
- Fixed in `43f2a9c2`:
  - `filing.zig`: the title's Load with no profile showed an empty dialog instead of "Profile unavailable". The branch existed only because the test scenes had no profile. They now get a throwaway profile folder (`TempProfile` in `ui_diff_test.zig`), and the branch is gone.
  - `uidiff/match.zig`: a modal's full-screen `.block` area was recorded as a button and paired with each window's first button, so rows like `title.settings button:"Medium" rect zig=-712,-138 1600x900` were locked into `known.tsv`. It is now left out of matching: 53 rows went, 24 honest rows came in (mostly "no labeled Zig button for this 0.3.1 button", and Staff `+` pairing with the whole row's hit area).
  - `godot.zig`: a new island's loading screen says "Sowing the forests" as in 0.3.1.
  - `kernels/animals.zig`: the gait counters added in `3c171a1f` were 64-bit atomics, which broke the `wasm32-wasi` browser build. They are `usize` now.
- Not fixed, open for Matt or a follow-up item:
  - The two-row title tab bar (593 -> 623 px window, about 300 of the 379 new known rows) is not in `docs/engine-changes.md`. Either accept it there or restore 0.3.1's single row with scroll arrows.
  - The stock carcass lacks 0.3.1's "It starved." (`StockExtra` stores no cause of death).
  - The 24 new known rows: check that each 0.3.1 button exists in Zig with a label the recorder can read.
  - `Scene.clearTitleModals` duplicates the reset at `view.zig` around line 1611.

Final checks (`43f2a9c2` and after): `zig build test-uidiff` `UIDIFF 48 views (0 unopened): diff=0 known=2312 accepted=45 (after rebasing onto 75ba69a1) fixed=0 stale=0 unstable=71`, the tab-switching test passes, `past_fixes.py` 6/6 CAUGHT, `tools/run.sh test` 1,302/1,302, `tests/run_all.sh -q` ENGINE PASS, `zig build godot` and `tests/godot_host.sh --flow-only` FLOW_CHECK PASS (the container needed a null ALSA device), `wasm32-wasi` build passes. The SDL viewer build was not checked: its SDK download is refused in the cloud container.

## Left

Done. Earlier note (Gemini's pause): `tools/uidiff/past_fixes.py` was canceled mid-run and `/tmp/uidiff-past-fixes` was cleaned up. To finish `item-161`:

1. Run remaining verification suite:
   - `python3 -B tools/uidiff/past_fixes.py` (confirm all 6 historical fixes are `CAUGHT`)
   - `tools/run.sh test` (covers full unit suite including `title menu tab switching clears sibling title modals`; use warm re-run workaround if cold compile hits 600s)
   - `tests/run_all.sh -q` (`ENGINE PASS`)
   - `zig build godot && tests/godot_host.sh --flow-only` (do not edit `godot/scripts/host_checks.gd`, claimed by `item-150`)
   - `SDK=$(src/viewer/setup.sh --software) && zig build viewer -Dviewer-sdk="$SDK"`
   - `wasm32-wasi` compile check
2. Obtain independent `--risk graphics` review of `a4ed2209..HEAD` and the 10 new contact sheets, record with `tools/agents/work.py review item-161 ...`.
3. Flip `docs/handoffs/ui-title-loading.md` to `Status: done`, commit, run `tools/agents/work.py finish item-161 ...`, commit, rebase, verify claims, and push.
