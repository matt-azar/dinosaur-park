# Active work

Who is working on what, so two agents never edit the same files at once. Every agent (Claude threads, Codex, Grok Build) reads this before starting. The rules are in `CLAUDE.md`, "Working beside other agents".

- **Claim:** add one line below and push it before your first code change: the date, who you are, the area, the files (or folders) you will change, and your handoff file. Commit it alone (`Claim: <area>`) so a rebase conflict here is easy to settle.
- **Stay out** of files another line claims. If you need one, say so to Matt rather than edit it. Shared files everyone touches in small ways (`main.gd`'s test hooks and flag list, `tools/test/run_all.sh`'s `TESTS` table, `docs/testing-flags.md`, the `docs/` index in `CLAUDE.md`) are not claimed: add your own lines and rebase.
- **Release:** take your line out in the push that ends the work, with the handoff file current.
- **Stale:** a line older than two days with no commits in its files may be stale. Ask Matt before taking its files over.

Line format: `- YYYY-MM-DD · agent · area · files · handoff`

## Claimed

- 2026-12-15 · Grok Build · Dinosaurs stuck on fences · `native/src/animals.zig`, `native/src/animal_kernel.zig`, `scripts/entities/animals.gd`, `scripts/entities/dinosaur.gd`, `scripts/entities/dino_routine.gd`, `native/src/route.zig`, `scripts/dino_stuck_test.gd`, `scripts/fence_stuck_test.gd`, `docs/concepts/movement.md` · `docs/handoffs/dino-fence-stuck.md`
- 2026-12-14 · animation overhaul (outside agent, reviewed by Claude; code on `dev`) · dinosaur foot placement, gaits, neck and tail lag, vehicle wheels: waiting on Matt's live check in walk mode and benchmarks on `dellpc` and `mjapc`, no agent working on it now. Ask Matt before changing how these look · `scripts/entities/dino_model.gd`, `dino_feet.gd`, `wheel_set.gd`, `owner_body.gd`, `scripts/util/bone_ik.gd` · `docs/handoffs/animation-overhaul.md`
- 2026-12-15 · Codex · Giant sequoia · `assets/environment/giant_c.*`, `assets/environment/forest_*`, `assets/icons/build/tree_giant.png`, tree pipeline in `tools/environment/` and `tools/landscape/`, `shaders/tree.gdshader`, `scripts/world/park_visuals.gd`, `scripts/ui/build_icons.gd`, `scripts/tree_test.gd`, `docs/concepts/buildings.md`, `docs/art-direction.md`, `docs/handoffs/living-paleoart.md` · `docs/handoffs/paleoart-sequoia.md`
