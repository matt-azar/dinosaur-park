# Working on Dinosaur Park

This is the shared rulebook for every agent. Before starting, read the [design principles](docs/principles.md), [assignment procedures](docs/handoffs/assignments.md) and [generated claims](docs/handoffs/ACTIVE.md). Follow [orientation](docs/orientation.md) to the relevant area guide. Keep area-specific details there and use the [history index](docs/history.md) for earlier decisions.

## Rules

- Call the main game **Dinosaur Park**. Develop it on `dev`. Use Zig as an engine description only when relevant. Use the frozen [Godot 0.3.1 GDScript reference on shipping/godot](docs/versions.md) (`0ac406c5`, tag `v0.3.1`) as the reference for features, prices, layout, interactions and quality. Inspect the relevant reference before redesigning a feature. Keep every feature unless Matt approves its removal. Record deliberate differences and their benefits in [engine changes](docs/engine-changes.md). Backward compatibility never dictates architecture or release criteria. Convert 0.3 saves only through [the importer](docs/import-saves.md), which the title's Load park window and the `importer` tool share (Matt, 2026-12-21). The live save format stays independent of it.
- Retain the game's own characters, levels, text, art and sound. Track sources and licenses. Follow [Living Paleoart](docs/art-direction.md) and 0.3.1's lighting and look for people, animals, buildings, terrain, plants and UI. Since **0.5.0**, Godot (`godot/`, GL Compatibility) draws the Zig game via GDExtension (`src/godot.zig`) as the primary desktop frontend. Keep the standalone Zig SDL3 viewer (`src/view.zig`) compiling on `dev` as a long-term native backend, and keep the older Zig browser build (`src/web.zig`) until Matt decides whether to retire it. Inspect changes in the views a player actually uses, including on foot.
- Treat `dellpc` as a gaming laptop with a dedicated GPU. Start at High and measure Ultra in the same scenes, aiming for 60 fps. Medium is a comparison preset. Keep the 30 fps Low goal on `mjapc`. Pay attention to hitches and first person. Batch rendering, cull distant chunks and put expensive detail behind settings. Desktop quality takes priority over browser limitations.
- Use American English for player text, identifiers, files, documentation and comments. Preserve third-party names. Keep player text short, use “carnivore” and “herbivore” and omit semicolons. Use the guest's own pronouns. Preserve dialog when correcting spelling. Update the speech index and manifest hash together for spelling-only changes so clips can be reused.
- Use [version labels](docs/versions.md) in comparisons, handoffs and measurements. Work stays in this repository. Keep the local core independent of game and platform code. Geonomos is a separate candidate. Its next step waits for Matt. Preserve local implementations until Matt approves a dependency switch and removal. Flag changes to `src/kernels/rng.zig`, Zig 0.17.1 or how builds expose `park` in advance. Record the versions and result in the [integration ledger](docs/handoffs/geonomos.md).

## Package layout

