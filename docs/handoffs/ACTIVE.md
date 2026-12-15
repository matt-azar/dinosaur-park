# Active work

Who is working on what, so two agents never edit the same files at once. Every agent (Claude threads, Codex, Grok Build) reads this before starting. The rules are in `CLAUDE.md`, "Working beside other agents".

- **Claim:** add one line below and push it before your first code change: the date, who you are, the area, the files (or folders) you will change, and your handoff file. Commit it alone (`Claim: <area>`) so a rebase conflict here is easy to settle.
- **Stay out** of files another line claims. If you need one, say so to Matt rather than edit it. Shared files everyone touches in small ways (`main.gd`'s test hooks and flag list, `tools/test/run_all.sh`'s `TESTS` table, `docs/testing-flags.md`, the `docs/` index in `CLAUDE.md`) are not claimed: add your own lines and rebase.
- **Release:** take your line out in the push that ends the work, with the handoff file current.
- **Stale:** a line older than two days with no commits in its files may be stale. Ask Matt before taking its files over.

Line format: `- YYYY-MM-DD · agent · area · files · handoff`

## Claimed

- 2026-12-15 · Claude (cloud) · guest thinking in Zig (`docs/perf/zig-todo.md` items 2 and 4) · `scripts/entities/visitor.gd` (`_think`, `_update_happiness`, `_passing` and their helpers), `scripts/entities/guest_draw.gd`, `native/src/guests.zig`, `native/src/guest_kernel.zig`, `scripts/entities/dinosaur.gd` (`watched`, `wow`, `showing`, `sight_point`, `spectacle` and the watch fields only), the matching row fields in `native/src/animals.zig` / `animal_kernel.zig` · `docs/handoffs/zig-thinking.md`
- 2026-12-15 · Claude (cloud) · engine overhead: the idle physics server and the scene tree's node count (`docs/perf/zig-todo.md`, Engine side) · `project.godot` (physics settings only), `docs/perf/zig-todo.md` · `docs/handoffs/engine-overhead.md`
- 2026-12-15 · Claude (cloud) · test hygiene: objects leaked at exit and `dinotest`'s budget under load · `scripts/render_count.gd`, exit cleanup in `scripts/main.gd` (shared), the `dinotest` line in `tools/test/run_all.sh` and its test script · `docs/handoffs/test-hygiene.md`
- 2026-12-15 · Grok Build · Low's slow frames on the showcase · `scripts/livestock.gd`, `scripts/util/shader_warm.gd`, `scripts/benchmark.gd`, `scripts/world/park_visuals.gd`, `docs/concepts/livestock.md`, `docs/concepts/performance.md`, `docs/perf/rendering.md` · `docs/handoffs/low-tail.md`
- 2026-12-14 · animation overhaul (outside agent, reviewed by Claude; code on `dev`) · dinosaur foot placement, gaits, neck and tail lag, vehicle wheels: waiting on Matt's live check in walk mode and benchmarks on `dellpc` and `mjapc`, no agent working on it now. Ask Matt before changing how these look · `scripts/entities/dino_model.gd`, `dino_feet.gd`, `wheel_set.gd`, `owner_body.gd`, `scripts/util/bone_ik.gd` · `docs/handoffs/animation-overhaul.md`
- 2026-12-15 · Codex · Binding review · `tools/rigging/{fit.py,rig.py,inspect_bind.py,test_selection.py}`, `docs/models.md`, `docs/tooling-review.md` · `docs/handoffs/binding-review.md`
