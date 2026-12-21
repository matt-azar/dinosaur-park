# Parity program wave 0: shared `tools/paritydiff/` harness, calibration and static sweep

Status: open

Stage Wave 0 (PD-1, PD-2, PD-3) of [parity-program.md](parity-program.md), incorporating the animal and crowd catalogs from [behavior-diff.md](behavior-diff.md). Paused by Gemini (Antigravity) to pivot to `item-153`, resumed 2026-12-19 by `Claude@cloud-xnji7k-3` for the showcase calibration and the reserve census.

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

- `f9ddb2e5` `reserve_trace` 16-seed A/A (0 noisy), 8-seed 0.3.1 baseline and Zig comparison (18/18 MATCH); `c163d570` `park.rating` in stars and the Wave 1 scenarios (see Left 1 below for both).
- (this commit, resumed by Claude) `showcase_trace` 16-seed A/A on 0.3.1 (0 noisy stats, noted in `noisy.tsv`), Zig 8-seed comparison against the committed 0.3.1 baseline (36 MATCH, 9 DIFF, logged in `known.tsv` as `regression`), and the Day-24 reserve census on seeds 987, 718 and 12345 for both versions in [paritydiff-g6.md](paritydiff-g6.md) section 1.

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
- **Partial A/A cache (`.zig-cache/paritydiff/`):** `showcase_trace` seeds `101..108` completed (~52.5 s/game day per core); `109..116` were still to run (all 16 done 2026-12-19, below). `reserve` measured at `111.4 s` per 480 s game day on 1 core.

- **`showcase_trace` A/A, 2026-12-19** (0.3.1 `0ac406c5`, seeds `101..116` split `101..108` against `109..116`, `PARITYDIFF_JOBS=1 tools/paritydiff/run.sh --calibrate /tmp/dinopark-ref031 --scenario tests/fixtures/paritydiff/guests/scenarios/showcase_trace.json`, about 2 min a seed): `A/A guests/showcase_trace: 0 noisy stats`. Largest median shifts between the halves, all inside the other half's range: `fin_souvenirs` p50 +39%, mean +31%, final +29%; `fin_rides` p50 +20%; `fin_hotel` p50 +16%; `fin_food` p50 +8%; everything else under 6%. Seeds `101..108` of the rerun summarize byte for byte to the committed baseline `guests/godot-0.3.1/showcase_trace.tsv`, so 0.3.1 `--deterministic --rng` recordings repeat exactly.
- **Zig `showcase_trace` against the 0.3.1 baseline** (Zig 0.5.0-dev+g1b62ed01 ReleaseFast, `tools/paritydiff/run.sh --scenario tests/fixtures/paritydiff/guests/scenarios/showcase_trace.json`, 8 seeds in 16 s): `COMPARE guests/showcase_trace: {'DIFF': 9, 'MATCH': 36}` before logging, `{'KNOWN': 9, 'MATCH': 36}` after.

| Metric | Stat | 0.3.1 median [range] | Zig median | Effect |
|---|---|---|---:|---:|
| `park.cash` | final / mean / p50 | 1,231,480 [1,166,440..1,257,470] / 1,148,760 / 1,145,700 | 1,121,740 / 1,064,940 / 1,067,420 | −8.9% / −7.3% / −6.8% |
| `park.fin_food` | final / mean / p50 | 51,894 [43,020..54,720] / 25,020 / 24,474 | 38,370 / 19,563 / 19,266 | −26.1% / −21.8% / −21.3% |
| `park.fin_hotel` | p50 | 13,250 [2,500..22,500] | 2,250 | −83.0% |
| `park.guests` | mean / p50 | 384.5 [344..402] / 387 | 313.4 / 313.5 | −18.5% / −19.0% |

  The same causes as the 5-day books in [paritydiff-g6.md](paritydiff-g6.md) 1b (resort tried far less often in Zig, so fewer overnight guests and less food). `fin_hotel` mean and final are also −83% but sit inside 0.3.1's wide seed range, so they read MATCH; `fin_souvenirs` (−35 to −42%), `fin_rides` (−22 to −44%) and `fin_profit` (−22 to −31%) also read MATCH for the same reason. Matching closely: `visitors_total` (−0.2 to −0.7%), `rating` (−2 to −4%), `fin_tickets` (−3 to +9%), `livestock`, `dinosaurs`. `fin_upkeep`, `litter_tiles` and `litter_total` are 0 in every sample on both sides: inert in this scenario (upkeep is charged at the day's end; litter needs a check of the getters before it counts as covered).
- **Reserve census** (seeds 987, 718, 12345, 24 days, both versions): see [paritydiff-g6.md](paritydiff-g6.md) section 1. Large gap against 0.3.1 (Matt set no release bar): 0.3.1 kills 6–32 a day on every Day 16–24, all six Zig runs have zero-kill days.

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

1. Done before the pause and pushed on `dev`: `f9ddb2e5` (`reserve_trace` 16-seed A/A, 0 noisy, 8-seed baseline, Zig 18/18 MATCH), `c163d570` (`park.rating` × 5 to stars, Wave 1 scenarios, Bug #9 as `improvement`), and the `showcase_trace` 8-seed baseline.
2. Done 2026-12-19: `showcase_trace` A/A (0 noisy), Zig comparison (9 DIFF logged as `regression`), reserve census for both versions.
3. Still open to finish `item-155`:
   - `tests/run_all.sh -q` was not run in this resume (shared 4-core container; only `python3 -B -m unittest discover -s tools/paritydiff`, `static_sweep.py --check` and `zig build test-paritydiff` ran). No game code changed.
   - Check the `park.litter_*` and `park.fin_upkeep` getters on both sides (0 in every sample), or replace them with metrics that move inside the trace window.
   - The 9 `showcase_trace` regressions and the reserve hunting collapse go to item-142 (fixes), then re-run `tools/paritydiff/run.sh --scenario ...showcase_trace.json` and the six reserve runs.
   - Finish the item (`work.py finish item-155`) once the parent has pushed this.
