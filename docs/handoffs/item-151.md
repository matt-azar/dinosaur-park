# Dock windows and build tools work together (item-151)

Status: open

In 0.3.1 a dock window (Finances, Staff, Dinosaurs, Paleontology, Manager,
the Reserve window) stayed open while a tool key, Tab, F1 or N did what it
does, and opening a window kept the build tool. The engine closed one for the
other and sent every key to the legacy `Scene.key` layer while Finances or
Staff was open, where F, G and J switched windows instead of picking the
fence, rock and lower tools. The key comparison listed 106 such cases.

## Done

- 6f1a657 and the follow-up (`hudInfo` no longer hides the held tool
  beside Finances or Staff): the shared `Scene` (`src/view.zig`, used by both the Godot
  frontend and the SDL viewer).
  - `dockPanel`, `dockWindows`, `dropTool`, `closeWindows` beside
    `overviewMode`. Picking, swapping or putting down a tool (`selectEditor`,
    `.ruler`, `.walk`, `.inspect`, a second category click) keeps the dock
    windows and the camera. Opening a window (`.report`, `.advice`, ...,
    `.census`) keeps the tool in hand. With nothing in the other role both
    fall back to `overviewMode`, so the old behavior is unchanged there.
  - Keys with Finances or Staff open: only Esc, Backspace, plus and minus go
    to the window. Every other key takes the normal path. F1 toggles the
    interface directly (it used to go through H, which the windows
    swallowed). R and the brush shape key work on a held tool with a window
    open. The guest inspector (F8) keeps all its keys, Tab included.
  - Clicks: with a tool held, Finances and a docked Staff roster no longer
    block world clicks, and an empty-patch left click with a tool keeps the
    dock windows as well as the tool. Panning and key zoom are blocked only
    while the roster follows a worker. Terrain strokes work with Finances
    open.
  - Y (next animal) keeps windows and the tool. It only closes an inspector
    that holds the camera.
  - `src/ui/hud/hud.zig`: the walk-placement hint and the ruler draw beside
    Finances or Staff.
- `known.tsv`: all 106 "Windows and tools" lines and reserve window I and Y
  removed (31 lines left, none of them this item's).
- `accepted.tsv`: `reserve.overview.window Y`. The window now stays; the
  only difference left is the "No visible animals to follow." hint, the
  approved reserve-view change already accepted for `reserve.overview Y`
  (engine-changes 2026-12-20, item-150). Matt may want to confirm.

## Choices made (not confirmed by Matt)

- Lost engine-only shortcuts inside Finances: L borrowed and P repaid. They
  are now the flatten and path tools, as in 0.3.1. The window's buttons still
  borrow and repay. Tab no longer steps Finances or Staff pages (it is the
  walk tool, as in 0.3.1); Backspace still steps back.
- A staff roster opened by clicking a worker on the map counts as an
  inspector and closes when a tool is picked. The docked roster stays.

## Tests

- `zig build test-inputdiff`: 3,000 cases, 0 unexplained differences.
- `tests/run_all.sh -q`: ENGINE PASS.
- Godot frontend under Xvfb with a playbot (Finances + path tool, right
  click, left click on empty ground, F4, Staff + ruler, Tab): see Measured.

## Measured

Godot frontend, Showcase, Low, 1280x720 under Xvfb, driven by a playbot.
Pictures in project files `agent-shots/2026-12-21-windows-tools/`.

- Paused, F6 then P: Finances open and the Paths flyout with Path held.
  A right-drag laid path for $75 (Construction -$75 in the open Finances
  window, cash $968,555 to $968,480). A left click on empty ground kept
  both. Esc closed Finances first and kept the tool.
- Path held, F4: Dinosaurs opened beside the Paths flyout.
- F7 then B: Staff open with the ruler and its hint.
- The first run showed P picked the tool but the flyout and cursor were
  hidden while Finances or Staff was open: `Scene.hudInfo` returned before
  the editing block. Fixed in the second commit.
- The flyout's one-line hint ("Right-drag to build...") sits behind a tall
  window. 0.3.1 has the same layout. Left as is.

## Left

- Nothing known for this item. Matt's look in game.
- `src/view.zig` is still in item-142's claim (Grok, idle since 2026-12-20).
  These edits landed under rule 13 as small rebased pushes.
