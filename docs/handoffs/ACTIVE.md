# Active work

Who is working on what, so two agents never edit the same files at once. Every agent (Claude threads, Codex, Grok Build) reads this before starting. The rules are in `CLAUDE.md`, "Working beside other agents".

- **Claim:** add one line below and push it before your first code change: the date, who you are, the area, the files (or folders) you will change, and your handoff file. Commit it alone (`Claim: <area>`) so a rebase conflict here is easy to settle. Add files to your line as the work needs them, pushed before you edit them. A one-commit fix in a file nobody claims needs no line. Sign it with your own name (`Codex@dellpc`, `Grok Build@dellpc`, `Codex@cloud-3f9a`: `assignments.md`, "Your name").
- **Stay out** of files another line claims. If you need one, work around it or write it in your handoff's Left. Shared files everyone touches in small ways (`main.gd`'s test hooks and flag list, `tools/test/run_all.sh`'s `TESTS` table, `docs/testing-flags.md`, the `docs/` index in `CLAUDE.md`) are not claimed: add your own lines and rebase.
- **Release:** take your line out in the push that ends the work, with the handoff file current.
- **Stale:** a line older than two days with no commits in its files may be stale. Say so in your handoff; Matt or the coordinator clears it.

Line format: `- YYYY-MM-DD · name · item and area · files · handoff`

## Claimed

- 2026-12-14 · animation overhaul (outside agent, reviewed by Claude; code on `dev`) · dinosaur foot placement, gaits, neck and tail lag, vehicle wheels: waiting on Matt's live check in walk mode and benchmarks on `dellpc` and `mjapc`, no agent working on it now. Ask Matt before changing how these look · `scripts/entities/dino_model.gd`, `dino_feet.gd`, `wheel_set.gd`, `owner_body.gd`, `scripts/util/bone_ik.gd` · `docs/handoffs/animation-overhaul.md`
- 2026-12-15 · Grok Build@dellpc · Open bugs, the vehicle piece now (people, buildings, guests yielding, the jeep camera); stepping and feeders are on `dev`, so the coordinator narrowed this line at 20:50 UTC to the files its uncommitted work touches · `native/src/{map.zig,map_kernel.zig,route.zig,guests.zig,guest_kernel.zig}`, `scripts/entities/{drive.gd,staff_walker.gd,commuter.gd,vehicle.gd,visitor.gd}`, `scripts/{staff.gd,shifts.gd,park_sim.gd,map_ref.gd,native_test.gd,vehicle_body_test.gd,camera_rig.gd}`, `scripts/world/{park_map.gd,terrain.gd}`, `docs/concepts/movement.md`, `docs/perf/map.md`, `docs/native.md`, `docs/handoffs/{open-bugs.md,vehicle-people-buildings.md}` · `docs/handoffs/open-bugs.md`
- 2026-12-15 · Codex@mjapc · pool-4 UI rebuild spikes · `scripts/ui/hud.gd`, `scripts/hover_test.gd`, `scripts/exhibit.gd`, `docs/concepts/exhibits.md`, `docs/concepts/advisers-ui.md`, `docs/perf/zig-todo.md` · `docs/handoffs/ui-rebuild-spikes.md`
- 2026-12-15 · Codex@dellpc · item-19 Quetzalcoatlus crest and livestock contours · `tools/rigging/hides.py`, `tools/environment/stock_details.gd`, `tools/environment/stock_details.gd.uid`, `tools/environment/stock_details.py`, `assets/models/pterosaur_albedo.png`, `assets/environment/{goat,pig}.res`, `docs/models.md`, `docs/concepts/livestock.md`, `docs/handoffs/living-paleoart.md` · `docs/handoffs/animal-details.md`
- 2026-12-15 · Codex@cloud-35d9 · item-25 reliable reserve balance reports · `tools/test/{reserve_runs,test_reserve_runs}.py`, `docs/orientation.md` · `docs/handoffs/reserve-reports.md`
