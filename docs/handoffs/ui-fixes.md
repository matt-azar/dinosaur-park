# Bring the Zig interface to 0.3.1 (item-157)

Status: done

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
- `ceccd7f8` — Checkpoint handoff after Stage 5.
- `cc82c541` — Apply independent `--risk graphics` review follow-ups: 25% ink blend on `UiKit.chip` labels (`kit.zig`, `development.zig`), `kit.head` color on dock `Achievements` title and close hover (`scenario.zig`), drop nested parentheses in `"Island seed {d} ({s})"` (`menu.zig`), include header/scrollbar width when measuring Manager and Objectives (`counsel.zig`, `story.zig`), and wire themed building `selectBox` to cycle venue style (`palette.zig`). Rebaselined `known.tsv` (`1,995 -> 1,972`, 23 more color diffs fixed).
- `bca725ba` — Restore short-display / enlarged-minimap `beside` fallback in `guests.zig:inspectGuest` (`above < @min(420, measure.y + 50)`) so `960×600` medical emergency text and need meters remain visible and clear of the minimap (`1600×900` stays top-right matching `0.3.1`), and update the star breakdown heading assertion in `guests.zig` to uppercase (`"WHERE THE"` / `"STARS COME FROM"`) matching `0.3.1` `UiKit.section`.
- Follow-up — Snap all `1 px` UI button, rule, plate, scrollbar, and box outlines (`Canvas.snapRect`, `Canvas.outlinedBox`, `Canvas.ruleAlpha`, `Canvas.plate` in `src/ui/hud/hud.zig` and 15 `src/ui/` files) to integer physical pixels across fractional UI scales while preserving logical `record.zig` rects, and restore clicking dead dinosaurs and dead livestock (`src/view.zig`, `src/presentation/animal.zig`, `src/ui/management/animal_card.zig`, `src/presentation/livestock.zig`) to open `0.3.1`'s carcass popup (`"Dead: ..."` cause of death and `"Meat left"`).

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
| Review follow-ups & final | `cc82c541` / `bca725ba` | 1,972 | 42 | 0 / 0 / 0 | 67 |

Final `known.tsv` field counts (`1,972` rows): `extra 958`, `rect 275`, `missing 257`, `text 166`, `pos 164`, `color 72`, `fill 30`, `alpha 15`, `border_width 13`, `border_color 12`, `em 7`, `radius 3`.

## Choices made

- Reverted `0.4.0` look, layout, and wording deviations to `0.3.1` while keeping Matt-approved `0.4.0`-only features (guest list filter + star breakdown click area, rating trend graph, terrain `Round`/`Rectangle` + price strip, notices badge, forecast `"X soon"`, loan borrowing/repaying at bottom of single-scroll Finances, extra Controls bindings, role-click Staff sub-pages, actionable alerts, and office CRT computer UI).
- Kept office CRT layouts (`c.window != null`) untouched across `accounts.zig`, `roster.zig`, `inspection.zig`, `inspection_detail.zig`, `report_prices.zig`, and `inspection_fence.zig`.
- Added `Canvas.ruleAlpha` (`hud.zig`) so `UiKit.chip` renders `border_a = 0.45` matching `match.zig` `deltaE` checks.
- Kept disabled button feedback (`#b9a77a` / `#e9dcc0`) on capped Staff `+` buttons and unavailable Paleontology `Send` buttons.
- Kept `"Spayed. Cannot breed."` in `animal_card.zig` because `animal_parity_test.zig` asserts that exact wording.
- Kept `roster.zig` width flush with the `12 px` scrollbar when scrolling (`b.w += 4` when `need_scroll`) so Staff column positions match `0.3.1` without altering `Body.scroll` globally.
- Kept the short-screen / enlarged-minimap `beside` fallback in `guests.zig:inspectGuest` (`above < @min(420, measure.y + 50)`) so `960×600` medical emergency text and need meters remain visible and hit areas never overlap the enlarged minimap (`guests.zig:581`, `staff_parity_test.zig:19`). At `1600×900` (`above = 508 >= 420`), `beside` is `false` so `uidiff` stays identical to `0.3.1` top-right placement.
- Updated `guests.zig:640-641` test expectations to `"WHERE THE"` / `"STARS COME FROM"` to match `0.3.1` `UiKit.section` uppercase rendering (`l.text = text.to_upper()`).

## Workarounds

- `item-142` holds a broad claim covering `src/ui/`, so `item-157` claims non-overlapping paths (`tests/fixtures/uidiff/`, `docs/handoffs/ui-fixes.md`, `tools/uidiff/`, `src/integration/uidiff/`) and limits `src/ui/` edits to look, layout, and wording as directed under `Direction`.

## Tests

