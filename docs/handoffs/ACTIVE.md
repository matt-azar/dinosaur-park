# Active work

Who is working on what, so two agents never edit the same files at once. Every agent (Claude threads, Codex, Grok Build) reads this before starting. The rules are in `CLAUDE.md`, "Working beside other agents".

- **Claim:** add one line below and push it before your first code change: the date, who you are, the area, the files (or folders) you will change, and your handoff file. Commit it alone (`Claim: <area>`) so a rebase conflict here is easy to settle. Add files to your line as the work needs them, pushed before you edit them. A one-commit fix in a file nobody claims needs no line. Sign it with your own name (`Codex@dellpc`, `Grok Build@dellpc`, `Codex@cloud-3f9a`: `assignments.md`, "Your name").
- **Others' files:** a claim protects its holder's changes, not the whole file. A small change in a part the holder is not changing is fine in a commit of its own. Never settle for a narrower fix because a file is claimed: write the right fix as an item and wait on that item (`assignments.md` rule 13). Shared files everyone touches in small ways (`main.gd`'s test hooks and flag list, `tools/test/run_all.sh`'s `TESTS` table, `docs/testing-flags.md`, the `docs/` index in `CLAUDE.md`) are not claimed: add your own lines and rebase.
- **Release:** take your line out in the push that ends the work, with the handoff file current.
- **Recovery and investigations** follow [the backlog](assignments.md#how-work-reaches-you). `dispatch` marks a provisional reservation. A `failure` claim names one investigator for a baseline and test.

Line format: `- YYYY-MM-DD · name · item and area · files · handoff`

## Claimed
- 2026-12-16 · Codex@cloud-6d6f · item-69 Zig simulation commands and events · `engine/{command*,event*,simulation,main,save*,format,view*,edit*,population,clock,island*}.zig`, `engine/viewer/`, `engine/{commands,check,edit,island}.sh`, `engine/README.md`, `docs/zig-engine.md` · `docs/handoffs/engine-commands.md`
- 2026-12-16 · Codex@cloud-6d6f · item-70 Zig building and construction system · `engine/{construction*,building*,hatch*,dino*,stock*,animal*,main,catalog,simulation,format,command*,event*,save*,view*,edit*,island*,population*,world*,entities*,guest_routes}.zig`, `engine/{viewer,data}/`, `engine/{construction,commands,view,check,resources}.sh`, `engine/examples/`, `engine/README.md`, `docs/zig-engine.md` · `docs/handoffs/engine-construction.md`
- 2026-12-16 · Codex@cloud-6d6f · item-71 Zig park economy · `engine/{economy*,finance*,price*,building*,construction*,edit*,world_grid,main,catalog,simulation,format,command*,event*,save*,island*,view*}.zig`, `engine/{viewer,data,examples}/`, `engine/{economy,construction,edit,commands,resources,check,view}.sh`, `engine/README.md`, `docs/zig-engine.md` · `docs/handoffs/engine-economy.md`
