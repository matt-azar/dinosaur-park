# Dinosaur Park release roadmap

**[Dinosaur Park 0.5.0-dev](versions.md) combines the Zig game from 0.4.0 with Godot drawing it in 0.3.1's look.** Use the frozen [Godot 0.3.1 GDScript reference](versions.md) (`shipping/godot`, tag `v0.3.1`) for behavior, prices, assets, UI and visual look. Keep features unless Matt approves removal. Document intentional improvements in [engine changes](engine-changes.md). See [godot-return.md](handoffs/godot-return.md) for the full design rationale and comparison details, and [godot-trial.md](handoffs/godot-trial.md) for active M1 progress.

## Completed Zig game foundations (0.4.0-beta.1, tagged `v0.4.0-beta.1`)

| Completed | What to recheck | Where to start |
| --- | --- | --- |
| 1 · Park economy | Open a paying park, fund research, process fossils and release an animal. | [Opening](../tests/park.sh) and [research](../tests/research.sh) |
| 2 · Living park | Check visitor decisions, staff, services, animals, infrastructure and finances through a year. | [Full year](../tests/year.sh) |
| 3 · Desktop play | Start at the title, build and manage a park, save, quit and continue using the interface. | [Play guide](game-guide.md#start-at-the-title) and [viewer checks](testing-flags.md#viewer) |
| 4 · Modes and missions | Check the owner, vehicles, interiors, reserve, survival, story, exercises, missions and achievements. | [Feature coverage](engine-parity.md#animals-owner-and-modes) |
| 5 · Saved progress | Checkpoint a busy park, restart with different worker counts and check interrupted writes and recovery. | [Save guide](game-guide.md#save-and-return) and [restart test](testing-flags.md) |

These milestones remain intact in 0.5.0 because Zig continues to own simulation, world, terrain tools, kernels, saves, UI, input bindings, animation and asset loading. [Legacy conversion](import-saves.md) remains an offline convenience.

## 0.5.0 milestones (Godot draws, Zig runs the game)

All 0.5.0 work runs on `dev` in one phase. The standalone Zig SDL3 viewer (`src/view.zig`, `src/viewer/`) stays on `dev` as a long-term native backend rather than being retired at M5, while Godot (`godot/`, `src/godot.zig`) is the primary 0.5.0 desktop frontend. The current Zig WebGL browser build stays until desktop 0.5.0 ships.

| # | Milestone | Scope | Gate / verification |
| --- | --- | --- | --- |
| **M0** | **Freeze and set up** *(done)* | Tags `v0.3.0`, `v0.3.1` and `v0.4.0-beta.1` pushed; `godot-showcase-trial` merged into `dev`; version bumped to `0.5.0-dev`; SDL renderer/packaging items (`77, 84, 97, 119, 148, 149`) and Geonomos (`100`) paused; `AGENTS.md`, `versions.md`, `engine-parity.md` and this roadmap updated. | Completed on `dev`. |
| **M1** | **Showcase trial** *(in progress)* | Godot draws the Showcase's terrain, water, buildings, trees and animated residents from Zig with 0.3.1's lighting and sky ([godot-trial.md](handoffs/godot-trial.md)). Run on `dellpc` and `mjapc`. | **Matt review:** no pass/fail bar and no automatic fallback; report screenshots, triangle counts and frame times for Matt to decide the next step. |
| **M2** | **Host foundation** | Implement all remaining host calls (HUD/windows, minimap, input, audio, saves, full title → play → save → quit → continue loop). | **G2a:** key comparison (`zig build test-inputdiff`, 23 states / 1,380 cases) through the Godot host matches headless Zig. **G2b:** scripted session gives identical checkpoint hashes on SDL and Godot hosts. `tests/run_all.sh -q` passes. |
| **M3** | **0.3.1 look on everything** | Port all material families (ground/water/sky, rigid scenery/buildings/fences/roads/bridges, foliage, skinned creatures/people, effects/rain/litter/lamps, interiors/office) and move drawing policy to 0.3.1's fixed camera ranges, capped shadows, distant tree billboards and screen-error dino LODs. Keep 0.4.0's far zoom with fixed ranges. | **G3 (Matt):** 7 views in `tests/fixtures/parity.json` plus morning, evening, reserve, interior and night approved; no missing kinds; triangles per matched view within 10% of 0.3.1. |
| **M4** | **Presets and speed** | Map Low/Medium/High/Ultra presets to 0.3.1 values (shadow distance/splits/atlas, render distance, `lod_pixels`, clutter, detail, render scale), keep far zoom with fixed ranges, warm up shaders under the loading screen. | **G4 (Matt; `mjapc` needs his go):** 0.3.1 benchmark route on `mjapc` Low ≥ 30 fps average (1% low ≥ 25); `dellpc` High ≥ 60 fps in first person; no stall over 100 ms entering walk mode. |
| **M5** | **Platforms** | Linux, Windows (cross-built, Wine plus real hardware if available) and macOS Godot+Zig packages. Keep the standalone Zig SDL3 viewer compiling on `dev` as a long-term secondary frontend. | **G5:** install, launch, play, save, load and quit on each platform; saves transfer across platforms. |
| **M6** | **Simulation parity** *(parallel)* | Continue `item-142` (647 comparison cases, reserve ecology hunting regression, 1-year finances, Critics' Week rating), `item-150` (remaining modes/states) and `item-151` (dock windows/tools). | **G6:** release bar pending Matt's confirmation (target proposal in [godot-return.md](handoffs/godot-return.md)). |
| **M7** | **Release 0.5.0** | Full test suites, Matt's playtest on `dellpc` and `mjapc`, packages and devlog entry. | **G7 (Matt):** Matt's explicit approval before any uploads or release promotion. |

## Standalone Zig viewer and Geonomos

- **Standalone Zig viewer:** Kept on `dev` as a long-term native backend (`./play`, `zig build viewer`). Keep it compiling across shared presentation changes; pause dedicated SDL renderer optimization and packaging items (`77, 84, 97, 119, 148, 149`) while 0.5.0 ships.
- **Geonomos:** The [integration ledger](handoffs/geonomos.md) tracks the local core, candidate revisions, tests and license review. Per Matt's 2026-12-18 decision, Geonomos (`item-100`) is paused with no agent time until Dinosaur Park 0.5.0 ships. Keep production code local until Matt approves any dependency change.
