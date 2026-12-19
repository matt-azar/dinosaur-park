# Parity program wave 0: shared `tools/paritydiff/` harness, calibration and static sweep

Status: open

Stage Wave 0 (PD-1, PD-2, PD-3) of [parity-program.md](parity-program.md), incorporating the animal and crowd catalogs from [behavior-diff.md](behavior-diff.md). Runs on `dev` in parallel with `item-154` (M2 Godot host) and `item-142` (647-case comparison pass) with disjoint paths.

## Done

(in progress)

## Measured

(pending)

## Choices made

- Keep all new Zig harness code under `src/integration/paritydiff/` and minimal wiring in `src/main.zig`, `src/unit.zig`, and `build.zig` so `item-142` and `item-154` claims stay untouched.
- Commit converted 0.3.1 v10 JSON and `.save` start parks (`showcase`, `starter`, `reserve`, `lab`) in `tests/fixtures/paritydiff/parks/` so Zig and 0.3.1 always start from identical islands, buildings, and animals.

## Workarounds

(none yet)

## Tests

(pending)

## Left

1. Reconcile `behavior-diff` catalogs into `tests/fixtures/paritydiff/mechanics.tsv` and verify paths.
2. Generate shared start parks and build `tools/paritydiff/godot.py` + `recorder.gd` with checksum invariance.
3. Build Zig `park trace`, `reseed.zig`, `compare.py`, `report.py`, `run.sh`, and `zig build test-paritydiff`.
4. Run 16-seed A/A calibration, 8-seed Showcase/Reserve baseline traces, and the 3 historical revert proofs (`a987c702`, `5d90bf00`, `b13398d7` / `f2597e0e`).
5. Run PD-3 static constants and tables sweep (`tools/paritydiff/static_sweep.py`).
6. Clean up `/home/antigravity/ref031`, run all checks, update handoffs, and finish item.
