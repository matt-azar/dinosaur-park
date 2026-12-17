# Active work

Who is working on what, so two agents never edit the same files at once. Every agent (Claude threads, Codex, Grok Build) reads this before starting. The rules are in `CLAUDE.md`, "Working beside other agents".

- **Claim:** add one line below and push it before your first code change: the date, who you are, the area, the files (or folders) you will change, and your handoff file. Commit it alone (`Claim: <area>`) so a rebase conflict here is easy to settle. Add files to your line as the work needs them, pushed before you edit them. A one-commit fix in a file nobody claims needs no line. Sign it with your own name (`Codex@dellpc`, `Grok Build@dellpc`, `Codex@cloud-3f9a`: `assignments.md`, "Your name").
- **Others' files:** a claim protects its holder's changes, not the whole file. A small change in a part the holder is not changing is fine in a commit of its own. Never settle for a narrower fix because a file is claimed: write the right fix as an item and wait on that item (`assignments.md` rule 13). Shared files everyone touches in small ways (`main.gd`'s test hooks and flag list, `tools/test/run_all.sh`'s `TESTS` table, `docs/testing-flags.md`, the `docs/` index in `CLAUDE.md`) are not claimed: add your own lines and rebase.
- **Release:** take your line out in the push that ends the work, with the handoff file current.
- **Recovery and investigations** follow [the backlog](assignments.md#how-work-reaches-you). `dispatch` marks a provisional reservation. A `failure` claim names one investigator for a baseline and test.

Line format: `- YYYY-MM-DD · name · item and area · files · handoff`

## Claimed

- 2026-12-17 · Codex@dellpc · item-116 Living Paleoart graphics pass · src/presentation/, src/viewer/shaders/, src/web/gpu.zig, src/view.zig, tools/view.sh, tools/standalone/art/review.py, src/core/assets/{glb,glb_test,model_data}.zig, docs/art-direction.md, docs/engine-changes.md · docs/handoffs/graphics-pass.md
- 2026-12-17 · Codex@dellpc-2 · item-117 documentation review · docs/{dave,desktop-build,engine-experiment,engine-mechanics,guest-realism,main-menu,models,perf-overhaul-plan,shared-mechanics,sound,tooling-review,web-build,standalone-build,standalone-desktop,standalone-web,history,performance}.md, docs/concepts/, docs/perf/, docs/playtest/, docs/handoffs/, docs/{orientation,principles,standalone-roadmap,game-guide,zig-engine,engine-parity,testing-flags,versions,kernels}.md, README.md, AGENTS.md, tools/engine-experiment/README.md, tools/environment/README.md, tools/people/README.md, tools/speech/README.md, assets/standalone/README.md, data/examples/showcase/README.md · docs/handoffs/documentation.md
