# Active work

Who is working on what, so two agents never edit the same files at once. Every agent (Claude threads, Codex, Grok Build) reads this before starting. The rules are in `CLAUDE.md`, "Working beside other agents".

- **Claim:** add one line below and push it before your first code change: the date, who you are, the area, the files (or folders) you will change, and your handoff file. Commit it alone (`Claim: <area>`) so a rebase conflict here is easy to settle. Add files to your line as the work needs them, pushed before you edit them. A one-commit fix in a file nobody claims needs no line. Sign it with your own name (`Codex@dellpc`, `Grok Build@dellpc`, `Codex@cloud-3f9a`: `assignments.md`, "Your name").
- **Others' files:** a claim protects its holder's changes, not the whole file. A small change in a part the holder is not changing is fine in a commit of its own. Never settle for a narrower fix because a file is claimed: write the right fix as an item and wait on that item (`assignments.md` rule 13). Shared files everyone touches in small ways (`main.gd`'s test hooks and flag list, `tools/test/run_all.sh`'s `TESTS` table, `docs/testing-flags.md`, the `docs/` index in `CLAUDE.md`) are not claimed: add your own lines and rebase.
- **Release:** take your line out in the push that ends the work, with the handoff file current.
- **Recovery and investigations** follow [the backlog](assignments.md#how-work-reaches-you). `dispatch` marks a provisional reservation. A `failure` claim names one investigator for a baseline and test.

Line format: `- YYYY-MM-DD · name · item and area · files · handoff`

## Claimed
- 2026-12-16 · Codex@cloud-35d9 · item-60 standalone dinosaur simulation in Zig · `engine/{dinos,dino_test,behavior,behavior_test,hunting,hunting_test,stock,stock_test,simulation,format,main,build}.zig`, `engine/README.md`, `native/src/{standalone,animals,body_route}.zig`, `tools/engine-experiment/{capture_park.gd,park_dinos.gd,park_dinos.gd.uid,park_prey.gd,park_prey.gd.uid}`, `docs/zig-engine.md` · `docs/handoffs/zig-dinos.md`
- 2026-12-16 · Codex@cloud-35d9 · item-61 standalone Zig entity lifetimes · `engine/{entities,entity_test,population,population_test,simulation,guests,dinos,format,main,build}.zig`, `engine/README.md`, `tools/engine-experiment/{capture_park.gd,park_entities.gd,park_entities.gd.uid}`, `docs/zig-engine.md` · `docs/handoffs/zig-entities.md`
- 2026-12-16 · Codex@cloud-35d9 · item-62 standalone Zig save and resume · `engine/{save,save_test,format,simulation,main,build,guests,dinos,entities,population,world}.zig`, `engine/{run,check}.sh`, `engine/README.md`, `docs/zig-engine.md` · `docs/handoffs/zig-save.md`
- 2026-12-16 · Codex@cloud-35d9 · item-63 standalone Zig worker pool · `native/src/{jobs,standalone,world}.zig`, `engine/{workers,worker_test,simulation,build,main}.zig`, `engine/check.sh`, `engine/README.md`, `docs/zig-engine.md` · `docs/handoffs/zig-workers.md`
- 2026-12-16 · Codex@cloud-35d9 · item-64 standalone Zig park viewer with SDL3 GPU · `engine/viewer/`, `engine/{view,view_test,build,simulation,main}.zig`, `native/src/{ground,standalone}.zig`, `engine/{view,check}.sh`, `engine/README.md`, `docs/zig-engine.md`, `tools/engine-experiment/{capture_park.gd,park_scenery.gd,park_scenery.gd.uid}`, `engine/{format,save}.zig` · `docs/handoffs/zig-viewer.md`