Completed (Linux VM, isolated profile under `/home/antigravity/.cache/dinopark/agent-user/cloud-6984`, verified at `bca725ba` unless noted):
- `git diff --name-only 5359e738..HEAD -- '*.zig' | xargs zig fmt --check` — OK (`zig fmt --check src/ui/management/guests.zig` — OK).
- `zig build test-core` — pass (pre-`bca725ba`, after `cc82c541` rebase; `src/core/` untouched).
- `zig build test-uidiff` — pass (`UIDIFF 38 views (0 unopened): diff=0 known=1972 accepted=42 fixed=0 stale=0 unstable=67`).
- `zig build test-inputdiff` — pass (`INPUTDIFF 1380 cases, 0 unexplained differences, 25 wording differences`).
- `python3 -B tools/uidiff/past_fixes.py` — `6/6` `CAUGHT` (`ROW 17, 18, 19, 22, 28, 31`).
- `python3 -B tools/uidiff/sheet.py` & `python3 -B tools/uidiff/test_uidiff.py` (at `90c66e37`, after Stage 5 fresh `.rgba` capture) — wrote 38 contact sheets into `.zig-cache/uidiff/ui-diff/2026-12-19/` and passed (`Ran 1 test ... OK`). Visually inspected `hud`, `window.finances`, `window.staff`, `window.dinosaurs`, `window.paleontology.species`, `menu.controls`, `menu.graphics`, `build.terrain`, `inspect.building`, `inspect.dinosaur`, `inspect.guest`, `inspect.fence`, and `inspect.stock`.
- `tests/run_all.sh` — pass (`Build Summary: 9/9 steps succeeded; 1248/1248 tests passed` in `ReleaseSafe` incl. `staff_parity_test` and `guests.zig:open-operate`, `Ran 4 tests` data Python suite, `PASS verified 120 source files`, all 7 scenario checks, `tests/park.sh`, `ENGINE PASS`).
- `zig build godot` — pass.
- `SDK=$(src/viewer/setup.sh --software) && zig build viewer -Dviewer-sdk="$SDK"` — pass.
- `zig build-exe -target wasm32-wasi -OReleaseSmall -fsingle-threaded -fno-entry -rdynamic --stack 12582912 src/ui/clay/layout.c --dep park --dep content --dep sdl -Mroot=src/web.zig -Mcontent=data/root.zig -Mpark=src/kernels/standalone.zig -Msdl=src/web/sdl.zig -femit-bin="$TMPDIR/park.wasm"` — pass (`36M`).
- Independent `--risk graphics` review (`research` subagent over `5359e738..ceccd7f8` + 13 contact sheets) — **Approve with follow-ups**; all 6 follow-ups resolved in `cc82c541`.
- Unverified platforms: macOS and Windows native desktops (not available on this Linux VM).
- Follow-up checks (border snapping + dead dinosaur/livestock popups): `git diff --name-only -- '*.zig' | xargs zig fmt --check` pass, `zig build test-core` pass, `zig build test-uidiff` pass (`diff=0 known=1972 accepted=42 fixed=0 stale=0 unstable=67`), `zig build test-inputdiff` pass (`1380 cases, 0 unexplained differences`), `python3 -B tools/uidiff/past_fixes.py` `6/6` `CAUGHT`, `tools/run.sh test` `1250/1250` `ReleaseSafe` tests passed (incl. fractional-scale border coverage and dead-dinosaur carcass popup tests), `zig build godot` pass, `zig build viewer -Dviewer-sdk="$SDK"` pass, and `wasm32-wasi` `park.wasm` (`36M`) pass.

## Left

- Remaining `1,972` `known.tsv` rows are simulation-state differences between Godot `0.3.1` and Zig `0.5.0-dev` Showcase Park fixtures (e.g. different day/time/rating, `showProfit=false` in Finances, unspayed Triceratops, Carlos couple guest, `v.days[0]==null` + 30% wear on Brassclaw Grill, 1-line exhibit name, younger goat, Paula advice card), discrete volume-slider hit areas in `menu.sound` (`169` rows), vector glyph primitives vs invisible `ColorRect` placeholders in `window.notices` (`128` rows), `3 px` left accent stripes drawn as rects instead of `border_width_left`, muted disabled buttons at crew/research caps, and kept `0.4.0` additions.
- `uidiff` blind spots outside the 38 static `1600×900` `ui_scale 100%` Showcase Park `t = 0` views: start menu (`src/ui/management/title.zig`), loading screen (`title.zig:loadingAt`, `loading_tips.zig`), non-`1.0` UI scale / physical pixel rasterization, and conditional runtime inspector states absent at `t = 0` (dead carcasses, nests, emergencies, staff/vehicles).
- Optional minor non-blocking follow-ups noted during review: `c.window == null` polish guards on shared helpers (`counsel.zig`, `report.zig`, `report_prices.zig:tickets`, `advice.zig`, `story.zig`), `extra_top` accounting for `roster_people.selected` height on `.vehicles`/`.shifts` sub-pages (`roster.zig:50-59`), objective radio cutout tint on shaded rows (`story.zig:183`), and hint-plate width check around `~900px` with minimap (`palette.zig:649`).
