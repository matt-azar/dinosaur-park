# Active work

Who is working on what, so two agents never edit the same files at once. Every agent (Claude threads, Codex, Grok Build) reads this before starting. The rules are in `CLAUDE.md`, "Working beside other agents".

- **Claim:** add one line below and push it before your first code change: the date, who you are, the area, the files (or folders) you will change, and your handoff file. Commit it alone (`Claim: <area>`) so a rebase conflict here is easy to settle. Add files to your line as the work needs them, pushed before you edit them. A one-commit fix in a file nobody claims needs no line. Sign it with your own name (`Codex@dellpc`, `Grok Build@dellpc`, `Codex@cloud-3f9a`: `assignments.md`, "Your name").
- **Others' files:** a claim protects its holder's changes, not the whole file. A small change in a part the holder is not changing is fine in a commit of its own. Never settle for a narrower fix because a file is claimed: write the right fix as an item and wait on that item (`assignments.md` rule 13). Shared files everyone touches in small ways (`main.gd`'s test hooks and flag list, `tools/test/run_all.sh`'s `TESTS` table, `docs/testing-flags.md`, the `docs/` index in `CLAUDE.md`) are not claimed: add your own lines and rebase.
- **Release:** take your line out in the push that ends the work, with the handoff file current.
- **Recovery and investigations** follow [the backlog](assignments.md#how-work-reaches-you). `dispatch` marks a provisional reservation. A `failure` claim names one investigator for a baseline and test.

Line format: `- YYYY-MM-DD · name · item and area · files · handoff`

## Claimed
- 2026-12-16 · Codex@dellpc · item-88 normal park, game loop, paid opening and infrastructure · engine/{view*,entities*,island*,session*,examples,*.sh,README.md,main,simulation,format,save,command*,events,edit*,construction*,building*,economy*,finance,prices,research,island,weather,world_grid,progress*,park_*,decks*,attractions*,data,viewer}.zig, engine/{viewer,examples,data}, docs/{engine-parity,engine-changes,zig-engine,standalone-roadmap}.md · docs/handoffs/engine-management.md
- 2026-12-16 · Codex@dellpc · item-89 paying guests, exhibits and campaigns · engine/{visitor*,marketing*,demand*,guest*,exhibit*}.zig · docs/handoffs/engine-demand.md
- 2026-12-16 · Codex@dellpc · item-90 research and paid park progression · engine/{research*,examples/research.json,viewer/paleo*,viewer/development*} · docs/handoffs/engine-research.md
- 2026-12-16 · Codex@dellpc · item-91 services and transport · engine/{staff*,vehicle*,operation*,bus*,dispatch*,tour*,services*}.zig · docs/handoffs/engine-services.md
- 2026-12-16 · Codex@dellpc · item-92 wildlife and stock · engine/{behavior*,hunting*,stock*,wild*,herd*,dino*,population*,hatch*,ecology*,nest*,animal*,fish*,breeding*}.zig · docs/handoffs/engine-wildlife.md
- 2026-12-16 · Codex@dellpc · item-93 live advice and manager questions · engine/{adviser*,advisor*,questions*,dave*,paula*,viewer/advice*,viewer/counsel*}.zig · docs/handoffs/engine-advice.md
- 2026-12-16 · Codex@dellpc · item-79 sound and music · engine/{audio*,music*,sound*,speech*,viewer/audio*,viewer/music*,viewer/sound*}.zig, engine/viewer/sdl.h, engine/sound · docs/handoffs/engine-sound.md
- 2026-12-16 · Codex@dellpc · item-80 owner, movement and rooms · engine/{owner*,room*,walk*,player*,interaction*,viewer/owner*,viewer/room*,viewer/walk*}.zig · docs/handoffs/engine-owner.md
- 2026-12-16 · Codex@dellpc · item-77 motion, light, passengers, weather and effects · engine/viewer/{shaders,*.zig}, engine/view.zig · docs/handoffs/engine-rendering.md
- 2026-12-16 · Codex@dellpc · item-83 reserve and ecology · engine/{reserve*,habitat*,viewer/reserve*}.zig · docs/handoffs/engine-reserve.md
- 2026-12-16 · Codex@dellpc · item-94 employee conversations and story · engine/{story*,plot*,moby*,conversation*,viewer/story*}.zig · docs/handoffs/engine-story.md
- 2026-12-16 · Codex@dellpc · item-81 survival and camp · engine/{survival*,camp*,forag*,viewer/survival*,viewer/camp*}.zig · docs/handoffs/engine-survival.md
- 2026-12-16 · Codex@dellpc · item-82 missions, exercises and scenario editor · engine/{scenario*,mission*,exercise*,editor*,viewer/scenario*,viewer/exercise*,viewer/mission*}.zig, engine/scenarios/ · docs/handoffs/engine-scenarios.md
- 2026-12-16 · Codex@dellpc · item-95 achievements and best times · engine/{award*,achievement*,profile*,record*,viewer/award*}.zig · docs/handoffs/engine-achievements.md