- Work from the repository root. [build.zig](build.zig) owns build steps and [build.zig.zon](build.zig.zon) owns package metadata. Use `tools/standalone.sh version` for the actual game revision. Read the game version and minimum Zig version from `build.zig.zon`. `0.5.0` is released (tag `v0.5.0`) and `dev` is `0.5.1-dev`. Follow the [release rule](docs/versions.md) for the next one. Tag `v0.4.0-beta.1` preserves the pre-0.5.0 standalone Zig snapshot. Use the frozen Godot `0.3.1` reference on `shipping/godot` (`v0.3.1`) for comparisons. The Devlog 3 release on `master` is `0.3.0` (`v0.3.0`).
- Treat `src/trace/tracy/` (Tracy 0.14.1 client) and `src/ui/clay/clay.h` (Clay) as vendored third-party code. They stay in the repository so profiling and builds work offline. `.ignore` and `.gitattributes` keep them out of searches and GitHub's language stats. Don't read, edit or count them as ours. Upgrade them only as their READMEs say.
- Put Zig application code in `src/`, the Godot 0.5.0 frontend in `godot/`, authored content and generated catalog outputs in `data/`, assets in `assets/`, and operational scripts in `tools/`. Put end-to-end scenarios and fixtures in `tests/`. Keep focused Zig checks beside their owners. The [source map](docs/zig-engine.md#repository-layout) explains the entry points and internal viewer checks.
- Use `@import("content")` for shared data types and embedded game files. Keep the content module independent of simulation, presentation and platform code. Preserve the isolated `src/core/` tests and the `park` interface. Keep direct compiler commands, packaging, source exports and candidate comparisons in sync with the build graph.

## Conventions

- Run the simulation at 15 fixed ticks per game second. Apply commands in deterministic order and keep simulation RNG streams seeded and separate from drawing. Use stable row ordering and deterministic merges across worker counts. Rendering reads snapshots and interpolates. Camera motion and UI timing stay independent of simulation speed.
- Share one implementation per mechanic across park, reserve, survival and missions. Start with existing behavior and parameterize differences. Document any exception under [principle 7](docs/principles.md). Keep persistent state in the owning system and cover serialization, validation, restart and deterministic replay when relevant.
- Keep park rules in `src/game/`, terrain and edits in `src/world/`, and batch algorithms in [kernels](docs/kernels.md). Use `@import("park")` outside that module. Maintain editable data in `data/source.json` and rebuild its generated outputs. Follow `zig fmt` on changed Zig code.
- Keep controls rebindable and derive prompts from the active bindings. Respect contextual actions and scroll-wheel behavior. Keep the in-world office computer separate from management windows.

## Working beside other agents

Matt can assign an outcome directly to a parent agent. That agent owns the result through integration, checks, regular pushes and handoff. Delegate independent work at your discretion under [rule 12](docs/handoffs/assignments.md#rules-for-every-task). Include delegated files in the parent’s claim. Coordinate directly through the shared records when another parent is active. No standing oversight agent is assumed.

1. Use your own clone on `dev`. Fetch and rebase before starting and before pushing. Keep ordinary work off other branches. Leave Matt's checkout, personal saves in `assets/parks/`, and real player profiles alone. Observe the [limits on spending, GPU use and outside actions](docs/handoffs/assignments.md#rules-for-every-task). Publishing and releases require explicit direction.
2. Read `tools/agents/status.sh --once` and `tools/agents/work.py active --rev origin/dev`. Use the [assignment commands](docs/handoffs/assignments.md#how-work-reaches-you) to create or claim one [record](docs/handoffs/items/) per outcome. Use a distinct parent name and a separate `--path` per file or directory. Push the claim before editing. A claim lapses after [six hours without a commit](docs/handoffs/assignments.md#lapsed-claims) and covers at most 60 files. A one-commit fix in an unclaimed file is exempt. For overlaps follow rule 13. Run `tools/agents/status.sh --check-claims` after staging and again after rebasing. Leave unattended dispatch disabled unless Matt requests it.
3. Commit and push working stages regularly. Preserve everyone else's edits. End each commit message with `Agent: <kind>@<machine>`, for example `Agent: Codex@dellpc`. Claude threads retain their attribution lines.
4. **Handoff file.** For work beyond one commit keep `docs/handoffs/<topic>.md` current. Below its title write `Status: open` or `Status: done`. Include Done with commits, Measured, Choices made, Workarounds if any, Tests with commands, and Left. Record verified milestones with `work.py progress`. Flag consequential simulation, save, architecture or graphics work with `--risk` and obtain a focused independent review of the verified commit. Record it with `work.py review`. Use `work.py finish` or `work.py pause` and push with the handoff. For an interruption, fetch and run `tools/agents/work.py recover <id>` before touching local edits.

## Skills

Each [skill](.claude/skills/) is a short procedure for a recurring job. It gives the order of steps and the reasons, and links to the guide that owns the details. Read the one that fits before starting. Open the file yourself. Only a Claude Code session started inside this repository lists them by name. When a procedure changes, update its guide and the skill in the same push.

| Skill | Read it when |
| --- | --- |
| [park-assignment](.claude/skills/park-assignment/SKILL.md) | Claiming, resuming, reviewing, pausing or finishing work, and writing its handoff |
| [park-verify](.claude/skills/park-verify/SKILL.md) | Choosing the smallest check for a change, or proving a simulation or save change is deterministic |
| [park-playtest](.claude/skills/park-playtest/SKILL.md) | Running the game to look at a change: isolated profile, GPU lock, scripted play, repeatable pictures |
| [park-benchmark](.claude/skills/park-benchmark/SKILL.md) | Measuring frame rate, hitches or tick cost, and recording figures others can repeat |
| [park-reference](.claude/skills/park-reference/SKILL.md) | Checking 0.3.1 before changing a feature, price, layout or key, and logging a deliberate difference |
| [park-content](.claude/skills/park-content/SKILL.md) | Editing catalog data, models, player text or spoken lines |

## Setting up and running

On Linux run `tools/setup.sh`, ensure `~/.local/bin` is on PATH and check `zig version`. Use `zig build godot` to build the Godot 0.5.0 host library into `godot/bin/`, `./play` (`dinopark`, which runs `tools/godot.sh`) to build and open the Godot frontend (Godot 4.7 on PATH as `godot`), `./view` (`dinopark-view`) for the standalone SDL3 viewer, `tools/run.sh --help` for the simulator and `tools/standalone.sh version` for the revision. Follow the [isolated profile instructions](docs/testing-flags.md) during development. See [orientation](docs/orientation.md) for the source tree and build guides.

## Testing

Run the smallest useful check for each change. Use `zig build test-core` for the independent core, `zig build test` for Zig tests and `tests/run_all.sh -q` for the headless suite. `tests/godot_host.sh` runs the Godot frontend's gates. Compare identical seeded runs and checkpoints for simulation changes. Check visible work in the viewer. For build and packaging changes use the [clean source build](docs/standalone-build.md). Documentation-only edits need a link and command review. Keep testing proportionate. Record what ran, what differed and any unverified platforms.
