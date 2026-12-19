# Clean up and update all docs · item 162
Status: done

Claude@cloud-docs · Dinosaur Park 0.5.0-dev · December 19, 2026 · Matt: "Clean up and update all docs"

## Done

- Folded 32 finished handoffs into the living docs and removed them. Each has a line under "Handoffs folded on December 19, 2026" in the [history index](../history.md). Gameplay went to the game guide, mechanics, parity and survival notes; rendering and frame cost to `docs/perf/`, art direction and models; compile-time work to the comptime audit; coordination proposals to [assignments](assignments.md#proposed-not-adopted).
- Checked every living doc against the code: README, AGENTS.md (facts only), orientation (a "What runs where" table for Godot, SDL3 and browser, and every living note now linked), versions, roadmap (M1 to M5 done with their commits), build, desktop and web packaging, kernels (23 files), principles (paths only), tool and data READMEs (speech now names the Zig functions). Perf notes say which renderer each figure is for.
- Art direction keeps the style guide. The December 14 to 16 audit and production record are linked at their identical frozen copy.
- Links to removed handoffs in `engine-changes.md`, `testing-flags.md`, `zig-engine.md` and two comparison notes now point at the pinned copy (link-only edits beside item-142's claim).

## Measured

Every relative link and anchor in every Markdown file outside `behavior-diff/` resolves (scripted check). No British spelling in any doc outside one table header in item-142's herd comparison.

## Choices made

- Left alone because other threads are writing them: the godot-* handoffs, ui-diff, ui-fixes, distance-meshes, water-routing and every open handoff.
- `docs/perf-overhaul-plan.md` is now a four-point pointer. Suggest merging it into principles as a Performance section.

## Tests

Documentation only. `python3` link check over all docs, `tools/agents/status.sh --check-claims`.

## Left

- When the 0.5.0 frontend work settles, fold godot-host, godot-look, godot-platforms, godot-presets and godot-trial into a living `docs/godot.md` (gates, presets, benchmark figures) linked from orientation, and repoint `tools/godot.sh` line 3.
- `docs/testing-flags.md` (item-142's claim) does not yet list `tests/godot_host.sh` and `tests/godot_platforms.sh` and their flags.
- The SDL viewer still reads `tail_bend`, always 0 since the flexible tail, so its tails can pass through fences.
