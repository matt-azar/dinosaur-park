# Active work

Who is working on what, so two agents never edit the same files at once. Every agent (Claude threads, Codex, Grok Build) reads this before starting. The rules are in `CLAUDE.md`, "Working beside other agents".

- **Claim:** add one line below and push it before your first code change: the date, who you are, the area, the files (or folders) you will change, and your handoff file. Commit it alone (`Claim: <area>`) so a rebase conflict here is easy to settle.
- **Stay out** of files another line claims. If you need one, say so to Matt rather than edit it. Shared files everyone touches in small ways (`main.gd`'s test hooks and flag list, `tools/test/run_all.sh`'s `TESTS` table, `docs/testing-flags.md`, the `docs/` index in `CLAUDE.md`) are not claimed: add your own lines and rebase.
- **Release:** take your line out in the push that ends the work, with the handoff file current.
- **Stale:** a line older than two days with no commits in its files may be stale. Ask Matt before taking its files over.

Line format: `- YYYY-MM-DD · agent · area · files · handoff`

## Claimed

- 2026-12-14 · Grok Build · Determinism: seats and thread runs · `scripts/entities/seating.gd`, `scripts/entities/vehicle.gd`, `scripts/entities/visitor.gd` (guest number only if the seat key needs it), `scripts/entities/dinosaur.gd` (campfire circle salt only), `scripts/world/interior_guests.gd` (indoor dwell salt only), `scripts/thread_test.gd`, row-kernel callers in `scripts/entities/guest_draw.gd` and `scripts/entities/animals.gd`, `native/src/guests.zig`, `native/src/animals.zig`, `native/src/jobs.zig`, `docs/perf/threads.md`, `docs/concepts/owner.md` · `docs/handoffs/determinism-leaks.md`
- 2026-12-14 · animation overhaul (outside agent, reviewed by Claude; code on `dev`) · dinosaur foot placement, gaits, neck and tail lag, vehicle wheels: waiting on Matt's live check in walk mode and benchmarks on `dellpc` and `mjapc`, no agent working on it now. Ask Matt before changing how these look · `scripts/entities/dino_model.gd`, `dino_feet.gd`, `wheel_set.gd`, `owner_body.gd`, `scripts/util/bone_ik.gd` · `docs/handoffs/animation-overhaul.md`
- 2026-12-14 · Codex · Building interiors · `scripts/world/interior.gd`, `scripts/entities/employee.gd`, interior props in `tools/environment/` and `assets/environment/`, `docs/concepts/interiors-story.md`, `docs/art-direction.md`, `docs/handoffs/living-paleoart.md` · `docs/handoffs/paleoart-interiors.md`
