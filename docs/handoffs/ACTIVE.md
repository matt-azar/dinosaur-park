# Active work

Who is working on what, so two agents never edit the same files at once. Every agent (Claude threads, Codex, Grok Build) reads this before starting. The rules are in `CLAUDE.md`, "Working beside other agents".

- **Claim:** add one line below and push it before your first code change: the date, who you are, the area, the files (or folders) you will change, and your handoff file. Commit it alone (`Claim: <area>`) so a rebase conflict here is easy to settle. Add files to your line as the work needs them, pushed before you edit them. A one-commit fix in a file nobody claims needs no line. Sign it with your own name (`Codex@dellpc`, `Grok Build@dellpc`, `Codex@cloud-3f9a`: `assignments.md`, "Your name").
- **Others' files:** a claim protects its holder's changes, not the whole file. A small change in a part the holder is not changing is fine in a commit of its own. Never settle for a narrower fix because a file is claimed: write the right fix as an item and wait on that item (`assignments.md` rule 13). Shared files everyone touches in small ways (`main.gd`'s test hooks and flag list, `tools/test/run_all.sh`'s `TESTS` table, `docs/testing-flags.md`, the `docs/` index in `CLAUDE.md`) are not claimed: add your own lines and rebase.
- **Release:** take your line out in the push that ends the work, with the handoff file current.
- **Stale:** a line older than two days with no commits in its files may be stale. Say so in your handoff; Matt or the coordinator clears it.

Line format: `- YYYY-MM-DD · name · item and area · files · handoff`

## Claimed
- 2026-12-16 · Codex@cloud-a883 · item-40 verification · `docs/handoffs/brach-fence-backoff.patch`, `docs/handoffs/brach-fence-turn-test.gd.txt`, `docs/handoffs/dino-fence-stuck-walker.patch` · `docs/handoffs/dinosaur-navigation.md`
- 2026-12-16 · Codex@cloud-a883 · item-53 parallel workflow audit · `tools/setup.sh`, `tools/agents`, `tools/test`, `.github/workflows/tests.yml`, `docs/orientation.md`, `CLAUDE.md`, `scripts/ui/hud.gd`, `docs/testing-flags.md`, `docs/handoffs/review-queue.md`, `scripts/native_test.gd`, `scripts/menu_test.gd`, `docs/concepts/saves.md` · `docs/handoffs/parallel-work.md`
- 2026-12-16 · Codex@cloud-a883 · item-36 vehicle walls · `scripts/entities/drive.gd`, `scripts/entities/vehicle.gd`, `scripts/vehicle_body_test.gd`, `scripts/bus_line_test.gd`, `native/src/map.zig`, `native/src/map_kernel.zig`, `native/src/body_route.zig`, `native/src/route.zig`, `scripts/world/park_map.gd`, `scripts/world/terrain.gd`, `docs/concepts/movement.md`, `docs/native.md`, `docs/perf/map.md`, `docs/handoffs/vehicle-people-buildings.patch` · `docs/handoffs/vehicle-walls.md`
- 2026-12-16 · Codex@cloud-a883 · pool-5 guest thinking · `scripts/entities/visitor.gd`, `scripts/entities/guest_draw.gd`, `native/src/guests.zig`, `native/src/guest_kernel.zig`, `scripts/entities/dinosaur.gd`, `native/src/animals.zig`, `native/src/animal_kernel.zig`, `scripts/entities/animals.gd`, `scripts/guest_tests.gd`, `scripts/guest_test.gd`, `docs/perf/guests.md`, `docs/perf/zig-todo.md` · `docs/handoffs/zig-thinking.md`
- 2026-12-16 · Codex@cloud-a883 · item-30 measure cached route masks in private copy · `docs/perf/route-keys` · `docs/handoffs/route-masks.md`
- 2026-12-16 · Codex@cloud-a883 · pool-6 park glue (parallel preparation, integrate after pool-5) · `scripts/park_sim.gd`, `scripts/guest_tick_test.gd`, `scripts/entities/guest_draw.gd`, `scripts/entities/visitor.gd`, `native/src/guest_kernel.zig`, `native/src/guests.zig`, `scripts/entities/{party,crowd}.gd` · `docs/handoffs/zig-park-sim.md`
