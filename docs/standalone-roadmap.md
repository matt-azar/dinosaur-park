# Dinosaur Park release roadmap

**Dinosaur Park 0.5.0 was released on December 21, 2026, and `dev` is now [0.5.1-dev](versions.md).** It combines the Zig game from 0.4.0 with Godot drawing it in 0.3.1's look. Use the frozen [Godot 0.3.1 GDScript reference](versions.md) (`shipping/godot`, tag `v0.3.1`) for behavior, prices, assets, UI and visual look. Keep features unless Matt approves removal. Document intentional improvements in [engine changes](engine-changes.md). [godot-return.md](handoffs/godot-return.md) holds the design rationale, Matt's decisions of 2026-12-18 and the proposed G6 bar. The [orientation](orientation.md#what-runs-where) says how to build and run each frontend.

## Completed Zig game foundations (0.4.0-beta.1, tagged `v0.4.0-beta.1`)

| Completed | What to recheck | Where to start |
| --- | --- | --- |
| 1 · Park economy | Open a paying park, fund research, process fossils and release an animal. | [Opening](../tests/park.sh) and [research](../tests/research.sh) |
| 2 · Living park | Check visitor decisions, staff, services, animals, infrastructure and finances through a year. | [Full year](../tests/year.sh) |
| 3 · Desktop play | Start at the title, build and manage a park, save, quit and continue using the interface. | [Play guide](game-guide.md#start-at-the-title) and [viewer checks](testing-flags.md#viewer) |
| 4 · Modes and missions | Check the owner, vehicles, interiors, reserve, survival, story, missions and achievements. | [Feature coverage](engine-parity.md#animals-owner-and-modes) |
| 5 · Saved progress | Checkpoint a busy park, restart with different worker counts and check interrupted writes and recovery. | [Save guide](game-guide.md#save-and-return) and [restart test](testing-flags.md) |

These milestones remain intact in 0.5.0 because Zig continues to own simulation, world, terrain tools, kernels, saves, UI, input bindings, animation and asset loading. [0.3 save import](import-saves.md) runs from the title's Load park window.

## 0.5.0 milestones (Godot draws, Zig runs the game)

All 0.5.0 work runs on `dev` in one phase. The standalone Zig SDL3 viewer (`src/view.zig`, `src/viewer/`) stays on `dev` as a long-term native backend rather than being retired at M5, while Godot (`godot/`, `src/godot.zig`) is the primary 0.5.0 desktop frontend. The browser version of 0.5.0 is a [Godot web export](handoffs/godot-web.md). Whether to retire the older Zig WebGL build (`src/web.zig`) is Matt's call, asked on 2026-12-21.

| # | Milestone | Scope | Gate / verification |
| --- | --- | --- | --- |
| **M0** | **Freeze and set up** *(done 2026-12-18)* | Tags `v0.3.0`, `v0.3.1` and `v0.4.0-beta.1` pushed; `godot-showcase-trial` merged into `dev`; version bumped to `0.5.0-dev`; SDL renderer/packaging items (`77, 84, 97, 119, 148, 149`) and Geonomos (`100`) paused. | Completed on `dev`. |
| **M1** | **Showcase trial** *(done, `item-152`, `ba7b029e`)* | Godot draws the Showcase's terrain, water, buildings, trees and animated residents from Zig with 0.3.1's lighting and sky. | Matt reviewed the dellpc shots and benchmarks and moved on to M2. |
| **M2** | **Host foundation** *(done, `item-154`, `ba356410`)* | All host calls (HUD/windows, minimap, input, audio, saves, title → play → save → quit → Continue). | **G2a** passes: 1,380 key cases in 23 states through the Godot host match `zig build test-inputdiff`. **G2b**: identical checkpoint hashes on SDL and Godot hosts. Rerun with `tests/godot_host.sh`. |
| **M3** | **0.3.1 look on everything** *(done, `item-156`, `03135d69`; Matt's G3 approval open)* | All material families and 0.3.1's drawing policy: fixed camera ranges, capped shadows, distant tree billboards, screen-error dinosaur levels. 0.4.0's far zoom kept with fixed ranges. Ground style `--ground 040` (default) or `031` for Matt's comparison. Dinosaur and vehicle distance levels followed in `item-160`. | **G3 (Matt):** 7 views in `tests/fixtures/parity.json` plus morning, evening, reserve, interior and night; no missing kinds; triangles per matched view within 10% of 0.3.1. Independent review approved. Matt found mornings and evenings worse than 0.3.1 on 2026-12-19; the low-sun lighting fix that followed is not yet measured on a real GPU. |
| **M4** | **Presets and speed** *(done, `item-158`, `22ebd0a5`; mjapc run open)* | Low/Medium/High/Ultra take 0.3.1's ten preset values (`--preset 0..3`), far zoom with fixed ranges, shader warm-up, 0.3.1's six-shot benchmark route (`tools/godot.sh --benchmark all\|0..3`). | **G4:** dellpc GTX 1660 Ti High walk 105 fps, walk-entry stall 37.6 ms (bars 60 fps and 100 ms). Open: Matt's `mjapc` Low run, `tools/godot.sh --benchmark 0 -- --nohud` (bar 30 fps average, 1% low 25). |
| **M5** | **Platforms** *(done, `item-159`, `4d9557b4`)* | Linux, Windows and macOS Godot packages (`tools/godot-native.sh`, `tools/godot-desktop.sh`, compact Ogg Vorbis audio). The SDL3 viewer keeps compiling. | **G5** passes with `tests/godot_platforms.sh`: five GDExtensions, three packages under 900 MB, the unpacked Linux package plays outside the repository, saves verify across frontends. Open: runtime checks on Windows and a Mac. |
| **M6** | **Simulation parity** *(in progress, parallel)* | `item-150` (every key in every state), `item-151` (dock windows and tools), `item-155` (paritydiff harness), `item-161` (title and loading screen, 48 interface views). `item-153` and `item-157` (interface diff and fixes) are done. | No release bar: Matt set none (2026-12-20). Gaps against 0.3.1 are reported to him. |
| **M7** | **Release 0.5.0** *(done 2026-12-21, tag `v0.5.0`)* | Full test suites, Matt's playtest on `dellpc` and `mjapc`, packages and devlog entry. | **G7 (Matt):** Matt's explicit approval before any uploads or release promotion. |

## Standalone Zig viewer and Geonomos

- **Standalone Zig viewer:** Kept on `dev` as a long-term native backend (`./view`, `zig build viewer`). Keep it compiling across shared presentation changes. Dedicated SDL renderer optimization and packaging items (`77, 84, 97, 119, 148, 149`) stay paused.
- **Geonomos:** The [integration ledger](handoffs/geonomos.md) tracks the local core, candidate revisions, tests and license review. Per Matt's 2026-12-18 decision, Geonomos (`item-100`) was paused until 0.5.0 shipped. The comparison was repeated on 2026-12-21, and the next step waits for his go. Keep production code local until Matt approves any dependency change.
