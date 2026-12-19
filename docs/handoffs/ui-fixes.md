# Bring the Zig interface to 0.3.1 (item-157)

Status: open

Fix the interface discrepancies that [item-153](ui-diff.md) cataloged in `tests/fixtures/uidiff/known.tsv` so the shared Zig interface matches the frozen Godot `0.3.1` reference (`0ac406c5`, tag `v0.3.1`) in every frontend.

## Direction

- 2026-12-18, Matt: revert all `0.4.0` interface deviations to `0.3.1`. That includes tabbed Finances, the dark-green Esc menu frame, sentence-case headers, reworded menu and help text, inspector and alert placement and the larger 11 px text cap. Features that `0.3.1` lacks stay (guest list filter and rating breakdown, rating trend graph, terrain shapes and price strip and similar).
- 2026-12-18, Matt: edit `src/ui/` alongside item-142 and coordinate through the shared records. The claim tool rejects overlapping paths, so item-157 claims only the fixtures and this handoff (plus `tools/uidiff/` and `src/integration/uidiff/`). Edits in `src/ui/` stay limited to look, layout and wording. They do not change behavior item-142 is restoring. Item-142 should rebase over these commits and preserve them. Conflicts are resolved by keeping both edits.

## Done

- `5359e738` — Claim `item-157` (`docs/handoffs/items/item-157.json`, `docs/handoffs/ui-fixes.md`, risk `graphics`).
- `a0f8d444` — Align 0.3.1 theme (`hud.zig`), status bar, dock, speed and navigation plates (`park_hud.zig`, `report.zig`), build tabBar (`palette.zig`), Esc menu frame and tabs (`menu_frame.zig`, `menu.zig`, `controls_table.zig`, `scenario.zig`), `match.zig` `visibleBorder`, and `tools/uidiff/rebaseline.py`.
- `0cb08012` — Expand `item-157` scope to `tools/uidiff/` and `src/integration/uidiff/`.
- `f1403e0b` — Unify dock window frame (`hud.zig`, `guests.zig`, `development.zig`), add `src/ui/management/kit.zig`, clamp `menu_frame.zig` `Layout.init` inside narrow screens.
- `cc8fb10c` — Align alert column (`_fit_messages`) and build flyout tiles (`palette.zig`).
- `eb71ce11` — Align Step 3 dock windows and chips: `Canvas.ruleAlpha` (`hud.zig`), Engineering/chips/tooltip/490 px Sheet cap (`development.zig`), Manager and Marketing (`counsel.zig`), Awards (`scenario.zig`), Goals (`story.zig`), Notices (`advice.zig`), Park & Tickets (`report.zig`, `report_prices.zig`), Feedback (`guests_feedback.zig`).
- `0b87135a` — Align Stage 4 windows: Staff (`roster.zig`, removing 6 header tabs on main page while preserving role-click sub-pages and fixing `24/54/26` gap `2` stepper), single-scroll Finances (`accounts.zig`, keeping Loans at bottom of single scroll), Dinosaurs (`hatchery.zig`), Paleontology (`paleo.zig`, keeping Advice badge).
- `f6d33a0d` — Align all five inspectors (`inspection.zig`, `inspection_detail.zig`, `report_prices.zig`, `guests.zig`, `inspection_fence.zig`, `animal_card.zig`, `livestock.zig`) to 0.3.1 `336`-wide top-right plates with Fraunces Italic `18` em titles and `UiKit`/`MeterBar` controls while keeping star breakdown click area, rename flow, `"Spayed. Cannot breed."`, and office CRT layouts.
- `90c66e37` — Record Stage 5 progress on `item-157`.

## Measured

Progression on `zig build test-uidiff` (`38` Showcase Park views, `1600×900`, `ui_scale 100%`):

| Stage | Commit | `known` | `accepted` | `diff` / `fixed` / `stale` | `unstable` |
| --- | --- | ---: | ---: | --- | ---: |
| Start | `e1be5000` | 13,282 | 80 | 0 / 0 / 0 | 67 |
| Unified dock frame & `kit.zig` | `f1403e0b` | 3,801 | — | 0 / 0 / 0 | 67 |
| Alerts & build flyout | `cc8fb10c` | 3,246 | — | 0 / 0 / 0 | 67 |
| Step 3 dock windows & chips | `eb71ce11` | 2,788 | 42 | 0 / 0 / 0 | 67 |
| Stage 4 heavy tables | `0b87135a` | 2,169 | 42 | 0 / 0 / 0 | 67 |
| Stage 5 all five inspectors | `f6d33a0d` | 1,995 | 42 | 0 / 0 / 0 | 67 |

