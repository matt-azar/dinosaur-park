# Active work

Who is working on what, so two agents never edit the same files at once. Every agent (Claude threads, Codex, Grok Build) reads this before starting. The rules are in `CLAUDE.md`, "Working beside other agents".

- **Claim:** add one line below and push it before your first code change: the date, who you are, the area, the files (or folders) you will change, and your handoff file. Commit it alone (`Claim: <area>`) so a rebase conflict here is easy to settle. Add files to your line as the work needs them, pushed before you edit them. A one-commit fix in a file nobody claims needs no line. Sign it with your own name (`Codex@dellpc`, `Grok Build@dellpc`, `Codex@cloud-3f9a`: `assignments.md`, "Your name").
- **Stay out** of files another line claims. If you need one, work around it or write it in your handoff's Left. Shared files everyone touches in small ways (`main.gd`'s test hooks and flag list, `tools/test/run_all.sh`'s `TESTS` table, `docs/testing-flags.md`, the `docs/` index in `CLAUDE.md`) are not claimed: add your own lines and rebase.
- **Release:** take your line out in the push that ends the work, with the handoff file current.
- **Stale:** a line older than two days with no commits in its files may be stale. Say so in your handoff; Matt or the coordinator clears it.

Line format: `- YYYY-MM-DD · name · item and area · files · handoff`

## Claimed

- 2026-12-14 · animation overhaul (outside agent, reviewed by Claude; code on `dev`) · dinosaur foot placement, gaits, neck and tail lag, vehicle wheels: waiting on Matt's live check in walk mode and benchmarks on `dellpc` and `mjapc`, no agent working on it now. Ask Matt before changing how these look · `scripts/entities/dino_model.gd`, `dino_feet.gd`, `wheel_set.gd`, `owner_body.gd`, `scripts/util/bone_ik.gd` · `docs/handoffs/animation-overhaul.md`
- 2026-12-15 · Grok Build@dellpc · item-33 four-cell roads · `scripts/world/park_map.gd`, `scripts/build_tool.gd`, `scripts/entities/drive.gd`, `scripts/save_system.gd`, `scripts/map_ref.gd`, `scripts/native_test.gd`, `scripts/move_test.gd`, `scripts/world/terrain.gd`, `scripts/world/park_visuals.gd`, `shaders/terrain.gdshader`, `native/src/ground.zig`, `native/src/map_kernel.zig`, `docs/concepts/saves.md`, `docs/concepts/map.md`, `docs/perf/map.md`, `docs/handoffs/four-cell-roads.md` · `docs/handoffs/four-cell-roads.md`
- 2026-12-15 · Codex@dellpc · item-20 tick spikes · `scripts/{park_sim,sim,guest_test}.gd`, `scripts/entities/{visitor,guest_draw}.gd`, `native/src/{guest_kernel,guests}.zig`, `docs/perf/{guests,zig-todo}.md` · `docs/handoffs/tick-spikes.md`
- 2026-12-15 · Codex@cloud-35d9 · item-39 swimming water survey in Zig · `native/src/{animal_kernel,water_survey}.zig`, `scripts/entities/{animals,water_habitat}.gd`, `scripts/{swim_prey_test,animal_test,water_survey_ref}.gd`, `scripts/water_survey_ref.gd.uid`, `docs/perf/animals.md`, `docs/native.md` (AnimalKernel) · `docs/handoffs/zig-pools.md`
- 2026-12-15 · Codex@mjapc-2 · item-40 dinosaur navigation and fence containment · `native/src/{animals,body_route,map}.zig`, `scripts/entities/dinosaur.gd`, `scripts/{fence_stuck_test,dino_stuck_test,contain_test}.gd`, `docs/concepts/movement.md` · `docs/handoffs/dinosaur-navigation.md`
