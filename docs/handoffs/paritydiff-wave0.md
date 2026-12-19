# Parity program wave 0: shared `tools/paritydiff/` harness, calibration and static sweep

Status: open

Stage Wave 0 (PD-1, PD-2, PD-3) of [parity-program.md](parity-program.md), incorporating the animal and crowd catalogs from [behavior-diff.md](behavior-diff.md). Paused cleanly to pivot to `item-153` (UI diff) at Matt's request.

## Done

- `a95be624` Claimed `item-155`, created isolated profile/cache directories, and opened this handoff.
- `bee15420` Added `tools/paritydiff/check_inventory.py` and reconciled `tests/fixtures/paritydiff/mechanics.tsv` with `catalog-animals.md` and `catalog-crowd.md` (`1,172` mechanics, `0` broken Zig or `0.3.1` paths).
- `3d6a0a08` Built the shared harness and fixtures:
  - 4 converted 0.3.1 v10 start parks (`showcase`, `starter`, `reserve`, `lab`) in `tests/fixtures/paritydiff/parks/` (all verified with `park verify` checkpoint round trip).
  - `tools/paritydiff/{reference_copy.py,metrics.tsv,godot.py,godot/recorder.gd,make_parks.py,compare.py,report.py,run.sh,test_paritydiff.py}`.
  - `src/integration/paritydiff/{reseed.zig,trace.zig,test.zig}`, wired into `src/main.zig` (`park trace`, `--seed N`), `src/unit.zig`, and `build.zig` (`test-paritydiff`).
  - `tools/standalone/{release.py,test_release.py}` updated for `tsv` and `save`.
  - PD-3 `tools/paritydiff/static_sweep.py` and `tests/fixtures/paritydiff/static/godot-0.3.1/constants.tsv`.
  - 3 deterministic 0.3.1 fixtures: `upkeep/godot-0.3.1/cleanable_litter.tsv`, `guests/godot-0.3.1/partial_sale_companions.tsv`, and `terrain/godot-0.3.1/grade_brushes.tsv`.
  - Scenario definitions for `showcase_trace.json` and `reserve_trace.json`.

## Measured

- **0.3.1 tick-checksum invariance (`--showcase --deterministic --rng=12345 --ticks=300 --rowsum`):**
  - Baseline: `TICKS 300 rows guests=21 2496dcd6 animals=bce1d35e06df9d dinos=30 stock=27 money=955342`
  - Recorder: `TICKS 300 rows guests=21 2496dcd6 animals=bce1d35e06df9d dinos=30 stock=27 money=955342` (`INVARIANCE OK`)
- **4 start parks verified (`zig-out/bin/park verify`):**
  - `showcase`: v10 day 13, 161 buildings, 30 dinosaurs, 25 livestock (`PASS checkpoint round trip`)
  - `starter`: v10 day 1, 9 buildings, 0 dinosaurs, 0 livestock (`PASS checkpoint round trip`)
  - `reserve`: v10 day 1, 20 buildings, 94 dinosaurs, 36 livestock (`PASS checkpoint round trip`)
  - `lab`: v10 day 1, 24 buildings, 5 dinosaurs, 1 livestock (`PASS checkpoint round trip`)
- **PD-3 static sweep (`python3 -B tools/paritydiff/static_sweep.py --check`):**
  - `506 checks, 501 match, 5 known, 0 accepted, 0 diff, 0 unlocated`.
  - 5 sound dB diffs logged in `tests/fixtures/paritydiff/known.tsv` as `question`: `engine_jeep` (`-5` vs `-9`), `engine_truck` (`-5` vs `-9`), `rotor` (`-2` vs `-8`), `amb_crowd` (`-1` vs `-9`), `amb_fountain` (`0` vs `-3`).
- **`terrain/grade_brushes` dry-ground improvements (`b13398d7`, `docs/engine-changes.md:144`):**
  - `40/44` exact match; 4 intentional dry-ground differences logged in `known.tsv` as `improvement` pending Matt review (`pond_h` `0.3614` vs `-1.57205`, `pond_wet` `0` vs `1` for `goat` and `guest`).
