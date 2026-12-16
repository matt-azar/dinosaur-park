# Engine changes from the Godot game

The standalone Zig engine (`engine/`, [docs/zig-engine.md](zig-engine.md)) is the game's future: Matt, 2026-12-16 17:15 UTC, "I want the engine to eventually replace godot completely", and 17:17 UTC, "I want codex to have the freedom to make the game better at its discretion rather than constraining it to fit the current game".

So in the engine, Codex may keep the engine's design where it judges it better than the Godot game's, and may redesign mechanics it thinks are weak. This file is how Matt keeps the last word: every deliberate difference from how the Godot game looks or plays is listed here, in the push that makes it, so he can veto any of them.

## Guardrails
- No feature of the current game is dropped without Matt's say. The list of what the game has and where the engine stands is item-76's `docs/engine-parity.md`. Dropping or postponing a feature for good is a question for Matt (rule 5 in `docs/handoffs/assignments.md`), not a line here.
- Shared low-level Zig stays one copy in `native/src`, used by the game and the engine: the map and its queries, routes and path search, rows, the spatial index, motion kernels, RNG, jobs, the ground mesher. A better version replaces the old one there and the Godot game's `TICKS` and tests still pass.
- The picks in the overlap map (`docs/handoffs/zig-overlap.md`) are Codex's to decide. Each pick that changes behavior from the Godot game gets a line here.
- A fix of a plain bug, or making something work as its doc says, needs no line.
- The shipped Godot game keeps working on `dev` until the engine replaces it. Moving it onto engine code is optional, wherever it helps.

## How to add a change
One line each, newest last, in the push that makes the change:

`- YYYY-MM-DD · item-N · area · what is different from the Godot game, and why · commit · how to see it (a test, a flag, a picture)`

When Matt vetoes one, mark it `VETOED (Matt, date)` and write the item that puts it back. Nothing is deleted from this list.

## Changes
- 2026-12-16 · item-74 · dinosaur stride · The viewer keeps all 65 authored limb keys on each track. Godot reduces the keys during its 30 Hz import. Keeping the original timing reduced the largest measured horizontal foot drift from 14.4 to 5.1 mm. · `b123b618` · Run `zig test --dep park -Mroot=engine/model_test.zig -Mpark=native/src/standalone.zig --test-filter 'dinosaur rigs'` at the repository root for the 484 flat and sloped cases.
