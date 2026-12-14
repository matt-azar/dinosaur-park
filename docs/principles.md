# Design principles

Matt, 2026-12-14. How every agent here (Claude, Codex, Grok Build, any other) builds the game. The rules in `CLAUDE.md` apply these. This file says what they are for, so you can decide the cases no rule covers. It starts from [TigerStyle](https://github.com/tigerbeetle/tigerbeetle/blob/main/docs/TIGER_STYLE.md), adapted to a game.

**When principles pull apart:** correct first, then what the player sees and feels (frame rate and quality), then simplicity. Never give up performance or quality to make code easier to read. Between frame rate and looks, the targets in `CLAUDE.md` decide: meet them, then spend what is left on looks.

## 1. No technical debt

Do it right the first time. A shortcut is rarely revisited, and every later agent builds on it.

- Find problems at design time, when they are cheap. Before writing, ask how many of this thing a big park has, what happens at 4x speed, in each mode, and in a save from last week.
- Quadratic loops over entities, unbounded searches and frame hitches do not get through.
- Fix the cause, not the symptom.
- No temporary paths, fallbacks kept "just in case", dead code or unused flags. Delete them, git keeps the history. The native library having no GDScript fallback is the model.
- What you cannot fix now goes under **Left** in your handoff with what you found, not in a TODO comment.

## 2. Performance is designed in and measured

The big wins come at design time, before anything can be measured. After that, performance is a number, not an opinion.

- **Sketch the cost first:** how many things, how often, how much each. The tick runs 15 times a game second, so 60 times a real second at 4x speed. A 60 fps frame is 16.7 ms, for logic, drawing and the GPU together. Design for the big case: the showcase with 1,000 guests, a reserve with 1,400 animals, at 4x.
- **Put a limit on everything:** work per tick, path searches, queues, retries, entity counts. Work that does not fit in one tick is spread over several.
- **Hot loops do not allocate.** Rows and buffers are sized up front or grown in batches. A GDScript loop on the tick builds no new arrays or dictionaries per entity.
- **Each feature has a budget:** state its cost before building it (ms of logic a frame on the reference scene, draw calls and triangles for anything drawn), then measure before and after. In the cloud, `--framecost=N` (a `COST` line a system) and `--rendercount`. Cloud frame times swing by 2 ms, so read small gains from the system lines. GPU figures come only from `./play --benchmark` on Matt's machines, with his OK (`docs/handoffs/assignments.md`, "Local and cloud"). How to measure: contract 5 in `docs/perf-overhaul-plan.md`.
- **Hitches count:** a frame over 33 ms misses the targets even when the mean is fine (`COST spike` lines, `Sim.SLOW_US`).
- Figures go under **Measured** in the handoff. A feature over its budget is not done: make it cheaper, or put it behind a setting (graphics presets in `CLAUDE.md`) and say so.

## 3. Data-oriented design

Design the data first: what each thing stores, how many there are, who reads and writes it, how often. The code follows.

- Things that come in hundreds or thousands are rows in tables, not nodes or objects: guests, animals, litter. A thin GDScript object over a row serves the UI and rare events.
- Loops run over arrays in row order. A kernel takes the whole batch in one call, never one call per entity from GDScript. The perf pass showed why: a kernel called once per entity saved 0.15 ms, while moving the guests' drawn state into rows took the renderer from 1.8 to 0.2 ms.
- "Who is near" goes through the spatial index (`Animals.K`), never a loop over everything.
- Drawing works the same way: MultiMesh, merged meshes, chunks culled by distance (`CLAUDE.md` Rules).
- One copy of each piece of state. A cache that can drift from its source needs a measured reason and one place that refreshes it.

## 4. Zig for the hot path, GDScript for the rest

- Anything that runs per entity per tick, or loops over the map, lives in Zig in the native library (`docs/native.md`).
- GDScript is the glue: UI, content and data tables, scenes, setup, rare events, one-off logic. Its cost is the overhead of each call, so it is fine where calls are few. Moving it to Zig would slow every content change for no frame time.
- A new mechanic may find its shape in GDScript. If it runs per entity per tick, it is not done until its loop is a kernel over rows.
- Typed GDScript everywhere: explicit types catch mistakes at parse time and run faster.
- Tools use the language their libraries need (Python for Blender, models, speech and Dave's classifier, shell for glue).

## 5. Determinism

The same seed and the same input give the same game, at any frame rate and any thread count. This is our strongest safety net: it makes every bug repeatable and proves every refactor.

- Simulated code draws random numbers only from its own seeded generator (`Sim.rng` and the others in `docs/orientation.md`, section 3). Never the global `randf()`, real time, instance ids, or anything the frame rate changes.
- Drawing reads the simulation and never writes it (`CLAUDE.md` Conventions).
- Thread jobs give the same rows with any number of threads (`docs/perf/threads.md`).
- A change that should not change behavior proves it: the same `TICKS` checksum before and after (`--ticks=N`), and `--rowsum` for guest rows. New simulated state goes into `_checksum()`.

## 6. Robust code: assert and fail loudly

- **Two kinds of error.** Operating errors are expected and handled: an old or damaged save, a missing file, a full disk, odd player input, a freed node (`Game.live`). Programmer errors are bugs, and they are asserted.
- **Assert what must be true:** arguments, results, invariants (a row index in range, a cell on the map, a count that matches its list). Assert what must never happen too. Data crossing between valid and invalid is where the bugs are.
- **Do not hide a bug at runtime** by clamping, skipping or defaulting a value that should never be wrong. Let it fail in a test, where an agent sees it.
- GDScript `assert()` prints a `SCRIPT ERROR` and stops the function, and `run_all.sh` fails any test that prints one. Release exports strip asserts, so players pay nothing for them.
- Zig's `std.debug.assert` is checked only in Debug and ReleaseSafe builds (the thread sanitizer's build is Debug). The shipped library is ReleaseFast, where a false assert is undefined behavior, so a Zig assert must hold.
- Whole-game invariants belong in tests that print a FAIL line, as `LEDGER FAIL` and `MAP FAIL` do.

## 7. One implementation, a strong default

- A mechanic is written once and shared across modes, with each mode's differences as parameters or `Game.RULES` lines (`CLAUDE.md` Rules, `docs/shared-mechanics.md`). Two copies drift: a fix lands in one and not the other.
- Before writing a mechanic, look for one that does the job and extend it.
- Break it for a good reason: sharing would cost measurable frame time or lose behavior, or the two only look alike and are meant to diverge. Write the reason in a comment at both places and in `docs/shared-mechanics.md`.

## 8. Simplicity, where it costs nothing

Prefer the simplest design that meets the performance and quality bar. Never trade performance or quality for simplicity: hand-tuned, data-oriented Zig is right where it earns its keep. Simplicity matters more with agents, not less:

- **Cost.** Every agent rereads the code on every step, so extra code is paid for in tokens and context, over and over.
- **Bugs.** Agents miss interactions they cannot see in one read. Fewer moving parts means fewer bugs that no one catches.
- **Consistency.** Agents copy simple patterns correctly. Clever, varied code makes them drift apart.

In practice: few abstractions, each earning its place. Straight control flow. No options or generality nobody asked for. Delete more readily than you add.

## 9. Consistent names and style

- Match the code around you. GDScript follows the Godot style guide. Zig follows `zig fmt` and the Zig style guide (camelCase functions, as in `native/src`).
- One word for one thing, across code, docs and UI, and never one word for two things. Use the game's nouns: exhibit, region, cell, row, tick.
- Put the unit in the name when a number has one and it is not obvious, above all cells against meters, game against real seconds, ticks against frames: `radius_m`, `wait_s`, `cost_ms`.
- Full words in new names, unless the short form is already the codebase's word for it.
- American spelling everywhere (`CLAUDE.md` Rules).
- Comments say why, not what.

## 10. Player-visible quality

A mechanic is not done until it reads correctly on screen. Correct code alone does not count.

- The player can tell what happened and why: an animation, a sound, a line in the inspector, a notification or an adviser's note.
- Look at it, from the views a player uses (first person too), in each mode it is in: a screenshot (`CLAUDE.md` Testing) or a picture flag (`docs/testing-flags.md`).
- It fits the game's look (the graphics rule in `CLAUDE.md`, `docs/art-direction.md`) and its text rules (`CLAUDE.md` Rules).
- Rough edges are bugs: an animal clipping a fence, a guest stuck at a corner, a button that does nothing.

## 11. Leave it documented

The next agent starts from what you wrote, not from what you remember.

- A handoff for anything beyond a one-commit fix (`CLAUDE.md`, "Working beside other agents").
- A note in the area's `docs/` file: what it does, each decision with who made it and when, the test flags. Mark which figures are Matt's and which are an agent's own, not yet confirmed.
- Commit messages name the feature and say what changed and why. A test says at its top what it checks and how.
- Docs change in the same push as the code. A stale note misleads every agent that reads it.