- **3 historical revert proofs (in isolated `/tmp/paritydiff-revert-proof`, since deleted):**
  - Proof 1 (`a987c702`, `upkeep/cleanable_litter`): `4` `DIFF` lines (`litter.swept final: ref=1.72 zig=0.000000`, `litter.remaining final: ref=1.28 zig=3.000000`, `litter.swept p50: ref=0.82 zig=0.000000`, `litter.remaining p50: ref=2.18 zig=3.000000`).
  - Proof 2 (`5d90bf00`, `guests/partial_sale_companions`): `2` `DIFF` lines (`companion.hidden_inside[venue=restaurant] exact: ref=2 zig=4`, `companion.visible_outside[venue=restaurant] exact: ref=2 zig=0`).
  - Proof 3 (`b13398d7` + `04fd980`, `terrain/grade_brushes`): `12` `DIFF` lines (`pond_near_h[occupant=goat/guest]: ref=-1.47035 zig=2.0000`, `brush_cost[size=0,1,3..10]: zig=10 vs ref={2,5,17,26,36,48,63,78,96,116}`).
- **Partial A/A cache (`.zig-cache/paritydiff/`):** `showcase_trace` seeds `101..108` completed (~52.5 s/game day per core); `109..116` still to run. `reserve` measured at `111.4 s` per 480 s game day on 1 core.

## Choices made

- Keep all new Zig harness code under `src/integration/paritydiff/` and minimal wiring in `src/main.zig`, `src/unit.zig`, and `build.zig` so `item-142` and `item-154` claims stay untouched.
- Commit converted 0.3.1 v10 JSON and `.save` start parks in `tests/fixtures/paritydiff/parks/`.
- Log `b13398d7`'s 4 dry-ground grading diffs in `known.tsv` as `improvement` rather than `accepted.tsv` until Matt approves them during PD-25 review.

## Workarounds

- `tools/paritydiff/run.sh --calibrate` passes `--timeout 600` and `godot.py` deletes partial output TSVs on failure so parallel 4-core batches retry cleanly without reusing truncated files.

## Tests

- `zig fmt --check build.zig src/main.zig src/unit.zig src/integration/paritydiff/` — PASS.
- `zig build test-paritydiff` — PASS (51/51 tests, including `reseed.zig` and the 3 deterministic scenarios in-process).
- `python3 -B tools/paritydiff/check_inventory.py` — PASS (`INVENTORY OK (1172 mechanics)`).
- `python3 -B tools/paritydiff/static_sweep.py --check` — PASS (`506 checks, 501 match, 5 known, 0 accepted, 0 diff, 0 unlocated`).
- `python3 -B -m unittest discover -s tools/paritydiff` — PASS (5 tests).
- `PYTHONPATH=tools/standalone python3 -B -m unittest discover -s tools/standalone -p 'test_release.py'` — PASS (2 tests).

## Left

1. **Paused at Matt's request (2026-12-19, token limit).** Completed and pushed on `dev`:
   - `f9ddb2e5`: `reserve_trace` 16-seed (`101..116`) A/A calibration (`0 noisy stats`), 8-seed (`101..108`) baseline at `tests/fixtures/paritydiff/reserve/godot-0.3.1/reserve_trace.tsv` (`144` rows), and Zig comparison (`COMPARE reserve/reserve_trace: {'MATCH': 18}`).
   - `c163d570`: `src/integration/paritydiff/trace.zig` `park.rating` scaled `* 5.0` (stars 0..5) to match 0.3.1 `Game.rating`, plus Wave 1 scenarios (`economy/ticket_pricing`, `staff/payroll_and_fleet`, `emergencies/rating_and_clinics`, `research/paleontology_lab`) passing `zig build test-paritydiff` (`51/51`) with Bug #9 (`rating.museum_exc[species=1]`) logged as `improvement`.
   - `showcase_trace` 8-seed (`101..108`) baseline summarized from seeds `101..113` (`360` summary rows, `stats=mean,p50,final`) at `tests/fixtures/paritydiff/guests/godot-0.3.1/showcase_trace.tsv`.
2. Remaining to finish `item-155`:
   - Run `showcase_trace` A/A calibration across all 16 seeds (`101..116`; seeds `101..113` completed before pause in ephemeral `/tmp/m6-wave0/cache/`, since cleaned), run `compare.py aa`, and update `tests/fixtures/paritydiff/noisy.tsv`.
   - Run Zig 8-seed (`101..108`) `showcase_trace` comparison against `tests/fixtures/paritydiff/guests/godot-0.3.1/showcase_trace.tsv` using the rebuilt `park` binary (with `park.rating * 5.0`), log any genuine open diffs in `tests/fixtures/paritydiff/known.tsv`.
   - Update `parity-program.md` / `behavior-diff.md` and run `tests/run_all.sh -q`, then finish `item-155`.