Current `known.tsv` field counts (`1,995` rows): `extra 958`, `rect 275`, `missing 257`, `text 166`, `pos 164`, `color 95`, `fill 30`, `alpha 15`, `border_width 13`, `border_color 12`, `em 7`, `radius 3`.

## Choices made

- Reverted `0.4.0` look, layout, and wording deviations to `0.3.1` while keeping Matt-approved `0.4.0`-only features (guest list filter + star breakdown click area, rating trend graph, terrain `Round`/`Rectangle` + price strip, notices badge, forecast `"X soon"`, loan borrowing/repaying at bottom of single-scroll Finances, extra Controls bindings, role-click Staff sub-pages, actionable alerts, and office CRT computer UI).
- Kept office CRT layouts (`c.window != null`) untouched across `accounts.zig`, `roster.zig`, `inspection.zig`, `inspection_detail.zig`, `report_prices.zig`, and `inspection_fence.zig`.
- Added `Canvas.ruleAlpha` (`hud.zig`) so `UiKit.chip` renders `border_a = 0.45` matching `match.zig` `deltaE` checks.
- Kept disabled button feedback (`#b9a77a` / `#e9dcc0`) on capped Staff `+` buttons and unavailable Paleontology `Send` buttons.
- Kept `"Spayed. Cannot breed."` in `animal_card.zig` because `animal_parity_test.zig` asserts that exact wording.
- Kept `roster.zig` width flush with the `12 px` scrollbar when scrolling (`b.w += 4` when `need_scroll`) so Staff column positions match `0.3.1` without altering `Body.scroll` globally.

## Workarounds

- `item-142` holds a broad claim covering `src/ui/`, so `item-157` claims non-overlapping paths (`tests/fixtures/uidiff/`, `docs/handoffs/ui-fixes.md`, `tools/uidiff/`, `src/integration/uidiff/`) and limits `src/ui/` edits to look, layout, and wording as directed under `Direction`.

## Tests

Completed so far (Linux VM, isolated profile under `/home/antigravity/.cache/dinopark/agent-user/cloud-6984`):
- `git diff --name-only 5359e738..HEAD -- '*.zig' | xargs zig fmt --check` — OK.
- `zig build test-core` — pass.
- `zig build test-uidiff` — pass (`52/52` in direct run with fresh screenshot capture, `UIDIFF 38 views (0 unopened): diff=0 known=1995 accepted=42 fixed=0 stale=0 unstable=67`).
- `zig build test-inputdiff` — pass (`INPUTDIFF 1380 cases, 0 unexplained differences, 25 wording differences`).
- `python3 -B tools/uidiff/sheet.py` & `python3 -B tools/uidiff/test_uidiff.py` — wrote 38 contact sheets into `.zig-cache/uidiff/ui-diff/2026-12-19/` and passed (`Ran 1 test ... OK`). Visually inspected `hud`, `window.finances`, `window.staff`, `window.dinosaurs`, `window.paleontology.species`, `menu.controls`, `menu.graphics`, `build.terrain`, `inspect.building`, `inspect.dinosaur`, `inspect.guest`, `inspect.fence`, and `inspect.stock`.

In progress / pending:
- `zig build`, `zig build godot`, `wasm32-wasi` web build, and SDL3 `viewer` build (`task-2117`).
- `zig build test` (previous chained run timed out at 600s; re-running standalone without `tail` buffering).
- `python3 -B tools/uidiff/past_fixes.py` (must report `6/6` `CAUGHT`).
- `tests/run_all.sh -q`.
- Independent `--risk graphics` review, `work.py review`, and `work.py finish`.
- Unverified platforms: macOS and Windows native desktops (not available on this Linux VM).

## Left

- Finish the pending builds, `zig build test`, `past_fixes.py`, `tests/run_all.sh -q`, independent graphics review, and `work.py review`/`finish`.
- Remaining `1,995` `known.tsv` rows are simulation-state differences between Godot `0.3.1` and Zig `0.5.0-dev` Showcase Park fixtures (e.g. different day/time/rating, `showProfit=false` in Finances, unspayed Triceratops, Carlos couple guest, `v.days[0]==null` + 30% wear on Brassclaw Grill, 1-line exhibit name, younger goat, Paula advice card), discrete volume-slider hit areas in `menu.sound` (`169` rows), vector glyph primitives vs invisible `ColorRect` placeholders in `window.notices` (`128` rows), `3 px` left accent stripes drawn as rects instead of `border_width_left`, muted disabled buttons at crew/research caps, and kept `0.4.0` additions.
