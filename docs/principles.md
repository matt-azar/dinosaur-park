# Design principles

Matt, 2026-12-14. How every agent here builds the game. The [shared rules](../AGENTS.md) apply these principles. This file says what they are for, so you can decide the cases no rule covers. It starts from [TigerStyle](https://github.com/tigerbeetle/tigerbeetle/blob/main/docs/TIGER_STYLE.md), adapted to a game.

**When principles pull apart:** correct first, then what the player sees and feels (frame rate and quality), then simplicity. Never give up performance or quality to make code easier to read. Between frame rate and looks, the targets in `AGENTS.md` decide: meet them, then spend what is left on looks.

## 1. No technical debt

Do it right the first time. A shortcut is rarely revisited, and every later agent builds on it.

- Find problems at design time, when they are cheap. Before writing, ask how many of this thing a big park has, what happens at 4x speed, in each mode, and in a save from last week.
- Quadratic loops over entities, unbounded searches and frame hitches do not get through.
- Fix the cause, not the symptom.
- Remove unused flags, dead code and superseded paths. Git preserves the history.
- What you cannot fix now goes under **Left** in your handoff with what you found, not in a TODO comment.

## 2. Performance is designed in and measured

The big wins come at design time, before anything can be measured. After that, performance is a number, not an opinion.

- **Sketch the cost first:** how many things, how often, how much each. The tick runs 15 times a game second, so 60 times a real second at 4x speed. A 60 fps frame is 16.7 ms, for logic, drawing and the GPU together. Design for the big case: the showcase with 1,000 guests, a reserve with 1,400 animals, at 4x.
- **Put a limit on everything:** work per tick, path searches, queues, retries, entity counts. Work that does not fit in one tick is spread over several.
- **Hot loops do not allocate.** Size rows and buffers up front or grow them in batches.
- **Each feature has a budget.** Estimate the cost and measure comparable scenes before and after. Record the save, revision, window size and settings. Use the [viewer benchmark](testing-flags.md#viewer) on authorized hardware for GPU figures.
- **Hitches count.** A frame over 33 ms misses the target even when the mean looks fine.
- Figures go under **Measured** in the handoff. A feature over its budget is not done: make it cheaper, or put it behind a setting (graphics presets in `AGENTS.md`) and say so.

## 3. Data-oriented design

Design the data first: what each thing stores, how many there are, who reads and writes it, how often. The code follows.

- Represent large populations such as guests and animals with rows in tables. Give UI and rare events stable handles.
- Process contiguous batches in row order. Pass whole batches to the kernels.
- Use the spatial index for nearby entities.
- Batch similar geometry and cull distant chunks before drawing.
- One copy of each piece of state. A cache that can drift from its source needs a measured reason and one place that refreshes it.

## 4. Zig throughout the game

- Keep hot loops in [kernels](kernels.md). Keep gameplay rules in the system that owns their state.
- The CLI, desktop and browser share the same simulation. Presentation code reads the world through explicit interfaces.
- Tools can use Python, shell or other appropriate languages offline. Keep content sources editable and packed outputs reproducible.
- Keep the [local core](../src/core) independent of Dinosaur Park data and host code.
- Tools use the language their libraries need (Python for Blender, models, speech and Dave's classifier, shell for glue).

## 5. Determinism

The same seed and the same input give the same game, at any frame rate and any thread count. This is our strongest safety net: it makes every bug repeatable and proves every refactor.

- Simulated code draws only from its seeded streams. Keep presentation randomness separate.
- Drawing reads the simulation and never writes it ([Conventions](../AGENTS.md#conventions)).
- Parallel jobs produce the same rows and event order at any supported thread count.
- Prove a refactor preserves behavior by comparing [replay and checkpoint results](testing-flags.md#deterministic-run). Include new persistent state in save, restore and validation.

## 6. Robust code: assert and fail loudly

- Handle expected failures such as damaged saves, missing files, a full disk or invalid player input. Treat a violated internal invariant as a programming error.
- **Assert what must be true:** arguments, results, invariants (a row index in range, a cell on the map, a count that matches its list). Assert what must never happen too. Data crossing between valid and invalid is where the bugs are.
- **Do not hide a bug at runtime** by clamping, skipping or defaulting a value that should never be wrong. Let it fail in a test, where an agent sees it.
- Use explicit errors for untrusted input and operations that can fail at runtime.
- Use Zig assertions for internal invariants. Exercise them in Debug or ReleaseSafe. Never depend on an assertion to guard untrusted input.
- Test whole-game invariants using deterministic scenarios that fail the command on a mismatch.

## 7. One implementation, a strong default

- Write each mechanic once and share it across modes, with differences as parameters. Two copies drift when fixes land in only one.
- Before writing a mechanic, look for one that does the job and extend it.
- Break it for a good reason: sharing would cost measurable frame time or lose behavior, or the two only look alike and are meant to diverge. Write the reason in a comment at both places and in the area's note in `docs/` (the old `docs/shared-mechanics.md` audit is in the [history index](history.md)).

## 8. Simplicity, where it costs nothing

Prefer the simplest design that meets the performance and quality bar. Never trade performance or quality for simplicity: hand-tuned, data-oriented Zig is right where it earns its keep. Simplicity matters more with agents, not less:

- **Cost.** Every agent rereads the code on every step, so extra code is paid for in tokens and context, over and over.
- **Bugs.** Agents miss interactions they cannot see in one read. Fewer moving parts means fewer bugs that no one catches.
- **Consistency.** Agents copy simple patterns correctly. Clever, varied code makes them drift apart.

In practice: few abstractions, each earning its place. Straight control flow. No options or generality nobody asked for. Delete more readily than you add.

## 9. Consistent names and style

- Match the surrounding code. Follow the Zig style guide and use `zig fmt`.
- One word for one thing, across code, docs and UI, and never one word for two things. Use the game's nouns: exhibit, region, cell, row, tick.
- Put the unit in the name when a number has one and it is not obvious, above all cells against meters, game against real seconds, ticks against frames: `radius_m`, `wait_s`, `cost_ms`.
- Full words in new names, unless the short form is already the codebase's word for it.
- American spelling everywhere ([project rules](../AGENTS.md#rules)).
- Comments say why, not what.

## 10. Player-visible quality

A mechanic is not done until it reads correctly on screen. Correct code alone does not count.

- The player can tell what happened and why: an animation, a sound, a line in the inspector, a notification or an adviser's note.
- Inspect each affected mode and view, including first person. Use [repeatable pictures](testing-flags.md#viewer) and play through interactions.
- It fits the game's look (the graphics rule in `AGENTS.md`, `docs/art-direction.md`) and its text rules ([project rules](../AGENTS.md#rules)).
- Rough edges are bugs: an animal clipping a fence, a guest stuck at a corner, a button that does nothing.

## 11. Leave it documented

The next agent starts from what you wrote, not from what you remember.

- A handoff for anything beyond a one-commit fix ([Working beside other agents](../AGENTS.md#working-beside-other-agents)).
- A note in the area's `docs/` file: what it does, each decision with who made it and when, the test flags. Mark which figures are Matt's and which are an agent's own, not yet confirmed.
- Commit messages name the feature and say what changed and why. A test says at its top what it checks and how.
- Docs change in the same push as the code. A stale note misleads every agent that reads it.
