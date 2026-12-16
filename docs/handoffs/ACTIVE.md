# Active work

Who is working on what, so two agents never edit the same files at once. Every agent (Claude threads, Codex, Grok Build) reads this before starting. The rules are in `CLAUDE.md`, "Working beside other agents".

- **Claim:** add one line below and push it before your first code change: the date, who you are, the area, the files (or folders) you will change, and your handoff file. Commit it alone (`Claim: <area>`) so a rebase conflict here is easy to settle. Add files to your line as the work needs them, pushed before you edit them. A one-commit fix in a file nobody claims needs no line. Sign it with your own name (`Codex@dellpc`, `Grok Build@dellpc`, `Codex@cloud-3f9a`: `assignments.md`, "Your name").
- **Others' files:** a claim protects its holder's changes, not the whole file. A small change in a part the holder is not changing is fine in a commit of its own. Never settle for a narrower fix because a file is claimed: write the right fix as an item and wait on that item (`assignments.md` rule 13). Shared files everyone touches in small ways (`main.gd`'s test hooks and flag list, `tools/test/run_all.sh`'s `TESTS` table, `docs/testing-flags.md`, the `docs/` index in `CLAUDE.md`) are not claimed: add your own lines and rebase.
- **Release:** take your line out in the push that ends the work, with the handoff file current.
- **Stale:** a line older than two days with no commits in its files may be stale. Say so in your handoff; Matt or the coordinator clears it.

Line format: `- YYYY-MM-DD · name · item and area · files · handoff`

## Claimed

- 2026-12-16 · Grok Build@dellpc · item-44 tour track curves · `native/src/ground.zig`, `shaders/terrain.gdshader`, `scripts/world/terrain.gd` (KERNEL), `scripts/track_shot.gd`, `scripts/native_test.gd` (track curve checks), `scripts/main.gd` (`--trackshot` hook), `scripts/world/park_map.gd` (bend_center, track_point, tour_route), `scripts/map_ref.gd` (bend_code and ground_chunk UV), `native/src/map_kernel.zig` (VERSION), `docs/concepts/movement.md` (tour-track bullet), `docs/perf/map.md` (bendCode note), `docs/{native,orientation}.md` (MapKernel version), `docs/handoffs/track-curves.md` · `docs/handoffs/track-curves.md`
- 2026-12-15 · Codex@mjapc-2 · item-40 dinosaur navigation and fence containment · `native/src/{animals,animal_kernel,body_route,map,map_kernel}.zig`, `scripts/entities/{animals,dinosaur}.gd`, `scripts/{fence_stuck_test,dino_stuck_test,map_ref,world/park_map}.gd`, `docs/perf/map.md` (mayStep), `docs/concepts/dinosaurs.md` (drinking and feeding), `docs/concepts/movement.md`, `docs/perf/animals.md`, `docs/native.md` (AnimalKernel), `docs/handoffs/{brach-fence-backoff.patch,brach-fence-turn-test.gd.txt,dino-fence-stuck-walker.patch}` · `docs/handoffs/dinosaur-navigation.md`
- 2026-12-16 · Codex@cloud-35d9 · item-52 standalone Zig engine core experiment · `tools/engine-experiment/`, `docs/engine-experiment.md` · `docs/handoffs/engine-core.md`
- 2026-12-15 · Codex@mjapc · item-51 backing gait · `scripts/entities/{dino_model,dino_feet}.gd`, `scripts/{pose_ref,pose_test}.gd`, `native/src/{pose,pose_kernel}.zig`, `tools/rigging/check.gd`, `docs/models.md`, `docs/handoffs/backing.webp` · `docs/handoffs/living-paleoart.md`
- 2026-12-15 · Codex@cloud-c847 · pool-8 integer route keys and heap · `docs/perf/zig-todo.md` (routes) · `docs/handoffs/route-keys.md`
- 2026-12-15 · Codex@dellpc · item-50 road width and reserve state names · `scripts/ui/hud.gd`, `scripts/{exhibit,build_tool}.gd`, `native/src/animals.zig` (DS and reserveBusy), `native/src/animal_kernel.zig`, `docs/{native,orientation}.md` (version for names), `docs/concepts/movement.md` (roads and bridges), `scripts/entities/animals.gd` (reserve stepping) · `docs/handoffs/road-reserve.md`
