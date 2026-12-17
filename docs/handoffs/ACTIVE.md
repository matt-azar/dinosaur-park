# Active work

Each parent agent records its own work here, including the paths delegated to subagents. Read [Working beside other agents](../../AGENTS.md#working-beside-other-agents) and the [assignment procedure](assignments.md#how-work-reaches-you) before starting.

- **Claim:** add one line below and push it before your first code change: the date, who you are, the area, the files (or folders) you will change, and your handoff file. Commit it alone (`Claim: <area>`) so a rebase conflict here is easy to settle. Add files to your line as the work needs them, pushed before you edit them. A one-commit fix in a file nobody claims needs no line. Sign it with your own name (`Codex@dellpc`, `Grok Build@dellpc`, `Codex@cloud-3f9a`: `assignments.md`, "Your name").
- **Others' files:** a claim protects its holder's changes, not the whole file. A small change in a part the holder is not changing is fine in a commit of its own. Never settle for a narrower fix because a file is claimed: write the right fix as an item and wait on that item (`assignments.md` rule 13). For small additions to shared indexes and test lists, add your own lines and rebase.
- **Release:** take your line out in the push that ends the work, with the handoff file current.
- **Recovery and investigations** follow [the backlog](assignments.md#how-work-reaches-you). `dispatch` marks a provisional reservation. A `failure` claim names one investigator for a baseline and test.

Use one line per claim and put **each path, including the handoff, in backticks**. The [overlap check](../../tools/agents/status.sh) reads only those paths. A directory covers its children. One brace group per path is supported.

```text
- YYYY-MM-DD · Codex@dellpc-2 · item-N short goal · `src/game/research/`, `tests/research.sh` · `docs/handoffs/research.md`
```

Stage both files and run `tools/agents/status.sh --check-claims` before pushing. Also inspect the live lines for unquoted paths. A manual agent can be working even when the watcher reports no live run.

## Claimed

- 2026-12-17 · Codex@dellpc-2 · item-118 coordination · `tools/agents/`, `docs/handoffs/{ACTIVE,assignments,README,coordination}.md`, `docs/handoffs/items/`, `docs/{orientation,testing-flags,principles,engine-parity,standalone-roadmap,history}.md`, `AGENTS.md`, `README.md`, `tests/run_all.sh`, `.github/workflows/tests.yml`, `.gitignore` · `docs/handoffs/coordination.md`

- 2026-12-17 · Codex@dellpc · item-116 Living Paleoart graphics pass · `src/presentation/`, `src/viewer/shaders/`, `src/web/gpu.zig`, `src/view.zig`, `src/model_contacts.zig`, `src/tests/view_test.zig`, `tools/view.sh`, `tools/standalone/art/review.py`, `src/core/assets/{glb,glb_test,model_data}.zig`, `docs/art-direction.md`, `docs/engine-changes.md` · `docs/handoffs/graphics-pass.md`
