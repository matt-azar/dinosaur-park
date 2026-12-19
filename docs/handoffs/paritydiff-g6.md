# 0.5.0 M6 G6 Simulation Parity Audit and Wave 1 Scenarios

Status: open

M6 audit of the G6 simulation parity bar from [godot-return.md](godot-return.md#milestones) against the frozen Godot 0.3.1 reference (`shipping/godot`, `0ac406c5`, tag `v0.3.1`), plus Wave 1 deterministic `tools/paritydiff/` scenarios.

## Done

- Claimed `docs/handoffs/paritydiff-g6.md` under `item-155` (`Antigravity@dellpc`).

## Measured

Pending:
1. Day-24 reserve ecology census (seeds `987`, `718`, `12345`, island 7).
2. 1-year standard opening books (`±10%` bar) on `starter.json` / `starter.save` across matched seeds (`101..104`).
3. Critics Week rating gap and audit of the 11 known 0.3.1 bugs (`godot-return.md:259-271`) in Zig (read-only against `item-142` paths).
4. Wave 1 deterministic single-seed `tools/paritydiff/` scenarios.

## Choices made

- Keep `src/game/`, `src/world/`, `src/ui/`, `src/view.zig`, and other `item-142` paths untouched while `item-142` is active; document exact `file:line` diagnoses and reproduction commands for every finding.

## Workarounds

None yet.

## Tests

Pending.

## Left

1. Complete Day-24 reserve census (`987`, `718`, `12345`).
2. Complete 1-year standard opening books, Critics Week gap audit, and 11-bug audit.
3. Add and verify Wave 1 deterministic `tools/paritydiff/` scenarios.
