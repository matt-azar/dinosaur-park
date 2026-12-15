# Active work

Who is working on what, so two agents never edit the same files at once. Every agent (Claude threads, Codex, Grok Build) reads this before starting. The rules are in `CLAUDE.md`, "Working beside other agents".

- **Claim:** add one line below and push it before your first code change: the date, who you are, the area, the files (or folders) you will change, and your handoff file. Commit it alone (`Claim: <area>`) so a rebase conflict here is easy to settle.
- **Stay out** of files another line claims. If you need one, say so to Matt rather than edit it. Shared files everyone touches in small ways (`main.gd`'s test hooks and flag list, `tools/test/run_all.sh`'s `TESTS` table, `docs/testing-flags.md`, the `docs/` index in `CLAUDE.md`) are not claimed: add your own lines and rebase.
- **Release:** take your line out in the push that ends the work, with the handoff file current.
- **Stale:** a line older than two days with no commits in its files may be stale. Ask Matt before taking its files over.

Line format: `- YYYY-MM-DD · agent · area · files · handoff`

## Claimed

- 2026-12-14 · animation overhaul (outside agent, reviewed by Claude; code on `dev`) · dinosaur foot placement, gaits, neck and tail lag, vehicle wheels: waiting on Matt's live check in walk mode and benchmarks on `dellpc` and `mjapc`, no agent working on it now. Ask Matt before changing how these look · `scripts/entities/dino_model.gd`, `dino_feet.gd`, `wheel_set.gd`, `owner_body.gd`, `scripts/util/bone_ik.gd` · `docs/handoffs/animation-overhaul.md`
- 2026-12-15 · Claude · herbivores reaching food and water a fence keeps their body from (Brachiosaurus starving beside a tree by a fence) · `scripts/entities/dinosaur.gd` (feeding and drinking errands only) · no handoff (one thread)
- 2026-12-15 · Claude · vehicles stopping for people (guests, staff, the owner on foot) and keeping their bodies off buildings · `scripts/entities/drive.gd`, `scripts/vehicle_body_test.gd`, the body checks in `native/src/map.zig` / `map_kernel.zig`, vehicles' people push in `scripts/park_sim.gd`, stepping aside in `scripts/entities/staff_walker.gd` · `docs/handoffs/vehicle-people-buildings.md`
- 2026-12-15 · Grok Build · Hottest GDScript into Zig · `docs/handoffs/hot-path-zig.md`, `scripts/entities/visitor.gd`, `scripts/entities/guest_draw.gd`, `scripts/entities/animals.gd`, `scripts/entities/stock.gd`, `scripts/entities/crowd.gd`, `scripts/livestock.gd`, `native/src/guests.zig`, `native/src/guest_kernel.zig`, `native/src/animals.zig`, `native/src/animal_kernel.zig`, `docs/perf/guests.md`, `docs/perf/animals.md`, `docs/concepts/performance.md` (NOT `walkStep`, `slideAlong` or `shuffle` in `native/src/animals.zig`: carved out to the Claude thread "Stop dinosaurs getting stuck on fences", the next line, coordinator 2026-12-15 06:35 UTC; see grok-12 in `assignments.md`) · `docs/handoffs/hot-path-zig.md`
- 2026-12-15 · Claude · dinosaurs stuck on fences: the walker's turning, backing off and giving up a way (`walkStep`, `slideAlong`, `shuffle` and their helpers in `native/src/animals.zig`, coordinator's OK 06:35 UTC), what a blocked way does in `Dinosaur._moved` / `_route_to`, the probe `scripts/dino_stuck_test.gd` · `docs/handoffs/dino-fence-stuck.md`
- 2026-12-15 · Codex · Exhibit fences and sliding gates · `scripts/world/park_visuals.gd`, `scripts/world/fence_part.gd`, `scripts/world/gates.gd`, `scripts/util/tex.gd`, `docs/art-direction.md` · `docs/handoffs/paleoart-fences.md`
