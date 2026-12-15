# Active work

Who is working on what, so two agents never edit the same files at once. Every agent (Claude threads, Codex, Grok Build) reads this before starting. The rules are in `CLAUDE.md`, "Working beside other agents".

- **Claim:** add one line below and push it before your first code change: the date, who you are, the area, the files (or folders) you will change, and your handoff file. Commit it alone (`Claim: <area>`) so a rebase conflict here is easy to settle.
- **Stay out** of files another line claims. If you need one, say so to Matt rather than edit it. Shared files everyone touches in small ways (`main.gd`'s test hooks and flag list, `tools/test/run_all.sh`'s `TESTS` table, `docs/testing-flags.md`, the `docs/` index in `CLAUDE.md`) are not claimed: add your own lines and rebase.
- **Release:** take your line out in the push that ends the work, with the handoff file current.
- **Stale:** a line older than two days with no commits in its files may be stale. Ask Matt before taking its files over.

Line format: `- YYYY-MM-DD · agent · area · files · handoff`

## Claimed

- 2026-12-14 · animation overhaul (outside agent, reviewed by Claude; code on `dev`) · dinosaur foot placement, gaits, neck and tail lag, vehicle wheels: waiting on Matt's live check in walk mode and benchmarks on `dellpc` and `mjapc`, no agent working on it now. Ask Matt before changing how these look · `scripts/entities/dino_model.gd`, `dino_feet.gd`, `wheel_set.gd`, `owner_body.gd`, `scripts/util/bone_ik.gd` · `docs/handoffs/animation-overhaul.md`
- 2026-12-14 · Grok Build · Checked native build · `native/build.sh`, `native/src/` (asserts only), `tools/test/run_all.sh`, `.github/workflows/tests.yml`, `docs/native.md`, `docs/testing-flags.md` · `docs/handoffs/checked-native.md`
- 2026-12-14 · Codex · Ordinary trees · assets/environment/{conifer,cycad,broadleaf}_{a,b}.{res,png}, forest_views.png, forest_normals.jpg, tools/environment/{foliage,model,generate}.py, tools/environment/README.md, tools/landscape/{export_trees.gd,forest.py}, shaders/tree.gdshader, docs/{art-direction,perf/rendering}.md · docs/handoffs/paleoart-trees.md
- 2026-12-15 · Claude (thread "Make the UI panes less intrusive") · the park HUD's panes: dock, windows, advice cards, minimap header, panel see-through, a hide-interface key · `scripts/ui/hud.gd` (`_build_dock`, `_build_window`, `_fit_window`, advice cards, the map panel, `make_theme`), `scripts/keys.gd` (one action), `scripts/ui/menu.gd` (`CONTROLS` row), `docs/concepts/advisers-ui.md` · `docs/handoffs/ui-panes.md`
- 2026-12-14 · Codex (Matt’s planning session) · Engine experiment plan · `docs/engine-experiment.md` · one document, handoff in commit
