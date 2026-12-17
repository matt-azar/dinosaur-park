# Active work

Who is working on what, so two agents never edit the same files at once. Every agent (Claude threads, Codex, Grok Build) reads this before starting. The rules are in `CLAUDE.md`, "Working beside other agents".

- **Claim:** add one line below and push it before your first code change: the date, who you are, the area, the files (or folders) you will change, and your handoff file. Commit it alone (`Claim: <area>`) so a rebase conflict here is easy to settle. Add files to your line as the work needs them, pushed before you edit them. A one-commit fix in a file nobody claims needs no line. Sign it with your own name (`Codex@dellpc`, `Grok Build@dellpc`, `Codex@cloud-3f9a`: `assignments.md`, "Your name").
- **Others' files:** a claim protects its holder's changes, not the whole file. A small change in a part the holder is not changing is fine in a commit of its own. Never settle for a narrower fix because a file is claimed: write the right fix as an item and wait on that item (`assignments.md` rule 13). Shared files everyone touches in small ways (`main.gd`'s test hooks and flag list, `tools/test/run_all.sh`'s `TESTS` table, `docs/testing-flags.md`, the `docs/` index in `CLAUDE.md`) are not claimed: add your own lines and rebase.
- **Release:** take your line out in the push that ends the work, with the handoff file current.
- **Recovery and investigations** follow [the backlog](assignments.md#how-work-reaches-you). `dispatch` marks a provisional reservation. A `failure` claim names one investigator for a baseline and test.

Line format: `- YYYY-MM-DD · name · item and area · files · handoff`

## Claimed
- 2026-12-17 · Codex@dellpc · item-77 final rendering review and measurements · engine/viewer/{gpu,geometry,scene*,mesh*,shaders*,camera*,model*,water*,ground*,detail*,benchmark*}, engine/view.zig, engine/{benchmark*,render*,graphics*}, docs/perf/standalone* · docs/handoffs/engine-rendering.md
- 2026-12-17 · Codex@dellpc · item-103 profile, backup and save recovery · engine/{save*,slot*,profile*,progress*,achievements*,scenario*,recovery*,session*,main.zig,format.zig,examples,viewer/{menu*,save*,slot*,profile*,session*,play*,title*,record*,preferences*,scenario*,hud*,files*,setup_profile*}}, docs/{standalone-roadmap.md,engine-parity.md,engine-changes.md}, engine/README.md, engine/viewer/{browser,filing,designs}.zig · docs/handoffs/engine-recovery.md
- 2026-12-17 · Codex@dellpc · item-104 editable art sources and independent model pipeline · engine/{models.sh,models/,art/,data/{models.py,targets.py,*.dpz,*.dpt},model_test.zig}, tools/standalone/art/, assets/standalone/ · docs/handoffs/engine-art.md
- 2026-12-17 · Codex@dellpc · item-105 browser, WebAssembly host and local save transfer · engine/{web/,web*.zig,web*.sh}, tools/standalone/web/, docs/standalone-web.md, engine/{*.zig,viewer/*.zig} (32-bit casts and browser adapter only) · docs/handoffs/engine-browser.md
- 2026-12-17 · Codex@dellpc · item-106 portable desktop builds and platform checks · engine/{desktop/,desktop*.sh,viewer/setup.sh,viewer/platform*,viewer/shaders/build*}, tools/standalone/desktop/, docs/standalone-desktop.md · docs/handoffs/engine-desktop.md
- 2026-12-17 · Codex@dellpc · item-107 neutral game data, independent build and showcase · engine/{data/{export.py,test_export.py,game.json,rules.zig,species.zig,catalog*,source*},catalog*,run.sh,view.sh,check.sh,showcase*,release*,standalone*,build.zig}, tools/standalone/{catalog*,release*,check*,showcase*,notices*}, .github/workflows/standalone*, docs/standalone-build.md · docs/handoffs/engine-independent.md
