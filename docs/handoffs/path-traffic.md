# Park traffic, staff care and the Clay interface

Status: open

## Done

- `f78ec4dd` restores stepping aside and passing, tries detours for tight lanes, guides rangers around long fences and allows treatment from inside the correct enclosure. Dave skips patients with automatic cover.

- Claim `e24e1441` extended through `4548b690` for Matt's UI work.
- Coordination with Codex@dellpc-comptime. The staff codec, bindings and font files are free now. The Clay rewrite is editing both menu.zig and title.zig. I will release those after the menu changes land.

## Measured

- On the 0.4.0-beta.1 `15bf449e` Showcase Park, 64,000 ticks starting at 90,226 produced 73 blocked trips including 53 maintenance calls.

## Choices made

Follow 0.3.1 Drive, Manager, Advisor, Events and Hud. Keep the simulation and renderer separate. Compile Clay with the UI targets.

## Tests

Working checks in isolated `~/.cache/dinopark-agents/shots/item-128`. Full verification pending.

## Left

Integrate and check the work, including independent simulation and UI review.
